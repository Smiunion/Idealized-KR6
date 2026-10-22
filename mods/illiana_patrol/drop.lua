local Cycle = require("mods.illiana_patrol.cycle")
local Mark = require("mods.illiana_patrol.mark")
local Kite = require("mods.illiana_patrol.kite")
local Road = require("mods.illiana_patrol.road")
local config = require("mods.illiana_patrol.config")
local Drop = {}

local function copy(pos) return { x = pos.x, y = pos.y } end

local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- Only project the human onto legal ground. No enemy, damage or skill score
-- participates in this choice, and the dragon keeps its current firing point.
function Drop.ground_point(owner, hero)
	local origin = hero.dragon.pos
	if Road.landable(hero, origin, owner.paths) then return copy(origin) end
	local nodes = owner.paths:nearest_nodes(origin.x, origin.y, nil, { 1, 2, 3 }, true, NF_RALLY)
	local best, closest
	for i = 1, math.min(8, #nodes) do
		local node = nodes[i]
		for _, point in ipairs(Road.candidates(owner.paths, node[1], node[3], config,
			function(pos) return Road.landable(hero, pos, owner.paths) end)) do
			local d = distance(point, origin)
			if not closest or d < closest then best, closest = point, d end
		end
	end
	return best
end

function Drop.clear(hero, state)
	local drop = state.auto_mark
	if not drop then return end
	Kite.clear(hero, state)
	if hero.transfer.min_distance == math.huge then hero.transfer.min_distance = drop.min_distance end
	if hero.dragon.follow_distance == math.huge then hero.dragon.follow_distance = drop.follow_distance end
	state.auto_mark = nil
end

function Drop.install(owner)
	local utils = package.loaded.utils
	if not utils or not utils.animation_start or utils._illiana_drop_hook then return end
	local animation_start = utils.animation_start
	utils.animation_start = function(entity, name, ...)
		local state = owner.states[entity]
		local drop = state and state.auto_mark
		if drop and not drop.placed and name == "walk_2_out" and entity.pos ~= entity.dragon.pos then
			-- Native transfer_out already detached the position and restored the
			-- human's combat fields. Keep its animation and place only the human.
			entity.pos.x, entity.pos.y = drop.ground.x, drop.ground.y
			state.target = copy(drop.ground)
			entity.nav_rally.pos, entity.nav_rally.center = state.target, copy(drop.ground)
			drop.placed = true
		end
		return animation_start(entity, name, ...)
	end
	utils._illiana_drop_hook = true
end

function Drop.dragon_step(dragon, dest)
	local entry = dragon._illiana_patrol
	local hero, state = entry and entry.hero, entry and entry.state
	local drop = state and state.auto_mark
	if not drop or hero.health.dead or dragon.cast_ult or dragon.ult_path then return false end
	if hero.pos == dragon.pos then
		-- Let the original carry loop reach its destination without moving the
		-- shared rider position while the human finishes its current attack.
		dest.x, dest.y = drop.origin.x, drop.origin.y
	elseif dragon.chase or dragon.ride_to or dragon.carry_to then
		return false
	end
	dragon.force_motion.v.x, dragon.force_motion.v.y = 0, 0
	dragon.force_motion.a.x, dragon.force_motion.a.y = 0, 0
	return true
end

local function pickup(owner, hero, state, now)
	state.mark_open, state.stun_open = nil, nil
	Cycle.reserve(hero, state)
	-- Human landing and stun waits accept a native rally interrupt. Only the
	-- dragon's active cast must finish, including the last mark's cancellation.
	if Cycle.dragon_busy(hero) then return end
	Drop.clear(hero, state)
	if not owner:begin(hero, state, state.anchor, state.route:copy()) then return end
	-- Track pickup through the actual remount. A native landing/ground coroutine
	-- may consume the first rally before starting the dragon's chase.
	state.relocation_target = copy(state.route.hover_pos or state.route:sample(state.route:project(state.anchor)))
	state.next_cycle_check = now + config.skill_check_interval
	owner.status = "No native mark targets - picking up Illiana"
end

function Drop.update(owner, hero, state, store)
	local now, dragon = store.tick_ts, hero.dragon
	local drop = state.auto_mark
	if not drop then
		if state.breath_window and hero.pos == dragon.pos then
			state.breath_window, state.mark_open, state.stun_open, state.breath_open = nil, nil, nil, nil
			Cycle.release(state)
		end
		if state.relocation_target then
			if hero.pos == dragon.pos and distance(hero.pos, state.relocation_target) <= 2 then
				state.relocation_target = nil
			else
				if hero.pos ~= dragon.pos and not Cycle.busy(hero) and not hero.nav_rally.new and
					not dragon.chase and not hero.mount_ts then hero.nav_rally.new = true end
				return
			end
		end
		if hero.pos ~= dragon.pos or Cycle.busy(hero) or now < (state.next_cycle_check or 0) then return end
		if not Mark.ready(owner, hero, state, store) then return end
		local point = Drop.ground_point(owner, hero)
		if not point then state.next_cycle_check = now + config.skill_check_interval; return end
		drop = { origin = copy(dragon.pos), ground = point, min_distance = hero.transfer.min_distance,
			follow_distance = dragon.follow_distance }
		state.auto_mark, state.phase = drop, "mark_drop"
		state.flight_job, state.skill_job, state.skill_plan = nil, nil, nil
		state.breath_window, state.mark_open, state.breath_open, state.stun_open = true, nil, nil, nil
		hero.transfer.min_distance, dragon.follow_distance = math.huge, math.huge
		state.target = copy(dragon.pos)
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = state.target, copy(state.target), true
		dragon.ride_to, dragon.carry_to = state.target, state.target
	end
	-- Recheck while still descending, before opening ground skills or waiting
	-- for the landing animation. An empty window must not start another stun.
	if not Mark.ready(owner, hero, state, store) then drop.finishing = true end
	state.breath_window, state.mark_open, state.breath_open, state.stun_open = true, drop.placed and not drop.finishing, nil, nil
	Cycle.reserve(hero, state)
	if drop.finishing then pickup(owner, hero, state, now); return end
	if not drop.placed or hero.pos == dragon.pos or hero.mount_ts then return end
	local sprite = hero.render.sprites[1]
	if sprite.name == "walk_2_out" and not package.loaded.utils.animation_finished(hero, 1) then return end
	state.phase = "mark_ground"
	local kiting = Kite.update(owner, hero, state, store, Cycle, true)
	if state.mark_kite then drop.moving, state.mark_kite.continuous = true, true end
	-- The human's original stun picker owns cooldowns, target count and throw
	-- timing. Once threatened, walking keeps priority until this mark window ends.
	state.stun_open = not drop.moving and not kiting and not hero.nav_rally.new
	Cycle.reserve(hero, state)
	owner.status = drop.moving and "Marking - continuous human dodge" or "Marking - native human stun enabled"
end

return Drop
