assert(loadfile("modding/scratch/runtime/version.lua"))()
if tonumber(version.string_short:match("^(%d+)")) < 3 then print("SKIP: build without Faustus"); return end

local H = assert(loadfile("modding/tests/bolin_harness.lua"))("defer_hooks")
local M, U = H.M, H.U
local exo = dofile("modding/scratch/runtime/faustus/hero_faustusDef.exo3")
H.new(false, 60, false)
H.native_animation()
for _, clip in ipairs(exo.animations) do
	H.animations.db[clip.name] = { from = 1, to = #clip.frames, prefix = clip.name }
end
package.loaded.upgrades.get_upgrade = function() end
M:install_hooks()
local enemies
U.find_foremost_enemy = function() return enemies[1], enemies, enemies[1] and enemies[1].pos end
U.find_enemies_in_range = function() return enemies end

local create = H.E.create_entity
function H.E:create_entity(name)
	local e = create(self, name)
	if name == "mod_hero_faustus_skill_c_stun" then e.modifier = {} end
	return e
end

local events, shots, stuns
function simulation:queue_insert_entity(e)
	events[e.template_name] = (events[e.template_name] or 0) + 1
	if e.template_name == "bullet_hero_faustus" then shots[#shots+1] = H.store.tick_ts end
	if e.template_name == "mod_hero_faustus_skill_c_stun" then stuns[#stuns+1] = H.store.tick_ts end
	H.systems.main_script:on_queue(e, H.store, true)
end

local function setup(fps, cooldown, skill, enabled)
	H.new(false, fps, false)
	local h, s = H.hero, H.hero.render.sprites[1]
	M.faustus_enabled = enabled
	s.animated, s.runs, s.flip_x, s.angles = true, 0, false, { walk = { "walk" } }
	H.animations.tick_length = H.store.tick_length
	h.template_name, h.flight_height, h.tween = "hero_faustus", 70, {}
	h.idle_flip = { last_animation = "idle", loop = true }
	h.hero.skills.skill_c.key = "DEADLY_RAGE"
	h.nav_grid.ignore_waypoints = true
	h.sound_events.change_rally_point = "HeroFaustusTaunt"
	local a = h.ranged.attacks[1]
	a.animation, a.bullet, a.cooldown, a.shoot_time = "attack", "bullet_hero_faustus", cooldown, 15/30
	a.sync_animation, a.chance, a.min_range, a.max_range, a.basic_attack = true, 1, 50, 220, true
	h.ranged.order = { 1 }
	h.timed_attacks.list = {
		{ cooldown = 24, disabled = true },
		{ cooldown = 16, disabled = skill ~= "breath", min_targets = 2, min_range = 50, max_range = 180,
			ignore_offset = {x=0,y=100}, radius = 125, offset = {x=50,y=-23}, cast_time = 14/30,
			hit_time = 5/30, loop_time = 22/30, image_width = 145, min_scale_x = 0.7,
			animation_in = "breath_in", animation_loop = "breath_loop", animation_out = "breath_out",
			fx_t = "fx", hit_fx_t = "hit", aura_t = "aura_hero_faustus_skill_b" },
		{ cooldown = 20, disabled = skill ~= "rage", animation = "deadly_rage", cast_time = 17/30,
			min_targets = 2, damage_radius = 140, damage_min = 64, damage_max = 96, damage_type = DAMAGE_TRUE,
			mod_stun = "mod_hero_faustus_skill_c_stun", hit_fx_t = "fx" },
		{ cooldown = 40, disabled = skill ~= "ultimate", min_targets = 3, min_range = 50, max_range = 200,
			offset = {x=35,y=-15}, node_prediction = 61/30, animation_in = "unliving_in",
			animation_loop = "unliving_loop", animation_out = "unliving_out", image_width = 190, min_scale_x = 0.7,
			hit_time = 15/30, loop_time = 67/30, fx_t = "fx", mouth_fx_t = "mouth",
			controller_t = "controller_hero_faustus_ultimate" }
	}
	events, shots, stuns = {}, {}, {}
	enemies = {}
	for i = 0, 2 do
		local enemy = table.deepclone(H.enemy)
		enemy.id, enemy.pos.x, enemy.vis = 900+i, 410+i, { flags=0, bans=0 }
		enemy.__ffe_pos = enemy.pos
		H.store.entities[enemy.id] = enemy
		enemies[#enemies+1] = enemy
	end
	h.main_script.co = coroutine.create(H.scripts.hero_faustus.update)
	H.store.tick = 0
	return h, s, a
end

local function tick()
	local store, s = H.store, H.hero.render.sprites[1]
	store.tick = store.tick + 1
	store.tick_ts = store.tick * store.tick_length
	H.systems.main_script:on_update(store.tick_length, store.tick_ts, store)
	local previous = s.runs
	local _, runs, frame = H.animations:fn(s.name, store.tick_ts-s.ts, s.loop, s.fps)
	if s.sync_flag == nil then s.sync_flag = frame == 1 else s.sync_flag = previous ~= runs end
	s.runs, s.frame_idx = runs, frame
end
local function until_true(condition)
	for i=1,420 do tick(); if condition() then return end end
	error("timed out waiting for native action")
end
local function voices()
	local n = 0
	for _, sound in ipairs(H.sounds) do if sound.event == "HeroFaustusTaunt" then n = n+1 end end
	return n
end

local function sustained_shots(fps, cooldown, enabled)
	setup(fps,cooldown,nil,enabled)
	for i=1,180*fps do tick() end
	assert(voices()==0)
	return #shots
end

for _, fps in ipairs({30,60}) do
	for _, cooldown in ipairs({2,1.8}) do
		local native = sustained_shots(fps,cooldown,false)
		local managed = sustained_shots(fps,cooldown,true)
		assert(managed > native, "shorter recovery did not improve native sync cadence")
		print(string.format("%d Hz, CD %.1f, 180s: %d native / %d managed shots", fps,cooldown,native,managed))
		local h,s,a = setup(fps,cooldown,nil,true)
		until_true(function() return #shots == 1 end)
		local start = s.ts
		assert(s.name == "attack" and H.store.tick_ts >= start + 0.5 - 1e-8)
		assert(not U.animation_finished(h), "outside caller ended the hero animation")
		until_true(function() return s.name == "idle" end)
		local frames = (H.store.tick_ts-start)*30
		local expected = cooldown==2 and 20 or 15
		assert(frames >= expected-1e-7 and frames <= expected+2*30/fps+1e-7, "wrong recovery frame: "..frames)
		assert(a.ts == start and a.cooldown == cooldown and voices()==0 and not h.nav_rally.new)
	end

	local h,s = setup(fps,1.8,"rage",true)
	until_true(function() return #stuns>0 end)
	local start, committed = s.ts, h.timed_attacks.list[3].ts
	assert(#H.store.damage_queue==3 and #stuns==3 and committed==H.store.tick_ts)
	tick()
	assert(s.name=="idle" and h.timed_attacks.list[3].ts==committed and voices()==0)
	assert((H.store.tick_ts-start)*30 < 20)

	h,s = setup(fps,1.8,"rage",true)
	until_true(function() return s.name=="deadly_rage" end)
	enemies={}
	until_true(function() return s.name=="idle" end)
	assert(#stuns==0 and #H.store.damage_queue==0 and H.store.tick_ts >= 54/30, "empty rage cancelled")

	for _,skill in ipairs({"breath","ultimate"}) do
		local function play(enabled)
			local hero,sprite=setup(fps,1.8,skill,enabled)
			local name=skill=="breath" and "breath_in" or "unliving_in"
			until_true(function() return sprite.name==name end)
			until_true(function() return sprite.name=="idle" end)
			local effect=skill=="breath" and "aura_hero_faustus_skill_b" or "controller_hero_faustus_ultimate"
			assert(events[effect]==1 and voices()==0)
			return H.store.tick, hero.timed_attacks.list[skill=="breath" and 2 or 4].ts
		end
		local natural,cd=play(false)
		local managed,actual=play(true)
		assert(natural==managed and cd==actual, "changed "..skill)
	end

	h,s = setup(fps,2,nil,true)
	until_true(function() return #shots==1 end)
	start=s.ts
	M:toggle_faustus(); M:toggle_faustus()
	until_true(function() return s.name=="idle" end)
	assert((H.store.tick_ts-start)*30 >= 33.9 and voices()==0, "stale shot survived toggle")

	for _,skill in ipairs({"basic","rage"}) do
		h,s=setup(fps,2,skill,true)
		until_true(function() return #shots+#stuns>0 end)
		H.move(360,100)
		local destination=h.nav_rally.pos
		until_true(function() return h.pos.x>=359.99 end)
		assert(h.nav_rally.pos==destination and voices()==1, "manual movement displaced or voice lost")
	end
	print("PASS: Faustus "..fps.." Hz; projectile and rage confirmation, native cooldowns, manual movement, silent recovery, breath and ultimate")
end
