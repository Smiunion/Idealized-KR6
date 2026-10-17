local config = require("mods.illiana_patrol.config")
local Road = require("mods.illiana_patrol.road")
local Bolin = {}
local update_hero
local mute_context = setmetatable({}, { __mode = "k" })
local main_thread = {}

local function copy(pos)
	return { x = pos.x, y = pos.y }
end

local function distance2(a, b)
	return (a.x - b.x)^2 + (a.y - b.y)^2
end

local function basic_animation(hero)
	local sprite = hero.render and hero.render.sprites[1]
	if sprite and (sprite.name == "shoot" or sprite.name == "shootup" or sprite.name == "shootdown") then
		return sprite
	end
end

function Bolin.clear(owner)
	for _, state in pairs(owner.bolin_states or {}) do
		for attack, cooldown in pairs(state.reservations or {}) do
			if attack.cooldown == math.huge then attack.cooldown = cooldown end
		end
	end
	mute_context = setmetatable({}, { __mode = "k" })
	owner.bolin_states = setmetatable({}, { __mode = "k" })
	owner.bolin_status = owner.bolin_enabled and "Bolin: waiting for a basic shot" or "Bolin: OFF"
end

local function reserve(owner, hero, state)
	local list = hero.timed_attacks and hero.timed_attacks.list or {}
	state.reservations = state.reservations or {}
	for index = 1, 2 do
		local attack = list[index]
		local held = attack and state.reservations[attack]
		if attack and not attack.disabled and type(attack.cooldown) == "number" and (index == 2 or owner.bolin_rapid_only) then
			if not held then state.reservations[attack] = attack.cooldown end
			attack.cooldown = math.huge
		elseif held then
			if attack.cooldown == math.huge then attack.cooldown = held end
			state.reservations[attack] = nil
		end
	end
end

local function command(hero, state, dest)
	state.target, state.moving, state.mute_target = dest, true, dest
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = dest, copy(dest), true
	hero.nav_grid.waypoints = {}
end

function Bolin.install(owner)
	local su, sound = package.loaded.script_utils, package.loaded.sound_db
	if not su or not sound or not su.y_hero_new_rally or not sound.queue or su._bolin_mute_hook then return end
	local rally, queue = su.y_hero_new_rally, sound.queue
	sound.queue = function(self, event, ...)
		local thread = coroutine.running() or main_thread
		if event and mute_context[thread] == event then
			mute_context[thread] = nil
			return
		end
		return queue(self, event, ...)
	end
	su.y_hero_new_rally = function(store, hero, ...)
		local state = owner.bolin_states[hero]
		local thread = coroutine.running() or main_thread
		if state and hero.nav_rally.new and state.mute_target == hero.nav_rally.pos then
			state.mute_target = nil
			mute_context[thread] = hero.sound_events and hero.sound_events.change_rally_point
		end
		-- Native rally queues its voice before its first yield. Consume only that
		-- event in this hero's coroutine, leaving manual orders and other voices.
		local result = rally(store, hero, ...)
		mute_context[thread] = nil
		return result
	end
	su._bolin_mute_hook = true
end

function Bolin.record(owner, entity, store)
	if not owner.bolin_enabled or store.paused or store.game_outcome or not entity.bullet then return end
	local hero = store.entities[entity.bullet.source_id]
	if not hero or hero.template_name ~= "hero_bolin" then return end
	local state = owner.bolin_states[hero]
	local attack = hero.ranged and hero.ranged.attacks[1]
	local sprite = basic_animation(hero)
	local ultimate = hero.hero and hero.hero.skills and hero.hero.skills.ultimate
	local rapid = hero.render and hero.render.sprites[1]
	if state and ultimate and (entity.template_name == ultimate.bullet or entity.template_name == ultimate.bullet_skill_c) and
		rapid and type(rapid.name) == "string" and rapid.name:match("^powershoot.*%d$") then
		if rapid.name:match("1$") then state.rapid_count = 0 end
		state.rapid_count = (state.rapid_count or 0) + 1
		local skill = hero.timed_attacks.list[3]
		if state.rapid_count == skill.shot_count and rapid.name:match("3$") and not hero.health.dead and
			not hero.unit.is_stunned and not hero.nav_rally.new and not state.moving then
			command(hero, state, copy(hero.pos))
			-- Native cancellation skips the completion award. All rounds now
			-- exist, so settle it once; the native rally branch sets the cooldown.
			package.loaded.script_utils.hero_gain_xp_from_skill(hero, ultimate)
			state.rapid_count = nil
		end
		return
	end
	-- Observe the fully constructed projectile at the native insertion queue.
	-- Skill C replaces the basic bullet; rapid recovery is handled separately.
	if state and attack and entity.template_name == attack.bullet and sprite then
		state.shot = { animation_ts = sprite.ts, target_id = entity.bullet.target_id }
		-- The bullet is complete. The native coroutine checks rally.new again
		-- immediately after queueing it, so recovery can end in this same tick.
		update_hero(hero, state, store)
	end
end

function Bolin.destination(hero, state, store)
	local step = math.max(0, math.min(8, config.bolin_step_distance or 0))
	local anchor = state.anchor
	local target = state.shot and store.entities[state.shot.target_id]
	local range = hero.ranged.attacks[1].max_range
	local function accept(pos)
		local bounds = store.visible_coords
		if bounds and (pos.x < bounds.left or pos.x > bounds.right or pos.y < bounds.bottom or pos.y > bounds.top) then return false end
		return Road.walkable(hero, pos)
	end
	-- The native recovery checks rally.new before testing whether a walk is
	-- needed. An independent same-position target cancels recovery without drift.
	if step == 0 then
		if accept(hero.pos) then return copy(hero.pos) end
		return
	end
	local function valid(pos)
		local d = distance2(hero.pos, pos)
		return d >= 0.25 and d <= (step * 2)^2 and
			(not target or package.loaded.utils.is_inside_ellipse(target.pos, pos, range)) and
			distance2(anchor, pos) <= step^2 + 0.001 and Road.segment_valid(hero.pos, pos, accept)
	end
	-- Return to the commanded position on alternate shots, preventing drift.
	if valid(anchor) then return copy(anchor) end
	local dx, dy = 1, 0
	if target then
		-- Approach the target instead of stepping out of range at its boundary.
		dx, dy = target.pos.x - hero.pos.x, target.pos.y - hero.pos.y
		local length = math.sqrt(dx * dx + dy * dy)
		if length > 0.001 then dx, dy = dx / length, dy / length else dx, dy = 1, 0 end
	end
	for i = 0, 7 do
		local angle = i * math.pi / 4
		local x, y = dx * math.cos(angle) - dy * math.sin(angle), dx * math.sin(angle) + dy * math.cos(angle)
		local pos = { x = anchor.x + step * x, y = anchor.y + step * y }
		if valid(pos) then return pos end
	end
end

update_hero = function(hero, state, store)
	local rally = hero.nav_rally
	if rally.new and rally.pos ~= state.target then
		state.anchor, state.target = copy(rally.pos), nil
		state.moving, state.shot = true, nil
		state.mute_target, state.rapid_count = nil, nil
	end
	if hero.health.dead or hero.pending_removal or hero.unit.is_stunned then
		state.shot = nil
		return "unavailable"
	end
	if rally.new then return "moving" end
	if state.moving then
		if distance2(hero.pos, rally.pos) > 0.01 then return "moving" end
		state.moving = nil
	end
	local shot = state.shot
	if not shot then return "ready" end
	local sprite = basic_animation(hero)
	local utils = package.loaded.utils
	if not sprite or sprite.ts ~= shot.animation_ts or utils.animation_finished(hero, 1) or
		hero.soldier.target_id then
		state.shot = nil
		return "ready"
	end
	local dest = Bolin.destination(hero, state, store)
	state.shot = nil
	if not dest then return "no space" end
	command(hero, state, dest)
	-- The original rally coroutine performs the walk and cancels the recovery.
	-- It also applies its own retry delay; no cooldown or animation fields change.
	return "stepping"
end

function Bolin.update(owner, store)
	if not owner.bolin_enabled then return end
	local count, stepping, moving = 0, 0, 0
	for _, hero in owner.entities:filter_iter(store.entities, "hero", "nav_rally") do
		if hero.template_name == "hero_bolin" then
			count = count + 1
			local state = owner.bolin_states[hero]
			if not state then
				state = { anchor = copy(hero.nav_rally.pos), moving = not hero.motion.arrived }
				owner.bolin_states[hero] = state
			end
			reserve(owner, hero, state)
			local status = update_hero(hero, state, store)
			if status == "stepping" then stepping = stepping + 1 end
			if status == "moving" then moving = moving + 1 end
		end
	end
	owner.bolin_status = count == 0 and "Bolin: not deployed" or
		(stepping > 0 and "Bolin: step after confirmed shot" or
		(moving > 0 and "Bolin: moving to destination" or
		(owner.bolin_rapid_only and "Bolin: rapid fire only" or "Bolin: rapid fire and smoke mortar")))
end

return Bolin
