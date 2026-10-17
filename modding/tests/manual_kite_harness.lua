return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move)
	local U, S = package.loaded.utils, package.loaded.sound_db
	local voices = 0
	hero.sound_events = { change_rally_point = "illiana_move" }
	function S:queue(event) if event == "illiana_move" then voices = voices + 1 end end
	function U.unblock_target(s, entity)
		entity.soldier.target_id = nil
		for _, enemy in ipairs(enemies) do enemy.enemy.blockers = {} end
	end
	U._illiana_kite_hook = nil
	require("mods.illiana_patrol.kite").install(M)
	step(3)
	local state = M.states[hero]
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	dragon.ranged.attacks[2].ts = -100
	move("ground", 320)
	step(5)
	local before = voices
	assert(before > 0 and state.manual_ground, "manual rally lost its voice")
	local anchor = state.anchor.x
	enemies[1].pos = { x = hero.pos.x - 5, y = hero.pos.y }
	hero.soldier.target_id, enemies[1].enemy.blockers = enemies[1].id, { hero.id }
	local start = { x = hero.pos.x, y = hero.pos.y }
	tick(1)
	assert(state.mark_kite and not hero.soldier.target_id, "manual ground melee did not release on next tick")
	step(1)
	assert((hero.pos.x - start.x)^2 + (hero.pos.y - start.y)^2 > 16, "melee withdrawal did not move")
	assert(voices == before, "automatic melee movement played a rally voice")
	assert(state.anchor.x == anchor and M.mode == "patrol", "dodge changed manual anchor or F7")
	for _, enemy in ipairs(enemies) do enemy.health.dead = true end
	step(4)
	assert(not state.mark_kite, "safe manual ground never stopped dodging")
	-- Actual damage without any nearby melee simulates a ranged hit. Further
	-- hits renew continuous movement; a quiet interval allows native resting.
	local before_shots = #events
	hero.health.hp = hero.health.hp - 10
	tick(1)
	assert(state.mark_kite and state.kite_hit_until > store.tick_ts, "ranged hit did not start continuous walking")
	for i = 1, 8 do
		if i == 4 then hero.health.hp = hero.health.hp - 10 end
		local walked = 0
		for _ = 1, math.ceil(0.5 / store.tick_length) do
			local x, y = hero.pos.x, hero.pos.y
			tick(1)
			walked = walked + math.sqrt((hero.pos.x - x)^2 + (hero.pos.y - y)^2)
		end
		assert(walked > 1, string.format("continuous dodge stalled: interval=%d pos=%.2f,%.2f target=%.2f,%.2f anim=%s",
			i, hero.pos.x, hero.pos.y, state.target.x, state.target.y, hero.render.sprites[1].name))
		assert(state.mark_kite, "ranged dodge stopped before the renewed quiet interval")
	end
	assert(voices == before and #events == before_shots, "dodge spoke or synthesized a mark without targets")
	step(3)
	assert(not state.mark_kite and state.manual_ground and hero.pos ~= dragon.pos,
		"quiet interval did not return to manual ground")
	hero.health.hp = hero.health.hp - 10
	tick(1)
	assert(state.mark_kite)
	move("flight", 440)
	step(6)
	assert(hero.pos == dragon.pos and not state.mark_kite and state.anchor.x == 440,
		"ranged dodge overrode manual flight")
	assert(voices > before, "manual flight voice was muted")
	assert(hero.transfer.min_distance == 0 and dragon.follow_distance == 25)
	print(string.format("PASS: %d Hz V melee immediate withdrawal, renewed ranged-hit walking, owned-movement silence, manual flight and cleanup",
		1 / store.tick_length))
end
