require("mods.illiana_patrol.config").flight_style = "curve"
package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local config = require("mods.illiana_patrol.config")
local Flight = require("mods.illiana_patrol.flight")
local Planner = require("mods.illiana_patrol.planner")
local Road = require("mods.illiana_patrol.road")
local breath_calls = 0
local original_breath = Planner.breath
Planner.breath = function(...)
	breath_calls = breath_calls + 1
	return original_breath(...)
end

for _, level in ipairs({ 14, 15 }) do
	local paths, grid, bounds = require("modding.tests.real_level").load(level)
	local anchor = level == 14 and { x = 461, y = 356 } or { x = 508, y = 465 }
	local hero = {
		pos = anchor, nav_grid = { valid_terrains = TERRAIN_LAND }, melee = { range = 72 },
		ranged = { attacks = { { max_range = 165, min_range = 70 } } },
		timed_attacks = { list = {
			[2] = { ts = -100, cooldown = 15, max_range = 165, min_targets = 3 },
			[3] = { ts = -100, cooldown = 35, detection_range = 200, min_targets = 3, distance = 50 }
		} },
		dragon = { flight_height = 60, force_motion = { max_v = 540 },
			timed_attacks = { list = { [2] = { distance = 50 } } } }
	}
	local store = { tick_ts = 1, visible_coords = bounds, entities = {} }
	for i = 1, 60 do
		local pi = (i - 1) % #paths.paths + 1
		local nearest = paths:nearest_nodes(anchor.x, anchor.y, { pi })[1]
		local ni = math.max(paths:get_visible_start_node(pi), nearest[3] - 15 - (i % 20))
		store.entities[i] = { enemy = {}, health = { dead = false, hp = 1000 }, vis = { flags = 0, bans = 0 },
			nav_path = { pi = pi, spi = 1, ni = ni }, pos = paths:node_pos(pi, 1, ni), motion = { speed = { x = 0, y = 0 } } }
	end
	local owner = { geometry = "curve", paths = paths, store = store,
		entities = { filter_iter = function(self, entities) return pairs(entities) end } }
	local start = os.clock()
	local route = assert(Flight.build(owner, hero, anchor))
	local edge_count = 0
	for _, pos in ipairs(route.landings) do
		assert(Road.landable(hero, pos, paths), "map scan kept a natively invalid landing")
		if pos.edge then edge_count = edge_count + 1 end
	end
	assert(edge_count > 0, "real-map scan omitted road edges")
	local flight = os.clock() - start
	breath_calls, start = 0, os.clock()
	local plan = Planner.select(owner, hero, { route = route, anchor = anchor }, store)
	local landing = os.clock() - start
	assert(plan and plan.breath and Road.walkable(hero, plan.pos), "crowded multi-road map lost a safe breath window")
	assert(breath_calls > 0 and breath_calls <= config.landing_candidate_limit, "breath shortlist exceeded its work budget")
	print(string.format("PASS: level %d, 60 targets, %d landings, %d detailed breath evaluations; flight %.1fms / skills %.1fms",
		level, #route.landings, breath_calls, flight * 1000, landing * 1000))
end
