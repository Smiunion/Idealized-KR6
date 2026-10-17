TEST_SIMULATION_FPS = 60
TEST_CONTINUOUS_STUN = true
local switched, picked_up = false, false
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	if not switched and dragon.ult_path then
		switched = true
		M:keypressed("f7", false)
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if not switched or picked_up then return end
	local state = M.states[hero]
	if state.breath_window then
		assert(hero.timed_attacks.list[2].cooldown == math.huge and
			dragon.ranged.attacks[2].cooldown == math.huge and dragon.timed_attacks.list[1].cooldown == math.huge,
			"F7 released another skill during breath or its pickup tail")
	elseif hero.pos == dragon.pos then
		picked_up = true
		assert(hero.timed_attacks.list[2].cooldown == 15 and dragon.ranged.attacks[2].cooldown == 12 and
			dragon.timed_attacks.list[1].cooldown == 1, "pickup failed to restore reserved skills")
		M:keypressed("f7", false)
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(switched and picked_up, "native breath tail and pickup not exercised")
print("PASS: F7 off during native spraying keeps mark/stun/bite reserved through pickup, even with stunned enemies")
