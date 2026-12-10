-- Scheduler fixtures enable all automatic skill types to cover shared cast and
-- pickup cleanup; production automatically selects mark landings only.
local harness = dofile("modding/tests/original_scripts.lua")
local U, SU, E, GR = harness.U, harness.SU, harness.E, harness.GR
local M, store, paths = harness.M, harness.store, harness.paths
local Cycle = require("mods.illiana_patrol.cycle")
local bit = require("bit")
local hero, dragon = table.deepclone(harness.hero), table.deepclone(harness.dragon)
hero.pos = { x = 300, y = 30 }
hero.nav_rally.pos, hero.nav_rally.center = { x = 300, y = 30 }, { x = 300, y = 30 }
hero.melee, hero.soldier = { range = 72 }, {}
hero.dragon = dragon
hero.hero.skills.skill_a, hero.hero.skills.skill_b = {}, {}
hero.hero.skills.skill_c, hero.hero.skills.ultimate = {}, {}
hero.timed_attacks.list[2] = { cooldown = 15, max_range = 165, min_targets = 3,
	animation = "skill_b", shoot_time = 27 / 30, bullet = "bullet_illiana_skill_b",
	offset = { x = -10, y = 5 }, flags = 0, bans = bit.bor(F_BOSS, F_FLYING) }
hero.timed_attacks.list[3] = { cooldown = 35, detection_range = 200, min_targets = 3,
	animation = "ulti", shoot_time = 21 / 30, bullet = "bullet_illiana_ulti_treat",
	shoot_offset = { x = 15, y = 15 }, flags = 0, bans = F_FLYING, distance = 50 }
dragon.ranged.attacks[1].max_range = 165
dragon.ranged.attacks[1].animation = "attack"
dragon.ranged.attacks[1].shoot_time = 14 / 30
dragon.ranged.attacks[1].bullet = "bullet_illiana_dragon_basic"
dragon.ranged.attacks[1].bullet_start_offset = { x = 10, y = -5 }
dragon.ranged.attacks[2] = table.deepclone(dragon.ranged.attacks[1])
dragon.ranged.attacks[2].cooldown, dragon.ranged.attacks[2].min_targets = 12, 3
dragon.ranged.attacks[2].animation = "skill_a"
dragon.ranged.attacks[2].bullet = "bullet_illiana_skill_a"
dragon.timed_attacks.list[1] = { cooldown = 1, detection_range = 165, animation = "skill_c",
	lower_time = 17 / 30, bite_time = 2 / 30, return_time = 13 / 30, return_duration = 5 / 30,
	flight_heights = { 60, 30, 20 }, damage_min = 42, damage_max = 58, hit_fx = "bite_fx",
	hit_fx_offset = { x = 25, y = 20 } }
dragon.timed_attacks.list[2] = { anim_in = "ulti_in", anim_wait = "ulti_loop_wait",
	anim_bite = "ulti_bite", anim_walk = "ulti_walk", anim_end = "ulti_end",
	bite_time = 10 / 30, fire_start_fx_time = 8 / 30, distance = 50, distance_between_nodes = 4,
	random_for_node = 4, fire_stream_cast_offset = { x = 8, y = 55 },
	fire_stream_hit_offset = { x = 70, y = 0 }, smoke_offset = { x = 30, y = 63 } }
dragon.mouth_offset, dragon.idle_flip = { x = 10, y = 0 }, { last_animation = "idle", loop = true }
dragon.render.sprites[1].offset = { x = 0, y = 60 }
store.tick_ts, store.entities, store.damage_queue = 0, { hero, dragon }, {}
store.level = { ignore_walk_backwards_paths = {} }
store.wave_group_number = 1
local enemies, projectiles = {}, {}
for i = 1, TEST_ENEMY_COUNT or 3 do
	local enemy = { id = 10 + i, enemy = { melee_slot = { x = 20, y = 0 } },
		pos = { x = 135 + i * 10, y = 30 }, health = { dead = false },
		nav_path = { pi = 1, spi = 1, ni = 28 + i * 2 }, vis = { flags = 0, bans = 0 },
		unit = { hit_offset = { x = 0, y = 10 } }, motion = { speed = { x = 0, y = 0 } } }
	enemies[#enemies + 1], store.entities[enemy.id] = enemy, enemy
end
-- The default scenario explicitly makes marking unavailable. Native breath
-- now stops at path boundaries, which can leave the dragon inside mark range;
-- the previous fixture depended on it flying beyond those targets.
if not TEST_SKILL_SCENARIO then
	dragon.ranged.attacks[2].min_targets = #enemies + 1
end
function GR:cell_type() return TERRAIN_LAND end
function paths:get_visible_start_node() return 1 end
function paths:predict_enemy_node_advance() return 0 end
function paths:node_pos(pi, spi, ni)
	local p = self.points[math.max(1, math.min(#self.points, ni))]
	return { x = p.x, y = p.y }
end
function E:filter_iter(entities, c1, c2)
	local function iter(t, k)
		local v
		repeat k, v = next(t, k) until not k or (v[c1] and (not c2 or v[c2]))
		return k, v
	end
	return iter, entities
end
function U.find_enemies_in_range(entities, origin, min_range, max_range, flags, bans, filter)
	local result = {}
	for _, enemy in ipairs(enemies) do
		local dx, dy = enemy.pos.x - origin.x, (enemy.pos.y - origin.y) / 0.7
		if not enemy.health.dead and bit.band(enemy.vis.flags, bans or 0) == 0 and
			dx * dx + dy * dy <= max_range * max_range and (not filter or filter(enemy, origin)) then
			result[#result + 1] = enemy
		end
	end
	return #result > 0 and result or nil
end
function U.find_foremost_enemy(entities, origin, min_range, max_range, prediction, flags, bans)
	local result = U.find_enemies_in_range(entities, origin, min_range, max_range, flags, bans)
	return result and result[1], result, result and result[1].pos
end
function U.predict_enemy_pos(enemy) return enemy.pos end
function U.frandom(a, b) return (a + b) / 2 end
function U.y_ease_key(s, object, key, from, to, duration)
	U.y_wait(s, duration); object[key] = to
end
function E:create_entity(name)
	return { template_name = name, pos = { x = 0, y = 0 }, bullet = {},
		render = { sprites = { {} } }, particle_system = {}, aura = {} }
end
function E:get_template() return { bullet = { flight_time = 20 / 30 } } end
simulation = {
	queue_insert_entity = function(self, entity)
		local system = package.loaded.systems.main_script
		system:on_queue(entity, store, true)
		if entity.template_name == "bullet_illiana_skill_b" then
			projectiles[#projectiles + 1] = store.tick_ts + 20 / 30
		end
	end,
	queue_remove_entity = function() end
}
function SU.delay_attack(s, attack, delay) attack.ts = s.tick_ts - attack.cooldown + delay - 0.000001 end
function SU.y_hero_wait(s, entity, duration)
	return U.y_wait(s, duration, function() return SU.soldier_interrupted(entity) end)
end
SU.y_hero_animation_wait = U.y_animation_wait
SU.y_soldier_animation_wait = U.y_animation_wait
function SU.hero_gain_xp_from_skill() end
local pick_ranged = SU.soldier_pick_ranged_target_and_attack
function SU.soldier_pick_ranged_target_and_attack(s, entity)
	if entity.pos == entity.dragon.pos then return pick_ranged(s, entity) end
end
function SU.soldier_pick_melee_target(s, entity)
	local found = U.find_enemies_in_range(s.entities, entity.pos, 0, entity.melee.range, 0, F_FLYING)
	return found and found[1]
end
-- Keep native melee eligibility/retry behavior while omitting unrelated
-- melee damage simulation; landing safety is checked by the plugin itself.
function SU.soldier_move_to_slot_step() return false end
function SU.soldier_pick_melee_attack() return nil end
M.states, M.enabled, M.mode = setmetatable({}, { __mode = "k" }), true, "skills"
M:install_hooks()
local hc = coroutine.create(harness.scripts.hero_illiana.update)
local dc = coroutine.create(harness.scripts.decal_illiana_dragon.update)
local airborne, ground_frames, phases, first_window = 0, 0, {}, nil
local finished
local system = package.loaded.systems.main_script
system._illiana_patrol_hook = nil
function system:on_update()
	local active = M.states[hero]
	if finished then assert(active.phase == "patrol" or active.rotation or active.manual_ground or active.recovering,
		"completed breath waited without flight, follow-up stun or recovery") end
	if active.breath_window and not first_window then first_window = table.deepclone(active.completed or {}) end
	for _, pair in ipairs({ { hc, hero }, { dc, dragon } }) do
		local ok, err = coroutine.resume(pair[1], pair[2], store, {})
		assert(ok, debug.traceback(pair[1], tostring(err)))
	end
end
M:install_hooks()
local function tick(count)
	for i = 1, count do
		store.tick_ts = store.tick_ts + store.tick_length
		for j = #projectiles, 1, -1 do
			if store.tick_ts >= projectiles[j] then
				for _, enemy in ipairs(enemies) do enemy.stun_until = store.tick_ts + 2 end
				table.remove(projectiles, j)
			end
		end
		for _, enemy in ipairs(enemies) do
			enemy.unit.is_stunned = TEST_CONTINUOUS_STUN or store.tick_ts < (enemy.stun_until or 0)
		end
		if TEST_BEFORE_SKILL_TICK then TEST_BEFORE_SKILL_TICK(M, hero, dragon, store) end
		local current = M.states[hero]
		finished = current and current.goals and current.goals.ultimate ~= nil and
			(current.completed and current.completed.ultimate or 0) > current.goals.ultimate and
			not current.recovering and not current.escape and not current.pending_anchor and not current.request_job and not hero.nav_rally.new and
			not Cycle.busy(hero)
		system:on_update(store.tick_length, store.tick_ts, store)
		local state = M.states[hero]
		if state.reservations and next(state.reservations) then
			assert(not hero.dragon_skill_c_in_progress, "bite preempted a reserved breath window")
		end
		phases[state.phase or "stopped"] = true
		if hero.pos == dragon.pos then airborne = airborne + 1 else ground_frames = ground_frames + 1 end
		if (dragon.ult_path or hero.dragon_skill_c_in_progress) and not state.escape then
			assert(not dragon.chase, "patrol interrupted an active dragon skill")
		end
		if TEST_AFTER_SKILL_TICK then TEST_AFTER_SKILL_TICK(M, hero, dragon, store) end
	end
end
if TEST_SKILL_SCENARIO then
	TEST_SKILL_SCENARIO(M, hero, dragon, store, tick, enemies)
	return
end
tick(math.floor(150 / store.tick_length + 0.5))
local state = M.states[hero]
if TEST_EXPECT_HOVER_ONLY then
	assert(state.route.hover_pos and phases.patrol and not phases.landing and not phases.ground,
		"stronger stationary attacks were interrupted for a weaker skill")
	assert(airborne * store.tick_length > 148)
	print("PASS: 150 seconds of native stationary attacks without a low-value landing")
	return
end
assert(phases.patrol and phases.landing and phases.ground, "cycle phases missing")
assert(airborne > 600 and ground_frames > 100, "did not alternate flight and skills")
assert(state.completed and state.completed.ultimate >= 3, "breath did not repeat")
for _, name in ipairs({ "skill_a", "skill_c" }) do
	assert(first_window and (state.completed[name] or 0) == (first_window[name] or 0),
		name .. " chained into a breath-only landing")
end
if TEST_EXPECT_STUN then assert((state.completed.skill_b or 0) >= 2, "approved stuns did not repeat") end
print(string.format("PASS: original skill coroutines over 150s: breath=%d stun=%d, unavailable mark skipped and bite suppressed, %.1fs airborne",
	state.completed.ultimate, state.completed.skill_b or 0, airborne * store.tick_length))

-- Planning must reject a crowded landing, insufficient targets and forbidden terrain.
local snapshot = table.deepclone(enemies)
for _, attack in pairs({ dragon.ranged.attacks[2], hero.timed_attacks.list[2], hero.timed_attacks.list[3] }) do
	attack.ts = store.tick_ts - attack.cooldown - 1
end
for _, enemy in ipairs(enemies) do enemy.health.dead = true end
assert(not Cycle.plan(M, hero, state, store), "landed with no valid targets")
enemies[1].health.dead = false
assert(not Cycle.plan(M, hero, state, store), "ignored minimum target counts")
for i, enemy in ipairs(enemies) do enemy.health.dead = false; enemy.pos = snapshot[i].pos end
function GR:cell_type() return bit.bor(TERRAIN_LAND, TERRAIN_NOWALK) end
assert(not Cycle.plan(M, hero, state, store), "landed on forbidden terrain")
function GR:cell_type() return TERRAIN_LAND end
local plan = assert(Cycle.plan(M, hero, state, store))
for _, enemy in ipairs(enemies) do
	local dx, dy = enemy.pos.x - plan.pos.x, (enemy.pos.y - plan.pos.y) / 0.7
	if plan.kind == "breath" then assert(dx * dx + dy * dy > hero.melee.range^2, "native feeding gate ignored") end
end
local before = state.completed.skill_b
SU.delay_attack(store, hero.timed_attacks.list[2], 0.2)
assert(state.completed.skill_b == before, "retry counted as a skill cast")
print("PASS: native feeding eligibility, unavailable targets, terrain rejection, retry is not cast success")

dragon.cast_ult = true
local was_mounted = hero.pos == dragon.pos
local anchor = { x = 420, y = 30 }
hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = anchor, anchor, true
M:before_tick(store)
for _ = 1, 120 do
	if not state.request_job then break end
	store.tick_ts = store.tick_ts + store.tick_length
	M:before_tick(store)
end
assert(not state.request_job, "queued relocation search did not finish within two seconds")
if was_mounted then
	assert(state.pending_anchor and state.pending_anchor.x == 420 and not hero.nav_rally.new,
		"airborne relocation did not preserve the pending native handoff")
else
	assert(state.escape and state.escape.anchor.x == 420 and hero.nav_rally.new,
		"manual escape did not reach the human while the dragon was busy")
end
dragon.cast_ult, dragon.ult_path, dragon.treat = nil, nil, nil
hero.cast_ult, hero.dragon_skill_c_in_progress, hero.can_transfer = nil, nil, true
hero.render.sprites[1].name, dragon.render.sprites[1].name = "idle", "idle"
local function reserve_breath()
	Cycle.release(state)
	state.goals = { ultimate = state.completed.ultimate or 0 }
	state.breath_window = true
	Cycle.reserve(hero, state)
	assert(dragon.ranged.attacks[2].cooldown == math.huge and dragon.timed_attacks.list[1].cooldown == math.huge and
		hero.timed_attacks.list[2].cooldown == math.huge)
end
local function restored()
	assert(dragon.ranged.attacks[2].cooldown == 12 and dragon.timed_attacks.list[1].cooldown == 1 and hero.timed_attacks.list[2].cooldown == 15,
		"lifecycle transition leaked reserved dragon skills")
end
reserve_breath()
M.mode = M.mode == "skills" and "patrol" or "skills"
assert(state.reservations, "fixture mode released other skills before pickup")
M:before_tick(store)
for _ = 1, 120 do
	if state.anchor.x == 420 and state.route then break end
	store.tick_ts = store.tick_ts + store.tick_length
	M:before_tick(store)
end
assert(M.mode == "patrol" and state.anchor.x == 420 and not state.pending_anchor)
reserve_breath()
M.enabled = false
M:stop(hero, state)
restored()
assert(not M.enabled and hero.transfer.min_distance == 160 and not state.route)
print("PASS: deferred relocation, mode switch, complete restoration on disable")

-- Exercise recovery without resuming the already completed coroutine scenario.
-- Preserve the committed-wait opt-out; active contact dodging is covered by
-- the native kiting scenarios instead of this paused-coroutine fixture.
local kite_config = require("mods.illiana_patrol.config")
local saved_kiting = kite_config.mark_kiting
kite_config.mark_kiting = false
M.enabled, M.mode = true, "skills"
hero.pos = { x = 300, y = 30 }
hero.nav_rally.new = false
M:begin(hero, state, { x = 300, y = 30 })
state.phase, state.phase_ts = "ground", store.tick_ts - 10
state.goals = { ultimate = state.completed.ultimate }
state.cast_kind, state.cast_committed, state.breath_window = "breath", true, true
hero.nav_rally.new, hero.soldier.target_id = false, enemies[1].id
Cycle.update(M, hero, state, store)
assert(state.phase == "ground" and state.breath_open and not hero.nav_rally.new,
	"committed cast escaped after a timeout or melee threat")
M.mode = M.mode == "skills" and "patrol" or "skills"
Cycle.update(M, hero, state, store)
assert(state.phase == "patrol" and hero.nav_rally.new and not state.cast_committed,
	"fixture mode did not cancel the pending cast")
M.mode = M.mode == "skills" and "patrol" or "skills"
state.phase = "ground"
store.paused = true
M:before_tick(store)
assert(state.phase == "ground", "paused state advanced")
store.paused = false
reserve_breath()
hero.health.dead = true
M:before_tick(store)
restored()
assert(not state.route and hero.transfer.min_distance == 160, "death did not restore movement")
hero.health.dead = false
M:begin(hero, state, state.anchor)
reserve_breath()
store.game_outcome = "win"
M:before_tick(store)
restored()
assert(not state.route, "level end retained patrol state")
print("PASS: committed wait, explicit fixture mode cancellation, pause, death and level-end restoration")
kite_config.mark_kiting = saved_kiting
