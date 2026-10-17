local H = dofile("modding/tests/bolin_harness.lua")
local Economy = require("mods.illiana_patrol.economy")
local Forecast = require("mods.illiana_patrol.forecast")
local native = assert(loadfile("modding/originals/all/utils.lua"))()
local b = assert(loadfile("modding/originals/kr6/data/balance/balance.lua"))().heroes.hero_illiana
assert(b.basic_ranged.damage_type == DAMAGE_PHYSICAL)
assert(b.ultimate.fire_stream.damage_type == DAMAGE_TRUE and b.ultimate.fire_decal.damage_type == DAMAGE_TRUE)
package.loaded["klove.sso"].is_all_entities = function() return false end
local paths = package.loaded.path_db
function paths:nodes_to_goal(pi, spi, ni) return (pi == 2 and 160 or 121) - ni end
local front = { enemy = {}, vis = { flags = 0, bans = 0 }, pos = { x = 60, y = 0 },
	nav_path = { pi = 1, spi = 1, ni = 90 },
	health = { hp = 10000, armor = 0.8, magic_armor = 0.9, poison_armor = 0, damage_factor = 1 } }
local back = table.deepclone(front)
back.nav_path.ni, back.pos.x, back.health.armor = 50, 100, 0
local store = { entities = { front, back }, tick_ts = 100, tick_length = 1 / 60 }
local owner = { entities = H.E, paths = paths }
local shot = { bullet = { damage_min = b.basic_ranged.damage_min[10], damage_max = b.basic_ranged.damage_max[10],
	damage_type = b.basic_ranged.damage_type, use_unit_damage_factor = true } }
function H.E:get_template() return shot end
local hero = { pos = { x = 0, y = 0 }, unit = { damage_factor = 2 },
	ranged = { attacks = { { bullet = "bullet_illiana_basic", max_range = 165, min_range = 70, node_prediction = 0.5 } } },
	dragon = { force_motion = { max_v = 540 } } }
local state = { route = { hover_pos = hero.pos, advance = function(self, pos) return pos end } }
local function snap() return Forecast.snapshot(owner, store) end
assert(native.find_foremost_enemy(store.entities, hero.pos, 0, 165, 0, 0, 0) == front)
local armored = Economy.airborne(owner, hero, state, snap(), store, 4)
front.health.armor = 0
local unarmored = Economy.airborne(owner, hero, state, snap(), store, 4)
assert(math.abs(armored / unarmored - 0.2) < 0.000001, "baseline chose the unarmored rear target instead of the native foremost target")
front.health.armor = 0.8
for _, kind in ipairs({ DAMAGE_PHYSICAL, DAMAGE_TRUE, DAMAGE_MAGICAL }) do
	local predicted = native.predict_damage(front, { damage_type = kind, value = 100, reduce_armor = 0, reduce_magic_armor = 0 })
	assert(math.abs(Economy.damage(front, 100, kind) - predicted) <= 1, "damage type disagrees with native armor calculation")
end
assert(Economy.damage(front, 100, DAMAGE_TRUE) == 100)
local breath = { finish = 3, end_pos = hero.pos, ledger = { [front] = 80, [back] = 80 } }
local result = Economy.evaluate(owner, hero, state, snap(), store, hero.pos, breath)
assert(result.worthwhile and result.skill_damage == 160, "true-damage breath lost its armored-frontline advantage")
front.health.armor = 0
local plain = Economy.evaluate(owner, hero, state, snap(), store, hero.pos, breath)
assert(not plain.worthwhile and plain.flight_damage > result.flight_damage * 4.9)
front.health.armor = 1
assert(Economy.airborne(owner, hero, state, snap(), store, 4) == 0, "zero-damage native target was incorrectly skipped")
front.nav_path.pi, front.nav_path.ni = 2, 100
assert(native.find_foremost_enemy(store.entities, hero.pos, 0, 165, 0, 0, 0) == front)
front.nav_path.ni = 60
assert(native.find_foremost_enemy(store.entities, hero.pos, 0, 165, 0, 0, 0) == back)
assert(Economy.airborne(owner, hero, state, snap(), store, 4) > 0, "cross-path goal priority was not updated")
front.health.ignore_damage = true
assert(Economy.damage(front, 100, DAMAGE_TRUE) == 0, "temporary damage immunity was ignored")
print("PASS: shipped physical shots / true breath and embers, native armor calculation, armored-first target priority, multi-path progress and profitable breath")
