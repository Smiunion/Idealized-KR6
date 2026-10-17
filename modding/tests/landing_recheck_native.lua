TEST_SIMULATION_FPS = 60
local introduced, released, resumed, threat, before = false, false, false, nil, nil
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if not introduced and state and state.phase == "landing" and hero.pos ~= dragon.pos and not state.breath_open then
		introduced = true
		before = state.completed and state.completed.ultimate or 0
		for _, entity in pairs(store.entities) do if entity.enemy then threat = entity; break end end
		assert(threat and not hero.cast_ult and not dragon.ult_path)
		threat.ranged = { attacks = { { max_range = 1000 } } }
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if introduced and not resumed then
		local state = M.states[hero]
		released = (state.completed and state.completed.ultimate or 0) > before
		if not released then
			assert(state.phase ~= "patrol" and not hero.nav_rally.new,
				"new ground threat cancelled a committed cast")
		elseif state.phase == "patrol" then
			resumed, threat.ranged = true, nil
		end
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(introduced and released and resumed)
print("PASS: a new post-landing threat cannot revoke the airborne decision; native breath finishes before takeoff")
