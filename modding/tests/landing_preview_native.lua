TEST_SIMULATION_FPS = 60
local introduced, escaped, threat = false, false, nil
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if not introduced and state and state.phase == "approach" then
		introduced = true
		for _, entity in pairs(store.entities) do if entity.enemy then threat = entity; break end end
		threat.health.dead = true
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if introduced and not escaped then
		local state = M.states[hero]
		assert(hero.pos == dragon.pos and not hero.nav_rally.new and not hero.cast_ult,
			"invalid target count landed or interrupted flight before confirmation")
		if state.phase == "patrol" then
			assert(state.rejected_landing and state.next_cycle_check - store.tick_ts >=
				require("mods.illiana_patrol.config").skill_failed_retry_delay - store.tick_length)
			escaped, threat.health.dead = true, false
		end
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(introduced and escaped)
print("PASS: insufficient native targets cancel preview without landing or a new rally; retry backs off")
