TEST_SIMULATION_FPS = 60
function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	M.mode = "patrol"
	local state = M.states[hero]
	local Defense = require("mods.illiana_patrol.defense")
	package.loaded.grid_db.cell_type = function() return TERRAIN_LAND end
	local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
	package.loaded.script_utils.soldier_regen = native.soldier_regen
	local heals = 0
	package.loaded["hump.signal"].emit = function(name) if name == "health-regen" then heals = heals + 1 end end
	local old = { x = state.anchor.x, y = state.anchor.y }
	local first = { x = 100, y = 30 }
	local second = { x = 500, y = 30 }
	store.entities[701] = { template_name = "decal_defend_point5", pos = first }
	store.entities[702] = { template_name = "decal_defend_point5", pos = second }
	store.entities[703] = { enemy = {}, pos = first, nav_path = { pi = 1, spi = 1, ni = 21 },
		vis = { flags = 0, bans = 0 }, health = { hp = 1000 }, ranged = { attacks = { { max_range = 180 } } } }
	hero.regen = { last_hit_ts = store.tick_ts, last_hit_standoff_time = 2, ts_counter = 0, cooldown = 0.5, health = 10 }
	hero.health.hp = 50
	local arrived
	for _ = 1, 1800 do
		tick(1)
		if state.recovering then
			assert(state.rest_zone and state.rest_zone.pos.x == second.x, "healing chose a threatened exit or the click anchor")
			assert(Defense.contains(state.rest_zone, state.rest_anchor))
			if hero.pos ~= dragon.pos then arrived = true end
		end
		if arrived and hero.health.hp == 100 and hero.pos == dragon.pos and not state.recovering then break end
	end
	assert(arrived and hero.health.hp == 100 and heals == 5, "native healing in a safe exit region failed")
	assert(state.anchor.x == old.x and state.anchor.y == old.y, "full health did not return to the previous hover point")
	store.entities[703] = nil
	hero.health.hp, hero.regen.last_hit_ts = 60, store.tick_ts
	for _ = 1, 180 do tick(1); if state.recovering then break end end
	assert(state.recovering)
	local function move(pos)
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = pos, { x = pos.x, y = pos.y }, true
		state.input_command = { target = pos }
	end
	move({ x = 300, y = 30 })
	tick(240)
	assert(state.rest_suppressed and not state.recovering and not state.rest_job and hero.health.hp < 100)
	move({ x = second.x - 60, y = second.y })
	local restarted = false
	for _ = 1, 1200 do
		tick(1)
		if state.recovering then
			restarted = true
			assert(not state.rest_suppressed and state.rest_zone.pos.x == second.x, "manual rearm ignored another exit area")
		end
		if restarted and hero.health.hp == 100 and hero.pos == dragon.pos and not state.recovering then break end
	end
	assert(restarted and hero.health.hp == 100 and hero.pos == dragon.pos)
	print("PASS: native multi-exit safe landing, original regeneration, return to combat point, persistent cancel and outer-area rearm")
	local Rest = require("mods.illiana_patrol.rest")
	local Work = require("mods.illiana_patrol.work")
	hero.health.hp = 70
	state.rest_job = Work.start(function() return { pos = first } end)
	state.rest_job.resume = old
	store.entities[703] = { enemy = {}, pos = first, nav_path = { pi = 1, spi = 1, ni = 21 },
		vis = { flags = 0, bans = 0 }, health = { hp = 1000 }, ranged = { attacks = { { max_range = 180 } } } }
	Work.begin(M, store)
	Rest.check(M, hero, state)
	assert(not state.recovering and not state.rest_job, "new threat did not invalidate a completed healing search")
	store.entities[703] = nil
	local saved_gui, saved_mode = package.loaded.game_gui, GUI_MODE_CINEMATIC_LOCK
	GUI_MODE_CINEMATIC_LOCK = 777
	package.loaded.game_gui = { mode = 777 }
	Rest.request(M, hero, state, second, Defense.at(M, store, second), old)
	for _ = 1, 120 do
		Rest.update(M, hero, state)
		if not state.rest_pending then break end
		package.loaded.game_gui.mode = 0
		tick(1)
	end
	package.loaded.game_gui.mode = 777
	tick(1)
	assert(state.cinematic_rest and not state.recovering and not state.reservations)
	hero.health.hp = hero.health.hp_max
	package.loaded.game_gui.mode = 0
	for _ = 1, 240 do tick(1); if state.route and not state.request_job then break end end
	assert(state.route and state.anchor.x == old.x and state.anchor.y == old.y,
		"cinematic healing lost the combat return point")
	package.loaded.game_gui, GUI_MODE_CINEMATIC_LOCK = saved_gui, saved_mode
	print("PASS: healing plan rechecks new threats and cinematic full healing preserves the combat return point")
end
dofile("modding/tests/original_scripts.lua")
