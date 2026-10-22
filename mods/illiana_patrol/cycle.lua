local config = require("mods.illiana_patrol.config")
local Planner = require("mods.illiana_patrol.planner")
local Work = require("mods.illiana_patrol.work")
local Tactics = require("mods.illiana_patrol.tactics")
local Rotation = require("mods.illiana_patrol.rotation")
local Melee = require("mods.illiana_patrol.melee")
local F = require("mods.illiana_patrol.forecast")
local Kite = require("mods.illiana_patrol.kite")
local Cycle = {}

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

local function attacks(hero)
	local dragon = hero.dragon
	local list = hero.timed_attacks and hero.timed_attacks.list or {}
	return {
		skill_a = dragon and dragon.ranged and dragon.ranged.attacks[2],
		skill_b = list[2], ultimate = list[3]
	}
end

local function animation_busy(entity, name)
	local sprite = entity.render and entity.render.sprites[1]
	local utils = package.loaded.utils
	return name and sprite and sprite.name == name and utils and
		utils.animation_finished and not utils.animation_finished(entity, 1)
end

function Cycle.dragon_busy(hero)
	local dragon = hero.dragon
	if not dragon then return false end
	if hero.cast_ult or dragon.cast_ult or dragon.ult_path or dragon.treat or
		hero.dragon_skill_c_in_progress or hero.can_transfer == false then return true end
	local skills = attacks(hero)
	local sprite = dragon.render and dragon.render.sprites[1]
	-- A finished mark animation can still be suspended inside its native
	-- coroutine. It clears the sprite to idle before checking bite in the same
	-- resume; issuing a rally in that tail can collide with the bite startup.
	if sprite and skills.skill_a and skills.skill_a.animation and sprite.name == skills.skill_a.animation then return true end
	return false
end

function Cycle.busy(hero)
	if not hero.dragon then return false end
	if Cycle.dragon_busy(hero) then return true end
	local skills = attacks(hero)
	return animation_busy(hero, skills.skill_b and skills.skill_b.animation) or
		animation_busy(hero, skills.ultimate and skills.ultimate.animation)
end

function Cycle.record_projectile(owner, entity, store)
	if not entity.bullet then return end
	local hero = store.entities[entity.bullet.source_id]
	local state = hero and owner.states[hero]
	if not state or hero.template_name ~= "hero_illiana" or not hero.dragon or hero.pos ~= hero.dragon.pos then return end
	local attack = hero.ranged and hero.ranged.attacks[1]
	local sprite = hero.render.sprites[1]
	if attack and entity.template_name == attack.bullet and sprite.name == attack.animation then
		state.air_shot_ts = sprite.ts
	end
end

function Cycle.waiting_for_shot(hero, state)
	local attack = hero.ranged and hero.ranged.attacks[1]
	local sprite = hero.render and hero.render.sprites[1]
	return attack and sprite and animation_busy(hero, attack.animation) and state.air_shot_ts ~= sprite.ts
end

function Cycle.record(hero, state, skill, now)
	for _, name in ipairs({ "skill_a", "skill_b", "skill_c", "ultimate" }) do
		if hero.hero.skills[name] == skill then
			state.completed = state.completed or {}
			state.completed[name] = (state.completed[name] or 0) + 1
			state.last_cast = now
			return
		end
	end
end

function Cycle.pending_cast(state)
	if not state.cast_committed or not state.goals then return false end
	for name, before in pairs(state.goals) do
		if (state.completed and state.completed[name] or 0) <= before then return true end
	end
	return false
end

Cycle.plan = Planner.select
Cycle.validate = Planner.validate

function Cycle.release(state)
	for attack, cooldown in pairs(state.reservations or {}) do
		if attack.cooldown == math.huge then attack.cooldown = cooldown end
	end
	state.reservations = nil
end

function Cycle.hold_attack(state, attack)
	if not attack or attack.disabled or type(attack.ts) ~= "number" or type(attack.cooldown) ~= "number" then return end
	state.reservations = state.reservations or {}
	if attack.cooldown ~= math.huge then state.reservations[attack] = attack.cooldown end
	attack.cooldown = math.huge
end

local function release_attack(state, attack)
	local saved = attack and state.reservations and state.reservations[attack]
	if saved then
		if attack.cooldown == math.huge then attack.cooldown = saved end
		state.reservations[attack] = nil
	end
end

function Cycle.hold_skills(hero, state, include_breath)
	local dragon = hero.dragon
	if not dragon then return end
	local list = hero.timed_attacks and hero.timed_attacks.list or {}
	state.reservations = state.reservations or {}
	local candidates = { dragon.ranged and dragon.ranged.attacks[1], dragon.ranged and dragon.ranged.attacks[2],
		dragon.timed_attacks and dragon.timed_attacks.list[1], list[2], include_breath and list[3] or nil }
	for _, attack in pairs(candidates) do
		Cycle.hold_attack(state, attack)
	end
end

function Cycle.reserve(hero, state)
	if not state.breath_window then return end
	Cycle.hold_skills(hero, state, true)
	-- The native dragon falls through from mark to its basic ball in the same
	-- resume. Reserve that animation too, so it cannot delay breath or pickup.
	if state.manual_ground and not (state.rotation and state.rotation.kind) and
		not state.mark_open and not state.breath_open and not state.stun_open then
		release_attack(state, hero.dragon.ranged.attacks[1])
	end
	if state.mark_open then release_attack(state, hero.dragon.ranged.attacks[2]) end
	if state.stun_open then release_attack(state, hero.timed_attacks.list[2]) end
	if state.breath_open then release_attack(state, hero.timed_attacks.list[3]) end
end

local function resume(owner, hero, state, now, message, failed)
	-- Geometry did not change while casting; resume the cached route instead
	-- of rescanning the whole map after every ground window.
	state.stun_open, state.breath_open, state.mark_open, state.rotation = nil, nil, nil, nil
	if failed and state.landing then
		state.rejected_landing = { pos = { x = state.landing.x, y = state.landing.y },
			kind = state.cast_kind, until_ts = now + config.skill_rejected_point_time }
	end
	state.ready_plan, state.confirmed_at, state.next_confirm_check = nil, nil, nil
	if state.phase == "approach" and hero.pos == hero.dragon.pos then
		-- Cancelling an airborne preview needs no rally and must not cancel a shot.
		state.phase, state.goals, state.breath_window, state.cast_kind = "patrol", nil, nil, nil
		if not state.route.hover_pos and state.route.project then
			state.route.offset, state.route.joining = state.route:project(hero.pos), true
		end
		Cycle.release(state)
	else
		Cycle.reserve(hero, state)
		owner:begin(hero, state, state.anchor, state.route:copy())
	end
	state.next_cycle_check = now + (failed and config.skill_failed_retry_delay or config.skill_retry_delay)
	owner.status = message
end

function Cycle.update(owner, hero, state, store)
	if not state.route then return end
	local now = store.tick_ts
	if state.breath_window and state.phase == "patrol" and hero.pos == hero.dragon.pos then
		state.breath_window, state.cast_kind, state.stun_open, state.followup = nil, nil, nil, nil
		state.breath_open, state.mark_open, state.rotation = nil, nil, nil
		Cycle.release(state)
	end
	Cycle.reserve(hero, state)
	if state.relocation_target then
		if hero.pos == hero.dragon.pos and distance(hero.pos, state.relocation_target) <= config.relocation_arrival_radius then
			state.relocation_target = nil
			state.next_cycle_check = now + config.relocation_settle_time
			owner.status = state.route.hover_pos and "Hover position reached" or "New patrol center reached"
		else
			local sprite = hero.render and hero.render.sprites[1]
			if hero.pos ~= hero.dragon.pos and not Cycle.busy(hero) and not hero.nav_rally.new and
				not hero.dragon.chase and not hero.mount_ts and sprite and sprite.name == "idle" then
				-- An old landing coroutine can consume the rally issued when a
				-- sliced route finishes. Retry only an idle, unstarted pickup.
				hero.nav_rally.new = true
			end
			owner.status = "Moving to new patrol center - skills deferred"
			return
		end
	end
	if owner.mode ~= "skills" and owner.mode ~= "mark" then
		if state.mark_kite then
			Kite.clear(hero, state)
			state.mark_open, state.stun_open = nil, nil
			Cycle.reserve(hero, state)
		end
		state.waiting_for_shot = nil
		state.skill_job, state.skill_plan = nil, nil
		if not state.breath_window then Cycle.release(state) end
		if state.phase ~= "patrol" and not Cycle.busy(hero) then
			resume(owner, hero, state, now, "Patrolling")
		end
		return
	end
	if state.phase == "patrol" then
		-- Wait for the native pickup and attack initialization before reserving
		-- a landing window; do not reschedule while still approaching the dragon.
		if hero.pos ~= hero.dragon.pos or Cycle.busy(hero) then return end
		if not state.skill_job and not state.skill_plan and now < (state.next_cycle_check or 0) then return end
		-- Do not run a full search before the protected shot only to discard it.
		-- Continue a sliced search during later windups, but never land in one.
		if not state.skill_job and Cycle.waiting_for_shot(hero, state) then
			state.waiting_for_shot = true
			owner.status = "Finishing current shot before landing"
			return
		end
		state.waiting_for_shot = nil
		if not state.skill_job and not state.skill_plan then
			state.flight_job = nil
			state.skill_job = Work.start(function(checkpoint)
				return Cycle.plan(owner, hero, state, store, checkpoint)
			end)
		end
		if state.skill_job then
			local done, plan = Work.step(owner, store, state.skill_job)
			if not done then return end
			state.skill_job, state.skill_plan = nil, plan
			state.next_cycle_check = now + config.skill_check_interval
		end
		if not state.skill_plan then return end
		if Cycle.waiting_for_shot(hero, state) then state.waiting_for_shot = true; return end
		-- Validate only the selected point with fresh targets after the shot.
		local plan = Cycle.validate(owner, hero, state, store, state.skill_plan)
		state.skill_plan = nil
		if not plan then return end
		state.phase, state.landing, state.goals = "approach", plan.pos, plan.goals
		state.due_at, state.economy = plan.due_at, plan.economy
		state.phase_ts, state.last_cast = now, nil
		state.breath_window = true
		state.cast_kind = plan.kind or (plan.goals.ultimate ~= nil and "breath" or "stun")
		state.stun_open, state.followup, state.breath_open, state.mark_open, state.rotation = nil, nil, nil, nil, nil
		state.ready_plan, state.confirmed_at, state.next_confirm_check = plan, nil, 0
		Cycle.reserve(hero, state)
		owner.status = "Approaching skill point while airborne"
		return
	end
	if state.phase == "approach" then
		if now - state.phase_ts > config.skill_landing_timeout then
			resume(owner, hero, state, now, "Skill preview expired - staying airborne", true)
			return
		end
		if hero.pos ~= hero.dragon.pos or distance(hero.pos, state.landing) > 2 then return end
		if now < (state.next_confirm_check or 0) and (not state.confirmed_at or
			now - state.confirmed_at < config.skill_confirm_time or Cycle.waiting_for_shot(hero, state)) then return end
		state.next_confirm_check = now + 0.1
		local plan = Cycle.validate(owner, hero, state, store, state.ready_plan)
		if not plan then
			resume(owner, hero, state, now, "Skill window changed - staying airborne", true)
			return
		end
		state.ready_plan = plan
		local attack = state.cast_kind == "mark" and hero.dragon.ranged.attacks[2] or
			hero.timed_attacks.list[state.cast_kind == "stun" and 2 or 3]
		if Tactics.remaining(attack, state, now) > 0 then
			state.confirmed_at = nil
			owner.status = "Hovering - waiting for skill cooldown"
			return
		end
		state.confirmed_at = state.confirmed_at or now
		if now - state.confirmed_at < config.skill_confirm_time or Cycle.waiting_for_shot(hero, state) then
			owner.status = "Hovering - confirming skill window"
			return
		end
		state.phase, state.phase_ts, state.cast_committed = "landing", now, true
		state.due_at, state.economy = plan.due_at, plan.economy
		state.ready_plan, state.confirmed_at = nil, nil
		state.target.x, state.target.y = plan.pos.x, plan.pos.y
		hero.nav_rally.pos = state.target
		hero.nav_rally.center = { x = plan.pos.x, y = plan.pos.y }
		hero.nav_rally.new = true
		if hero.pos == hero.dragon.pos then
			hero.dragon.ride_to, hero.dragon.carry_to = state.target, state.target
		end
		owner.status = state.cast_kind == "mark" and "Landing for continuous marking" or
			state.cast_kind == "stun" and "Landing to defend with stun" or "Landing for Dragon Breath"
		return
	end
	-- The final airborne check commits this cast. Once dismounted, release only
	-- the approved skill and let the native coroutine retry its legal targets.
	-- Only a new melee-contact risk can revoke the committed ground window;
	-- missing targets, ranged presence and native retry delays keep their cast.
	if state.mark_kite then
		if Kite.update(owner, hero, state, store, Cycle) == "done" then
			resume(owner, hero, state, now, "Mark targets exhausted - taking off")
		end
		return
	end
	local grounded = hero.pos ~= hero.dragon.pos and not hero.mount_ts and
		not hero.nav_rally.new and not animation_busy(hero, "walk_2_out")
	if not grounded then owner.status = "Landing - committed skill pending"; return end
	if state.phase ~= "ground" then state.phase, state.phase_ts = "ground", now end
	local marking = state.rotation and state.rotation.kind == "mark" or not state.rotation and state.cast_kind == "mark"
	if config.mark_kiting then
		local kiting = Kite.update(owner, hero, state, store, Cycle)
		if kiting == "done" then resume(owner, hero, state, now, "Mark targets exhausted - taking off") end
		if kiting then return end
	end
	if not (marking and config.mark_kiting) and config.landing_melee_safety and not state.melee_retreat and now >= (state.next_melee_check or 0) then
		state.next_melee_check = now + config.skill_check_interval
		local horizon = config.landing_melee_window
		if not state.rotation and state.cast_kind == "breath" and state.economy then
			horizon = math.max(horizon, state.economy.duration)
		end
		state.melee_retreat = not Melee.assess(hero, hero.pos, F.snapshot(owner, store), horizon, 0, hero.nav_rally.center)
	end
	if state.melee_retreat then
		-- Stop scheduling new actions, but let a native windup generate its shot
		-- or an already-running breath finish before handing back to pickup.
		state.mark_open, state.breath_open, state.stun_open = nil, nil, nil
		Cycle.reserve(hero, state)
		if not Cycle.busy(hero) then resume(owner, hero, state, now, "Melee approaching - resuming flight", true) end
		return
	end
	if Rotation.update(owner, hero, state, store, false, Cycle) then
		resume(owner, hero, state, now, "Skill rotation complete - taking off")
	else owner.status = "Casting - mark, breath and concurrent stun" end
end

function Cycle.ground(owner, hero, state, store)
	state.breath_window = true
	Cycle.reserve(hero, state)
	if state.pending_ground or hero.pos == hero.dragon.pos or hero.mount_ts or
		animation_busy(hero, "walk_2_out") then return end
	if state.mark_kite or not hero.nav_rally.new then
		local kiting = Kite.update(owner, hero, state, store, Cycle, true)
		if kiting and kiting ~= "done" then return end
	end
	if hero.nav_rally.new then return end
	if not state.rotation and store.tick_ts < (state.next_ground_check or 0) then return end
	if Rotation.update(owner, hero, state, store, true, Cycle) then
		state.rotation = nil
		state.next_ground_check = store.tick_ts + config.skill_check_interval
	end
end

return Cycle
