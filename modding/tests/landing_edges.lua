package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Road = require("mods.illiana_patrol.road")
local Planner = require("mods.illiana_patrol.planner")
local F = require("mods.illiana_patrol.forecast")
local config = require("mods.illiana_patrol.config")
local paths = {}
function paths:path_width() return 42 end
function paths:node_pos(pi, spi, ni) return { x = (ni - 1) * 10, y = 300 + (spi == 2 and 12 or spi == 3 and -12 or 0) } end
function paths:is_node_valid(pi, ni) return ni >= 1 and ni <= 101 end
function paths:nearest_nodes(x, y, pis) return { { pis and pis[1] or 1, 1, math.floor(x / 10 + 0.5) + 1 } } end
function paths:valid_node_nearby(x, y) return math.abs(y - 300) < 42 end
local grid = { cell_type = function(self, x, y) return y >= 271.6 and y < 342 and TERRAIN_LAND or TERRAIN_NOWALK end }
package.loaded.grid_db = grid
local hero = { pos = { x = 400, y = 300 }, nav_grid = { valid_terrains = TERRAIN_LAND }, melee = { range = 72 },
	timed_attacks = { list = { [3] = { ts = -100, cooldown = 35, min_targets = 3, detection_range = 200, distance = 50 } } },
	dragon = { force_motion = { max_v = 540 }, offset = { x = 0, y = 0 },
		timed_attacks = { list = { {}, { distance = 50, fire_stream_hit_offset = { x = 0, y = 0 } } } } } }
local points = Road.landing_candidates(paths, 1, 41, config, function(p) return Road.walkable(hero, p) end)
local edges = {}
for _, pos in ipairs(points) do
	assert(Road.landable(hero, pos, paths))
	if pos.edge then edges[pos.side] = pos end
end
assert(edges[1].y > 341 and edges[1].y < 342, "full-width edge was clamped to the flight lane")
assert(edges[-1].y >= 271.6 and edges[-1].y < 273, "blocked edge was not refined inward")
assert(not Road.landable(hero, { x = 400, y = 342 }, paths), "strict native road width ignored")
local store = { tick_ts = 10, entities = {} }
local enemy_y = edges[1].y - (hero.melee.range + config.landing_margin + 1) * 0.7
for i = 1, 3 do
	store.entities[i] = { enemy = {}, health = { hp = 1000 }, vis = { flags = 0, bans = 0 },
		pos = { x = 385 + i * 5, y = enemy_y }, nav_path = { pi = 1, ni = 40 }, unit = {} }
end
local owner = { paths = paths, entities = { filter_iter = function(self, entities) return pairs(entities) end } }
local snapshot = F.snapshot(owner, store)
assert(not Planner.safe(hero, { x = 400, y = 337.8 }, snapshot, 1, config.landing_margin))
assert(Planner.safe(hero, edges[1], snapshot, 1, config.landing_margin))
local state = { anchor = hero.pos, route = { landings = points } }
local candidates = Planner.candidates(owner, hero, state, store, snapshot)
local retained = false
for _, pos in ipairs(candidates) do if pos == edges[1] then retained = true end end
assert(retained, "spatial shortlist erased the only safe outer edge")
local plan = assert(Planner.select(owner, hero, state, store))
assert(plan.pos.y > 341 and plan.goals.ultimate == 0 and plan.economy.worthwhile)
print("PASS: strict road width, terrain boundary refinement, narrow safe edge retained through shortlist and net-value selection")
