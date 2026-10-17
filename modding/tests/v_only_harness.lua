return function(M, hero, dragon, store, tick, enemies, events, feeds, step, move)
	local UI = require("mods.illiana_patrol.ui")
	local Planner = require("mods.illiana_patrol.planner")
	local U, S, GR = package.loaded.utils, package.loaded.sound_db, package.loaded.grid_db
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
	local mark, stun, breath = dragon.ranged.attacks[2], hero.timed_attacks.list[2], hero.timed_attacks.list[3]
	mark.ts, stun.ts, breath.ts = 10000, 10000, 10000
	M.mode = "mark"
	local function until_true(condition, seconds, message)
		for _ = 1, math.ceil(seconds / store.tick_length) do
			tick(1)
			if condition() then return end
		end
		error(message .. ": " .. tostring(M.status) .. " / " .. tostring(state.phase))
	end
	local function fly(x, y)
		local target = { x = x, y = y }
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = target, { x = x, y = y }, true
		state.input_command = { mode = "flight", target = target }
	end
	local plan, breath_plan = Planner.select, Planner.breath
	Planner.select, Planner.breath = function() error("default drop ran a landing search") end,
		function() error("ground control ran a breath scorer") end
	local cell_type = GR.cell_type
	function GR:cell_type(x, y) return y > 50 and TERRAIN_NOWALK or TERRAIN_LAND end
	fly(320, 90)
	until_true(function() return hero.pos == dragon.pos and math.abs(hero.pos.x - 320) < 0.01 and math.abs(hero.pos.y - 90) < 0.01 end,
		8, "manual air point not reached")
	step(1)
	assert(not state.auto_mark and UI.mark_active(M, hero) and not UI.ground_active(M, hero))
	mark.ts, stun.ts, breath.ts = -100, -100, -100
	local before = #events
	tick(1)
	assert(state.auto_mark and state.phase == "mark_drop", "native mark eligibility did not drop on the next tick")
	local origin = { x = dragon.pos.x, y = dragon.pos.y }
	until_true(function() return #events >= before + 4 and (state.completed.skill_b or 0) >= 1 end, 10,
		"stationary dragon did not mark alongside native human stun")
	assert(hero.pos ~= dragon.pos and GR:cell_type(hero.pos.x, hero.pos.y) == TERRAIN_LAND)
	assert(math.abs(dragon.pos.x - origin.x) < 0.001 and math.abs(dragon.pos.y - origin.y) < 0.001,
		"ground placement moved the dragon's firing position")
	assert(mark.ts == -100 and #feeds == 0 and not state.manual_ground and not state.skill_job)
	M:keypressed("f7", false)
	assert(M.mode == "mark" and state.auto_mark and not UI.ground_active(M, hero))
	local stuns = state.completed.skill_b or 0
	hero.soldier.target_id, enemies[1].enemy.blockers = enemies[1].id, { hero.id }
	before = voices
	tick(1)
	assert(state.mark_kite and not hero.soldier.target_id, "melee contact was not released immediately")
	for _ = 1, 10 do
		local travelled = 0
		for _ = 1, math.ceil(0.5 / store.tick_length) do
			local x, y = hero.pos.x, hero.pos.y
			tick(1)
			travelled = travelled + math.sqrt((hero.pos.x - x)^2 + (hero.pos.y - y)^2)
		end
		assert(travelled > 1 and state.auto_mark and state.mark_kite, "latched melee dodge stopped between balls")
	end
	assert(voices == before and (state.completed.skill_b or 0) == stuns and #feeds == 0)
	assert(math.abs(dragon.pos.x - origin.x) < 0.001 and math.abs(dragon.pos.y - origin.y) < 0.001)
	enemies[3].health.dead = true
	until_true(function() return hero.pos == dragon.pos and not state.auto_mark end, 8, "target count loss did not pick up")
	assert(not state.mark_kite and hero.transfer.min_distance == 0 and dragon.follow_distance == 25)
	print("PASS: immediate dragon-centered drop, legal human-only placement, native stun, persistent silent melee dodge and target-loss pickup")

	-- V releases the person, every skill and dragon following to the original AI.
	enemies[3].health.dead = false
	GR.cell_type = cell_type
	mark.ts, stun.ts, breath.ts = -100, -100, -100
	move("ground", 320)
	until_true(function() return state.manual_ground and not state.pending_ground and #feeds > 0 end, 12,
		"V did not release native breath while mark was also ready")
	assert(not state.route and not state.auto_mark and not state.reservations and not state.mark_kite)
	assert(hero.transfer.min_distance == 160 and dragon.follow_distance == 25 and UI.ground_active(M, hero))
	assert(mark.cooldown == 12 and stun.cooldown == 15 and breath.cooldown == 35)
	step(12)
	stun.ts, breath.ts, dragon.timed_attacks.list[1].ts = 10000, 10000, 10000
	hero.health.hp = hero.health.hp - 10
	hero.soldier.target_id = enemies[1].id
	tick(1)
	assert(not state.mark_kite and not state.reservations and not hero.nav_rally.new,
		"V mode still scheduled human evasion or skill reservations")
	hero.soldier.target_id = nil
	mark.ts = -100
	before = #events
	until_true(function() return #events >= before + 3 end, 8, "V lost native ball tail cancellation")
	until_true(function()
		local sprite = dragon.render.sprites[1]
		return sprite.name == mark.animation and store.tick_ts - sprite.ts < mark.shoot_time * 0.5
	end, 3, "missed mark windup before V retarget")
	before = #events
	move("ground", 340)
	tick(1)
	assert(state.pending_ground and not hero.nav_rally.new, "new V movement interrupted the pending ball")
	until_true(function() return not state.pending_ground and state.anchor.x == 340 end, 5, "V command remained queued after cancellation")
	assert(#events >= before + 1 and mark.ts == -100, "V retarget settled the pending ball's cooldown")
	until_true(function()
		local sprite = dragon.render.sprites[1]
		return not hero.nav_rally.new and sprite.name == mark.animation and store.tick_ts - sprite.ts < mark.shoot_time * 0.5
	end, 5, "missed mark windup before flight retarget")
	before = #events
	move("flight", 420)
	tick(1)
	assert(state.after_mark_command and not hero.nav_rally.new and not state.manual_ground)
	move("flight", 440)
	tick(1)
	assert(state.after_mark_command and state.after_mark_command.x == 440, "latest flight command was lost in mark cancellation")
	step(8)
	assert(#events >= before + 1 and mark.ts == -100, "flight command settled the pending ball's cooldown")
	assert(hero.pos == dragon.pos and state.anchor.x == 440 and not state.auto_mark and not state.manual_ground,
		"default drop searched a different firing point or stole the manual destination")
	assert(not UI.ground_active(M, hero) and UI.mark_active(M, hero))
	print("PASS: V retains original human AI, skill order, follow distance and movement; queued command follows confirmed mark cancellation")

	-- A ranged hit latches walking for the whole default mark window, with no
	-- automatic healing detour and no quiet-time stop after three seconds.
	move("flight", 320)
	until_true(function() return state.auto_mark and state.auto_mark.placed and state.phase == "mark_ground" end, 8,
		"second default mark window did not open")
	hero.health.hp = hero.health.hp - 10
	before = voices
	tick(1)
	assert(state.mark_kite and state.auto_mark.moving)
	step(5)
	assert(state.mark_kite and state.auto_mark and not state.recovering and voices == before)
	move("ground", 320)
	step(5)
	assert(state.manual_ground and not state.auto_mark and not state.mark_kite and not state.reservations,
		"V did not release the persistent dodge")
	mark.ts = store.tick_ts
	move("flight", 320)
	step(5)
	assert(hero.pos == dragon.pos and not state.auto_mark and not state.recovering, "cooldown or injury caused another automatic landing")
	move("ground", 320)
	step(3)
	hero.health.dead = true
	M:before_tick(store)
	assert(not state.manual_ground and not UI.ground_active(M, hero) and not state.reservations)
	hero.health.dead = false
	M:before_tick(store)
	assert(state.manual_ground and not state.route and not state.request_job,
		"V respawn unexpectedly restored automatic human control")
	GUI_MODE_CINEMATIC_LOCK = "locked"
	local gui = { mode = GUI_MODE_CINEMATIC_LOCK }
	package.loaded.game_gui = gui
	M:before_tick(store)
	local scripted = { x = 350, y = 30 }
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = scripted, scripted, false
	gui.mode = "idle"
	M:before_tick(store)
	assert(state.manual_ground and state.target == scripted and not state.route and not state.reservations,
		"cinematic migration reenabled V skill or movement control")
	move("flight", 320)
	step(5)
	mark.ts = -100
	until_true(function() return state.auto_mark and state.auto_mark.placed and state.phase == "mark_ground" end, 8,
		"cleanup fixture did not reach a mark window")
	hero.health.hp = hero.health.hp - 5
	tick(1)
	local drop = state.auto_mark
	store.paused = true
	M:before_tick(store)
	assert(state.auto_mark == drop and state.mark_kite, "pause discarded the owned drop")
	store.paused, gui.mode = false, GUI_MODE_CINEMATIC_LOCK
	M:before_tick(store)
	assert(not state.auto_mark and not state.mark_kite and not state.reservations and not dragon._illiana_patrol)
	assert(hero.transfer.min_distance == 160 and dragon.follow_distance == 25,
		"cinematic cleanup leaked drop or dodge overrides")
	print("PASS: V stays native after respawn/story migration; pause preserves the window and cinematics release all drop overrides")
	Planner.select, Planner.breath = plan, breath_plan
	print(string.format("PASS: %d Hz persistent silent ranged-hit dodge, no recovery detour, V release and native mark cooldown", 1 / store.tick_length))
end
