package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Route = require("mods.illiana_patrol.route")
local config = require("mods.illiana_patrol.config")
local Cycle = require("mods.illiana_patrol.cycle")
local M = require("mods.illiana_patrol.main")
local paths = { blocked = false }
function paths:nearest_nodes(x, y)
	if x > 950 then return {} end
	return { { 1, 1, math.max(1, math.min(101, math.floor(x / 10) + 1)) } }
end
function paths:node_pos(pi, spi, ni)
	return { x = (math.max(1, math.min(101, ni)) - 1) * 10, y = 300 + (spi == 2 and 12 or spi == 3 and -12 or 0) }
end
function paths:path_width() return 42 end
function paths:is_node_valid(pi, ni) return ni >= 1 and ni <= 101 end
package.loaded.grid_db = { cell_type = function(self, x)
	return paths.blocked and x >= 410 and x <= 420 and TERRAIN_NOWALK or TERRAIN_LAND
end }
local hero = { id = 1, template_name = "hero_illiana", hero = {}, health = { dead = false },
	ui = { can_click = true }, transfer = { min_distance = 160 },
	pos = { x = 300, y = 300 }, nav_grid = { valid_terrains = TERRAIN_LAND },
	nav_rally = { pos = { x = 300, y = 300 }, center = { x = 300, y = 300 }, new = true } }
local dragon = { pos = hero.pos, force_motion = { max_v = 540, v = {}, a = {} }, render = { sprites = { {} } } }
hero.dragon = dragon
local store = { entities = { hero }, tick_ts = 10, tick_length = 1 / 60 }
M.paths, M.entities, M.enabled, M.mode = paths, { filter_iter = function(self, entities) return pairs(entities) end }, true, "patrol"
M:before_tick(store)
local state = M.states[hero]
local function move(x)
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = { x = x, y = 300 }, { x = x, y = 300 }, true
	M:before_tick(store)
end
local old_route, old_anchor = state.route, state.anchor
move(999)
assert(state.route == old_route and state.anchor == old_anchor and M.enabled,
	"an unusable new rally destroyed the previous patrol")
assert(hero.nav_rally.pos == state.target and not hero.nav_rally.new, "rejected move leaked to the native rider")

dragon.cast_ult = true
move(450)
assert(state.pending_anchor.x == 450 and not hero.nav_rally.new)
move(650)
assert(state.pending_anchor.x == 650 and not hero.nav_rally.new, "latest valid queued point did not replace the earlier one")
move(999)
assert(state.pending_anchor.x == 650 and state.route == old_route, "invalid input erased the queued valid destination")
for i = 1, 10 do
	M:keypressed("space", false)
	M:before_tick(store)
	assert(state.pending_anchor.x == 650 and M.enabled and not hero.nav_rally.new, "hero selection changed the queued move")
end
dragon.cast_ult = nil
M.mode = "skills"
local plans, original_plan = 0, Cycle.plan
Cycle.plan = function() plans = plans + 1; return nil end
M:before_tick(store)
assert(state.anchor.x == 650 and not state.pending_anchor and state.phase == "patrol")
assert(plans == 0, "automatic landing ran before relocation reached the new center")
for i = 1, 15 do store.tick_ts = store.tick_ts + 0.1; M:before_tick(store) end
assert(plans == 0, "elapsed time alone ended relocation while the hero was still far away")
hero.pos.x, hero.pos.y = state.relocation_target.x, state.relocation_target.y
M:before_tick(store)
assert(not state.relocation_target and plans == 0, "arrival skipped the short patrol window")
store.tick_ts = store.tick_ts + config.relocation_settle_time + 0.1
M:before_tick(store)
assert(plans == 1, "skill scheduling did not resume after arrival")
Cycle.plan = original_plan
print("PASS: invalid moves retain patrol, latest valid queued move wins, Space leaves control intact, relocation precedes automatic landing")

paths.blocked = true
local accept = function(p) return p.x < 410 or p.x > 420 end
local clipped = assert(Route.build(paths, { x = 300, y = 300 }, config, NF_RALLY, { accept = accept }),
	"a distant unwalkable segment rejected the whole route")
assert(clipped.last == 41 and clipped.length >= config.minimum_path_length)
for i = 2, #clipped.points do
	assert(require("mods.illiana_patrol.road").segment_valid(clipped.points[i - 1], clipped.points[i], accept))
end
assert(not Route.build(paths, { x = 300, y = 300 }, config, NF_RALLY,
	{ accept = function(p) return p.x >= 290 and p.x <= 320 end }), "accepted a clipped route too short to fly")
print("PASS: routes stop at terrain boundaries while retaining usable road around the selected center")
