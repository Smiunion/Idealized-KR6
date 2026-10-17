TEST_SIMULATION_FPS = 60
TEST_ENEMY_COUNT = 4
TEST_EXPECT_STUN = true
local windows, last = 0, false
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if state.stun_open and state.rotation and state.rotation.kind == "breath" then
		if not last then windows = windows + 1 end
		assert(dragon.ult_path, "concurrent stun opened without an active breath")
	end
	last = state.stun_open and state.rotation and state.rotation.kind == "breath"
end
dofile("modding/tests/skill_cycle.lua")
assert(windows >= 2, "four-target native breath did not overlap an approved stun")
print("PASS: native breath overlaps one four-target grenade then takes off without bite")
