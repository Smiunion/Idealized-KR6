return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move)
	local UI = require("mods.illiana_patrol.ui")
	local Planner = require("mods.illiana_patrol.planner")
	local config = require("mods.illiana_patrol.config")
	assert(config.mode_key == nil and config.mode == nil, "retired automatic mode still configurable")
	M.mode = "mark"
	step(3)
	local state = M.states[hero]
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	dragon.ranged.attacks[2].ts = store.tick_ts
	move("flight", 320)
	step(5)
	assert(hero.pos == dragon.pos and not UI.ground_active(M, hero) and UI.mark_active(M, hero))
	local count = #events
	M:keypressed("f7", false)
	M:keypressed("f7", true)
	hero.timed_attacks.list[3].ts = -100
	assert(not Planner.select(M, hero, state, store), "mark cooldown fell through into automatic breath")
	assert(not Planner.validate(M, hero, state, store, { pos = hero.pos, goals = { ultimate = 0 }, kind = "breath" }),
		"mark-only validation accepted a breath landing")
	step(3)
	assert(M.mode == "mark" and hero.pos == dragon.pos and #events == count and #feeds == 0,
		"retired F7 or unavailable mark enabled another automatic skill")
	dragon.ranged.attacks[2].ts = -100
	step(12)
	assert(#events >= count + 4 and not state.manual_ground and hero.pos ~= dragon.pos and #feeds == 0,
		"flying without V did not find a landing and repeat native marks")
	assert(UI.mark_active(M, hero) and not UI.ground_active(M, hero), "automatic mark landing lit the V indicator")
	M.ground_selection = { hero = hero, store = store }
	assert(not UI.ground_active(M, hero), "selection alone activated ground status")
	count = #events
	move("ground", 320)
	tick(1)
	assert(UI.ground_active(M, hero), "valid V ground order did not activate status")
	step(5)
	assert(state.manual_ground and hero.pos ~= dragon.pos and #events >= count + 4,
		"V landing lost native continuous marking")
	M:keypressed("f7", false)
	assert(UI.ground_active(M, hero) and state.manual_ground, "retired F7 changed V ground mode")
	move("flight", 440)
	tick(1)
	assert(not UI.ground_active(M, hero), "normal flight did not immediately clear V status")
	count = #events
	local arrived = false
	for _ = 1, math.ceil(12 / store.tick_length) do
		tick(1)
		if hero.pos == dragon.pos and math.abs(hero.pos.x - 440) <= config.relocation_arrival_radius then arrived = true end
	end
	assert(arrived and not state.manual_ground and state.anchor.x == 440, "automatic mark search stole the manual destination")
	assert(#events >= count + 4 and #feeds == 0, "mark search did not resume near the new flight destination")
	assert(dragon.ranged.attacks[2].ts == -100, "manual ground/flight handoff settled mark cooldown")
	for _, enemy in ipairs(enemies) do enemy.health.dead = true end
	step(5)
	assert(hero.pos == dragon.pos and not UI.ground_active(M, hero) and UI.mark_active(M, hero),
		"target loss did not restore flight with independent mark indication")
	for _, enemy in ipairs(enemies) do enemy.health.dead = false end
	local mark = dragon.ranged.attacks[2]
	local minimum = mark.min_targets
	mark.min_targets = 999
	assert(not Planner.select(M, hero, state, store), "insufficient mark targets fell through into automatic breath")
	step(4)
	assert(hero.pos == dragon.pos and #feeds == 0, "ready breath forced an automatic landing")
	mark.min_targets, mark.ts = minimum, store.tick_ts
	move("ground", 320)
	step(8)
	assert(state.manual_ground and #feeds > 0 and UI.ground_active(M, hero),
		"automatic mark-only policy blocked V ground breath")
	print(string.format("PASS: %d Hz automatic mark-only search without V, native ground repeat, cooldown respected, manual destination priority, independent icons and retired F7",
		1 / store.tick_length))
end
