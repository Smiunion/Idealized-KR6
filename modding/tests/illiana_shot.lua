local H = dofile("modding/tests/bolin_harness.lua")
local Cycle = require("mods.illiana_patrol.cycle")
local original_plan, original_record = Cycle.plan, Cycle.record_projectile
local original_validate = Cycle.validate
Cycle.validate = function(owner, hero, state, store, plan) return plan end
local exo = assert(loadfile("modding/scratch/runtime/illiana/hero_illiana_walk2Def.exo3"))()

local function start(fps)
	H.new(false, fps)
	H.native_animation()
	for _, a in ipairs(exo.animations) do H.animations.db[a.name] = { from = 1, to = #a.frames, prefix = a.name } end
	assert(exo.fps == 30 and H.animations.db.walk_2_attack.to == 18)
	local hero, store = H.hero, H.store
	hero.template_name = "hero_illiana"
	hero.dragon = { pos = hero.pos, ranged = { attacks = {} }, render = { sprites = { {} } } }
	hero.can_transfer = true
	local a = hero.ranged.attacks[1]
	a.animation, a.bullet, a.shoot_time = "walk_2_attack", "bullet_illiana_basic", 11 / 30
	hero.main_script.co = coroutine.create(function()
		H.SU.y_soldier_do_ranged_attack(store, hero, H.enemy, a, H.enemy.pos)
		while true do coroutine.yield() end
	end)
	H.M:before_tick(store)
	hero.timed_attacks.list[2] = { ts = -100, cooldown = 15 }
	local plan = { pos = hero.pos, goals = { skill_b = 0 }, due_at = store.tick_ts }
	local state = { route = {}, phase = "approach", anchor = hero.pos, target = { x = 300, y = 100 },
		ready_plan = plan, landing = hero.pos, goals = plan.goals, cast_kind = "stun", breath_window = true,
		phase_ts = store.tick_ts, confirmed_at = -1 }
	H.M.states[hero], H.M.mode = state, "skills"
	Cycle.plan = function() return { pos = { x = 480, y = 100 }, goals = { skill_b = 0 }, due_at = store.tick_ts } end
	H.tick(0.1)
	return hero, store, state
end

for _, fps in ipairs({ 30, 60 }) do
	local hero, store, state = start(fps)
	Cycle.update(H.M, hero, state, store)
	assert(state.phase == "approach" and not hero.nav_rally.new)
	local landed_at
	for i = 1, fps do
		if state.phase == "approach" then
			Cycle.update(H.M, hero, state, store)
			if state.phase == "landing" then landed_at = store.tick_ts end
		end
		H.tick(store.tick_length)
	end
	assert(#H.projectiles == 1, "automatic landing cancelled the airborne shot")
	local shot = H.projectiles[1]
	assert(shot.ts - shot.animation_ts >= 11 / 30 - 1e-8)
	assert(landed_at and landed_at - shot.ts <= 1 / fps + 1e-8, "landing waited through the entire recovery")
	assert(landed_at < shot.animation_ts + 18 / 30, "did not leave during native recovery")
	print(string.format("PASS: %d Hz native Illiana windup retained projectile; landing %.4fs after queue", fps, landed_at - shot.ts))
end

local hero, store, state = start(60)
Cycle.update(H.M, hero, state, store)
Cycle.validate = function() return nil end
for i = 1, 45 do Cycle.update(H.M, hero, state, store); H.tick(store.tick_length) end
assert(#H.projectiles == 1 and state.phase == "patrol" and not hero.nav_rally.new, "stale landing survived replanning")
Cycle.validate = function(owner, hero, state, store, plan) return plan end

hero, store, state = start(60)
Cycle.record_projectile = function() end
Cycle.update(H.M, hero, state, store)
H.tick(0.35)
Cycle.update(H.M, hero, state, store)
assert(#H.projectiles == 1 and state.phase == "approach", "missing queue event guessed a cancellable frame")
H.tick(0.3)
Cycle.update(H.M, hero, state, store)
assert(state.phase == "landing", "animation-finished fallback stalled forever")
Cycle.record_projectile = original_record

hero, store, state = start(60)
state.air_shot_ts = hero.render.sprites[1].ts - 1
assert(Cycle.waiting_for_shot(hero, state), "previous attack's marker released a new windup")
Cycle.update(H.M, hero, state, store)
H.M.mode = "patrol"
Cycle.update(H.M, hero, state, store)
assert(not state.waiting_for_shot and not hero.nav_rally.new, "flight-only switch retained landing request")
Cycle.plan, Cycle.record_projectile = original_plan, original_record
Cycle.validate = original_validate
print("PASS: replan after shot, missing-hook fallback, per-animation marker and flight-only cancellation")
