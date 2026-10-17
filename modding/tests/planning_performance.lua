require("mods.illiana_patrol.config").flight_style = "curve"
package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local config = require("mods.illiana_patrol.config")
local Flight = require("mods.illiana_patrol.flight")
local Airspace = require("mods.illiana_patrol.airspace")
local Planner = require("mods.illiana_patrol.planner")
local Forecast = require("mods.illiana_patrol.forecast")
local Work = require("mods.illiana_patrol.work")
local Level = require("modding.tests.real_level")
local Rest = require("mods.illiana_patrol.rest")
local Defense = require("mods.illiana_patrol.defense")
local scans, original_scan = 0, Airspace.scan
Airspace.scan = function(...)
	scans = scans + 1
	return original_scan(...)
end

for _, level in ipairs({ 14, 15, 18 }) do
	local paths, grid, bounds, terrain, data = Level.load(level)
	local anchor = level == 14 and { x = 461, y = 356 } or level == 15 and { x = 508, y = 465 } or paths:node_pos(1, 1, 60)
	local hero = { pos = { x = anchor.x, y = anchor.y }, nav_grid = { valid_terrains = TERRAIN_LAND },
		unit = { damage_factor = 2 }, melee = { range = 72 },
		ranged = { attacks = { { bullet = "bullet_illiana_basic", max_range = 165, min_range = 70 } } },
		timed_attacks = { list = {
			[2] = { ts = -100, cooldown = 15, max_range = 165, min_targets = 3 },
			[3] = { ts = -100, cooldown = 35, detection_range = 200, min_targets = 3, distance = 50 }
		} },
		dragon = { flight_height = 60, force_motion = { max_v = 540 }, timed_attacks = { list = {
			{ ts = -100, cooldown = 1, detection_range = 165, damage_min = 50, damage_max = 50 },
			{ distance = 50, decal_fire_ground_aura = "aura_illiana_ult_ground_fire", random_for_node = 4, distance_between_nodes = 4 }
		} } }
	}
	hero.dragon.pos = hero.pos
	local store = { tick_ts = 1, tick_length = 1 / 60, visible_coords = bounds, entities = {} }
	for i = 1, 120 do
		local pi = (i - 1) % #paths.paths + 1
		local nearest = paths:nearest_nodes(anchor.x, anchor.y, { pi })[1]
		local ni = math.max(paths:get_visible_start_node(pi), nearest[3] - 15 - (i % 20))
		store.entities[i] = { enemy = {}, health = { dead = false, hp = 1000 }, vis = { flags = 0, bans = 0 },
			nav_path = { pi = pi, spi = 1, ni = ni }, pos = paths:node_pos(pi, 1, ni),
			motion = { speed = { x = 16, y = 0 } } }
	end
	local owner = { geometry = "curve", paths = paths, store = store, entities = {
		filter_iter = function(self, entities) return pairs(entities) end,
		get_template = function(self, name)
			if name == "bullet_illiana_basic" then
				return { bullet = { damage_min = 16, damage_max = 31, damage_type = DAMAGE_PHYSICAL, use_unit_damage_factor = true } }
			elseif name == "aura_illiana_ult_ground_fire" then
				return { aura = { damage_min = 3, damage_max = 5, damage_type = DAMAGE_TRUE, radius = 50, duration = 3, cycle_time = 0.25 } }
			end
		end
	} }
	local function run(job)
		local count, worst, total, result = 0, 0, 0
		while true do
			store.tick_ts = store.tick_ts + store.tick_length
			Work.begin(owner, store)
			local started = os.clock()
			local done, value = Work.step(owner, store, job)
			local elapsed = os.clock() - started
			count, total, worst = count + 1, total + elapsed, math.max(worst, elapsed)
			if done then result = value; break end
			assert(count < 600, "planning did not complete within ten simulation seconds")
		end
		assert(worst < 0.020, "planner still blocks an entire 60Hz frame")
		return result, count, worst, total
	end
	local build = Work.start(function(checkpoint)
		local options = Flight.options(owner, hero, anchor, store)
		options.checkpoint = checkpoint
		return Flight.build(owner, hero, anchor, options)
	end)
	local route, frames, worst = run(build)
	assert(route and route.closed and route.catalog, "real map lost curve geometry")
	local state = { phase = "patrol", route = route, anchor = anchor }
	local initial_scans, timings = scans, {}
	for i = 1, 420 do
		store.tick_ts = store.tick_ts + store.tick_length
		Work.begin(owner, store)
		local start = os.clock()
		Flight.update(owner, hero, state, store)
		timings[#timings + 1] = os.clock() - start
		local next_pos = state.route:advance(hero.pos, 540 * store.tick_length)
		hero.pos.x, hero.pos.y = next_pos.x, next_pos.y
	end
	assert(scans == initial_scans, "periodic scoring rescanned unchanged map geometry")
	table.sort(timings)
	assert(timings[#timings] < 0.020, "cached scoring exceeded one 60Hz frame")
	local plan, skill_frames, skill_worst = run(Work.start(function(checkpoint)
		return Planner.select(owner, hero, state, store, checkpoint)
	end))
	local validation = 0
	if plan then
		local start = os.clock()
		Planner.validate(owner, hero, state, store, plan)
		validation = os.clock() - start
	end
	for _, entity in ipairs(data.entities_list) do
		if entity.template == "decal_defend_point5" then
			store.entities[#store.entities + 1] = { template_name = entity.template, pos = entity.pos }
		end
	end
	owner.defense_cache = nil
	Rest.plan(owner, hero, state)
	local recovery, rest_frames, rest_worst = run(state.rest_job)
	state.rest_job = nil
	assert(recovery and Defense.contains(recovery.zone, recovery.pos), "crowded map lost all safe healing regions")
	print(string.format("PASS: map %d / 120 targets, multi-exit healing search %d slices max %.2fms", level, rest_frames, rest_worst * 1000))
	local before_revision = Flight.revision(owner, store)
	grid.grid = {}
	assert(Flight.revision(owner, store) ~= before_revision, "terrain replacement did not invalidate geometry")
	state.next_lane_check = 0
	for i = 1, 600 do
		store.tick_ts = store.tick_ts + store.tick_length
		Work.begin(owner, store)
		Flight.update(owner, hero, state, store)
		if not state.flight_job then break end
	end
	assert(scans == initial_scans + 1, "terrain replacement was not rebuilt exactly once")
	local snapshot, enemy = Forecast.snapshot(owner, store), store.entities[1]
	local x = enemy.pos.x
	enemy.pos.x = enemy.pos.x + 100
	assert(snapshot:at(enemy, 0).pos.x == x, "sliced forecast used a later frame as its origin")
	print(string.format("PASS: map %d / 120 moving enemies; initial %d slices max %.2fms; cached p99 %.2fms max %.2fms; skills %d slices max %.2fms; revalidate %.2fms; no periodic map rescans",
		level, frames, worst * 1000, timings[math.ceil(#timings * 0.99)] * 1000,
		timings[#timings] * 1000, skill_frames, skill_worst * 1000, validation * 1000))
end
