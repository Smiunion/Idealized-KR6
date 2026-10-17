package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local F = require("mods.illiana_patrol.forecast")
local Embers = require("mods.illiana_patrol.embers")
local Economy = require("mods.illiana_patrol.economy")
local Planner = require("mods.illiana_patrol.planner")
local Route = require("mods.illiana_patrol.route")
local config = require("mods.illiana_patrol.config")
FPS = 30
local balance = assert(loadfile("modding/originals/kr6/data/balance/balance.lua"))().heroes.hero_illiana.ultimate
local templates = {
	fire = { aura = { damage_min = 3, damage_max = 5, damage_type = DAMAGE_TRUE, radius = 50, duration = 3, cycle_time = 0.25 } },
	stream = { aura = { damage_min = 55, damage_max = 85, damage_type = DAMAGE_TRUE, radius = 60, cycle_time = 0.25 } },
	shot = { bullet = { damage_min = 1, damage_max = 1, use_unit_damage_factor = true } }
}
assert(balance.random_for_node == 4 and balance.distance_between_nodes == 4)
for _, key in ipairs({ "damage_min", "damage_max", "damage_type", "duration", "cycle_time" }) do
	assert(templates.fire.aura[key] == balance.fire_decal[key], "fire fixture drifted from shipped balance: " .. key)
end
assert(templates.fire.aura.radius == balance.fire_decal.damage_radius)
local paths = {}
function paths:is_node_valid() return true end
function paths:node_pos(pi, spi, ni) return { x = (ni - 1) * 5, y = (spi - 1) * 5 } end
function paths:nearest_nodes(x, y) return { { 1, 1, math.floor(x / 5 + 0.5) + 1 } } end
function paths:get_visible_start_node() return 1 end
local store = { tick_ts = 100, tick_length = 1 / 60, entities = {} }
local owner = { store = store, paths = paths, entities = { filter_iter = function(self, e) return pairs(e) end,
	get_template = function(self, name) return templates[name] end } }
local hero = { pos = { x = 200, y = 0 }, unit = { damage_factor = 2 }, melee = { range = 72 },
	ranged = { attacks = { { bullet = "shot", min_range = 70, max_range = 165 } } },
	timed_attacks = { list = { [3] = { detection_range = 200, min_targets = 3, distance = 50, shoot_time = 0.7 } } },
	dragon = { force_motion = { max_v = 540 }, timed_attacks = { list = { [2] = {
		stream_aura = "stream", decal_fire_ground_aura = "fire", random_for_node = 4, distance_between_nodes = 4, distance = 50
	} } } } }
hero.dragon.pos = hero.pos
local enemy = { enemy = {}, health = { hp = 10000 }, vis = { flags = 0, bans = 0 },
	pos = { x = 100, y = 0 }, nav_path = { pi = 1, spi = 1, ni = 21 } }
store.entities = { enemy }
local snap, ledger = F.snapshot(owner, store), {}
Embers.add(owner, hero, snap, 1, 21, 0, 0, ledger)
assert(math.abs(ledger[enemy] - 24) < 1e-8, "single native fire patch probability or discount was wrong")
local twins = {}
Embers.add(owner, hero, snap, 1, 21, 0, 1, twins)
assert(math.abs(twins[enemy] - 48) < 1e-8, "alternating native side-lane fire patches were lost")
enemy.health.immune_to = DAMAGE_TRUE
local immune = {}
Embers.add(owner, hero, F.snapshot(owner, store), 1, 21, 0, 0, immune)
assert((immune[enemy] or 0) == 0)
enemy.health.immune_to = 0
enemy.motion = { forced_waypoint = true, speed = { x = 150, y = 0 } }
local moving = {}
Embers.add(owner, hero, F.snapshot(owner, store), 1, 21, 0, 0, moving)
assert((moving[enemy] or 0) < ledger[enemy], "fire assumed a moving target stayed in the patch")

enemy.pos.x, enemy.motion.speed.x = 120, -40
snap = F.snapshot(owner, store)
assert(not Planner.safe(hero, { x = 0, y = 0 }, snap, 3, 6, 0))
assert(Planner.safe(hero, { x = 0, y = 0 }, snap, 3, 6, 0, { [enemy] = 0.8 }), "predicted dead target kept vetoing the entire exposure")
assert(not Planner.safe(hero, { x = 0, y = 0 }, snap, 3, 6, 0, { [enemy] = 1.5 }), "late damage concealed an unsafe skill startup")

enemy.pos.x, enemy.motion = 100, nil
for i = 2, 3 do
	store.entities[i] = { enemy = {}, health = { hp = 10000 }, vis = { flags = 0, bans = 0 },
		pos = { x = 100 + i * 5, y = 0 }, nav_path = { pi = 1, spi = 1, ni = 21 + i } }
end
local breath = assert(Planner.breath(owner, hero, F.snapshot(owner, store), hero.pos, 0.5))
config.breath_fire_credit = 0
local stream_only = assert(Planner.breath(owner, hero, F.snapshot(owner, store), hero.pos, 0.5))
config.breath_fire_credit = 0.5
assert(breath.damage > stream_only.damage and breath.fire_damage > 0, "real ground fire did not increase the skill estimate")
local state = { route = setmetatable({ hover_pos = hero.pos }, Route) }
local basis = Economy.evaluate(owner, hero, state, F.snapshot(owner, store), store, hero.pos, breath)
local damage = (breath.damage + stream_only.damage) / 2 / config.breath_flight_ratio / basis.flight_damage
templates.shot.bullet.damage_min, templates.shot.bullet.damage_max = damage, damage
assert(Economy.evaluate(owner, hero, state, F.snapshot(owner, store), store, hero.pos, breath).worthwhile)
assert(not Economy.evaluate(owner, hero, state, F.snapshot(owner, store), store, hero.pos, stream_only).worthwhile)
for _, target in ipairs(store.entities) do target.health.hp = 20 end
local lethal = assert(Planner.breath(owner, hero, F.snapshot(owner, store), hero.pos, 0.5))
assert(lethal.neutralized[enemy] and lethal.neutralized[enemy] > 0.5 and lethal.damage <= 60)
print("PASS: native fire parameters, jitter, alternating patches, movement, immunity, death timing, HP cap and newly worthwhile breath")
