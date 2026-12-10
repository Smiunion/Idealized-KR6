package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
require("klua.table")
local V = require("klua.vector")
local H = {}
for _, name in ipairs({ "achievements", "grid_db", "game_settings", "sound_db", "level_utils", "upgrades", "wave_db",
	"klove.font_db", "klove.image_db", "features", "exoskeleton", "i18n", "scripts", "hump.signal", "klove.sso", "path_db" }) do
	package.loaded[name] = {}
end
setmetatable(package.loaded.scripts, { __index = function(t, k) local v = {}; rawset(t, k, v); return v end })
local log = setmetatable({}, { __index = function() return function() end end })
function log:new() return self end
package.loaded["klua.log"] = log
love = { graphics = {} }
IS_KR5, IS_TRILOGY, IS_SEQUEL, FPS, __CHAINED_SCRIPTS = false, false, true, 30, {}
package.loaded.constants = assert(loadfile("modding/originals/all/constants.lua"))() or true
local native_audio = ... == "native_audio"
if native_audio then
	package.loaded.sound_db = assert(loadfile("modding/scratch/runtime/osnir/sound_db.lua"))()
end
local E = {}
package.loaded.entity_db = E
local U = assert(loadfile("modding/originals/all/utils.lua"))()
package.loaded.utils = U
local native_start, native_finished, native_facing = U.animation_start, U.animation_finished, U.animation_name_facing_point
local SU = assert(loadfile("modding/originals/all/script_utils.lua"))()
package.loaded.script_utils = SU
local P, GR, S = package.loaded.path_db, package.loaded.grid_db, package.loaded.sound_db
if not native_audio then
	function S:queue(event)
		if event and H.sounds then H.sounds[#H.sounds + 1] = { event = event, ts = H.store.tick_ts } end
	end
	function S:stop() end
end
function GR:cell_type(x, y) return H.blocked and TERRAIN_NOWALK or TERRAIN_LAND end
function GR:cell_is(x, y, terrain) return require("bit").band(self:cell_type(x, y), terrain) ~= 0 end
function P:nearest_nodes(x, y) return { { 1, 1, math.floor(x / 5) + 1, math.abs(y - 100) } } end
function P:node_pos(pi, spi, ni) return { x = (ni - 1) * 5, y = 100 } end
function P:is_node_valid(pi, ni) return ni >= 1 and ni <= 121 end
function P:path_width() return 42 end
function P:is_path_active() return true end
function P:predict_enemy_pos(e) return V.vclone(e.pos) end
function P:find_valid_node(pi, ni) return pi, ni end
function P:get_all_valid_pos(x, y) return { { x = x, y = y } } end
function E:filter_iter(entities, ...)
	local comps, key = { ... }
	return function()
		while true do
			local e
			key, e = next(entities, key)
			if not key then return end
			local valid = true
			for _, comp in ipairs(comps) do if not e[comp] then valid = false end end
			if valid then return key, e end
		end
	end
end
function E:create_entity(name)
	H.next_id = H.next_id + 1
	return { id = H.next_id, template_name = name, pos = { x = 0, y = 0 },
		bullet = name:find("bullet_") == 1 and { use_unit_damage_factor = true } or nil,
		render = { sprites = { {} } } }
end
function E:get_template() return { bullet = { fixed_height = 80, g = -500 } } end
function U.animation_start(e, name, flip, ts, loop)
	local sprite = e.render.sprites[1]
	sprite.name, sprite.ts, sprite.loop = name, ts, loop
	if flip ~= nil then sprite.flip_x = flip end
end
function U.animation_finished(e)
	local s = e.render.sprites[1]
	local duration = (s.name == "shoot" or s.name == "mortarskill") and 2 or
		(s.name == "powerstart" and 1 or 0.4)
	return H.store.tick_ts - (s.ts or 0) >= duration
end
function U.animation_name_facing_point(e, name, pos)
	return name == "powershoot" and "" or name, pos.x < e.pos.x, 1
end
function U.find_foremost_enemy(entities, pos, min_range, max_range)
	if not max_range then return nil, {} end
	local enemies = {}
	for _, e in pairs(entities) do
		if e.enemy and not e.health.dead then
			if U.is_inside_ellipse(e.pos, pos, max_range) and
				(min_range == 0 or not U.is_inside_ellipse(e.pos, pos, min_range)) then enemies[#enemies + 1] = e end
		end
	end
	return enemies[1], enemies, enemies[1] and V.vclone(enemies[1].pos)
end
function U.unblock_target(store, e) if e.soldier then e.soldier.target_id = nil end end
function SU.hero_level_up() return false end
function SU.soldier_pick_melee_target(store, hero)
	if H.pick_melee_target then return H.pick_melee_target(store, hero) end
end
function SU.soldier_go_back_step() return false end
function SU.soldier_regen() end
function SU.soldier_idle(store, e) U.animation_start(e, "idle", nil, store.tick_ts, true) end
function SU.hero_gain_xp_from_skill(hero, skill)
	H.skill_counts[skill.key] = (H.skill_counts[skill.key] or 0) + 1
end
function SU.y_hero_death_and_respawn_kr5(store, e)
	while e.health.dead do coroutine.yield() end
end
local scripts = assert(loadfile("modding/originals/kr6/scripts_game.lua"))()
local systems = { main_script = {} }
function systems.main_script:on_queue(e, store, insertion) H.queue_calls = H.queue_calls + 1 end
function systems.main_script:on_update(dt, ts, store)
	for _, e in pairs(store.entities) do
		if e.main_script then
			local co = e.main_script.co
			local ok, err = coroutine.resume(co, e, store)
			assert(ok, debug.traceback(co, tostring(err)))
		end
	end
end
package.loaded.systems = systems
local M = require("mods.illiana_patrol.main")
if ... ~= "defer_hooks" then M:install_hooks() end
simulation = {}
function simulation:queue_insert_entity(e)
	if e.bullet and H.before_queue then H.before_queue(e) end
	systems.main_script:on_queue(e, H.store, true)
	if e.bullet then
		H.projectiles[#H.projectiles + 1] = { entity = e, ts = H.store.tick_ts,
			pos = V.vclone(H.hero.pos), animation_ts = H.hero.render.sprites[1].ts,
			animation = H.hero.render.sprites[1].name, flip = H.hero.render.sprites[1].flip_x,
			step_queued = H.hero.nav_rally.new }
	end
end
function simulation:queue_remove_entity() end

function H.new(enabled, fps, skills)
	H.projectiles, H.skill_counts, H.next_id, H.queue_calls, H.blocked = {}, {}, 1000, 0, false
	H.before_queue = nil
	H.sounds = {}
	M.bolin_rapid_only = false
	local offsets = { { x = 20, y = 15 }, { x = 8, y = 8 }, { x = 4, y = 0 } }
	local hero = {
		id = 303, template_name = "hero_bolin", pos = { x = 300, y = 100 },
		health = { dead = false, hp = 300, last_damage_types = 0, immune_to = 0 }, health_bar = {}, ui = { can_click = true },
		unit = { damage_factor = 1 }, soldier = {}, vis = { bans = 0 }, sound_events = { change_rally_point = "HeroBolinTaunt" },
		hero = { skills = { skill_a = { key = "A" }, skill_b = { key = "B" },
			skill_c = { level = 1, disabled = false, bullet = "bullet_bolin_skill_c", damage_cap = { 75 } },
			ultimate = { key = "U", bullet = "bullet_bolin_ultimate", bullet_skill_c = "bullet_bolin_ultimate_skill_c", aura_decal = "decal_bolin_ultimate" },
			talent_1 = {}, talent_2 = { disabled = false, shot_count = 5, aura = "aura_bolin_talent_2_area_damage" } } },
		nav_rally = { pos = { x = 300, y = 100 }, center = { x = 300, y = 100 }, new = false, immune_to = 0 },
		nav_grid = { valid_terrains = TERRAIN_LAND, waypoints = {} },
		motion = { arrived = true, max_speed = 60, speed = { x = 0, y = 0 } },
		render = { sprites = { { name = "idle", ts = 0 } } },
		melee = { attacks = { { cooldown = 1 } } },
		ranged = { attacks = { { animation = "shoot", bullet = "bullet_bolin", cooldown = 2.75, ts = -10,
			max_range = 200, shoot_time = 19 / 30, bullet_start_offset = offsets, casings_to_spawn = 1,
			casing_spawn_time = 47 / 30, animations_for_casings = { "shoot" } } } },
		timed_attacks = { list = {
			{ disabled = not skills, ts = 0, cooldown = 16, animation = "mortarskill", shoot_time = 45 / 30,
				bullet = "bullet_bolin_skill_a", min_range = 200, max_range = 300, min_targets = 3, bullet_count = 3, mortar_gap = 10,
				bullet_start_offset = { x = 12, y = 32 }, damage_min = 10, damage_max = 15 },
			{ disabled = not skills, ts = 0, cooldown = 6, max_trigger_range = 150, min_range = 40, max_range = 120,
				bullet = "bullet_bolin_skill_b", range_offset = 10, max_mines = 4, min_dist_between_mines = 30,
				animations = { "mineskillstart", "mineskillloop", "mineskillend" }, throw_time = 16 / 30, bullet_start_offset = { x = 8, y = 35 } },
			{ disabled = not skills, ts = 0, cooldown = 35, animation = "powershoot", animations = { "powerstart", "powershoot" },
				min_targets = 3, min_hp = 500, max_range = 200, shot_count = 8, sound_time = 11 / 30, shoot_time = 6 / 30,
				casings_to_spawn = 8, casing_spawn_time = 18 / 30, animations_for_casings = { "powershoot3" }, bullet_start_offset = offsets }
		} }, casing_controller = "controller_bolin_spawn_casing", death_dmg_controller = "controller_bolin_death_explosion"
	}
	local store = { tick_ts = 0, tick_length = 1 / (fps or 60), wave_group_number = 1, damage_queue = {}, entities = {} }
	H.hero, H.store = hero, store
	store.entities[hero.id] = hero
	H.enemy = { id = 900, enemy = {}, pos = { x = 410, y = 100 }, health = { hp = 10000, dead = false },
		unit = { hit_offset = { x = 0, y = 10 } }, nav_path = { pi = 1, spi = 1, ni = 82 } }
	store.entities[900] = H.enemy
	hero.main_script = { co = coroutine.create(scripts.hero_bolin.update) }
	M.enabled, M.bolin_enabled = false, enabled
	return H
end
function H.tick(seconds, verify)
	for i = 1, math.floor(seconds / H.store.tick_length + 0.5) do
		if not H.store.paused then
			H.store.tick_ts = H.store.tick_ts + H.store.tick_length
			systems.main_script:on_update(H.store.tick_length, H.store.tick_ts, H.store)
			if H.animations then
				local s = H.hero.render.sprites[1]
				local _, runs, idx = H.animations:fn(s.name, H.store.tick_ts - s.ts, s.loop, s.fps)
				s.runs, s.frame_idx = runs, idx
			end
		end
		if verify then verify() end
	end
end
-- Use the original direction selection, frame clock and animation completion
-- with frame counts from the packaged skeleton. No graphics context is needed.
function H.native_animation()
	local A = assert(loadfile("modding/scratch/runtime/bolin/animation_db.lua"))()
	local exo = assert(loadfile("modding/scratch/runtime/bolin/bolinDef.exo3"))()
	for _, a in ipairs(exo.animations) do A.db[a.name] = { from = 1, to = #a.frames, prefix = a.name } end
	A.tick_length = H.store.tick_length
	H.animations = A
	U.animation_start, U.animation_finished, U.animation_name_facing_point = native_start, native_finished, native_facing
	local s = H.hero.render.sprites[1]
	s.animated, s.runs, s.flip_x = true, 0, false
	s.angles = { walk = { "walk" }, shoot = { "shoot", "shootup", "shootdown" }, powershoot = { "", "up", "down" } }
	s.angles_custom = { shoot = { 35, 145, 215, 325 }, powershoot = { 35, 145, 215, 325 } }
	s.angles_flip_vertical = { shoot = true, powershoot = true }
	return exo
end
function H.move(x, y)
	H.hero.nav_rally.pos, H.hero.nav_rally.center, H.hero.nav_rally.new = { x = x, y = y }, { x = x, y = y }, true
end
H.M, H.U, H.SU, H.systems, H.scripts, H.E = M, U, SU, systems, scripts, E
return H
