package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Planner = require("mods.illiana_patrol.planner")
local F = require("mods.illiana_patrol.forecast")
local Melee = require("mods.illiana_patrol.melee")
local config = require("mods.illiana_patrol.config")
package.loaded.grid_db = { cell_type = function() return TERRAIN_LAND end }
local paths = { is_node_valid = function() return true end, valid_node_nearby = function() return true end }
local owner = { paths = paths, entities = {
	filter_iter = function(self, entities) return pairs(entities) end,
	get_template = function() return { bullet = { damage_min = 90, damage_max = 90, damage_type = DAMAGE_TRUE }, max_bounces = 2 } end
} }
local hero = { pos = { x = 0, y = 0 }, melee = { range = 72 }, nav_grid = { valid_terrains = TERRAIN_LAND },
	timed_attacks = { list = { {}, { disabled = true }, { disabled = true } } },
	dragon = { offset = { x = 10, y = 0 }, force_motion = { max_v = 540 },
		ranged = { attacks = { {}, { ts = -100, cooldown = 12, min_targets = 3, max_range = 165, bullet = "mark" } } } } }
local unsafe = { x = 0, y = 0, pi = 1, ni = 1 }
local edge = { x = 82, y = 41.5, pi = 1, ni = 9, edge = true, side = 1 }
local state = { anchor = hero.pos, route = { landings = { unsafe, { x = 90, y = 0, pi = 1, ni = 10 }, edge } } }
local store = { tick_ts = 10, tick_length = 1 / 30, entities = {} }
for i = 1, 3 do
	store.entities[i] = { enemy = {}, health = { hp = 1000 }, unit = {}, vis = { flags = 0, bans = 0 },
		pos = { x = i * 10, y = 0 }, nav_path = { pi = 1, spi = 1, ni = i + 1 } }
end
config.landing_candidate_limit = 1
local plan = assert(Planner.select(owner, hero, state, store))
assert(plan.kind == "mark" and plan.pos.x == edge.x and plan.pos.y == edge.y,
	"unsafe high-ranked candidates displaced the sole safe edge")
assert(Melee.assess(hero, plan.pos, F.snapshot(owner, store), 2))
store.entities[1].pos = { x = edge.x, y = edge.y }
assert(Planner.validate(owner, hero, state, store, plan), "melee contact vetoed a legal mark instead of allowing kiting")
state.route.landings = { unsafe }
assert(Planner.select(owner, hero, state, store), "native-eligible mark had no fallback near melee")
store.entities[3].health.dead = true
assert(not Planner.select(owner, hero, state, store), "mark ignored native minimum targets")
print("PASS: safe edges rank first; legal mark can land for kiting; native target minimum still applies")
