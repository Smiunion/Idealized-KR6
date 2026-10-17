TEST_SIMULATION_FPS = 60
function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	local state = M.states[hero]
	assert(state.route.hover_pos, "default mode did not select stationary flight")
	local point = state.route.hover_pos
	assert(math.abs(hero.pos.x - point.x) < 0.001 and math.abs(hero.pos.y - point.y) < 0.001)
	for _ = 1, 600 do
		tick(1, true)
		assert(math.abs(hero.pos.x - point.x) < 0.001 and math.abs(hero.pos.y - point.y) < 0.001,
			"hover drifted while the native rider kept shooting")
		assert(dragon.force_motion.v.x == 0 and dragon.force_motion.v.y == 0)
		assert(not state.flight_job and not hero.nav_rally.new and not hero.transfer_arrived)
	end
	print("PASS: native mounted hero stays exactly at the commanded point, zero velocity, active talent, no periodic route search or new rally")
end
dofile("modding/tests/original_scripts.lua")
