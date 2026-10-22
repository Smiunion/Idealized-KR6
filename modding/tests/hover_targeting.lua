local H = dofile("modding/tests/bolin_harness.lua")
-- Keep this range/animation baseline at native recovery; production cancellation
-- and command handoff are exercised by hover_tail_* with the full riding loop.
require("mods.illiana_patrol.config").hover_attack_cancel = false
-- Keep the shipped selector and ellipse/prediction checks, including immunity
-- and foremost-path ordering. Only the spatial index is absent in this harness.
H.U.find_foremost_enemy = assert(loadfile("modding/originals/all/utils.lua"))().find_foremost_enemy
package.loaded["klove.sso"].is_all_entities = function() return false end
local paths = package.loaded.path_db
function paths:nodes_to_goal(pi, spi, ni) return 121 - ni end
local native_pick = assert(loadfile("modding/originals/all/script_utils.lua"))().soldier_pick_ranged_target_and_attack
local exo = assert(loadfile("modding/scratch/runtime/illiana/hero_illiana_walk2Def.exo3"))()

for _, fps in ipairs({ 30, 60 }) do
	H.new(false, fps)
	H.native_animation()
	for _, a in ipairs(exo.animations) do H.animations.db[a.name] = { from = 1, to = #a.frames, prefix = a.name } end
	assert(exo.fps == 30 and H.animations.db.walk_2_attack.to == 18)
	local hero, store, enemy = H.hero, H.store, H.enemy
	hero.template_name = "hero_illiana"
	hero.dragon = { pos = hero.pos }
	hero.ranged.order = { 1 }
	local a = hero.ranged.attacks[1]
	a.animation, a.bullet, a.shoot_time = "walk_2_attack", "bullet_illiana_basic", 11 / 30
	a.cooldown, a.min_range, a.max_range, a.chance, a.node_prediction = 1, 70, 165, 1, 0.5
	a.vis_bans, a.vis_flags = F_NIGHTMARE, 0
	enemy.vis = { flags = 0, bans = 0 }
	enemy.pos = { x = hero.pos.x, y = hero.pos.y }
	enemy.motion = { forced_waypoint = true, speed = { x = 0, y = 0 } }
	local state = { route = { hover_pos = hero.pos }, phase = "patrol" }
	H.M.enabled, H.M.mode, H.M.store, H.M.states[hero] = true, "patrol", store, state
	local function pick() return H.SU.soldier_pick_ranged_target_and_attack(store, hero) end
	assert(not native_pick(store, hero), "native inner dead zone was not reproduced")
	local target, attack = pick()
	assert(target == enemy and attack == a and a.min_range == 70, "hover did not remove and restore the inner dead zone")
	a.ts = store.tick_ts
	target, attack = pick()
	assert(target == enemy and not attack and a.ts == store.tick_ts, "hover bypassed an active native cooldown")
	a.ts = -10
	enemy.pos.x = hero.pos.x + 166
	assert(not pick(), "hover extended the maximum attack range")
	enemy.pos.x, enemy.motion.speed.x = hero.pos.x + 160, 20
	assert(not pick(), "native half-second outbound prediction was bypassed")
	enemy.pos.x, enemy.motion.speed.x = hero.pos.x, 0
	enemy.vis.flags = F_NIGHTMARE
	assert(not pick(), "hover ignored native target immunity")
	enemy.vis.flags, enemy.health.dead = 0, true
	assert(not pick(), "hover targeted a dead enemy")
	enemy.health.dead = false
	state.route.hover_pos = nil
	assert(not pick(), "optional curve targeting changed")
	state.route.hover_pos = hero.pos
	hero.dragon.pos = { x = hero.pos.x, y = hero.pos.y }
	assert(not pick(), "ground attack lost its native inner dead zone")
	hero.dragon.pos = hero.pos
	H.M.enabled = false
	assert(not pick(), "disabled plugin still changed targeting")
	H.M.enabled = true
	hero.template_name = "hero_bolin"
	assert(not pick(), "another hero inherited hover targeting")
	hero.template_name = "hero_illiana"
	-- Exercise the original wait/projectile/animation code at both simulation rates.
	hero.main_script.co = coroutine.create(function()
		while true do
			local t, attack, predicted = pick()
			if attack then H.SU.y_soldier_do_ranged_attack(store, hero, t, attack, predicted) end
			coroutine.yield()
		end
	end)
	H.tick(0.1)
	assert(hero.render.sprites[1].name == "walk_2_attack")
	enemy.pos.x = hero.pos.x + 200
	pick()
	assert(hero.render.sprites[1].name == "walk_2_attack", "idle cancelled an unfinished native shot")
	H.tick(0.7)
	assert(#H.projectiles == 1, "leaving range cancelled an already started shot")
	local shot, sprite = H.projectiles[1], hero.render.sprites[1]
	assert(shot.ts - shot.animation_ts >= 11 / 30 - 1e-8, "native windup was shortened")
	assert(sprite.name == "walk_2" and sprite.loop, "no-target hover froze on the final attack frame")
	assert(sprite.ts - shot.animation_ts >= 18 / 30 - 1e-8, "idle truncated native recovery")
	enemy.pos.x = hero.pos.x
	H.tick(0.8)
	assert(#H.projectiles == 2, "returning underfoot target did not resume attacks")
	assert(H.projectiles[2].animation_ts - shot.animation_ts >= 18 / 30, "hover shortened native attack cadence")
	assert(a.ts == -10, "hover changed the native riding loop's cooldown timestamp")
	assert(a.min_range == 70 and a.cooldown == 1 and a.shoot_time == 11 / 30 and not sprite.fps)
	print(string.format("PASS: %d Hz native hover targeting, inner/outer range, prediction, immunity, shot recovery and idle resume", fps))
end
