local Road = require("mods.illiana_patrol.road")
local Skills = require("mods.illiana_patrol.osnir_skills")
local Audio = require("mods.illiana_patrol.osnir_audio")
local Osnir = {}
local mute_targets = setmetatable({}, { __mode = "k" })
local mute_context = setmetatable({}, { __mode = "k" })
local main_thread = {}
local function copy(p) return { x = p.x, y = p.y } end
local function distance2(a, b) return (a.x - b.x)^2 + (a.y - b.y)^2 end

local function without_sound(event, fn, ...)
	local thread = coroutine.running() or main_thread
	local previous = mute_context[thread]
	mute_context[thread] = event
	local result = fn(...)
	mute_context[thread] = previous
	return result
end

local function command(hero, point)
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = point, copy(point), true
	hero.nav_grid.waypoints = {}
	mute_targets[hero] = point
end

local function stop(hero, state)
	-- A new player or story command already owns the rally: never replace it.
	if state.target and hero.nav_rally.pos == state.target then
		state.stop_target = copy(hero.pos)
		command(hero, state.stop_target)
		hero.motion.dest, hero.motion.arrived = copy(hero.pos), true
		hero.motion.speed.x, hero.motion.speed.y = 0, 0
	end
	state.target, state.points, state.cancel_restart, state.restart_target = nil, nil, nil, nil
end

function Osnir.clear(owner)
	for hero, state in pairs(owner.osnir_states or {}) do stop(hero, state) end
	owner.osnir_states = setmetatable({}, { __mode = "k" })
end

local function endpoints(owner, hero, anchor, from)
	local paths = owner.paths
	local function accept(point) return Road.landable(hero, point, paths) end
	if not accept(anchor) or not Road.segment_valid(from, anchor, accept) then return end

	local function segment(dx, dy)
		local length = math.sqrt(dx * dx + dy * dy)
		if length < 0.001 then return end
		dx, dy = 0.1 * dx / length, 0.1 * dy / length
		local a = { x = anchor.x + dx, y = anchor.y + dy }
		local b = { x = anchor.x - dx, y = anchor.y - dy }
		if not accept(a) then a = anchor end
		if not accept(b) then b = anchor end
		if a == b or not Road.segment_valid(a, b, accept) then return end
		-- A rally to the current position never enters the native walk coroutine.
		if distance2(from, a) < distance2(from, b) then a, b = b, a end
		if Road.segment_valid(from, a, accept) then return { a, b } end
	end

	for _, node in ipairs(paths:nearest_nodes(anchor.x, anchor.y, nil, { 1 }, true, NF_RALLY)) do
		local pi, ni = node[1], node[3]
		local before, after = paths:node_pos(pi, 1, ni - 1), paths:node_pos(pi, 1, ni + 1)
		local dx, dy = after.x - before.x, after.y - before.y
		if dx ~= 0 or dy ~= 0 then
			local points = segment(dx, dy)
			if points then return points end
			-- At a corner both tangent ends can be outside. Take an inward step.
			local center = paths:node_pos(pi, 1, ni)
			return segment(center.x - anchor.x, center.y - anchor.y) or segment(-dy, dx)
		end
		-- One-node branches have no tangent. Try the next nearest road.
	end
end

local function start_patrol(owner, hero, state)
	local trail = state.slot_trail
	while trail and #trail > 0 and distance2(hero.pos, trail[#trail]) < 1e-12 do table.remove(trail) end
	if trail and #trail == 0 then trail, state.slot_trail = nil, nil end
	local from = trail and trail[1] or hero.pos
	local points = endpoints(owner, hero, state.anchor, from)
	if not points and distance2(from, state.anchor) > 0.000001 then
		points = endpoints(owner, hero, from, from)
	end
	if not points then return false end
	state.points = points
	if state.facing == nil then state.facing = hero.render.sprites[1].flip_x == true end
	if trail then
		-- Retrace the steps that native melee actually took outside rally terrain.
		state.index, state.target = nil, copy(trail[#trail])
	else
		state.index, state.target = 1, copy(points[1])
	end
	command(hero, state.target)
	return true
end

function Osnir.set_hold(owner, hero, hold)
	local state = owner.osnir_states[hero]
	if not state then
		state = { anchor = copy(hero.nav_rally.pos), manual = true }
		owner.osnir_states[hero] = state
	end
	local target = hero.nav_rally.pos
	if not rawequal(state.input_target, target) then Audio.manual_move() end
	state.hold, state.input_target = hold, target
end

local function resume_from_melee(owner, hero, state)
	if not state or state.manual or state.hold or hero.health.dead or hero.unit.is_stunned or
		hero.hero.skills.skill_a.level <= 0 or hero.nav_rally.new then return false end
	if state.target then command(hero, state.target)
	elseif not start_patrol(owner, hero, state) then return false end
	state.plan, state.next_check = nil, nil
	return true
end

function Osnir.update(owner, store)
	if not owner.osnir_enabled or owner.compatible == false then Osnir.clear(owner); return end
	for _, hero in owner.entities:filter_iter(store.entities, "hero", "nav_rally") do
		if hero.template_name == "hero_osnir" and hero.walk_attack then
			local state = owner.osnir_states[hero]
			if not state then
				state = { anchor = copy(hero.nav_rally.pos), manual = true }
				owner.osnir_states[hero] = state
			end
			local r = hero.nav_rally
			if r.new and r.pos ~= state.target and r.pos ~= state.stop_target and r.pos ~= state.restart_target then
				state.hold = state.input_target == r.pos and state.hold or false
				state.input_target, state.manual_target, state.slot_trail = nil, r.pos, nil
				state.anchor, state.manual, state.target, state.points = copy(r.pos), true, nil, nil
				state.next_check, state.plan, state.facing, state.cancel_restart, state.restart_target = nil, nil, nil, nil, nil
			end
			local basic = hero.melee.attacks[1]
			if hero.render.sprites[1].name == basic.animation then resume_from_melee(owner, hero, state) end
			if hero.health.dead or hero.pending_removal or hero.unit.is_stunned or hero.hero.skills.skill_a.level <= 0 then
				stop(hero, state)
				state.plan = nil
				if hero.health.dead then state.facing, state.slot_trail = nil, nil end
			elseif state.manual and (r.new or distance2(hero.pos, r.pos) > 0.01) then
				-- Let the complete native manual route finish first.
			elseif state.plan and state.plan.started and not state.plan.done then
				-- Native cast owns windup, damage, cooldown and recovery.
			elseif state.plan and state.plan.done and state.plan.kind == "slam" and hero.antler_last_ts ~= hero.melee.attacks[2].ts then
				-- Give the native update its next iteration to commit heal and random CD.
			elseif not state.next_check or store.tick_ts >= state.next_check then
				state.manual, state.next_check = nil, store.tick_ts + 0.2
				local targets = package.loaded.utils.find_targets_in_range(store.entities, hero.pos, 0,
					hero.walk_attack.radius, F_RANGED, require("bit").bor(F_FRIEND, F_FLYING))
				local running_targets = targets
				if state.hold then running_targets = nil end
				state.plan = Skills.choose(owner, hero, store, running_targets)
				if state.plan and state.target and state.plan.kind ~= "ulti" and
					(state.slot_trail or hero.walk_attack_active and not hero.walk_attack_hit_done) then
					state.plan = nil -- Finish the return or current run hit before an optional skill.
				end
				if state.plan then
					stop(hero, state)
				elseif not state.hold and (state.slot_trail or targets and #targets > 0) then
					if not state.target then
						start_patrol(owner, hero, state)
					end
				elseif state.target then
					stop(hero, state)
				end
			end
		end
	end
end

function Osnir.install(owner)
	Audio.install(owner)
	Skills.install(owner)
	local scripts = package.loaded.scripts
	local native = scripts and scripts.hero_osnir
	if native and native.walk_step and not native._osnir_facing_hook then
		local walk_step = native.walk_step
		local do_walk_attack = native.do_walk_attack
		native.do_walk_attack = function(store, hero)
			if owner.osnir_states[hero] then
				return without_sound(hero.walk_attack_sound, do_walk_attack, store, hero)
			end
			return do_walk_attack(store, hero)
		end
		native.walk_step = function(store, hero, ...)
			local result = walk_step(store, hero, ...)
			local state = owner.osnir_states[hero]
			local automatic = state and state.target and hero.nav_rally.pos == state.target
			local manual = state and state.manual and hero.nav_rally.pos == state.manual_target and
				distance2(hero.pos, state.manual_target) > 0.000001
			if state and (automatic or manual) and not hero.nav_rally.new then
				-- The repeated rally cancels recovery through the native movement flow.
				-- It is still one automatic route, not a new journey worth extra XP.
				if state.cancel_restart then
					hero.walk_attack_xp_pending, state.cancel_restart = false, nil
				end
				-- Moving attacks hit around the hero, independently of sprite facing.
				if automatic then hero.render.sprites[1].flip_x = state.facing end
				if hero.walk_attack_active and hero.walk_attack_hit_done and
					(not automatic or distance2(hero.pos, state.target) > 1e-12) then
					if automatic then command(hero, state.target)
					else
						-- The current waypoint was removed from the queue by the native
						-- coroutine. Put it back before restarting, preserving the route.
						if not hero.motion.arrived and distance2(hero.motion.dest, hero.nav_rally.pos) > 0.000001 then
							table.insert(hero.nav_grid.waypoints, 1, copy(hero.motion.dest))
						end
						hero.nav_rally.new = true
						mute_targets[hero] = hero.nav_rally.pos
					end
					state.restart_target = hero.nav_rally.pos
					state.cancel_restart, state.next_check = true, nil
				end
			end
			return result
		end
		native._osnir_facing_hook = true
	end
	local U, SU, S = package.loaded.utils, package.loaded.script_utils, package.loaded.sound_db
	if not U or not U.walk or not SU or not SU.y_hero_new_rally or not S or not S.queue or U._osnir_patrol_hook then return end
	local walk, rally, queue = U.walk, SU.y_hero_new_rally, S.queue
	local melee = SU.y_soldier_do_single_melee_attack
	SU.y_soldier_do_single_melee_attack = function(store, hero, target, attack)
		if attack == hero.melee.attacks[1] and resume_from_melee(owner, hero, owner.osnir_states[hero]) then return false end
		return melee(store, hero, target, attack)
	end
	U.walk = function(hero, dt, ...)
		local state = owner.osnir_states[hero]
		local slot_move = state and not state.manual and not state.hold and not state.target and hero.soldier.target_id
		local x, y = hero.pos.x, hero.pos.y
		local result = walk(hero, dt, ...)
		if slot_move and (x ~= hero.pos.x or y ~= hero.pos.y) then
			if Road.landable(hero, hero.pos, owner.paths) then
				state.slot_trail = nil
			else
				local previous = { x = x, y = y }
				if not state.slot_trail and Road.landable(hero, previous, owner.paths) then state.slot_trail = {} end
				if state.slot_trail then table.insert(state.slot_trail, previous) end
			end
		end
		if state and state.target and hero.nav_rally.pos == state.target and not hero.nav_rally.new and
			not hero.health.dead and not hero.unit.is_stunned and hero.motion.arrived then
			if not state.index then
				table.remove(state.slot_trail)
				local point = state.slot_trail[#state.slot_trail]
				if point then
					state.target.x, state.target.y = point.x, point.y
					U.set_destination(hero, point)
					return false
				end
			end
			local index = state.index and 3 - state.index or 1
			state.slot_trail = nil
			local point = state.points[index]
			if Road.segment_valid(hero.pos, point, function(p) return Road.landable(hero, p, owner.paths) end) then
				state.index = index
				-- Arrival is real; switch the next destination before the coroutine
				-- checks arrived, keeping its native attack loop and route alive.
				state.target.x, state.target.y = point.x, point.y
				U.set_destination(hero, point)
				return false
			end
			stop(hero, state)
		end
		return result
	end
	S.queue = function(self, event, ...)
		local thread = coroutine.running() or main_thread
		if event and mute_context[thread] == event then mute_context[thread] = nil; return end
		return queue(self, event, ...)
	end
	SU.y_hero_new_rally = function(store, hero, ...)
		if hero.nav_rally.new then
			local target = hero.nav_rally.pos
			local automatic = rawequal(mute_targets[hero], target)
			mute_targets[hero] = nil
			-- The final automatic stop can outlive the managed state.
			if automatic then
				return without_sound(hero.sound_events and hero.sound_events.change_rally_point, rally, store, hero, ...)
			end
		end
		return rally(store, hero, ...)
	end
	U._osnir_patrol_hook = true
end

return Osnir
