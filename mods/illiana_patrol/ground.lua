local Cycle = require("mods.illiana_patrol.cycle")
local Escape = require("mods.illiana_patrol.escape")
local Kite = require("mods.illiana_patrol.kite")
local Drop = require("mods.illiana_patrol.drop")
local Repeat = require("mods.illiana_patrol.mark_repeat")
local Ground = {}

local function copy(pos)
	return { x = pos.x, y = pos.y }
end

function Ground.request(owner, hero, state, anchor)
	Kite.clear(hero, state)
	Drop.clear(hero, state)
	state.kite_hit_until = nil
	if owner.mode ~= "mark" and Escape.active(hero) then return Escape.request(owner, hero, state, anchor, "ground") end
	state.manual_ground, state.pending_ground = true, copy(anchor)
	state.after_mark_command = nil
	state.request_job, state.pending_anchor, state.pending_route = nil, nil, nil
	state.flight_job, state.skill_job, state.skill_plan, state.rest_job = nil, nil, nil, nil
	state.recovering, state.rest_pending = nil, nil
	if owner.mode == "mark" then
		state.rotation, state.mark_open, state.breath_open, state.stun_open = nil, nil, nil, nil
		if Repeat.busy(hero) then state.breath_window = true; Cycle.reserve(hero, state) end
	end
	-- Preserve the current shot or native skill until it can hand off. This
	-- destination replaces older commands without running the landing planner.
	owner:restore_target(hero, state)
end

local function native_update(owner, hero, state)
	if state.pending_ground then
		-- Do not let the next rally consume a generated ball's cancellation.
		-- Other human skills keep the original command interruption behavior.
		if Repeat.busy(hero) then
			owner.status = "Ground command queued - finishing mark cancellation"
			return
		end
		local anchor = state.pending_ground
		owner:stop(hero, state)
		state.manual_ground, state.phase = true, "manual_ground"
		state.anchor, state.defense_anchor, state.target = copy(anchor), copy(anchor), copy(anchor)
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = state.target, copy(anchor), true
		if hero.pos == hero.dragon.pos then
			hero.dragon.ride_to, hero.dragon.carry_to = state.target, state.target
		end
	end
	-- No skill reservation, kiting, follow override, regeneration scheduling or
	-- positional correction after handing this destination to the original AI.
	state.ground_arrived = hero.pos ~= hero.dragon.pos and not hero.mount_ts and not hero.nav_rally.new
	owner.status = "Native ground control - mark tail cancellation only"
end

function Ground.update(owner, hero, state)
	if owner.mode == "mark" then return native_update(owner, hero, state) end
	if state.pending_ground then
		if Cycle.busy(hero) or hero.pos == hero.dragon.pos and Cycle.waiting_for_shot(hero, state) then
			owner.status = "Ground point queued - finishing current attack"
			return
		end
		local anchor = state.pending_ground
		owner:stop(hero, state)
		state.manual_ground, state.phase = true, "manual_ground"
		state.anchor, state.defense_anchor, state.target = copy(anchor), copy(anchor), copy(anchor)
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = state.target, copy(anchor), true
		if hero.pos == hero.dragon.pos then
			hero.dragon.ride_to, hero.dragon.carry_to = state.target, state.target
		end
	end
	-- The native carrier can drift during the rider's final attack. Complete
	-- arrival with one ordinary walk, then leave combat and regeneration native.
	if not state.ground_arrived and hero.pos ~= hero.dragon.pos and not hero.mount_ts and
		not hero.nav_rally.new and not Cycle.busy(hero) then
		local sprite = hero.render and hero.render.sprites[1]
		local utils = package.loaded.utils
		local landing = sprite and sprite.name == "walk_2_out" and utils and
			utils.animation_finished and not utils.animation_finished(hero, 1)
		local dx, dy = hero.pos.x - state.target.x, hero.pos.y - state.target.y
		if not landing and dx * dx + dy * dy < 100 then
			state.ground_arrived = true
		elseif not landing and not state.ground_adjusted and
			(hero.transfer_arrived or sprite and sprite.name == "idle") then
			state.ground_adjusted, hero.nav_rally.new = true, true
		end
	end
	Cycle.ground(owner, hero, state, owner.store)
	owner.status = "Manual ground position - skill priority and idle healing"
end

return Ground
