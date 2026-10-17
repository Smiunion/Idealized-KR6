TEST_SIMULATION_FPS = 60
function TEST_SKILL_SCENARIO(M, hero, dragon, store, tick, enemies)
	M.mode = "patrol"
	tick(180)
	local state = M.states[hero]
	assert(hero.pos == dragon.pos)
	local p = { x = 300, y = 30 }
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = p, { x = 300, y = 30 }, true
	state.input_command = { target = p, mode = "ground" }
	local requested = false
	function TEST_AFTER_SKILL_TICK()
		if not state.pending_ground then
			assert(not state.route and not hero.dragon_skill_c_in_progress, "manual landing retained a flight route or allowed bite")
		end
		if not requested and dragon.ult_path then
			requested = true
			local next_point = { x = 308, y = 30 }
			hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = next_point, { x = 308, y = 30 }, true
			state.input_command = { target = next_point, mode = "ground" }
		end
	end
	tick(60 * 100)
	assert(requested and state.manual_ground and not state.pending_ground and state.anchor.x == 308)
	assert(hero.pos ~= dragon.pos and hero.transfer.min_distance == 160)
	assert(state.completed and (state.completed.ultimate or 0) >= 2 and (state.completed.skill_b or 0) >= 2,
		"native ground skills did not repeat with automatic skills OFF")
	local reservations = state.reservations or {}
	assert((reservations[hero.timed_attacks.list[3]] or hero.timed_attacks.list[3].cooldown) == 35 and
		(reservations[hero.timed_attacks.list[2]] or hero.timed_attacks.list[2].cooldown) == 15)
	print(string.format("PASS: native manual-ground combat with F7 OFF: breath=%d stun=%d; manual escape during breath, cooldowns intact, no forced takeoff",
		state.completed.ultimate, state.completed.skill_b))
	TEST_AFTER_SKILL_TICK = nil
	for _ = 1, 2400 do
		if dragon.ult_path then break end
		tick(1)
	end
	assert(dragon.ult_path, "fixture missed the next native breath")
	local casts = state.completed.ultimate
	local next_point = { x = 340, y = 30 }
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = next_point, { x = 340, y = 30 }, true
	state.input_command = { target = next_point, mode = "flight" }
	tick(1)
	assert(not state.manual_ground and state.escape and dragon.ult_path,
		"flight command failed to start human escape while preserving native breath")
	tick(1800)
	assert(hero.pos == dragon.pos and state.route and state.anchor.x == 340 and not state.pending_anchor)
	assert(state.completed.ultimate >= casts and not state.reservations and hero.unit.damage_factor == 2)
	print("PASS: ordinary flight ordered during native breath moves the human first, then returns to mounted attacks at the new point")
end
dofile("modding/tests/skill_cycle.lua")
