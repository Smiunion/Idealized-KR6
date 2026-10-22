local config = require("mods.illiana_patrol.config")
local Rider = {}
local pulses = {}
local running = false

local function eligible(owner, hero, state, store)
	return config.hover_attack_cancel and owner.enabled and owner.compatible and owner.store == store and
		not store.paused and not store.game_outcome and not owner.cinematic and
		hero.template_name == "hero_illiana" and not hero.health.dead and not hero.pending_removal and
		hero.dragon and hero.pos == hero.dragon.pos and not hero.mount_ts and not hero.transfer_arrived and
		not hero.unit.is_stunned and state.route and state.route.hover_pos and state.phase == "patrol" and
		not state.manual_ground and not state.auto_mark and not state.recovering and not state.escape and
		not state.input_command and not state.pending_anchor and not state.pending_ground and
		not state.request_job and not state.rest_job and not state.after_mark_command and
		hero.nav_rally and not hero.nav_rally.new
end

local function restore(pulse)
	local hero, state = pulse.hero, pulse.state
	-- A real command replaces the rally point and/or the input record. Never
	-- clear that command while releasing the one-tick automatic interrupt.
	if hero.nav_rally == pulse.rally and pulse.rally.pos == pulse.pos and
		pulse.rally.center == pulse.center and state.input_command == pulse.command then
		pulse.rally.new = false
	end
end

function Rider.clear(hero, state)
	if state.rider_pulse then restore(state.rider_pulse) end
	state.rider_pulse, state.rider_shot, state.rider_seen_ts, state.rider_cancelled_ts = nil, nil, nil, nil
end

local function pulse(owner, hero, state, store)
	local shot = state.rider_shot
	if not shot or state.rider_pulse then return end
	local attack = hero.ranged and hero.ranged.attacks[1]
	local sprite = hero.render and hero.render.sprites[1]
	local utils = package.loaded.utils
	if not eligible(owner, hero, state, store) or not attack or attack ~= shot.attack or
		not sprite or sprite.hidden or sprite.name ~= "walk_2_attack" or sprite.ts ~= shot.cast_ts or
		store.tick_ts - sprite.ts < (attack.shoot_time or 0) or
		not utils or utils.animation_finished(hero, 1) then
		state.rider_shot = nil
		return
	end

	local rally = hero.nav_rally
	local entry = { hero = hero, state = state, shot = shot, rally = rally,
		pos = rally.pos, center = rally.center, command = state.input_command }
	state.rider_pulse = entry
	pulses[#pulses + 1] = entry
	-- Only the native post-projectile wait sees this flag. Restore it before
	-- the riding loop can process a new destination on the next script tick.
	rally.new = true
end

function Rider.record(owner, entity, store)
	local hero = entity.bullet and store.entities[entity.bullet.source_id]
	local state = hero and owner.states[hero]
	if not state or not eligible(owner, hero, state, store) then return end
	local attack = hero.ranged and hero.ranged.attacks[1]
	local sprite = hero.render and hero.render.sprites[1]
	if not attack or entity.template_name ~= attack.bullet or not sprite or
		sprite.name ~= "walk_2_attack" or not sprite.ts or
		store.tick_ts - sprite.ts < (attack.shoot_time or 0) or state.rider_seen_ts == sprite.ts then return end
	state.rider_seen_ts = sprite.ts
	state.rider_shot = { cast_ts = sprite.ts, attack = attack }
	if running then pulse(owner, hero, state, store) end
end

function Rider.before_tick(owner, store)
	running = true
	for hero, state in pairs(owner.states) do pulse(owner, hero, state, store) end
end

function Rider.after_tick()
	for _, entry in ipairs(pulses) do
		local state = entry.state
		if state.rider_pulse == entry then
			restore(entry)
			state.rider_cancelled_ts = entry.shot.cast_ts
			state.rider_pulse, state.rider_shot = nil, nil
		end
	end
	pulses = {}
	running = false
end

function Rider.install(owner)
	local su, utils = package.loaded.script_utils, package.loaded.utils
	if not su or not su.soldier_pick_ranged_target_and_attack or not utils or su._illiana_rider_hook then return end
	local original = su.soldier_pick_ranged_target_and_attack
	su.soldier_pick_ranged_target_and_attack = function(store, hero)
		local state = owner.states[hero]
		if not owner.enabled or owner.cinematic or not state or not state.route or
			hero.template_name ~= "hero_illiana" or not hero.dragon or hero.pos ~= hero.dragon.pos then
			return original(store, hero)
		end
		local basic = hero.ranged and hero.ranged.attacks[1]
		if not basic then return original(store, hero) end
		-- Native range checks use the ground projection even when the rider is
		-- above the enemy. Remove the inner ring only during managed hover picks.
		local minimum = basic.min_range
		if state.route.hover_pos then basic.min_range = 0 end
		local ok, target, attack, predicted = pcall(original, store, hero)
		basic.min_range = minimum
		if not ok then error(target, 0) end
		local sprite = hero.render and hero.render.sprites[1]
		-- The native riding loop leaves a finished non-looping shot on screen
		-- when no target can be selected. A confirmed cancellation also ends recovery.
		if not attack and sprite and not sprite.hidden and sprite.name == "walk_2_attack" and
			(utils.animation_finished(hero, 1) or state.rider_cancelled_ts == sprite.ts) then
			utils.animation_start(hero, "walk_2", nil, store.tick_ts, true, 1, true)
		end
		return target, attack, predicted
	end
	su._illiana_rider_hook = true
end

return Rider
