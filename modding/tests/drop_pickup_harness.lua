return function(M, hero, dragon, store, tick, enemies, events, step, move)
	local U, SU = package.loaded.utils, package.loaded.script_utils
	local Cycle = require("mods.illiana_patrol.cycle")
	local mark, stun = dragon.ranged.attacks[2], hero.timed_attacks.list[2]
	step(3)
	M.mode = "mark"
	local state = M.states[hero]
	hero.timed_attacks.list[3].ts = 10000
	local function until_true(condition, seconds, message)
		for _ = 1, math.ceil(seconds / store.tick_length) do
			tick(1)
			if condition() then return end
		end
		error(message .. ": " .. tostring(state.phase) .. " / " .. tostring(M.status))
	end
	local function targets(count)
		for i, enemy in ipairs(enemies) do enemy.health.dead = i > count end
	end
	local function hover()
		targets(0)
		move("flight", 320)
		until_true(function() return hero.pos == dragon.pos and not state.auto_mark and math.abs(hero.pos.x - 320) < 0.001 end,
			8, "setup did not reach hover")
		step(0.2)
		mark.ts, stun.ts = -100, 10000
		targets(3)
	end
	local function requested_within(frames, label)
		for _ = 1, frames do
			tick(1)
			if not state.auto_mark and (hero.nav_rally.new or dragon.chase or dragon.ride_to or hero.mount_ts or hero.pos == dragon.pos) then return end
		end
		error(label .. " delayed pickup: " .. tostring(hero.render.sprites[1].name) .. " / " .. tostring(dragon.render.sprites[1].name))
	end
	local function airborne(label)
		local started = store.tick_ts
		until_true(function() return hero.pos == dragon.pos and not state.auto_mark end, 3, label .. " did not remount")
		assert(not state.mark_kite and hero.transfer.min_distance == 0 and dragon.follow_distance == 25)
		assert(hero.unit.damage_factor == 2 and not state.manual_ground)
		print(string.format("PASS: %d Hz %s, native remount %.3fs", 1 / store.tick_length, label, store.tick_ts - started))
	end

	hover()
	until_true(function() return state.auto_mark and state.auto_mark.placed and hero.render.sprites[1].name == "walk_2_out" end,
		5, "missing landing window")
	local count = #events
	targets(0)
	requested_within(1, "targets lost during landing")
	airborne("targets lost during landing")
	assert(#events == count, "landing with no targets produced a mark")

	-- A stun windup must not keep an automatic mark window on the ground.
	hover()
	stun.ts = -100
	until_true(function() return state.phase == "mark_ground" and hero.render.sprites[1].name == stun.animation end,
		5, "missing native stun windup")
	local stun_count = state.completed and state.completed.skill_b or 0
	targets(0)
	until_true(function() return not require("mods.illiana_patrol.mark_repeat").busy(hero) end, 1, "last mark did not cancel")
	requested_within(1, "targets lost during stun windup")
	airborne("targets lost during stun windup")
	assert((state.completed.skill_b or 0) == stun_count, "pickup waited for another stun projectile")

	-- Use the native interruptible stun tail rather than the older fixture's
	-- unconditional animation wait, and retain native cooldown settlement.
	package.loaded.constants = true
	local native_su = assert(loadfile("modding/originals/all/script_utils.lua"))()
	SU.y_hero_animation_wait = native_su.y_hero_animation_wait
	hover()
	stun.ts = -100
	until_true(function() return hero.render.sprites[1].name == stun.animation and
		(state.completed.skill_b or 0) > stun_count end, 6, "missing native stun tail")
	targets(0)
	until_true(function() return not require("mods.illiana_patrol.mark_repeat").busy(hero) end, 1, "mark tail did not finish")
	requested_within(1, "targets lost during stun recovery")
	airborne("targets lost during stun recovery")
	assert(stun.ts > 0, "stun recovery cancellation lost its native cooldown")

	-- A started mark keeps its full windup and cancellation before pickup.
	hover()
	until_true(function() return state.phase == "mark_ground" and dragon.render.sprites[1].name == mark.animation and
		store.tick_ts - dragon.render.sprites[1].ts < mark.shoot_time / 2 end, 6, "missing mark windup")
	count = #events
	local cast_ts = dragon.render.sprites[1].ts
	targets(2)
	airborne("target count lost during mark windup")
	assert(#events == count + 1 and events[#events].time - cast_ts >= mark.shoot_time,
		"pickup cancelled the last valid mark before its projectile")
	assert(mark.ts == -100, "pickup settled the final mark cooldown")

	-- An actual cooldown, rather than count loss, also ends the drop immediately.
	hover()
	until_true(function() return state.phase == "mark_ground" and not Cycle.busy(hero) end, 6, "no idle ground slot")
	mark.ts = store.tick_ts
	requested_within(1, "mark entered cooldown")
	airborne("mark entered cooldown")
	local cooldown_ts = mark.ts
	step(1)
	assert(mark.ts == cooldown_ts and not state.auto_mark, "pickup rewound cooldown or dropped again")

	hover()
	until_true(function() return state.phase == "mark_ground" end, 6, "no ground dodge window")
	hero.health.hp = hero.health.hp - 5
	tick(1)
	assert(state.mark_kite and state.auto_mark.moving, "ranged hit did not start native-window dodge")
	targets(0)
	airborne("targets lost while dodging")
	assert(not state.mark_kite, "pickup retained a ground dodge override")

	-- Simulate a pending native ground coroutine consuming the first rally.
	-- The automatic return must retain its destination and reissue pickup.
	hover()
	until_true(function() return state.phase == "mark_ground" and not Cycle.busy(hero) end, 6, "no idle retry slot")
	local begin, consumed = M.begin, false
	function M:begin(entity, active, ...)
		local result = begin(self, entity, active, ...)
		if entity == hero and not consumed then
			consumed = true
			entity.nav_rally.new = false
		end
		return result
	end
	targets(0)
	tick(1)
	assert(consumed and state.relocation_target and hero.pos ~= dragon.pos,
		"lost-rally fixture did not leave a pending pickup")
	airborne("consumed first pickup command")
	M.begin = begin

	-- V ground mode remains intentional even when there are no mark targets.
	move("ground", 320)
	targets(0)
	step(3)
	assert(state.manual_ground and hero.pos ~= dragon.pos and not state.auto_mark,
		"automatic pickup overrode V ground mode")
	print("PASS: V ground intent and real cooldown remain native")
end
