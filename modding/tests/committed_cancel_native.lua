TEST_SIMULATION_FPS = 60
local started, cancelled, resumed, before = nil, false, false, nil
local enemies = {}
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if not started and state and state.phase == "landing" and state.cast_kind == "breath" then
		started, before = store.tick_ts, state.completed and state.completed.ultimate or 0
		for _, enemy in pairs(store.entities) do
			if enemy.enemy then enemies[#enemies + 1] = enemy; enemy.health.dead = true end
		end
	end
	if started and not cancelled and store.tick_ts - started >= 4 and state.phase == "ground" then
		cancelled = true
		if TEST_CANCEL_MODE then M.mode = M.mode == "skills" and "patrol" or "skills"
		else
			local pos = { x = 300, y = 30 }
			hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = pos, pos, true
		end
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if started and not resumed then
		local state = M.states[hero]
		assert((state.completed and state.completed.ultimate or 0) == before and not hero.cast_ult and not dragon.ult_path,
			"cancelled pending breath started during relocation")
		if cancelled and hero.pos == dragon.pos and state.phase == "patrol" then
			assert(not state.cast_committed)
			resumed = true
			for _, enemy in ipairs(enemies) do enemy.health.dead = false end
			if TEST_CANCEL_MODE then M.mode = M.mode == "skills" and "patrol" or "skills" end
		end
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(started and cancelled and resumed)
print("PASS: explicit " .. (TEST_CANCEL_MODE and "fixture mode" or "relocation") .. " cancels a pending native cast and restores flight")
