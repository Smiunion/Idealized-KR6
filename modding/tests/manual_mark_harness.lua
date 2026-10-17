return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move)
	step(3)
	local state = M.states[hero]
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	for _, mode in ipairs({ "ground", "flight" }) do
		for _, offset in ipairs({ 0, 0.15, 0.5, 17 / 30, 0.6, 0.7 }) do
			move("ground", 320)
			dragon.ranged.attacks[2].ts = -100
			step(4)
			assert(state.manual_ground and hero.pos ~= dragon.pos)
			local previous = dragon.render.sprites[1].ts
			for _ = 1, math.ceil(2 / store.tick_length) do
				tick(1)
				local sprite = dragon.render.sprites[1]
				if sprite.name == "skill_a" and sprite.ts ~= previous then break end
			end
			assert(dragon.render.sprites[1].name == "skill_a", "no native mark windup")
			step(offset)
			local before = #events
			move(mode, mode == "flight" and 440 or 330)
			step(6)
			assert(dragon.ranged.attacks[2].ts == -100,
				mode .. " command at " .. offset .. " settled native mark cooldown")
			assert(not state.pending_ground and not state.pending_anchor and not state.request_job)
			assert(state.anchor.x == (mode == "flight" and 440 or 330), "manual destination changed")
			if mode == "flight" then
				assert(hero.pos == dragon.pos and #events <= before + 1, "tail cancellation delayed manual pickup")
			else assert(state.manual_ground and hero.pos ~= dragon.pos) end
		end
	end
	print(string.format("PASS: %d Hz manual ground/flight at six cast offsets preserves CD and latest destination; delayed queue=%s",
		1 / store.tick_length, tostring(TEST_DELAY_MARK_QUEUE or false)))
end
