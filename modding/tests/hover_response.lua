package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local config = require("mods.illiana_patrol.config")
local Flight = require("mods.illiana_patrol.flight")
local Airspace = require("mods.illiana_patrol.airspace")
local Planner = require("mods.illiana_patrol.planner")
local Road = require("mods.illiana_patrol.road")
local Work = require("mods.illiana_patrol.work")
local scans, original_scan = 0, Airspace.scan
Airspace.scan = function(...)
	scans = scans + 1
	return original_scan(...)
end
config.flight_style = "hover"

for _, level in ipairs({ 14, 15, 18 }) do
	local paths, grid, bounds = require("modding.tests.real_level").load(level)
	local anchor = level == 14 and { x = 461, y = 356 } or { x = 508, y = 465 }
	local hero = { pos = { x = anchor.x, y = anchor.y }, nav_grid = { valid_terrains = TERRAIN_LAND },
		unit = { damage_factor = 2 }, melee = { range = 72 },
		ranged = { attacks = { { bullet = "bullet_illiana_basic", max_range = 165, min_range = 70 } } },
		timed_attacks = { list = {
			[2] = { ts = -100, cooldown = 15, max_range = 165, min_targets = 3 },
			[3] = { ts = -100, cooldown = 35, detection_range = 200, min_targets = 3, distance = 50 }
		} },
		dragon = { flight_height = 60, force_motion = { max_v = 540 },
			timed_attacks = { list = { [2] = { distance = 50 } } } }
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
	local queries = 0
	local owner = { geometry = "curve", paths = paths, store = store, entities = {
		filter_iter = function(self, entities) queries = queries + 1; return pairs(entities) end,
		get_template = function() return { bullet = { damage_min = 16, damage_max = 31, use_unit_damage_factor = true } } end
	} }
	local before, started = scans, os.clock()
	Work.begin(owner, store)
	local done, route = Work.step(owner, store, Work.start(function(checkpoint)
		local options = Flight.options(owner, hero, anchor, store)
		options.checkpoint = checkpoint
		return Flight.build(owner, hero, anchor, options)
	end))
	local elapsed = os.clock() - started
	assert(done and route and route.hover_pos and route.kind == "hover", "ordinary hover position waited for curve planning")
	assert(scans == before and queries == 0 and not route.catalog, "hover relocation performed map or combat scoring")
	assert(route.pending_landings and not route.landings and route:valid(paths))
	local moved = route:advance({ x = anchor.x + 100, y = anchor.y }, 9)
	assert(moved.x < anchor.x + 100 and moved.x > anchor.x, "new hover route did not advance immediately")
	for _, pos in ipairs(route.targets) do assert(Road.landable(hero, pos, paths), "remote rally target was invalid") end
	local state = { phase = "patrol", route = route, anchor = anchor }
	local count = 0
	local job = Work.start(function(checkpoint) return Planner.select(owner, hero, state, store, checkpoint) end)
	repeat
		store.tick_ts = store.tick_ts + store.tick_length
		Work.begin(owner, store)
		done = Work.step(owner, store, job)
		count = count + 1
		assert(count < 600, "lazy skill landing search stalled")
	until done
	assert(scans == before + 1 and not route.pending_landings and route.landings, "skills lost the lazy landing scan")
	local edges = 0
	for _, pos in ipairs(route.landings) do
		assert(Road.landable(hero, pos, paths), "lazy scan retained an invalid landing")
		if pos.edge then edges = edges + 1 end
	end
	assert(edges > 0, "lazy landing scan dropped road edges")
	Planner.select(owner, hero, state, store)
	assert(scans == before + 1, "repeated skill decision rescanned unchanged landing geometry")
	print(string.format("PASS: map %d / 120 targets; hover build 1 slice %.2fms, no enemy/map scoring; lazy skill scan %d slices / %d edge points",
		level, elapsed * 1000, count, edges))
end
