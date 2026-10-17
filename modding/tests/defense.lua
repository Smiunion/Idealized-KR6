package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local F = require("mods.illiana_patrol.forecast")
local Planner = require("mods.illiana_patrol.planner")
local Tactics = require("mods.illiana_patrol.tactics")
local config = require("mods.illiana_patrol.config")
local paths = {}
function paths:is_node_valid() return true end
local owner = { paths = paths, entities = { filter_iter = function(self, entities) return pairs(entities) end } }
package.loaded.grid_db = { cell_type = function() return TERRAIN_LAND end }
local hero = { id = 1, pos = { x = 0, y = 0 }, melee = { range = 72 },
	timed_attacks = { list = { [2] = { ts = 0, cooldown = 15, max_range = 165, min_targets = 3, shoot_time = 0.9 } } } }
local state = { anchor = { x = -100, y = 0 } }
local store = { entities = {}, tick_ts = 20 }
for i = 1, 4 do
	store.entities[i] = { enemy = {}, pos = { x = -100 - i, y = 0 }, health = { hp = 300 },
		unit = {}, vis = { flags = 0, bans = 0 }, nav_path = { pi = 1, ni = 50 } }
end
local function stun(followup)
	return Tactics.stun(owner, hero, state, F.snapshot(owner, store), hero.pos, 0, followup, store.tick_ts)
end
assert(stun(true).hits == 4 and stun(false).defenders == 4)
assert(Tactics.stun(owner, hero, state, F.snapshot(owner, store), hero.pos, 0, true, store.tick_ts,
	{ [store.entities[4]] = 300 }).hits == 3, "predicted breath kill was rewarded as follow-up control")
store.entities[4].health.dead = true
assert(stun(true).hits == 3 and stun(false).hits == 3, "concurrent stun must keep the native minimum")
store.entities[4].health.dead, store.entities[4].vis.bans = false, F_STUN
assert(stun(true).hits == 3, "immune target counted toward follow-up")
store.entities[4].vis.bans, store.entities[4].unit.is_stunned = 0, true
assert(stun(true).hits == 3, "already stunned target counted as new control")
store.entities[4].unit.is_stunned = false
state.anchor = { x = 600, y = 0 }
assert(not stun(false) and stun(true), "defense stun ignored the selected defense point")
for i, enemy in pairs(store.entities) do enemy.pos.x = i <= 2 and -140 or 140 end
assert(not stun(true), "scattered enemies falsely counted around a chosen cluster")
print("PASS: native three-target concurrent/defense minimum, immunity, existing stun, defense proximity and native grenade center")

local enemy = store.entities[1]
store.entities = { enemy }
enemy.pos = { x = 250, y = 0 }
enemy.motion = { speed = { x = -30, y = 0 } }
local snapshot = F.snapshot(owner, store)
assert(Planner.safe(hero, hero.pos, snapshot, 1, 6, 0))
assert(not Planner.safe(hero, hero.pos, snapshot, 7, 6, 0), "only checked startup instead of full exposed window")
enemy.pos.x, enemy.motion.speed.x = 150, 0
enemy.ranged = { attacks = { { max_range = 200 } } }
assert(not Planner.safe(hero, hero.pos, F.snapshot(owner, store), 2, 6, 0), "ranged threat outside melee was ignored")
enemy.ranged.attacks[1].disabled = true
assert(Planner.safe(hero, hero.pos, F.snapshot(owner, store), 2, 6, 0))
assert(not Planner.safe(hero, hero.pos, { enemies = {}, projectiles = { { bullet = { target_id = 1 } } } }, 2, 6, 0))
assert(not Planner.safe(hero, hero.pos, { enemies = {}, projectiles = {
	{ bullet = { to = { x = 10, y = 0 }, damage_radius = 20 } } } }, 2, 6, 0))
print("PASS: full-window approach safety, ranged danger, disabled attacks and incoming targeted/area projectiles")
