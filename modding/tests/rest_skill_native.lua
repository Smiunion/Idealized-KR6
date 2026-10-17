TEST_SIMULATION_FPS = 60
local requested, landed, resumed, heals, before = false, false, false, 0, nil
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	local trigger = TEST_INJURED_LANDING and state and state.phase == "landing" or not TEST_INJURED_LANDING and dragon.ult_path
	if not requested and trigger then
		requested = true
		before = state.completed and state.completed.ultimate or 0
		local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
		package.loaded.script_utils.soldier_regen = native.soldier_regen
		package.loaded["hump.signal"].emit = function(name)
			if name == "health-regen" then heals = heals + 1 end
		end
		hero.regen = { last_hit_ts = store.tick_ts, last_hit_standoff_time = 2,
			ts_counter = 0, cooldown = 0.5, health = 10 }
		hero.health.hp = 50

	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if not requested then return end
	local state = M.states[hero]
	if TEST_INJURED_LANDING and (state.completed and state.completed.ultimate or 0) <= before then
		assert(not state.recovering and state.phase ~= "patrol", "automatic healing cancelled the committed breath")
	end
	if state.rest_pending then
		assert(not hero.nav_rally.new and not dragon.chase, "healing drag interrupted spraying")
	elseif state.recovering then
		landed = true
		assert(not state.route and hero.timed_attacks.list[3].cooldown == math.huge,
			"recovery allowed another automatic breath")
	elseif landed and hero.pos == dragon.pos then
		resumed = true
		assert(hero.health.hp == hero.health.hp_max and state.anchor.x == 300)
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(requested and landed and resumed and heals == 5, "native breath/recovery/patrol loop incomplete")
print("PASS: automatic injured return waits for native breath, reserves ground skills, heals fully and resumes at the defense point")
