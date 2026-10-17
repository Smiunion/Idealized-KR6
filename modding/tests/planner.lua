package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local config = require("mods.illiana_patrol.config")
local F = require("mods.illiana_patrol.forecast")
local Planner = require("mods.illiana_patrol.planner")
local Cycle = require("mods.illiana_patrol.cycle")
local Route = require("mods.illiana_patrol.route")
local paths = { points = {} }
for i = 1, 101 do paths.points[i] = { x = (i - 1) * 10, y = 300 } end
function paths:path() return self.points end
function paths:path_width() return 42 end
function paths:node_pos(pi, spi, ni)
	local p = self.points[math.max(1, math.min(#self.points, ni))]
	return { x = p.x, y = p.y + (spi == 2 and 12 or spi == 3 and -12 or 0) }
end
function paths:is_node_valid(pi, ni) return ni >= 1 and ni <= #self.points end
function paths:get_visible_start_node() return 1 end
function paths:nearest_nodes(x, y, pis)
	return { { pis and pis[1] or 1, 1, math.max(1, math.min(101, math.floor(x / 10 + 0.5) + 1)) } }
end
local owner = { paths = paths, entities = {} }
function owner.entities:filter_iter(entities) return pairs(entities) end
function owner.entities:get_template() return { aura = { damage_min = 55, damage_max = 85, radius = 60, cycle_time = 0.25 } } end
package.loaded.grid_db = { cell_type = function() return TERRAIN_LAND end }
local hero = { pos = { x = 600, y = 300 }, melee = { range = 72 }, nav_grid = { valid_terrains = TERRAIN_LAND },
	timed_attacks = { list = { {}, { ts = 90, cooldown = 15, max_range = 165, min_targets = 3 },
		{ ts = 65.75, cooldown = 35, detection_range = 200, min_targets = 3, shoot_time = 0.7, distance = 50 } } },
	dragon = { offset = { x = 10, y = 0 }, force_motion = { max_v = 540 },
		ranged = { attacks = { {}, { ts = 80, cooldown = 12 } } },
		timed_attacks = { list = { { ts = 98, cooldown = 1 }, { distance = 50, stream_aura = "stream" } } } } }
local store = { tick_ts = 100, entities = {}, level = {} }
owner.store = store
for i = 1, 3 do
	store.entities[i] = { pos = { x = 450 + i * 10, y = 300 }, health = { hp = 1000 },
		enemy = {}, unit = {}, vis = { flags = 0, bans = 0 }, nav_path = { pi = 1, spi = 1, ni = 46 + i },
		motion = { speed = { x = 0, y = 0 } } }
end
local state = { anchor = hero.pos, route = assert(Route.build(paths, hero.pos, config, NF_RALLY)) }
state.phase, owner.mode = "patrol", "skills"
hero.dragon.pos = { x = 610, y = 300 }
Cycle.update(owner, hero, state, store)
assert(state.phase == "patrol" and not state.reservations and hero.dragon.ranged.attacks[2].cooldown == 12,
	"reserved skills before native pickup and initialization")
local before_ts = hero.timed_attacks.list[3].ts
local plan = assert(Planner.select(owner, hero, state, store))
assert(plan.goals.ultimate == 0 and plan.due_at >= 100.75, "did not prepare before breath cooldown expired")
assert(hero.timed_attacks.list[3].ts == before_ts, "planning changed cooldown timestamp")
hero.timed_attacks.list[3].ts = 100
assert(not Planner.select(owner, hero, state, store), "mark or bite alone triggered a landing")
hero.timed_attacks.list[3].ts = 65
local function breath(pos) return Planner.breath(owner, hero, F.snapshot(owner, store), pos or hero.pos, 0) end
local full = assert(breath())
assert(full.hits == 3 and full.damage > 3)
for _, enemy in ipairs(store.entities) do enemy.health.hp = 1 end
local weak = assert(breath())
assert(weak.damage <= 3 and full.damage > weak.damage, "breath score rewards overkill")
assert(not breath({ x = 400, y = 300 }), "breath targeted downstream enemies")
store.level.ignore_walk_backwards_paths = { 1 }
assert(not breath(), "breath selected a prohibited reverse path")
store.level.ignore_walk_backwards_paths = {}
store.entities[1].vis.bans = F_AREA
assert(breath().hits == 2, "area damage immunity ignored in breath score")
print("PASS: prelanding on actual cooldown, no mark-only landing, directional breath scoring, HP cap and target masks")

local turn = { path = function() return { { x = 0, y = 0 }, { x = 10, y = 0 }, { x = 10, y = 10 } } end }
local enemy = { pos = { x = 0, y = 0 }, motion = { speed = { x = 10, y = 0 } },
	nav_path = { pi = 1, spi = 1, ni = 1 }, enemy = {}, unit = {} }
local future = F.position(turn, enemy, 1.5)
assert(future.x == 10 and future.y == 5, "enemy prediction cut across a road bend")
enemy.enemy.blockers = { 5 }
assert(F.position(turn, enemy, 1.5).x == 0, "blocked enemy predicted as moving")
enemy.enemy.blockers, enemy.unit.is_stunned = {}, true
assert(F.position(turn, enemy, 1.5).x == 0, "stunned enemy predicted as moving")
enemy.unit.is_stunned, enemy.nav_path.dir = false, -1
enemy.pos, enemy.nav_path.ni = { x = 10, y = 10 }, 3
future = F.position(turn, enemy, 1.5)
assert(future.x == 5 and future.y == 0, "reverse movement forecast is wrong")
store.entities[2].motion.speed.x = 1000
local crossing = { enemies = { store.entities[2] }, at = function(self, target, t)
	return { pos = { x = 600 + (t - 0.5) * 1000, y = 300 } }
end }
assert(not Planner.safe(hero, hero.pos, crossing, 1, 0), "safety missed enemy crossing between endpoints")
print("PASS: forecasts follow bends, blockers, stuns and reverse travel; safety checks the whole waiting interval")

state.goals, state.completed, state.breath_window = { ultimate = 0 }, {}, true
local mark, bite = hero.dragon.ranged.attacks[2], hero.dragon.timed_attacks.list[1]
local mark_ts, bite_ts = mark.ts, bite.ts
Cycle.reserve(hero, state)
assert(mark.cooldown == math.huge and bite.cooldown == math.huge)
assert(mark.ts == mark_ts and bite.ts == bite_ts)
hero.dragon.ult_path = {}
Cycle.reserve(hero, state)
assert(mark.cooldown == math.huge and bite.cooldown == math.huge and hero.timed_attacks.list[2].cooldown == math.huge,
	"feeding released stun or dragon skills before breath completed")
hero.dragon.ult_path = nil
Cycle.reserve(hero, state)
mark.cooldown = 9
Cycle.reserve(hero, state)
Cycle.release(state)
assert(mark.cooldown == 9 and bite.cooldown == 1, "release lost a concurrent upgrade")
Cycle.reserve(hero, state)
bite.cooldown = 0.8
Cycle.release(state)
assert(bite.cooldown == 0.8, "release overwrote an external cooldown update")
Cycle.reserve(hero, state)
state.completed.ultimate = 1
Cycle.reserve(hero, state)
assert(state.reservations, "breath completion released skills before native pickup")
Cycle.release(state)
assert(not state.reservations and mark.cooldown == 9 and bite.cooldown == 0.8)
assert(hero.timed_attacks.list[2].cooldown == 15)
print("PASS: breath reserves mark/stun/bite through spraying and pickup; release preserves timestamps and upgrades")
