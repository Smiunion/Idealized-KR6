function TEST_SKILL_SCENARIO(M, hero, dragon, store, tick, enemies)
	local U, E = package.loaded.utils, package.loaded.entity_db
	local config = require("mods.illiana_patrol.config")
	local Repeat = require("mods.illiana_patrol.mark_repeat")
	local clips = {}
	for _, stem in ipairs({ "hero_illiana_dragonDef", "hero_illianaDef", "hero_illiana_walk2Def" }) do
		local exo = assert(loadfile("modding/scratch/runtime/illiana/" .. stem .. ".exo3"))()
		clips[stem] = {}
		for _, animation in ipairs(exo.animations) do clips[stem][animation.name] = #animation.frames / exo.fps end
	end
	function U.animation_finished(entity)
		local sprite = entity.render.sprites[1]
		local durations = clips[entity == dragon and "hero_illiana_dragonDef" or sprite.prefix or "hero_illianaDef"]
		return store.tick_ts - (sprite.ts or 0) >= (durations and durations[sprite.name] or 0.4)
	end
	U._illiana_repeat_hook = nil
	Repeat.install(M)
	local templates = {
		bullet_illiana_skill_b = { bullet = { flight_time = 20 / 30 } },
		bullet_illiana_skill_a = { bullet = { damage_min = 75, damage_max = 105, damage_type = DAMAGE_TRUE,
			fixed_speed = 360 }, max_bounces = 2, bounce_range = 75 },
		bullet_illiana_basic = { bullet = { damage_min = 16, damage_max = 31, damage_type = DAMAGE_PHYSICAL,
			use_unit_damage_factor = true } },
		stream = { aura = { damage_min = 55, damage_max = 85, damage_type = DAMAGE_TRUE, cycle_time = 0.25, radius = 60 } }
	}
	function E:get_template(name) return templates[name] or {} end
	hero.ranged.attacks[1].bullet, hero.ranged.attacks[1].max_range = "bullet_illiana_basic", 165
	hero.ranged.attacks[1].min_range = 70
	dragon.ranged.attacks[2].shoot_time = 17 / 30
	dragon.timed_attacks.list[2].stream_aura = "stream"
	for i, enemy in ipairs(enemies) do
		enemy.health.hp, enemy.health.hp_max = 10000, 10000
		enemy.pos.x = 190 + i * 10
	end
	local events, delivery, feeds = {}, {}, {}
	local queue = simulation.queue_insert_entity
	simulation.queue_insert_entity = function(self, entity)
		if entity.template_name == "bullet_illiana_ulti_treat" then feeds[#feeds + 1] = store.tick_ts end
		if entity.template_name == "bullet_illiana_skill_a" then
			events[#events + 1] = { time = store.tick_ts, ts = dragon.ranged.attacks[2].ts,
				x = hero.pos.x, y = hero.pos.y }
			if TEST_DELAY_MARK_QUEUE then delivery[#delivery + 1] = entity; return end
		end
		return queue(self, entity)
	end
	function TEST_BEFORE_SKILL_TICK()
		for _, entity in ipairs(delivery) do queue(simulation, entity) end
		delivery = {}
	end
	local function step(seconds) tick(math.ceil(seconds / store.tick_length)) end
	local function move(mode, x)
		local target = { x = x or 300, y = 30 }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = target, { x = target.x, y = target.y }, true
		M.states[hero].input_command = { mode = mode, target = target }
	end
	M.mode = "patrol"
	if TEST_DROP_PICKUP then
		return dofile("modding/tests/drop_pickup_harness.lua")(M, hero, dragon, store, tick, enemies, events, step, move)
	end
	if TEST_HOVER_MARK then
		return dofile("modding/tests/hover_mark_harness.lua")(M, hero, dragon, store, tick, enemies, events, step, move)
	end
	if TEST_V_ONLY then
		return dofile("modding/tests/v_only_harness.lua")(M, hero, dragon, store, tick, enemies,
			events, feeds, step, move, templates)
	end
	if TEST_MANUAL_MARK then
		return dofile("modding/tests/manual_mark_harness.lua")(M, hero, dragon, store, tick, enemies,
			events, feeds, step, move, templates)
	end
	if TEST_MANUAL_KITE then
		return dofile("modding/tests/manual_kite_harness.lua")(M, hero, dragon, store, tick, enemies,
			events, feeds, step, move, templates)
	end
	if TEST_MARK_KITE then
		return dofile("modding/tests/mark_kite_harness.lua")(M, hero, dragon, store, tick, enemies,
			events, feeds, step, move, templates)
	end
	if TEST_UNMANAGED_MARK then
		-- Let the original ground coroutines choose their own skills. No V
		-- command, landing plan, attack reservations or managed rotation exists.
		hero.nav_rally.new = false
		hero.timed_attacks.list[2].disabled, hero.timed_attacks.list[3].disabled = true, true
		dragon.timed_attacks.list[1].disabled = true
		step(8)
		local state = M.states[hero]
		assert(#events >= 8 and (state.completed.skill_a or 0) >= 8, "unmanaged ground casts did not repeat")
		assert(not state.route and not state.rotation and not state.manual_ground and not state.reservations,
			"native ground repeat created a managed rotation")
		assert(M.mode == "patrol" and not dragon.chase and hero.pos ~= dragon.pos)
		for _, event in ipairs(events) do
			assert(event.ts == events[1].ts and event.ts < 0, "fixture mode OFF cast settled its cooldown")
			assert(event.x == events[1].x and event.y == events[1].y, "unmanaged repeat moved the hero")
		end
		local before = #events
		move("flight", 420)
		step(6)
		assert(hero.pos == dragon.pos and #events <= before + 1, "native repeat blocked manual flight")
		print(string.format("PASS: %d Hz fixture mode OFF, native ground mark repeats without V or managed rotation; manual flight preserved",
			1 / store.tick_length))
		return
	end
	step(3)
	-- Hold other skills ready states back while measuring marking cadence.
	hero.timed_attacks.list[2].ts, hero.timed_attacks.list[3].ts = 10000, 10000
	dragon.ranged.attacks[2].ts = -100
	move("ground")
	step(8)
	local state = M.states[hero]
	assert(#events >= 8, "mark did not repeat: " .. #events)
	local total = 0
	for i, event in ipairs(events) do
		assert(event.ts == -100, "repeat wrote or settled the native cooldown")
		assert(math.abs(event.x - events[1].x) < 0.001 and math.abs(event.y - events[1].y) < 0.001,
			"repeat displaced the human")
		if i > 1 then
			local gap = event.time - events[i - 1].time
			assert(gap >= 17 / 30 and gap <= 17 / 30 + 4 * store.tick_length + 0.00001, "wrong cast interval: " .. gap)
			total = total + gap
		end
	end
	assert(not dragon.chase and not dragon.ride_to and not hero.mount_ts, "owned pulse leaked into pickup")
	print(string.format("PASS: %d Hz, %d balls, mean %.4fs, original CD timestamp preserved, no movement",
		1 / store.tick_length, #events, total / (#events - 1)))
	local before = #events
	move("flight", 420)
	step(6)
	assert(hero.pos == dragon.pos and not state.manual_ground and state.anchor.x == 420, "manual flight lost to repeat")
	assert(#events <= before + 1, "repeat ignored manual flight")
	assert(not state.mark_shot, "stale shot survived relocation")
	print("PASS: normal selection interrupts the burst and returns to flight")

	-- A real cooldown must still prevent casting; the plugin only exploits an
	-- interrupted tail and never resets a cooldown already settled by the game.
	dragon.ranged.attacks[2].ts = store.tick_ts
	move("ground")
	before = #events
	step(4)
	assert(#events == before, "repeat reset an existing cooldown")
	dragon.ranged.attacks[2].ts = -100
	step(3)
	assert(#events > before + 1, "repeat did not resume when native CD became ready")
	for _, enemy in ipairs(enemies) do enemy.health.dead = true end
	step(4)
	assert(not state.rotation and not state.mark_shot and not dragon.chase, "lost targets left a pending cast stuck")
	print("PASS: existing cooldown honored; target loss releases the rotation")

	-- Disabling the option must let the current native tail settle normally.
	for _, enemy in ipairs(enemies) do enemy.health.dead = false end
	config.mark_repeat_enabled = false
	dragon.ranged.attacks[2].ts = -100
	before = #events
	step(5)
	assert(#events == before + 1 and dragon.ranged.attacks[2].ts > 0, "opt-out did not restore normal cooldown")
	config.mark_repeat_enabled = true
	print("PASS: repeat opt-out restores a single normal cast")

	-- Native-eligible true-damage balls now keep priority even when a breath
	-- estimate is larger. Only loss of native eligibility ends this burst.
	templates.stream.aura.damage_min, templates.stream.aura.damage_max = 1000, 1000
	hero.timed_attacks.list[3].ts, dragon.ranged.attacks[2].ts = -100, -100
	before = #events
	local before_feeds = #feeds
	step(12)
	assert(#feeds == before_feeds and #events > before + 2, "DPS scoring preempted a legal native mark")
	print("PASS: native-eligible mark continues even when breath has higher estimated DPS")

	move("flight", 320)
	step(8)
	templates.stream.aura.damage_min, templates.stream.aura.damage_max = 55, 85
	hero.timed_attacks.list[3].ts, dragon.ranged.attacks[2].ts = 10000, -100
	M.mode = "skills"
	before = #events
	step(12)
	assert(#events > before + 4 and not state.manual_ground, "fixture mode automatic landing did not enter repeat")
	M.mode = M.mode == "skills" and "patrol" or "skills"
	before = #events
	step(5)
	assert(M.mode == "patrol" and hero.pos == dragon.pos and #events <= before + 1,
		"fixture mode OFF did not end automatic repeat and return to flight")
	print("PASS: fixture mode automatic repeat and fixture mode OFF flight handoff")
	if TEST_MELEE_RETREAT then
		config.mark_kiting = false
		M.mode, dragon.ranged.attacks[2].ts = "skills", -100
		before = #events
		for _ = 1, math.ceil(15 / store.tick_length) do
			tick(1)
			if state.phase == "ground" and #events >= before + 2 then break end
		end
		assert(state.phase == "ground" and #events >= before + 2, "safe automatic mark window did not start")
		local last_shot = events[#events].time
		for _ = 1, math.ceil(1 / store.tick_length) do
			tick(1)
			local sprite = dragon.render.sprites[1]
			if sprite.name == "skill_a" and sprite.ts > last_shot then break end
		end
		assert(dragon.render.sprites[1].name == "skill_a" and dragon.render.sprites[1].ts > last_shot,
			"next native mark windup did not start")
		local target = enemies[1]
		target.pos = { x = hero.nav_rally.center.x + 110, y = hero.nav_rally.center.y }
		target.motion.speed = { x = -30, y = 0 }
		assert(not require("mods.illiana_patrol.melee").assess(hero, hero.pos,
			require("mods.illiana_patrol.forecast").snapshot(M, store), 2, 0, hero.nav_rally.center),
			"fixture did not predict melee contact")
		before = #events
		local retreat, rejected_before = nil, state.rejected_landing
		for _ = 1, math.ceil(5 / store.tick_length) do
			tick(1)
			-- Pickup clears the transient flag in the same tick when no animation
			-- is busy; the rejected landing also records that safety handoff.
			retreat = retreat or state.melee_retreat or state.rejected_landing ~= rejected_before
			if retreat and hero.pos == dragon.pos and state.phase == "patrol" then break end
		end
		assert(retreat and hero.pos == dragon.pos and state.phase == "patrol",
			string.format("approaching melee did not return repeat to flight: retreat=%s mounted=%s phase=%s status=%s",
				tostring(retreat), tostring(hero.pos == dragon.pos), tostring(state.phase), tostring(M.status)))
		assert(#events <= before + 1, "unsafe repeat scheduled more than the current windup")
		M.mode, target.motion.speed.x = "patrol", 0
		move("ground", target.pos.x)
		step(5)
		assert(state.manual_ground and hero.pos ~= dragon.pos and not state.melee_retreat,
			"automatic safety overrode a manual ground destination")
		print("PASS: approaching melee ends automatic repeat before contact; V ground stays under manual control")
	end

	-- Pause and teardown cannot leave an owned chase flag behind.
	Repeat.after_tick(store)
	assert(not dragon.chase)
	M:stop(hero, state)
	assert(not state.mark_shot and not state.mark_seen_ts)
end
dofile("modding/tests/skill_cycle.lua")
