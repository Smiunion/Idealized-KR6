local Cycle = require("mods.illiana_patrol.cycle")
local config = require("mods.illiana_patrol.config")
local Defense = require("mods.illiana_patrol.defense")
local Forecast = require("mods.illiana_patrol.forecast")
local Planner = require("mods.illiana_patrol.planner")
local Work = require("mods.illiana_patrol.work")
local Road = require("mods.illiana_patrol.road")
local Rest = {}

local function copy(pos)
	return { x = pos.x, y = pos.y }
end

function Rest.injured(hero)
	local health = hero.health
	return health and not health.dead and type(health.hp) == "number" and
		type(health.hp_max) == "number" and health.hp < health.hp_max
end

function Rest.plan(owner, hero, state, zone, preferred, resume)
	local store = owner.store
	local zones = zone and { zone } or Defense.zones(owner, store)
	local origin = copy(hero.pos)
	state.rest_job = Work.start(function(checkpoint)
		local snapshot = Forecast.snapshot(owner, store)
		snapshot.checkpoint = checkpoint
		local best, score
		for _, area in ipairs(zones) do
			for _, pos in ipairs(Defense.candidates(owner, hero, store, area, preferred, checkpoint)) do
				checkpoint()
				local travel = Forecast.distance(origin, pos)
				local arrival = travel / math.max(1, hero.dragon.force_motion.max_v) + config.landing_setup_time
				if Planner.safe(hero, pos, snapshot, arrival + 3, config.landing_margin, arrival) then
					local value = travel + Forecast.distance(pos, area.pos) * 0.1
					if preferred then value = value + Forecast.distance(pos, preferred) * 2 end
					if not score or value < score then best, score = { pos = pos, zone = area }, value end
				end
			end
		end
		return best
	end)
	state.rest_job.resume = copy(resume or state.rest_return_anchor or state.anchor or hero.pos)
	owner.status = "Finding a safe healing area near map exits"
end

function Rest.command(owner, hero, state, anchor)
	local zones = Defense.zones(owner, owner.store)
	if #zones > 0 then
		local zone = Defense.at(owner, owner.store, anchor)
		if state.recovering or state.rest_job then
			state.rest_suppressed = true
			owner:request(hero, state, anchor)
			owner:notice("Auto healing paused - move into any healing area to resume")
		elseif zone then
			state.rest_suppressed = nil
			if Rest.injured(hero) then
				Rest.plan(owner, hero, state, zone, anchor, anchor)
				owner:restore_target(hero, state)
			else owner:request(hero, state, anchor) end
		else
			if Rest.injured(hero) then state.rest_suppressed = true end
			owner:request(hero, state, anchor)
		end
		return
	end
	local defense = state.defense_anchor
	local was_suppressed = state.rest_suppressed
	if not defense then
		state.defense_anchor = copy(anchor)
	elseif state.recovering then
		-- Every new manual order cancels this recovery, even at the same point.
		state.rest_suppressed = true
	elseif state.rest_suppressed then
		local dx, dy = anchor.x - defense.x, anchor.y - defense.y
		if dx * dx + dy * dy <= config.rest_rearm_radius ^ 2 then
			state.rest_suppressed = nil
		end
	elseif Rest.injured(hero) then
		state.rest_suppressed = true
	else
		state.defense_anchor = copy(anchor)
	end
	if Rest.injured(hero) and not state.rest_suppressed then
		Rest.request(owner, hero, state, state.defense_anchor)
	else
		owner:request(hero, state, anchor)
	end
	if not was_suppressed and state.rest_suppressed then
		owner:notice("Auto healing paused - move near the defense point to resume")
	elseif was_suppressed and not state.rest_suppressed then
		owner:notice("Auto healing resumed at the defense point")
	end
end

function Rest.check(owner, hero, state)
	local store = owner.store
	if state.rest_job then
		local job = state.rest_job
		if not Rest.injured(hero) then state.rest_job = nil; return end
		local done, result = Work.step(owner, store, job)
		if not done then return end
		state.rest_job = nil
		state.next_rest_check = store.tick_ts + config.rest_retry_interval
		if result then
			local snapshot = Forecast.snapshot(owner, store)
			local area = Defense.at(owner, store, result.pos)
			local arrival = Forecast.distance(hero.pos, result.pos) / math.max(1, hero.dragon.force_motion.max_v) + config.landing_setup_time
			if area and Road.landable(hero, result.pos, owner.paths) and
				Planner.safe(hero, result.pos, snapshot, arrival + 3, config.landing_margin, arrival) then
				Rest.request(owner, hero, state, result.pos, area, job.resume)
				return
			end
		end
		owner.status = "Healing areas threatened - waiting for a safe landing"
		return
	end
	if Rest.injured(hero) and not state.rest_suppressed and not state.request_job and not state.pending_anchor and
		not state.rest_pending and not Cycle.pending_cast(state) and store.tick_ts >= (state.next_rest_check or 0) then
		local zones = Defense.zones(owner, store)
		if #zones > 0 then
			state.next_rest_check = store.tick_ts + config.rest_retry_interval
			local safe = state.recovering and state.rest_zone and Defense.at(owner, store, state.rest_anchor) and
				Road.landable(hero, state.rest_anchor, owner.paths)
			if safe then
				safe = Planner.safe(hero, state.rest_anchor, Forecast.snapshot(owner, store), 1, config.landing_margin, 0)
			end
			if not safe then Rest.plan(owner, hero, state) end
			return
		end
	end
	if not state.recovering and not state.rest_suppressed and state.defense_anchor and
		not state.request_job and not state.pending_anchor and not Cycle.pending_cast(state) and Rest.injured(hero) and
		#Defense.zones(owner, store) == 0 then
		Rest.request(owner, hero, state, state.defense_anchor)
	end
end

function Rest.request(owner, hero, state, anchor, zone, resume)
	state.recovering, state.rest_pending = true, true
	state.rest_anchor = copy(anchor)
	state.rest_zone, state.rest_return_anchor = zone, copy(resume or state.rest_return_anchor or anchor)
	state.rest_job = nil
	state.flight_job, state.skill_job, state.skill_plan, state.request_job = nil, nil, nil, nil
	state.pending_anchor, state.pending_route, state.relocation_target = nil, nil, nil
	-- A move during a cast replaces the pending destination, but does not cut
	-- short the native skill. The finite rally is sent when its coroutine ends.
	owner:restore_target(hero, state)
	Rest.update(owner, hero, state)
end

function Rest.update(owner, hero, state)
	if not state.recovering then return end
	if state.rest_pending then
		if Cycle.busy(hero) or hero.pos == hero.dragon.pos and Cycle.waiting_for_shot(hero, state) then
			owner.status = "Healing point queued - finishing current attack"
			return
		end
		local anchor, zone, resume = copy(state.rest_anchor), state.rest_zone, copy(state.rest_return_anchor)
		owner:stop(hero, state)
		state.recovering, state.rest_anchor, state.anchor = true, anchor, copy(anchor)
		state.rest_zone, state.rest_return_anchor = zone, resume
		state.defense_anchor = copy(anchor)
		state.phase, state.target = "rest", copy(anchor)
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = state.target, copy(anchor), true
		if hero.pos == hero.dragon.pos then
			hero.dragon.ride_to, hero.dragon.carry_to = state.target, state.target
		end
	end
	-- Let the original idle regeneration run. Reserve new skills so they do not
	-- keep restarting casts at the healing point; never change HP or regen timing.
	Cycle.hold_skills(hero, state, true)
	if hero.pos ~= hero.dragon.pos then
		for _, attack in ipairs(hero.ranged and hero.ranged.attacks or {}) do Cycle.hold_attack(state, attack) end
	end
	local dx, dy = hero.pos.x - state.rest_anchor.x, hero.pos.y - state.rest_anchor.y
	local sprite = hero.render and hero.render.sprites[1]
	local utils = package.loaded.utils
	local landing = sprite and sprite.name == "walk_2_out" and utils and
		utils.animation_finished and not utils.animation_finished(hero, 1)
	local arrived = hero.pos ~= hero.dragon.pos and not hero.mount_ts and not hero.nav_rally.new and
		dx * dx + dy * dy < 100 and not landing and not Cycle.busy(hero)
	-- A native airborne shot can finish after the carrier reaches its target;
	-- the dragon's follow step may move the rider before transfer_out runs.
	-- Once grounded, use one ordinary walk to finish reaching the healing point.
	if not arrived and not state.rest_adjusted and hero.pos ~= hero.dragon.pos and not hero.mount_ts and
		not hero.nav_rally.new and not landing and not Cycle.busy(hero) and
		(hero.transfer_arrived or sprite and sprite.name == "idle") and dx * dx + dy * dy >= 100 then
		state.rest_adjusted = true
		hero.nav_rally.new = true
	end
	if arrived and not Rest.injured(hero) then
		local anchor = copy(state.rest_return_anchor or state.rest_anchor)
		owner:request(hero, state, anchor)
		owner.status = "Health full - resuming patrol"
	else
		owner.status = arrived and "Resting until full health" or "Moving to healing point"
	end
end

return Rest
