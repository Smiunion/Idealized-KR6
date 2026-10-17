return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move, templates)
	local SU = package.loaded.script_utils
	function package.loaded.utils.unblock_target(s, entity)
		entity.soldier = entity.soldier or {}
		entity.soldier.target_id = nil
		for _, enemy in ipairs(enemies) do enemy.enemy.blockers = {} end
	end
	step(3)
	templates.bullet_illiana_skill_b = { bullet = { flight_time = 20 / 30 } }
	local state = M.states[hero]
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	-- Native legal casts must not be vetoed by low damage or stronger flight.
	templates.bullet_illiana_skill_a.bullet.damage_min, templates.bullet_illiana_skill_a.bullet.damage_max = 1, 1
	templates.bullet_illiana_basic.bullet.damage_min, templates.bullet_illiana_basic.bullet.damage_max = 1000, 1000
	dragon.ranged.attacks[2].ts, M.mode = -100, "skills"
	local function until_true(condition, seconds, message)
		for _ = 1, math.ceil(seconds / store.tick_length) do
			tick(1)
			if condition() then return end
		end
		error(message .. ": " .. tostring(M.status) .. " / " .. tostring(state.phase))
	end
	until_true(function() return state.phase == "ground" and #events >= 2 end, 20, "low-damage native marks were blocked")
	local function approach()
		enemies[1].pos = { x = hero.pos.x - 10, y = hero.pos.y }
		enemies[2].pos = { x = dragon.pos.x - 90, y = dragon.pos.y }
		enemies[3].pos = { x = dragon.pos.x - 100, y = dragon.pos.y }
		hero.soldier.target_id, enemies[1].enemy.blockers = enemies[1].id, { hero.id }
		if TEST_KITE_STUN then hero.timed_attacks.list[2].ts = -100 end
	end
	approach()
	local start, before = { x = hero.pos.x, y = hero.pos.y }, #events
	local stuns = state.completed and state.completed.skill_b or 0
	until_true(function() return state.mark_kite ~= nil end, 2, "melee lock did not trigger kiting")
	local anchor = { x = dragon.pos.x, y = dragon.pos.y }
	step(6)
	assert(state.mark_kite and hero.pos ~= dragon.pos and not dragon.ride_to, "walking requested early pickup")
	assert(#events >= before + 6 and #feeds == 0, "dodge stopped native ball generation or allowed breath to steal it")
	assert((hero.pos.x - start.x)^2 + (hero.pos.y - start.y)^2 > 64, "human stayed in melee")
	assert(math.abs(dragon.pos.x - anchor.x) < 0.001 and math.abs(dragon.pos.y - anchor.y) < 0.001,
		"human walk dragged the dragon away from its firing position")
	if TEST_KITE_STUN then assert((state.completed.skill_b or 0) == stuns, "grenade delayed immediate melee withdrawal") end
	assert(not hero.soldier.target_id and hero.health.hp == hero.health.hp_max)
	assert(hero.transfer.min_distance == math.huge and dragon.follow_distance == math.huge)
	print(string.format("PASS: %d Hz native marks ignore DPS gate; melee releases, %d balls while human walks, stun=%s",
		1 / store.tick_length, #events - before, tostring(TEST_KITE_STUN or false)))
	enemies[3].health.dead = true
	before = #events
	until_true(function() return hero.pos == dragon.pos and state.phase == "patrol" end, 8, "lost native target count did not pick up")
	assert(not state.mark_kite and hero.transfer.min_distance == 0 and dragon.follow_distance == 25)
	assert(#events <= before + 1, "kept casting without native target minimum")
	print("PASS: loss of native eligibility ends burst, restores follow and transfer, and picks up before new planning")

	-- fixture mode alone must end a dodge, without relying on a manual rally to clean up.
	enemies[3].health.dead = false
	for i, enemy in ipairs(enemies) do enemy.pos = { x = 190 + i * 10, y = 30 } end
	before = #events
	until_true(function() return state.phase == "ground" and #events > before + 1 end, 20, "second mark window did not start")
	approach()
	until_true(function() return state.mark_kite ~= nil end, 3, "second dodge did not start")
	M.mode = M.mode == "skills" and "patrol" or "skills"
	until_true(function() return hero.pos == dragon.pos and not state.mark_kite end, 8, "fixture mode OFF did not end kiting")
	assert(hero.transfer.min_distance == 0 and dragon.follow_distance == 25)
	print("PASS: fixture mode OFF alone closes a kiting window and restores native pickup")

	-- A real flight destination also owns the handoff while fixture mode remains on.
	for i, enemy in ipairs(enemies) do enemy.pos = { x = 190 + i * 10, y = 30 } end
	before = #events
	M.mode = M.mode == "skills" and "patrol" or "skills"
	until_true(function() return state.phase == "ground" and #events > before + 1 end, 20, "third mark window did not start")
	approach()
	until_true(function() return state.mark_kite ~= nil end, 3, "third dodge did not start")
	move("flight", 440)
	until_true(function() return hero.pos == dragon.pos and not state.mark_kite end, 8, "manual flight lost ownership to kiting")
	assert(hero.transfer.min_distance == 0 and dragon.follow_distance == 25 and not state.pending_anchor)
	assert(state.anchor.x == 440 and M.mode == "skills", "manual destination or fixture mode state was overwritten")
	print("PASS: manual flight owns its new anchor while fixture mode remains on; no kiting parameters leak")
	for i, enemy in ipairs(enemies) do enemy.pos = { x = 190 + i * 10, y = 30 } end
	move("flight", 320)
	before = #events
	until_true(function() return state.phase == "landing" and state.cast_kind == "mark" end, 20, "landing preview did not commit")
	enemies[3].health.dead = true
	until_true(function() return hero.pos == dragon.pos and state.phase == "patrol" end, 8, "empty first cast waited on the ground forever")
	assert(#events == before, "target loss during landing generated an illegal mark")
	print("PASS: losing targets during descent picks up without waiting for an impossible first mark")
end
