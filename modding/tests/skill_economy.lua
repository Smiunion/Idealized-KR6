package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Economy = require("mods.illiana_patrol.economy")
local Planner = require("mods.illiana_patrol.planner")
local Route = require("mods.illiana_patrol.route")
local F = require("mods.illiana_patrol.forecast")
local bit = require("bit")
local templates = {
	shot = { bullet = { damage_min = 60, damage_max = 60, use_unit_damage_factor = true, damage_type = DAMAGE_PHYSICAL } },
	grenade = { bullet = { flight_time = 2 / 3, hit_payload = "stun" } },
	stun = { aura = { radius = 100, mod = "mod", vis_flags = F_AREA, vis_bans = F_FLYING } },
	mod = { modifier = { duration = 2, vis_flags = bit.bor(F_MOD, F_STUN), vis_bans = F_BOSS } }
}
local paths = {}
function paths:is_node_valid() return true end
local owner = { paths = paths, entities = { filter_iter = function(self, e) return pairs(e) end,
	get_template = function(self, name) return templates[name] end } }
local pos = { x = 0, y = 0 }
local route = setmetatable({ points = { { x = 0, y = 0 }, { x = 20, y = 0 } }, lengths = { 0, 20 },
	length = 20, offset = 0, direction = 1 }, Route)
local state = { route = route, anchor = pos }
local hero = { pos = pos, unit = { damage_factor = 2 }, ranged = { attacks = { { bullet = "shot", min_range = 70, max_range = 165 } } },
	timed_attacks = { list = { [2] = { bullet = "grenade", shoot_time = 0.9 } } },
	dragon = { force_motion = { max_v = 540 }, offset = { x = 0, y = 0 },
		timed_attacks = { list = { { ts = -100, cooldown = 1, detection_range = 165, damage_min = 50, damage_max = 50,
			damage_type = DAMAGE_PHYSICAL } } } } }
local store = { tick_ts = 100, tick_length = 1 / 60, entities = {} }
for i = 1, 3 do
	store.entities[i] = { enemy = {}, health = { hp = 10000, armor = 0 }, vis = { flags = 0, bans = 0 }, unit = {},
		pos = { x = 95 + 5 * i, y = 0 }, nav_path = { pi = 1, ni = 10 } }
end
local function snapshot() return F.snapshot(owner, store) end
local targets = store.entities
local snap = snapshot()
local stun = Economy.stun(owner, hero, snap, pos, 0.5, targets, store.tick_ts)
assert(stun.damage == 50, "stun invented damage or multiplied one bite by target count")
local low = Economy.evaluate(owner, hero, state, snap, store, pos, nil, stun)
assert(low.flight_damage > 500 and low.net < 0 and low.worthwhile, "negative conservative net estimate vetoed a valid three-target skill")
assert(stun.controlled_targets == 3, "stun control benefit omitted")
assert(route.offset == 0 and not route.joining and route.direction == 1 and hero.pos.x == 0, "forecast mutated live flight")
local short = Economy.airborne(owner, hero, state, snap, store, 1)
assert(short < low.flight_damage, "shared baseline cache returned longer candidate's cost")
local breath = { ledger = {}, finish = 4, end_pos = pos }
for _, enemy in ipairs(targets) do breath.ledger[enemy] = 600 end
local high = Economy.evaluate(owner, hero, state, snapshot(), store, pos, breath, nil)
assert(high.skill_damage == 1800 and high.net > 0 and high.worthwhile, "profitable breath rejected")
local both = Economy.evaluate(owner, hero, state, snapshot(), store, pos, breath, stun)
assert(both.skill_damage == high.skill_damage, "concurrent breath credited an unavailable dragon bite")
for _, enemy in ipairs(targets) do enemy.health.hp = 1 end
local overkill = Economy.evaluate(owner, hero, state, snapshot(), store, pos, breath, nil)
assert(overkill.skill_damage == 3 and not overkill.worthwhile, "low-HP overkill triggered landing")
for _, enemy in ipairs(targets) do enemy.health.hp, enemy.health.armor = 10000, 0.8 end
local armored = Economy.evaluate(owner, hero, state, snapshot(), store, pos, breath, nil)
assert(armored.flight_damage < high.flight_damage * 0.21, "physical flight loss ignored armor")
assert(Economy.damage(targets[1], 100, DAMAGE_TRUE) == 100)
targets[1].health.immune_to = DAMAGE_TRUE
assert(Economy.damage(targets[1], 100, DAMAGE_TRUE) == 0)
for _, enemy in ipairs(targets) do enemy.vis.bans = F_STUN end
local immune_stun = Economy.stun(owner, hero, snapshot(), pos, 0.5, targets, store.tick_ts)
assert(immune_stun.damage == 0 and immune_stun.controlled_targets == 0, "stun immunity still credited a useful skill")
assert(not Economy.evaluate(owner, hero, state, snapshot(), store, pos, nil, immune_stun).worthwhile)
for _, enemy in ipairs(targets) do enemy.vis.bans = 0; enemy.pos.x = 1000 end
local uncovered = Economy.evaluate(owner, hero, state, snapshot(), store, pos, nil, stun)
assert(uncovered.flight_damage == 0 and uncovered.worthwhile, "flight loss ignored actual route coverage")
for _, enemy in ipairs(targets) do
	enemy.pos.x, enemy.health.armor, enemy.health.immune_to = 0, 0, 0
end
assert(Economy.airborne(owner, hero, state, snapshot(), store, 3) == 0, "curve baseline lost native minimum range")
route.hover_pos = pos
assert(Economy.airborne(owner, hero, state, snapshot(), store, 3) > 0, "hover baseline omitted enemies directly below the rider")
route.hover_pos = nil
print("PASS: net used for ranking, effective control, flight damage factor, armor, HP cap, immunity, one bite and immutable forecast")

-- Exercise the actual planner gate, independently of the damage estimator.
package.loaded.grid_db = { cell_type = function() return TERRAIN_LAND end }
hero.nav_grid, hero.melee = { valid_terrains = TERRAIN_LAND }, { range = 72 }
hero.timed_attacks.list[2].ts, hero.timed_attacks.list[2].cooldown = -100, 15
hero.timed_attacks.list[2].max_range, hero.timed_attacks.list[2].min_targets = 165, 3
state.route.landings = { { x = 0, y = 0, pi = 1, ni = 1, edge = true, side = 1 } }
for i, enemy in ipairs(targets) do
	enemy.pos.x, enemy.health.armor, enemy.health.immune_to = 95 + i * 5, 0, 0
end
local defense = assert(Planner.select(owner, hero, state, store))
assert(defense.kind == "stun", "nearby defense group did not trigger a stun")
hero.timed_attacks.list[2].disabled = true
hero.timed_attacks.list[3] = { ts = -100, cooldown = 35, detection_range = 200, min_targets = 3, distance = 50 }
hero.dragon.timed_attacks.list[2] = { distance = 50, stream_aura = "stream" }
templates.stream = { aura = { damage_min = 70, damage_max = 70, radius = 60, cycle_time = 0.25 } }
function paths:nearest_nodes(x, y) return { { 1, 1, math.floor(x / 5 + 0.5) + 101 } } end
function paths:node_pos(pi, spi, ni) return { x = (ni - 101) * 5, y = 0 } end
state.route.landings[1].ni = 101
for i, enemy in ipairs(targets) do
	enemy.pos.x, enemy.nav_path.ni, enemy.health.hp = -95 - i * 5, 82 - i, 160
end
assert(not Planner.select(owner, hero, state, store), "low-value breath displaced stronger continuous flight")
for _, enemy in ipairs(targets) do enemy.health.hp = 10000 end
templates.stream.aura.damage_min, templates.stream.aura.damage_max = 300, 300
local ordinary = assert(Planner.select(owner, hero, state, store), "comparable breath was rejected")
assert(ordinary.economy.skill_damage >= ordinary.economy.flight_damage * 0.9 and ordinary.goals.ultimate == 0)
assert(Planner.validate(owner, hero, state, store, ordinary), "fresh valid breath plan failed validation")
local ult = hero.timed_attacks.list[3]
ult.ts = store.tick_ts - ult.cooldown + 0.4
assert(Planner.validate(owner, hero, state, store, ordinary), "short remaining cooldown rejected airborne prepositioning")
ult.ts = -100
targets[3].health.dead = true
assert(not Planner.validate(owner, hero, state, store, ordinary), "stale plan ignored the native three-target minimum")
assert(not Planner.select(owner, hero, state, store), "changed native minimum target count")
targets[3].health.dead = false
for _, enemy in ipairs(targets) do enemy.vis.bans = F_AREA end
assert(not Planner.validate(owner, hero, state, store, ordinary), "revalidation accepted immune breath targets")
for _, enemy in ipairs(targets) do enemy.vis.bans, enemy.health.hp = 0, 10000 end
templates.stream.aura.damage_min, templates.stream.aura.damage_max = 3000, 3000
local plan = assert(Planner.select(owner, hero, state, store))
assert(plan.goals.ultimate == 0 and plan.economy.net > 0)
templates.shot = nil
assert(not Planner.select(owner, hero, state, store), "unknown flight damage bypassed the comparison")
templates.shot = { bullet = { damage_min = 60, damage_max = 60, use_unit_damage_factor = true, damage_type = DAMAGE_PHYSICAL } }
local yields = 0
local co = coroutine.create(function()
	return Planner.select(owner, hero, state, store, function() yields = yields + 1; coroutine.yield() end)
end)
local sliced
repeat
	local ok, value = coroutine.resume(co)
	assert(ok, tostring(value))
	sliced = value
until coroutine.status(co) == "dead"
assert(yields > 1 and sliced and sliced.goals.ultimate == ordinary.goals.ultimate, "sliced planning lost a valid breath")
print("PASS: breath-only cadence, native minimum, stale/immune validation and cooperative planning")
