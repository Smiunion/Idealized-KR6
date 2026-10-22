TEST_USE_SYSTEM_HOOK = true

function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	local U, SU, E = package.loaded.utils, package.loaded.script_utils, package.loaded.entity_db
	local Rider = require("mods.illiana_patrol.rider")
	local config = require("mods.illiana_patrol.config")
	local system = package.loaded.systems.main_script
	local sound = package.loaded.sound_db
	local voices = 0
	hero.sound_events = { change_rally_point = "illiana_move" }
	function sound:queue(event) if event == "illiana_move" then voices = voices + 1 end end
	assert(config.hover_attack_cancel, "hover tail cancellation must default to enabled")
	package.loaded.constants = true
	local native_u = assert(loadfile("modding/originals/all/utils.lua"))()
	local native_su = assert(loadfile("modding/originals/all/script_utils.lua"))()
	local animations = assert(loadfile("modding/scratch/runtime/bolin/animation_db.lua"))()
	local clips = {}
	for _, stem in ipairs({ "hero_illianaDef", "hero_illiana_walk2Def", "hero_illiana_dragonDef" }) do
		local exo = assert(loadfile("modding/scratch/runtime/illiana/" .. stem .. ".exo3"))()
		clips[stem] = {}
		for _, animation in ipairs(exo.animations) do
			clips[stem][animation.name] = { from = 1, to = #animation.frames, prefix = animation.name }
		end
	end
	animations.tick_length = store.tick_length
	local old_start, old_finished, old_facing = U.animation_start, U.animation_finished, U.animation_name_facing_point
	local old_find, old_create = U.find_foremost_enemy, E.create_entity
	local old_attack, old_pick = SU.y_soldier_do_ranged_attack, SU.soldier_pick_ranged_target_and_attack
	U.animation_start, U.animation_finished = native_u.animation_start, native_u.animation_finished
	U.animation_name_facing_point = native_u.animation_name_facing_point
	SU.y_soldier_do_ranged_attack = native_su.y_soldier_do_ranged_attack
	SU.soldier_pick_ranged_target_and_attack = native_su.soldier_pick_ranged_target_and_attack
	SU._illiana_rider_hook = nil
	Rider.install(M)
	local attack = hero.ranged.attacks[1]
	attack.bullet, attack.shoot_time, attack.ts, attack.chance = "bullet_illiana_basic", 11 / 30, -100, 1
	attack.min_range, attack.max_range = 70, 165
	attack.bullet_start_offset = { { x = 5, y = 20 } }
	hero.ranged.order = { 1 }
	local targets = true
	U.find_foremost_enemy = function()
		if not targets then return end
		local target = { id = 999, pos = { x = hero.pos.x + 90, y = hero.pos.y },
			health = { dead = false }, unit = { hit_offset = { x = 0, y = 10 } } }
		return target, { target }, target.pos
	end
	E.create_entity = function(self, name)
		return { template_name = name, pos = { x = 0, y = 0 }, bullet = { use_unit_damage_factor = true } }
	end
	for _, entity in ipairs({ hero, dragon }) do
		local sprite = entity.render.sprites[1]
		sprite.animated, sprite.runs, sprite.ts = true, 0, store.tick_ts
	end
	local function animate()
		for _, entity in ipairs({ hero, dragon }) do
			local sprite = entity.render.sprites[1]
			animations.db = clips[entity == dragon and "hero_illiana_dragonDef" or sprite.prefix]
			assert(animations.db[sprite.name], "missing original animation: " .. tostring(sprite.name))
			local _, runs, frame = animations:fn(sprite.name, store.tick_ts - sprite.ts, sprite.loop, sprite.fps)
			sprite.runs, sprite.frame_idx = runs, frame
		end
	end
	local events, delivery, last_entity = {}, {}, nil
	simulation = { queue_remove_entity = function() end }
	function simulation:queue_insert_entity(entity)
		if entity.template_name ~= attack.bullet then return end
		assert(entity.bullet.damage_factor == 2, "flight damage multiplier lost")
		local windup = store.tick_ts - hero.render.sprites[1].ts
		assert(windup >= 11 / 30 - 1e-7, "native windup was shortened")
		events[#events + 1] = { time = store.tick_ts, windup = windup }
		last_entity = entity
		if TEST_DELAY_HOVER_QUEUE then delivery[#delivery + 1] = entity
		else system:on_queue(entity, store, true) end
	end
	local function step(seconds, stationary)
		local x, y = hero.pos.x, hero.pos.y
		for _ = 1, math.floor(seconds / store.tick_length + 0.5) do
			for _, entity in ipairs(delivery) do system:on_queue(entity, store, true) end
			delivery = {}
			tick(1, true)
			animate()
			if stationary then
				assert(math.abs(hero.pos.x - x) < 1e-7 and math.abs(hero.pos.y - y) < 1e-7, "hover moved")
			end
			assert(attack.ts == -100, "mounted attack settled a cooldown")
			assert(not hero.mount_ts and not hero.transfer_arrived, "unexpected mount or landing")
			assert(not M.states[hero].rider_pulse, "automatic interrupt survived the script tick")
		end
	end
	step(2, true)
	local results = {}
	for _, enabled in ipairs({ false, true }) do
		config.hover_attack_cancel = enabled
		step(1, true)
		local voice_count = voices
		events = {}
		step(120, true)
		assert(voices == voice_count, "automatic cancellation played a movement voice")
		local period = (events[#events].time - events[1].time) / (#events - 1)
		results[#results + 1] = 47 / period
		print(string.format("PASS: %d Hz hover cancel=%s delayed=%s shots=%d period=%.6fs DPS=%.3f; stationary, mounted, native windup and damage",
			TEST_SIMULATION_FPS, tostring(enabled), tostring(TEST_DELAY_HOVER_QUEUE or false), #events, period, 47 / period))
	end
	assert(results[2] > results[1] * 1.35, "tail cancellation did not improve cadence")
	local function move(x)
		local pos = { x = x, y = 20 }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = pos, { x = x, y = 20 }, true
		M.states[hero].input_command = { mode = "flight", target = pos }
	end
	-- A real command between ticks must win over both immediate and queued evidence.
	local count = #events
	repeat step(store.tick_length, true) until #events > count
	move(390)
	move(430)
	step(3, false)
	assert(M.states[hero].anchor.x == 430 and math.abs(hero.pos.x - 430) < 0.001, "last manual destination lost")
	-- Also relocate during a new windup; cancellation cannot consume this command.
	repeat step(store.tick_length, true) until store.tick_ts - hero.render.sprites[1].ts < 0.1
	move(210)
	step(3, false)
	assert(M.states[hero].anchor.x == 210 and math.abs(hero.pos.x - 210) < 0.001, "windup relocation lost")
	assert(voices > 0, "manual movement voice was suppressed")
	count = #events
	repeat step(store.tick_length, true) until #events > count
	targets = false
	step(2 * store.tick_length, true)
	assert(hero.render.sprites[1].name == "walk_2" and hero.render.sprites[1].loop, "cancelled shot froze without targets")
	local state = M.states[hero]
	system:on_queue(last_entity, store, true)
	assert(not state.rider_shot and not hero.nav_rally.new, "late notification interrupted idle")
	print("PASS: last manual position, windup movement, lost targets and stale queue events")
	U.find_foremost_enemy = old_find
	step(1, true)
	U.animation_start, U.animation_finished, U.animation_name_facing_point = old_start, old_finished, old_facing
	SU.y_soldier_do_ranged_attack, SU.soldier_pick_ranged_target_and_attack, E.create_entity = old_attack, old_pick, old_create
end

dofile("modding/tests/original_scripts.lua")
