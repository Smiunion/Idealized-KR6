local F = require("mods.illiana_patrol.forecast")
local Mark = require("mods.illiana_patrol.mark")
local Melee = require("mods.illiana_patrol.melee")
local Road = require("mods.illiana_patrol.road")
local config = require("mods.illiana_patrol.config")
local Kite = {}
local voices = setmetatable({}, { __mode = "k" })
local main_thread = {}

local function copy(pos) return { x = pos.x, y = pos.y } end

function Kite.clear(hero, state)
	local kite = state.mark_kite
	if not kite then return end
	if hero.transfer.min_distance == math.huge then hero.transfer.min_distance = kite.min_distance end
	if hero.dragon and hero.dragon.follow_distance == math.huge then hero.dragon.follow_distance = kite.follow_distance end
	state.mark_kite = nil
end

function Kite.observe(hero, state, now)
	local hp = hero.health.hp
	local hit = hero.regen and hero.regen.last_hit_ts
	if not hero.health.dead and hero.dragon and hero.pos ~= hero.dragon.pos and
		(hp and state.kite_hp and hp < state.kite_hp or
			hit and state.kite_last_hit and hit > state.kite_last_hit) then
		state.kite_hit_until = now + config.kite_hit_duration
	end
	state.kite_hp, state.kite_last_hit = hp, hit
end

function Kite.install(owner)
	local utils, sound = package.loaded.utils, package.loaded.sound_db
	if not utils or not utils.unblock_target or not sound or not sound.queue or utils._illiana_kite_hook then return end
	local unblock, queue = utils.unblock_target, sound.queue
	utils.unblock_target = function(store, hero, ...)
		local state = owner.states[hero]
		local kite = state and state.mark_kite
		if kite and kite.mute_target == hero.nav_rally.pos then
			voices[coroutine.running() or main_thread] = { hero = hero, target = kite.mute_target,
				event = hero.sound_events and hero.sound_events.change_rally_point, ts = store.tick_ts }
			kite.mute_target = nil
		end
		return unblock(store, hero, ...)
	end
	sound.queue = function(self, event, ...)
		local thread = coroutine.running() or main_thread
		local voice = voices[thread]
		if voice then
			voices[thread] = nil
			if event and event == voice.event and owner.store and voice.ts == owner.store.tick_ts and
				voice.hero.nav_rally.pos == voice.target then return end
		end
		return queue(self, event, ...)
	end
	utils._illiana_kite_hook = true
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
	state.target, state.mark_kite.target, state.mark_kite.mute_target = target, target, target
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = target, copy(target), true
	hero.nav_grid.waypoints = {}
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
function Kite.update(owner, hero, state, store, cycle, ground_hold)
	local kite, now = state.mark_kite, store.tick_ts
	local contact = hero.soldier and hero.soldier.target_id
	local hit = now < (state.kite_hit_until or 0)
	if not config.mark_kiting or hero.pos == hero.dragon.pos or hero.mount_ts or hero.health.dead or
		hero.pending_removal or state.pending_ground or state.pending_anchor or state.request_job or state.escape then return end
	if not kite and not contact and not hit and now < (state.next_kite_check or 0) then return end
	if not kite then
		state.next_kite_check = now + config.mark_kite_step
		local snapshot = F.snapshot(owner, store)
		if not contact and not hit and Melee.assess(hero, hero.pos, snapshot, 0.35, 0, hero.nav_rally.center) then return end
		kite = { min_distance = hero.transfer.min_distance, follow_distance = hero.dragon.follow_distance,
			next_move = now, ground_hold = ground_hold }
		state.mark_kite = kite
		hero.dragon._illiana_patrol = hero.dragon._illiana_patrol or { hero = hero, state = state }
		hero.transfer.min_distance, hero.dragon.follow_distance = math.huge, math.huge
		state.rotation, state.melee_retreat = nil, nil
	end
	state.breath_window = true
	state.mark_open, state.breath_open, state.stun_open = true, nil, nil
	if now >= (kite.next_targets or 0) then
		kite.next_targets = now + config.mark_kite_step
		if not kite.ground_hold and not Mark.ready(owner, hero, state, store) then kite.finishing = true end
	end
	if kite.finishing then
		state.mark_open, state.stun_open = nil, nil
		cycle.reserve(hero, state)
		if not cycle.busy(hero) then
			Kite.clear(hero, state)
			return "done"
		end
	end
	cycle.reserve(hero, state)
	if now >= kite.next_move or contact and not hero.nav_rally.new then
		kite.next_move = now + config.mark_kite_step
		local snapshot = F.snapshot(owner, store)
		local safe = not contact and Melee.assess(hero, hero.pos, snapshot, 0.35, 0, hero.nav_rally.center)
		if state.auto_mark then kite.continuous = true end
		local arrived = not kite.target or F.distance(hero.pos, kite.target) < 5
		if safe and arrived and not hit and not kite.continuous then
			if kite.ground_hold then
				Kite.clear(hero, state)
				state.mark_open = nil
				return "done"
			end
			if F.distance(hero.pos, hero.dragon.pos) < 35 then return true end
		end
		if arrived or not safe then
			local point = Kite.point(owner, hero, snapshot)
			if point then walk(hero, state, point)
			elseif contact then walk(hero, state, hero.pos) end
		end
	end
	owner.status = "Marking - human dodging near Sparky"
	return true
end

return Kite
