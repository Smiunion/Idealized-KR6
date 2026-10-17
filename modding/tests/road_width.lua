package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local bit = require("bit")
local config = require("mods.illiana_patrol.config")
config.flight_style = "curve"
local Road = require("mods.illiana_patrol.road")
local Route = require("mods.illiana_patrol.route")
local Flight = require("mods.illiana_patrol.flight")
local Cycle = require("mods.illiana_patrol.cycle")
local paths = {}
function paths:path_width() return 42 end
function paths:node_pos(pi, spi, ni)
	return { x = (math.max(1, math.min(101, ni)) - 1) * 10, y = 300 + (spi == 2 and 12 or spi == 3 and -12 or 0) }
end
function paths:is_node_valid(pi, ni) return ni >= 1 and ni <= 101 end
function paths:nearest_nodes(x, y) return { { 1, 1, math.max(1, math.min(101, math.floor(x / 10) + 1)) } } end
local grid = {}
function grid:cell_type(x, y) return math.abs(y - 300) <= 36 and TERRAIN_LAND or bit.bor(TERRAIN_LAND, TERRAIN_NOWALK) end
package.loaded.grid_db = grid
local hero = {
	pos = { x = 400, y = 300 }, hero = { skills = {} }, nav_grid = { valid_terrains = TERRAIN_LAND },
	nav_rally = { new = false }, melee = { range = 72 },
	ranged = { attacks = { { min_range = 70, max_range = 165 } } }, timed_attacks = { list = {} }
}
hero.dragon = { pos = hero.pos, offset = { x = 10, y = 0 }, ranged = { attacks = {} } }
local store = { tick_ts = 0, entities = {}, level = { ignore_walk_backwards_paths = {} } }
local owner = { paths = paths, entities = { filter_iter = function(self, entities) return pairs(entities) end } }
local anchor = { x = 400, y = 327 }
local accept = function(pos) return Road.walkable(hero, pos) end
local row = Road.candidates(paths, 1, 41, config, accept)
assert(#row > 3, "road search still limited to three lanes")
local route = assert(Route.build(paths, anchor, config, NF_RALLY, Flight.options(owner, hero, anchor, store)))
assert(route.lane > 0 and route:sample(route:project(anchor)).y > 312, "side click snapped back to center")
for _, point in ipairs(route.points) do assert(accept(point)) end
local moving = { x = 400, y = 327 }
for i = 1, 2000 do
	local next_pos = route:advance(moving, 9)
	local dx, dy = moving.x - next_pos.x, moving.y - next_pos.y
	assert(dx * dx + dy * dy <= 81.001 and accept(next_pos), "side route jumped or left road")
	moving = next_pos
end
print("PASS: dense transverse candidates, side-click preservation, bounded flight along road edge")

anchor = { x = 400, y = 300 }
local state = { route = assert(Route.build(paths, anchor, config, NF_RALLY, Flight.options(owner, hero, anchor, store))),
	anchor = anchor, phase = "patrol" }
assert(state.route.lane == 0)
store.entities = { { enemy = {}, health = { dead = false }, pos = { x = 400, y = 210 },
	vis = { flags = 0, bans = 0 }, nav_path = { pi = 1, ni = 41 } } }
store.tick_ts = 1
local function update_flight()
	for _ = 1, 600 do
		Flight.update(owner, hero, state, store)
		if not state.flight_job then return end
		store.tick_ts = store.tick_ts + 1 / 60
	end
	error("lateral scoring did not finish within its cooperative work budget")
end
update_flight()
assert(state.route.lane < 0 and not hero.nav_rally.new, "lateral selection failed or interrupted attack")
assert(hero.pos.x == 400 and hero.pos.y == 300, "selection teleported rider")
local selected = state.route
store.tick_ts = store.tick_ts + 1
update_flight()
assert(state.route == selected, "stable targets caused route oscillation")
assert(not Road.segment_valid({ x = 0, y = 0 }, { x = 20, y = 0 }, function(pos) return pos.x < 8 or pos.x > 12 end))
print("PASS: attack-range scoring, stable lateral switching, no rally reset or teleport, blocked transition rejection")

store.entities = {}
-- The target road is also valid terrain, outside the hero's local cross section.
local enemy_y = 316 - (72 + config.landing_margin) * 0.7
function grid:cell_type(x, y) return (math.abs(y - 300) <= 36 or y == enemy_y) and TERRAIN_LAND or TERRAIN_NOWALK end
for i = 1, 3 do
	store.entities[i] = { enemy = {}, health = { dead = false }, pos = { x = 380 + i * 10, y = enemy_y },
		vis = { flags = 0, bans = 0 }, nav_path = { pi = 1, ni = 41 }, motion = { speed = { x = 0, y = 0 } } }
end
hero.timed_attacks.list[2] = { ts = 0, cooldown = 1, max_range = 165, min_targets = 3 }
hero.timed_attacks.list[3] = { ts = -100, cooldown = 35, detection_range = 200, min_targets = 3, distance = 50 }
hero.dragon.timed_attacks = { list = { {}, { distance = 50, fire_stream_hit_offset = { x = 0, y = 0 } } } }
state.route.landings = Road.landing_candidates(paths, 1, 43, config, accept)
package.loaded.utils = { find_enemies_in_range = function(entities, origin, minimum, maximum)
	local result = {}
	for _, enemy in pairs(entities) do
		local dx, dy = enemy.pos.x - origin.x, (enemy.pos.y - origin.y) / 0.7
		if dx * dx + dy * dy <= maximum * maximum then result[#result + 1] = enemy end
	end
	return result
end }
local plan = assert(Cycle.plan(owner, hero, state, store))
assert(plan.pos.y > 312 and math.abs(plan.pos.x - 400) < 30, "safe skill position did not use road width")
print("PASS: skill landing can use safe points beyond the three original subpaths")

for _, level in ipairs({ 7, 18 }) do
	local data = assert(loadfile(string.format("modding/scratch/runtime/maps/level%02d_paths.lua", level)))()
	local terrain = assert(loadfile(string.format("modding/scratch/runtime/maps/level%02d_grid.lua", level)))()
	function grid:cell_type(x, y)
		local i, j = math.ceil((x - terrain.ox) / 16), math.ceil((y - terrain.oy) / 16)
		return terrain.grid[i] and terrain.grid[i][j] or TERRAIN_NOWALK
	end
	local map = { paths = data.paths }
	function map:path_width() return 42 end
	function map:node_pos(pi, spi, ni)
		local points = self.paths[pi][spi]
		return points[math.max(1, math.min(#points, ni))]
	end
	function map:is_node_valid(pi, ni)
		local point = self.paths[pi][1][ni]
		return point and point.x >= 0 and point.x <= 1024 and point.y >= 0 and point.y <= 768
	end
	function map:nearest_nodes(x, y)
		local best, distance
		for pi, subpaths in ipairs(self.paths) do
			for ni, point in ipairs(subpaths[1]) do
				local d = (point.x - x) ^ 2 + (point.y - y) ^ 2
				if self:is_node_valid(pi, ni) and (not distance or d < distance) then
					best, distance = { pi, 1, ni }, d
				end
			end
		end
		return best and { best } or {}
	end
	local built, lateral = 0, 0
	for pi, subpaths in ipairs(map.paths) do
		for ni = 1, #subpaths[1], 20 do
			if map:is_node_valid(pi, ni) then
				local point = Road.point(map, pi, ni, 1, config, accept)
				if point then
					local candidate = Route.build(map, point, config, NF_RALLY, { accept = accept })
					if candidate then
						built = built + 1
						if candidate.lane ~= 0 then lateral = lateral + 1 end
						for j = 2, #candidate.points do assert(Road.segment_valid(candidate.points[j - 1], candidate.points[j], accept)) end
					end
				end
			end
		end
	end
	assert(built > 0 and lateral > 0, "real map did not produce lateral routes")
	print(string.format("PASS: map %02d real geometry/grid, %d routes (%d lateral), all sampled segments walkable", level, built, lateral))
end
