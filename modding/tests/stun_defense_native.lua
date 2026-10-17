TEST_SIMULATION_FPS = 60
TEST_EXPECT_STUN = true
local windows, previous = 0, nil
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	-- Keep marking on cooldown so this scenario measures defensive grenades.
	dragon.ranged.attacks[2].ts = store.tick_ts
	local state = M.states[hero]
	if state then state.defense_anchor = { x = 160, y = 30 } end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if state.cast_kind == "stun" and state.goals ~= previous and not state.followup then
		windows, previous = windows + 1, state.goals
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(windows >= 2, "approaching defense group did not trigger independent stun windows")
print("PASS: native three-target defense stun works between breaths and restores flight")
