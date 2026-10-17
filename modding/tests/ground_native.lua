TEST_SIMULATION_FPS = 60
function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	-- Exercise the retained scheduled-ground helper separately from V's native mode.
	M.mode = "patrol"
	local state = M.states[hero]
	local Planner = require("mods.illiana_patrol.planner")
	local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
	package.loaded.script_utils.soldier_regen = native.soldier_regen
	local heals = 0
	package.loaded["hump.signal"].emit = function(name) if name == "health-regen" then heals = heals + 1 end end
	hero.regen = { last_hit_ts = store.tick_ts, last_hit_standoff_time = 2,
		ts_counter = 0, cooldown = 0.5, health = 10 }
	local function move(x, mode)
		local p = { x = x, y = 30 }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = p, { x = x, y = 30 }, true
		state.input_command = { target = p, mode = mode }
	end
	local safe, select = Planner.safe, Planner.select
	Planner.safe, Planner.select = function() error("manual command ran threat planner") end,
		function() error("manual command ran skill planner") end
	hero.health.hp = 50
	move(300, "ground")
	tick(1)
	if state.pending_ground then assert(not hero.nav_rally.new, "ground command interrupted the airborne shot") end
	tick(600)
	assert(state.manual_ground and state.ground_arrived and not state.route and not next(state.reservations or {}))
	assert(hero.pos ~= dragon.pos and hero.unit.damage_factor == 1 and hero.transfer.min_distance == 160)
	assert(hero.health.hp == 100 and heals == 5, "native idle healing did not finish")
	M:keypressed("f7", false)
	tick(120)
	assert(state.manual_ground and hero.pos ~= dragon.pos, "F7 or full HP forced takeoff")
	move(320, "ground")
	tick(180)
	assert(state.manual_ground and state.target.x == 320 and state.ground_arrived)
	print("PASS: manual ground bypasses planning, completes native landing, five original healing events, full HP/F7 stay grounded and short ground retarget works")

	M:keypressed("f7", false)
	hero.health.hp, hero.regen.last_hit_ts = 60, store.tick_ts
	move(340, "flight")
	tick(360)
	assert(not state.manual_ground and not state.pending_ground and not state.recovering and state.rest_suppressed)
	assert(hero.pos == dragon.pos and state.route and state.anchor.x == 340 and hero.health.hp < 100)
	assert(hero.unit.damage_factor == 2 and hero.transfer.min_distance == 0)
	print("PASS: ordinary flight command cancels manual ground and keeps an injured hero airborne without automatic healing pulling her back")

	dragon.cast_ult = true
	move(220, "ground")
	M:before_tick(store)
	assert(state.pending_ground.x == 220 and not hero.nav_rally.new)
	move(240, "ground")
	M:before_tick(store)
	assert(state.pending_ground.x == 240 and not hero.nav_rally.new)
	move(360, "flight")
	M:before_tick(store)
	for _ = 1, 120 do
		if not state.request_job then break end
		store.tick_ts = store.tick_ts + store.tick_length
		M:before_tick(store)
	end
	assert(not state.pending_ground and not state.manual_ground and state.pending_anchor.x == 360)
	move(260, "ground")
	M:before_tick(store)
	assert(state.pending_ground.x == 260 and not state.pending_anchor and not state.request_job)
	dragon.cast_ult = nil
	tick(600)
	assert(state.manual_ground and state.target.x == 260 and state.ground_arrived)
	assert(hero.pos ~= dragon.pos and hero.health.hp == 100)
	print("PASS: latest ground/flight order replaces pending movement during a skill; no stale flight job or automatic return survives")

	package.loaded.game_gui = { mode = "cinematic" }
	GUI_MODE_CINEMATIC_LOCK = "cinematic"
	store.paused = true
	M.ground_selection = { hero = hero, store = store }
	M:before_tick(store)
	assert(state.manual_ground and not M.ground_selection, "pause consumed ground state or retained the armed selection")
	store.paused = false
	M.ground_selection = { hero = hero, store = store }
	M:before_tick(store)
	assert(state.cinematic_ground and not state.manual_ground and not M.ground_selection)
	hero.nav_rally.pos, hero.nav_rally.center = { x = 400, y = 30 }, { x = 400, y = 30 }
	hero.nav_rally.new = false
	package.loaded.game_gui.mode = "idle"
	M:before_tick(store)
	assert(state.manual_ground and state.anchor.x == 400 and not state.route and not hero.nav_rally.new)
	hero.health.dead = true
	M:before_tick(store)
	assert(not state.manual_ground and not state.pending_ground and not state.reservations)
	hero.health.dead, hero.health.hp = false, 100
	package.loaded.game_gui = nil
	move(340, "flight")
	tick(360)
	assert(hero.pos == dragon.pos and state.route)
	Planner.safe, Planner.select = safe, select
	print("PASS: cinematic releases pending intent and keeps native relocated ground position; death clears ground ownership and flight can resume")
end
dofile("modding/tests/original_scripts.lua")
