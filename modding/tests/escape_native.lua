TEST_SIMULATION_FPS = TEST_ESCAPE_FPS or 60
function TEST_SKILL_SCENARIO(M, hero, dragon, store, tick)
	local U = package.loaded.utils
	local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
	package.loaded.script_utils.y_soldier_animation_wait = native.y_soldier_animation_wait
	package.loaded.script_utils.y_hero_animation_wait = native.y_hero_animation_wait
	local clips = {}
	for _, stem in ipairs({ "hero_illiana_dragonDef", "hero_illianaDef", "hero_illiana_walk2Def" }) do
		local exo = assert(loadfile("modding/scratch/runtime/illiana/" .. stem .. ".exo3"))()
		clips[stem] = {}
		for _, a in ipairs(exo.animations) do clips[stem][a.name] = #a.frames / exo.fps end
	end
	U.animation_finished = function(e)
		local s = e.render.sprites[1]
		local durations = clips[e == dragon and "hero_illiana_dragonDef" or s.prefix or "hero_illianaDef"]
		return store.tick_ts - (s.ts or 0) >= (durations and durations[s.name] or 0.4)
	end
	local function until_true(check, seconds)
		for _ = 1, math.ceil(seconds / store.tick_length) do
			tick(1)
			if check() then return end
		end
		error("native escape did not reach expected state")
	end
	local function move(x, mode)
		local p = { x = x, y = 30 }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = p, { x = x, y = 30 }, true
		M.states[hero].input_command = { target = p, mode = mode }
	end
	M.mode = "patrol"
	dragon.ranged.attacks[2].disabled = true
	tick(TEST_SIMULATION_FPS * 3)
	local state = M.states[hero]
	local function start_breath()
		hero.timed_attacks.list[3].ts = -100
		move(300, "ground")
		until_true(function() return dragon.render.sprites[1].name == "ulti_walk" and dragon.ult_path end, 12)
	end
	start_breath()
	local path, before, x = dragon.ult_path, state.completed and state.completed.ultimate or 0, hero.pos.x
	move(420, "flight")
	tick(math.ceil(0.2 / store.tick_length))
	assert(hero.pos.x > x and hero.pos ~= dragon.pos, "human waited for the full breath instead of moving")
	assert(dragon.ult_path == path and state.escape, "manual move destroyed the active breath")
	move(480, "flight")
	until_true(function() return hero.pos == dragon.pos and state.route and state.anchor.x == 480 end, 12)
	assert((state.completed.ultimate or 0) == before + 1, "native breath completion/XP changed")
	assert(not state.escape and not state.manual_ground and hero.can_transfer and not hero.teleport.disabled)
	print("PASS: native breath continues while human escapes; latest click wins and dragon returns for pickup")

	start_breath()
	x, path = hero.pos.x, dragon.ult_path
	move(450, "flight")
	tick(2)
	move(430, "ground")
	tick(math.ceil(0.2 / store.tick_length))
	assert(hero.pos.x > x and dragon.ult_path == path and state.escape.mode == "ground")
	until_true(function() return state.manual_ground and not state.pending_ground and not dragon.ult_path end, 12)
	tick(TEST_SIMULATION_FPS * 2)
	assert(hero.pos ~= dragon.pos and math.abs(hero.pos.x - 430) < 10, "V ground override was replaced by pickup")
	print("PASS: V replaces pending flight escape with ground stay; no forced pickup or stale destination")

	move(300, "ground")
	hero.timed_attacks.list[3].ts = -100
	until_true(function() return hero.cast_ult and not dragon.ult_path end, 12)
	move(500, "flight")
	until_true(function() return hero.pos == dragon.pos and state.route and state.anchor.x == 500 end, 12)
	assert(not dragon.ult_path and not state.escape and hero.can_transfer and not hero.teleport.disabled)
	print("PASS: movement during feeding uses the native interruption and leaves no stuck transfer flags")
end
dofile("modding/tests/skill_cycle.lua")
