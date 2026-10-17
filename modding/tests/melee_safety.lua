local H = dofile("modding/tests/bolin_harness.lua")
local F = require("mods.illiana_patrol.forecast")
local Melee = require("mods.illiana_patrol.melee")
local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
package.loaded["klove.sso"].is_all_entities = function() return false end
local hero = { id = 1, hero = {}, soldier = {}, pos = { x = 0, y = 0 }, nav_rally = { center = { x = 0, y = 0 } },
	melee = { range = 72 }, vis = { flags = F_HERO, bans = F_ALL } }
local enemy = { id = 10, enemy = { blockers = {} }, pos = { x = 71, y = 0 },
	vis = { flags = 0, bans = 0 }, unit = {}, health = { hp = 1000, dead = false },
	nav_path = { pi = 1, spi = 1, ni = 20 }, motion = { speed = { x = 0, y = 0 } } }
local store = { entities = { [10] = enemy }, tick_ts = 100 }
local owner = { paths = package.loaded.path_db, entities = H.E }
local function safe(seconds)
	return Melee.assess(hero, hero.pos, F.snapshot(owner, store), seconds or 2, 0, hero.nav_rally.center)
end
assert(native.soldier_pick_melee_target(store, hero) == enemy and not safe())
enemy.pos.x = 79
assert(not native.soldier_pick_melee_target(store, hero) and safe())
enemy.pos.x, enemy.pos.y = 0, 49
assert(native.soldier_pick_melee_target(store, hero) == enemy and not safe())
enemy.pos.y = 55
assert(not native.soldier_pick_melee_target(store, hero) and safe())
enemy.pos.x, enemy.pos.y = 30, 0
local soldier = { id = 20, health = { dead = false, hp = 100 }, soldier = {} }
store.entities[20] = soldier
enemy.enemy.blockers, enemy.enemy.max_blockers = { 20 }, 1
assert(not native.soldier_pick_melee_target(store, hero) and safe(), "occupied limited enemy wrongly vetoed landing")
enemy.enemy.max_blockers = nil
assert(native.soldier_pick_melee_target(store, hero) == enemy and not safe(), "unlimited enemy can still enlist the hero")
enemy.enemy.max_blockers, soldier.health.dead = 1, true
assert(not safe(), "dead blocker provided false cover")
soldier.health.dead = false
enemy.melee = { attacks = { { type = "area", damage_radius = 40, hit_offset = { x = 10, y = 0 }, vis_flags = F_AREA } } }
assert(not safe(), "held enemy splash or mounted immunity hid ground danger")
enemy.melee.attacks[1].vis_bans = F_HERO
assert(safe(), "hero-excluded splash vetoed landing")
enemy.melee = nil
enemy.enemy.blockers, enemy.enemy.max_blockers = {}, nil
enemy.pos.x, enemy.motion.speed.x = 120, -30
assert(not safe(), "approaching enemy was checked only at the starting position")
enemy.motion.speed.x = 30
assert(safe(), "enemy moving away rejected a safe point")
enemy.motion.speed.x, enemy.pos.x = 0, 200
enemy.ranged = { attacks = { { max_range = 1000 } } }
assert(safe(), "ranged reach was incorrectly used as melee contact distance")
enemy.pos.x, hero.nav_rally.center.x = 100, 50
assert(not safe(), "native rally-center interception range was ignored")
enemy.enemy.blockers, hero.soldier.target_id = { hero.id }, enemy.id
enemy.pos.x = 400
assert(not safe(), "existing melee lock was lost outside the acquisition radius")
print("PASS: native 72-unit ellipse, rally center, limited/unlimited blockers, dead cover, melee splash, prediction and existing lock")
