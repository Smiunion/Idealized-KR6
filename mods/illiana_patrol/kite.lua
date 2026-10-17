local F = require("mods.illiana_patrol.forecast")
local Mark = require("mods.illiana_patrol.mark")
local Melee = require("mods.illiana_patrol.melee")
local Road = require("mods.illiana_patrol.road")
local Tactics = require("mods.illiana_patrol.tactics")
local config = require("mods.illiana_patrol.config")
local Kite = {}

local function copy(pos) return { x = pos.x, y = pos.y } end

function Kite.clear(hero, state)
	local kite = state.mark_kite
	if not kite then return end
	if hero.transfer.min_distance == math.huge then hero.transfer.min_distance = kite.min_distance end
	if hero.dragon and hero.dragon.follow_distance == math.huge then hero.dragon.follow_distance = kite.follow_distance end
	state.mark_kite = nil
end

-- The original dragon follows the human between shots. During an owned
-- ground dodge, hold only that follow step; real pickup/breath always wins.
function Kite.dragon_step(dragon, dest)
	local entry = dragon._illiana_patrol
	local hero, state = entry and entry.hero, entry and entry.state
	local kite = state and state.mark_kite
	if not kite or dragon.chase or dragon.ride_to or dragon.carry_to or dragon.cast_ult or
		dragon.ult_path or hero.health.dead or hero.pos == dragon.pos then return false end
	local offset = dragon.offset
	if math.abs(dest.x - hero.pos.x - offset.x) > 0.01 or
		math.abs(dest.y - hero.pos.y - offset.y) > 0.01 then return false end
	dragon.force_motion.v.x, dragon.force_motion.v.y = 0, 0
	dragon.force_motion.a.x, dragon.force_motion.a.y = 0, 0
	return true
end

local function walk(hero, state, point)
	local target = copy(point)
	state.target, state.mark_kite.target = target, target
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = target, copy(target), true
	hero.nav_grid.waypoints = {}
end

local function stun_ready(hero, state, store)
	local attack = hero.timed_attacks.list[2]
	if Tactics.remaining(attack, state, store.tick_ts) > 0 then return false end
	local utils = package.loaded.utils
	local target, targets = utils.find_foremost_enemy(store.entities, hero.pos, 0,
		attack.max_range, 0, attack.flags, attack.bans)
	return target and targets and #targets >= (attack.min_targets or 3)
end

function Kite.point(owner, hero, snapshot)
	local dragon, best, score = hero.dragon, nil, -math.huge
	local function consider(pos)
		local distance = F.distance(hero.pos, pos)
		if distance < 8 or not Road.landable(hero, pos, owner.paths) or
			not Road.segment_valid(hero.pos, pos, function(p) return Road.walkable(hero, p) end) then return end
		local travel = distance / math.max(1, hero.motion.max_speed)
		local _, clearance = Melee.assess(hero, pos, snapshot, travel + 0.35, travel, pos, true)
		local value = math.min(40, clearance) * 4 - F.distance(pos, dragon.pos) * 0.6 - distance * 0.1
		if value > score then best, score = pos, value end
	end
	consider({ x = dragon.pos.x - dragon.offset.x, y = dragon.pos.y - dragon.offset.y })
	for _, center in ipairs({ hero.pos, dragon.pos }) do
		for _, radius in ipairs({ 20, 40, 64 }) do
			for i = 0, 7 do
				local angle = i * math.pi / 4
				consider({ x = center.x + radius * math.cos(angle), y = center.y + radius * math.sin(angle) })
			end
		end
	end
	return best
end

-- Returns nil for the ordinary stationary rotation, true while dodging, and
-- "done" once its native actions can hand off to pickup.
function Kite.update(owner, hero, state, store, cycle)
	local kite, now = state.mark_kite, store.tick_ts
	if not kite and (not config.mark_kiting or now < (state.next_kite_check or 0)) then return end
	if not kite then
		state.next_kite_check = now + config.mark_kite_step
		local snapshot = F.snapshot(owner, store)
		if Melee.assess(hero, hero.pos, snapshot, 0.35, 0, hero.nav_rally.center) then return end
		kite = { min_distance = hero.transfer.min_distance, follow_distance = hero.dragon.follow_distance,
			next_move = now, stun_before = state.completed and state.completed.skill_b or 0 }
		state.mark_kite = kite
		hero.transfer.min_distance, hero.dragon.follow_distance = math.huge, math.huge
		state.rotation, state.melee_retreat = nil, nil
		if stun_ready(hero, state, store) then
			kite.stun_started = now
			-- A same-point native rally releases any existing melee lock before
			-- offering the human's grenade, without requesting a dragon pickup.
			walk(hero, state, hero.pos)
		end
	end
	state.mark_open, state.breath_open, state.stun_open = true, nil, kite.stun_started ~= nil
	if now >= (kite.next_targets or 0) then
		kite.next_targets = now + config.mark_kite_step
		if not Mark.ready(owner, hero, state, store) then kite.finishing = true end
	end
	if kite.finishing then
		state.mark_open, state.stun_open = nil, nil
		cycle.reserve(hero, state)
		if cycle.busy(hero) then return true end
		Kite.clear(hero, state)
		return "done"
	end
	if kite.stun_started then
		local attack = hero.timed_attacks.list[2]
		local sprite = hero.render.sprites[1]
		local busy = sprite.name == attack.animation and not package.loaded.utils.animation_finished(hero, 1)
		local fired = (state.completed and state.completed.skill_b or 0) > kite.stun_before
		if busy or not fired and now - kite.stun_started < (attack.shoot_time or 0.9) + 1 then
			cycle.reserve(hero, state)
			return true
		end
		kite.stun_started, state.stun_open = nil, nil
	end
	cycle.reserve(hero, state)
	if now >= kite.next_move then
		kite.next_move = now + config.mark_kite_step
		local snapshot = F.snapshot(owner, store)
		local safe = Melee.assess(hero, hero.pos, snapshot, 0.35, 0, hero.nav_rally.center)
		local arrived = not kite.target or F.distance(hero.pos, kite.target) < 5
		if not safe and stun_ready(hero, state, store) then
			kite.stun_started, kite.stun_before = now, state.completed and state.completed.skill_b or 0
			state.stun_open = true
			walk(hero, state, hero.pos)
			cycle.reserve(hero, state)
			return true
		end
		if safe and arrived and F.distance(hero.pos, hero.dragon.pos) < 35 then return true end
		if arrived or not safe then
			local point = Kite.point(owner, hero, snapshot)
			if point then walk(hero, state, point) end
		end
	end
	owner.status = "Marking - human dodging near Sparky"
	return true
end

return Kite
