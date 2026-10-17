local F = require("mods.illiana_patrol.forecast")
local Planner = require("mods.illiana_patrol.planner")
local Economy = require("mods.illiana_patrol.economy")
local Mark = require("mods.illiana_patrol.mark")
local Tactics = require("mods.illiana_patrol.tactics")
local config = require("mods.illiana_patrol.config")
local Rotation = {}
local names = { mark = "skill_a", breath = "ultimate", stun = "skill_b" }

local function completed(state, kind)
	return state.completed and state.completed[names[kind]] or 0
end

local function select_next(owner, hero, state, store, session)
	local snapshot = F.snapshot(owner, store)
	local list = hero.timed_attacks.list
	if not session.done.mark and Tactics.remaining(hero.dragon.ranged.attacks[2], state, store.tick_ts) == 0 then
		local mark = Mark.predict(owner, hero, snapshot, hero.pos, 0)
		if mark and Mark.evaluate(owner, hero, state, snapshot, store, mark, session.manual).worthwhile then return "mark" end
	end
	if not session.done.breath and Tactics.remaining(list[3], state, store.tick_ts) == 0 then
		local breath = Planner.breath(owner, hero, snapshot, hero.pos, 0)
		if breath and (session.manual or Economy.evaluate(owner, hero, state, snapshot, store, hero.pos, breath).worthwhile) then
			return "breath"
		end
	end
	-- Automatic rotations fit the grenade into breath. Do not add a new ground
	-- stop after mark/breath just to spend a non-damaging ability. Manual ground
	-- has no flight opportunity cost and may use it as the last ready action.
	if session.manual and not session.done.stun and
		Tactics.stun(owner, hero, state, snapshot, hero.pos, 0, true, store.tick_ts) then return "stun" end
end

local function start(state, session, kind, now)
	session.kind, session.before, session.opened_at = kind, completed(state, kind), now
	state.goals = { [names[kind]] = session.before }
	state.mark_open, state.breath_open, state.stun_open = kind == "mark", kind == "breath", kind == "stun"
end

-- Human and dragon have separate native coroutines. Once feeding has started,
-- the human's stun may run alongside the dragon's breath, without a second stop.
function Rotation.update(owner, hero, state, store, manual, cycle)
	local session = state.rotation
	if not session then
		session = { done = {}, manual = manual }
		state.rotation = session
		local kind
		if manual then
			kind = select_next(owner, hero, state, store, session)
		else
			kind = state.cast_kind
		end
		if kind then start(state, session, kind, store.tick_ts) end
	end
	local kind = session.kind
	if not kind then return true end
	if kind == "breath" and hero.dragon.ult_path and not session.stun_before and not session.done.stun and
		store.tick_ts >= (session.next_stun_check or 0) then
		session.next_stun_check = store.tick_ts + config.skill_check_interval
		if Tactics.remaining(hero.timed_attacks.list[2], state, store.tick_ts) == 0 then
			local snapshot = F.snapshot(owner, store)
			if Tactics.stun(owner, hero, state, snapshot, hero.pos, 0, true, store.tick_ts) then
				session.stun_before = completed(state, "stun")
				state.goals.skill_b, state.stun_open = session.stun_before, true
			end
		end
	end
	if session.stun_before and completed(state, "stun") > session.stun_before then
		session.done.stun, state.stun_open = true, nil
	end
	local finished = completed(state, kind) > session.before
	session.cast_done = session.cast_done or finished
	local busy = cycle.busy(hero)
	-- A blocked native cast may retry without ever starting. Do not turn that
	-- retry into an indefinite ground hold; move on to another ready action.
	local expired = session.cast_done and not busy and store.tick_ts - session.opened_at > 2
	if finished or expired then
		session.done[kind] = true
		if kind == "mark" then state.mark_open = nil end
		if kind == "breath" then state.breath_open = nil end
		if kind == "stun" then state.stun_open = nil end
	end
	cycle.reserve(hero, state)
	if busy or not (finished or expired) then return false end
	if kind == "breath" and session.stun_before then
		-- Do not retry a concurrent grenade after the breath just to consume CD.
		session.done.stun, state.stun_open = true, nil
	end
	local next_kind = select_next(owner, hero, state, store, session)
	if not next_kind then
		state.mark_open, state.breath_open, state.stun_open = nil, nil, nil
		cycle.reserve(hero, state)
		return true
	end
	start(state, session, next_kind, store.tick_ts)
	cycle.reserve(hero, state)
	return false
end

return Rotation
