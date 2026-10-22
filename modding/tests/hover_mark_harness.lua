return function(M, hero, dragon, store, tick, enemies, events, step, move)
	local U, SU, E = package.loaded.utils, package.loaded.script_utils, package.loaded.entity_db
	local Rider = require("mods.illiana_patrol.rider")
	step(3)
	package.loaded.constants = true
	local native_su = assert(loadfile("modding/originals/all/script_utils.lua"))()
	SU.y_soldier_do_ranged_attack = native_su.y_soldier_do_ranged_attack
	SU.soldier_pick_ranged_target_and_attack = native_su.soldier_pick_ranged_target_and_attack
	SU._illiana_rider_hook = nil
	Rider.install(M)
	local attack, mark = hero.ranged.attacks[1], dragon.ranged.attacks[2]
	attack.shoot_time, attack.ts, attack.chance = 11 / 30, -100, 1
	attack.bullet_start_offset, hero.ranged.order = { { x = 5, y = 20 } }, { 1 }
	mark.ts = 10000
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	local create = E.create_entity
	function E:create_entity(name)
		local entity = create(self, name)
		if name == attack.bullet then entity.bullet.use_unit_damage_factor = true end
		return entity
	end
	local shots, queue = {}, simulation.queue_insert_entity
	function simulation:queue_insert_entity(entity)
		if entity.template_name == attack.bullet and hero.pos == dragon.pos then
			shots[#shots + 1] = store.tick_ts
			assert(entity.bullet.damage_factor == 2)
		end
		return queue(self, entity)
	end
	local function until_true(condition, seconds, message)
		for _ = 1, math.ceil(seconds / store.tick_length) do
			tick(1)
			if condition() then return end
		end
		error(message .. ": " .. tostring(M.status))
	end
	M.mode = "mark"
	move("flight", 300)
	until_true(function() return hero.pos == dragon.pos and #shots >= 5 end, 10, "no accelerated hover shots")
	local state = M.states[hero]
	assert(shots[#shots] - shots[#shots - 1] < 0.5 and state.rider_cancelled_ts, "hover tail was not cancelled")
	mark.ts = -100
	until_true(function() return #events >= 5 end, 10, "hover cancellation blocked automatic mark drop")
	assert(state.auto_mark and hero.pos ~= dragon.pos and mark.ts == -100 and not state.rider_pulse)
	move("flight", 420)
	move("flight", 375)
	until_true(function() return hero.pos == dragon.pos and state.anchor.x == 375 and math.abs(hero.pos.x - 375) < 0.001 end,
		8, "mark cancellation lost manual relocation")
	local count = #shots
	until_true(function() return #shots >= count + 4 end, 6, "hover cancellation did not resume after marks")
	assert(mark.ts == -100 and shots[#shots] - shots[#shots - 1] < 0.5)
	move("ground", 300)
	count = #events
	until_true(function() return state.manual_ground and hero.pos ~= dragon.pos and #events >= count + 4 end,
		10, "V ground command blocked mark repeat")
	assert(mark.ts == -100 and not state.rider_pulse and not state.rider_shot)
	print(string.format("PASS: %d Hz accelerated hover -> automatic mark repeats -> last manual flight -> accelerated hover -> V ground repeats",
		1 / store.tick_length))
end
