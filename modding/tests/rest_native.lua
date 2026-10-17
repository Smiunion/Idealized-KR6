TEST_SIMULATION_FPS = 60
function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	-- Recovery remains covered as a helper; default mark mode never calls it.
	M.mode = "patrol"
	local state = M.states[hero]
	local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
	package.loaded.script_utils.soldier_regen = native.soldier_regen
	local heals = 0
	package.loaded["hump.signal"].emit = function(name)
		if name == "health-regen" then heals = heals + 1 end
	end
	hero.regen = { last_hit_ts = store.tick_ts, last_hit_standoff_time = 2,
		ts_counter = 0, cooldown = 0.5, health = 10 }
	hero.health.hp = 50
	local function move(x, rest)
		local pos = { x = x, y = 30 }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = pos, { x = x, y = 30 }, true
		state.input_command = { target = pos, rest = rest }
	end
	local defense_x = state.defense_anchor.x
	tick(1)
	for _ = 1, 120 do
		if not state.rest_pending then break end
		assert(not hero.nav_rally.new, "automatic recovery interrupted a native attack")
		tick(1)
	end
	assert(state.recovering and not state.route and not dragon._illiana_patrol)
	assert(hero.transfer.min_distance == 160, "recovery retained forced flight")
	local arrived, full_at, checked_retired_key
	for _ = 1, 1200 do
		tick(1)
		if hero.pos ~= dragon.pos and not hero.nav_rally.new and hero.health.hp < 100 then
			arrived = true
			assert(state.recovering and not state.route, "resumed before native regeneration reached full HP")
		end
		if arrived and not checked_retired_key then
			checked_retired_key = true
			M:keypressed("f7", false)
			assert(state.recovering and M.mode == "patrol", "retired F7 changed recovery fixture mode")
		end
		if hero.health.hp == 100 then full_at = full_at or store.tick_ts end
		if full_at and hero.pos == dragon.pos and not state.recovering then break end
	end
	assert(arrived and full_at and heals == 5, "original idle regeneration did not restore HP")
	assert(hero.pos == dragon.pos and state.route and state.anchor.x == defense_x)
	assert(hero.unit.damage_factor == 2 and hero.transfer.min_distance == 0)
	tick(1)
	assert(not state.reservations, "pickup leaked healing reservations")
	print("PASS: native landing, five original regen events, no early takeoff, F7 while resting, automatic full-health patrol")

	hero.health.hp, hero.regen.last_hit_ts = 60, store.tick_ts
	tick(1)
	assert(state.recovering and state.rest_anchor.x == defense_x, "damage did not automatically return to defense")
	store.paused = true
	local target = hero.nav_rally.pos
	M:before_tick(store)
	assert(state.recovering and hero.nav_rally.pos == target)
	store.paused = false
	move(340, false)
	tick(240)
	assert(not state.recovering and state.rest_suppressed and state.anchor.x == 340 and hero.pos == dragon.pos,
		"manual order failed to cancel recovery persistently")
	assert(hero.health.hp < 100 and state.defense_anchor.x == defense_x,
		"cancel changed defense point or waited for full health")
	M:keypressed("f7", false)
	tick(120)
	assert(state.rest_suppressed and not state.recovering, "skill toggle rearmed cancelled recovery")
	move(defense_x + 80, false)
	tick(240)
	assert(state.rest_suppressed and not state.recovering, "far manual order rearmed recovery")

	local Cycle = require("mods.illiana_patrol.cycle")
	local original = dragon.ranged.attacks[2]
	dragon.ranged.attacks[2] = { animation = "skill_a", cooldown = 12, ts = store.tick_ts }
	dragon.render.sprites[1].name, dragon.render.sprites[1].ts = "skill_a", store.tick_ts - 10
	move(defense_x + 20, false)
	M:before_tick(store)
	assert(Cycle.busy(hero) and state.rest_pending and not state.rest_suppressed and not hero.nav_rally.new,
		"near-defense order did not rearm recovery safely during native cleanup")
	move(320, false)
	M:before_tick(store)
	assert(state.rest_suppressed and not state.recovering, "queued recovery ignored manual cancellation")
	move(defense_x, false)
	M:before_tick(store)
	assert(state.rest_pending and state.rest_anchor.x == defense_x)
	dragon.render.sprites[1].name = "idle"
	dragon.ranged.attacks[2] = original
	tick(120)
	assert(state.recovering and not state.rest_pending and not state.route and state.target.x == defense_x)
	M:stop(hero, state)
	assert(not state.recovering and not state.reservations and not state.rest_pending)
	print("PASS: automatic injured return, pause, persistent manual cancellation, same defense point, near-point rearm, cast tail and cleanup")
end
dofile("modding/tests/original_scripts.lua")
