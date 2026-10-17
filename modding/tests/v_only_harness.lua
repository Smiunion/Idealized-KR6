return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move)
	local UI = require("mods.illiana_patrol.ui")
	local Planner = require("mods.illiana_patrol.planner")
	local config = require("mods.illiana_patrol.config")
	assert(config.mode_key == nil and config.mode == nil, "retired automatic mode still configurable")
	step(3)
	local state = M.states[hero]
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	dragon.ranged.attacks[2].ts = -100
	local plan = Planner.select
	Planner.select = function() error("manual-only controls entered automatic skill planning") end
	move("flight", 320)
	step(5)
	assert(hero.pos == dragon.pos and not UI.ground_active(M, hero))
	local count = #events
	M:keypressed("f7", false)
	M:keypressed("f7", true)
	step(8)
	assert(M.mode == "patrol" and hero.pos == dragon.pos and #events == count,
		"retired F7 enabled automatic landing")
	M.ground_selection = { hero = hero, store = store }
	assert(not UI.ground_active(M, hero), "selection alone activated ground status")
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
	step(6)
	assert(hero.pos == dragon.pos and not state.manual_ground and state.anchor.x == 440)
	assert(dragon.ranged.attacks[2].ts == -100, "manual ground/flight handoff settled mark cooldown")
	Planner.select = plan
	print(string.format("PASS: %d Hz V-only landing, retired F7 inert, no automatic planning, immediate per-hero UI state, native marks and manual flight",
		1 / store.tick_length))
end
