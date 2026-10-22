package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
require("klua.table")
local V = require("klua.vector")
local function stub(name, value) package.loaded[name] = value or {}; return package.loaded[name] end
for _, name in ipairs({ "achievements", "grid_db", "game_settings", "sound_db", "script_utils", "utils", "level_utils", "upgrades", "wave_db", "klove.font_db", "klove.image_db", "features", "exoskeleton", "i18n", "scripts", "hump.signal", "klove.sso" }) do stub(name) end
setmetatable(package.loaded.scripts, { __index = function(t, k) local v = {}; rawset(t, k, v); return v end })
local log = setmetatable({}, { __index = function() return function() end end })
function log:new() return self end
stub("klua.log", log)
love = { graphics = {} }
IS_KR5 = false
IS_TRILOGY = false
IS_SEQUEL = true
FPS = 30
__CHAINED_SCRIPTS = {}
assert(loadfile("modding/originals/all/constants.lua"))()
local paths = { points = {} }
for i = 1, 121 do paths.points[i] = { x = (i - 1) * 5, y = 40 * math.sin((i - 1) * 0.03) } end
function paths:nearest_nodes(x, y)
	local best, dist = 1, math.huge
	for i, p in ipairs(self.points) do local d = V.dist2(x, y, p.x, p.y); if d < dist then best, dist = i, d end end
	return { { 1, 1, best, math.sqrt(dist) } }
end
function paths:is_node_valid(pi, ni) return self.points[ni] ~= nil end
function paths:node_pos(pi, spi, ni) return V.vclone(self.points[ni]) end
stub("path_db", paths)
local E = stub("entity_db", {})
local U, SU, GR, S = package.loaded.utils, package.loaded.script_utils, package.loaded.grid_db, package.loaded.sound_db
function package.loaded.upgrades:get_upgrade() return nil end
function E:filter_iter(entities) return pairs(entities) end
function S:queue() end
function S:stop() end
function U.unblock_target() end
function GR:find_waypoints() return {} end
function U.animation_start(e, name, flip, ts, loop)
	local s = e.render.sprites[1]
	s.name, s.ts, s.loop = name, ts, loop
	if flip ~= nil then s.flip_x = flip end
end
local simulation_fps = TEST_SIMULATION_FPS or 30
local store = { tick_ts = 0, tick_length = 1 / simulation_fps, wave_group_number = 1, entities = {}, damage_queue = {} }
function U.animation_finished(e) return store.tick_ts - (e.render.sprites[1].ts or 0) >= 0.4 end
function U.animation_name_facing_point(e, name, pos) return name, pos.x < e.pos.x, 1 end
function U.y_animation_wait(e) while not U.animation_finished(e) do coroutine.yield() end end
function U.y_animation_play(e, name, flip, ts) U.animation_start(e, name, flip, ts); U.y_animation_wait(e) end
function U.y_wait(s, seconds, interrupt)
	local start = s.tick_ts
	while s.tick_ts - start < seconds do if interrupt and interrupt(s) then return true end; coroutine.yield() end
end
function U.set_destination(e, p) e.motion.dest = V.vclone(p); e.motion.arrived = false end
function U.walk(e, dt)
	local p = e.motion.dest
	local d = V.dist(e.pos.x, e.pos.y, p.x, p.y)
	local step = math.min(d, e.motion.max_speed * dt)
	if d > 0 then e.pos.x, e.pos.y = e.pos.x + (p.x - e.pos.x) * step / d, e.pos.y + (p.y - e.pos.y) * step / d end
	e.motion.arrived = d <= step
end
function U.force_motion_step(e, dt, dest)
	local d = V.dist(e.pos.x, e.pos.y, dest.x, dest.y)
	local step = math.min(d, e.force_motion.max_v * dt)
	if d > 0 then
		e.force_motion.v.x, e.force_motion.v.y = (dest.x - e.pos.x) * step / d / dt, (dest.y - e.pos.y) * step / d / dt
		e.pos.x, e.pos.y = e.pos.x + e.force_motion.v.x * dt, e.pos.y + e.force_motion.v.y * dt
	end
end
function U.find_foremost_enemy() return nil end
function U.find_enemies_in_range() return nil end
function U.attack_order() return { 1 } end
function SU.hero_level_up() return false end
function SU.soldier_idle(s, e) U.animation_start(e, "idle", nil, s.tick_ts, true) end
function SU.soldier_regen() end
function SU.soldier_go_back_step() return false end
function SU.y_soldier_melee_block_and_attacks() return false end
function SU.y_soldier_ranged_attacks() return false end
function SU.soldier_pick_melee_target() return nil end
function SU.soldier_interrupted(e) return e.health.dead or e.nav_rally.new end
local shots, aborted = 0, 0
function SU.soldier_pick_ranged_target_and_attack(s, e)
	if e.dragon and e.pos ~= e.dragon.pos then return nil end
	return { id = 999, pos = { x = e.pos.x + 90, y = e.pos.y } }, e.ranged.attacks[1]
end
function SU.y_soldier_do_ranged_attack(s, e, target, attack)
	U.animation_start(e, attack.animation, false, s.tick_ts, false)
	local start = s.tick_ts
	while s.tick_ts - start < 11 / 30 do
		if e.nav_rally.new or e.health.dead then aborted = aborted + 1; return false end
		coroutine.yield()
	end
	assert(e.unit.damage_factor == 2, "original flight talent did not activate")
	shots = shots + 1
	U.y_animation_wait(e)
	return true
end
local scripts = assert(loadfile("modding/originals/kr6/scripts_game.lua"))()
assert(scripts.hero_illiana and scripts.decal_illiana_dragon)
print("PASS: original hero and dragon bytecode loaded")

local hero = {
	id = 1, template_name = "hero_illiana", pos = { x = 290, y = 30 },
	health = { hp = 100, hp_max = 100, dead = false, immune_to = 0 }, health_bar = {}, ui = { can_click = true },
	hero = { skills = { talent_2 = { damage_factor = 2 } } }, unit = { damage_factor = 1 },
	transfer = { min_distance = 160 }, teleport = {}, nav_grid = { waypoints = {}, valid_terrains = 1 },
	nav_rally = { pos = { x = 300, y = 30 }, center = { x = 300, y = 30 }, new = true, immune_to = 0 },
	motion = { speed = { x = 0, y = 0 }, max_speed = 70, dest = { x = 300, y = 30 } },
	vis = { bans = 0 }, render = { sprites = { { prefix = "hero_illianaDef", z = 10 } } },
	ranged = { attacks = { { animation = "range_attack", cooldown = 1 } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true }, { disabled = true } } }
}
local dragon = {
	id = 2, template_name = "decal_illiana_dragon", id_illiana = 1, pos = { x = 300, y = 30 },
	render = { sprites = { {} } }, ranged = { attacks = { { cooldown = 1 }, { disabled = true } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true } } }, flight_height = 60,
	force_motion = { max_v = 360, a_step = 20, max_a = 600, a = { x = 0, y = 0 }, v = { x = 0, y = 0 } },
	pickup_contact_time = 8 / 30, pickup_anim_time = 10 / 30, follow_distance = 25, offset = { x = 10, y = 0 }
}
if TEST_HARNESS_SETUP then TEST_HARNESS_SETUP(hero, dragon, store, paths, GR) end
local hero_template, dragon_template = table.deepclone(hero), table.deepclone(dragon)
hero.dragon = dragon
store.entities = { hero, dragon }
local M = require("mods.illiana_patrol.main")
local script_step
package.loaded.systems = { main_script = {
	on_update = function() if script_step then script_step() end end, on_queue = function() end
} }
M:install_hooks()
local hc, dc = coroutine.create(scripts.hero_illiana.update), coroutine.create(scripts.decal_illiana_dragon.update)
local function resume(co, entity)
	local ok, err = coroutine.resume(co, entity, store, {})
	assert(ok, debug.traceback(co, tostring(err)))
end
script_step = function()
	resume(hc, hero)
	resume(dc, dragon)
end
local function tick(count, verify)
	for i = 1, count do
		store.tick_ts = store.tick_ts + store.tick_length
		if TEST_USE_SYSTEM_HOOK then
			package.loaded.systems.main_script:on_update(store.tick_length, store.tick_ts, store)
		else
			M:before_tick(store)
			script_step()
		end
		if verify then
			if TEST_ASSERT_CURVE then assert(M.states[hero].route.closed, "curve fell back to road unexpectedly") end
			assert(hero.pos == dragon.pos, "rider detached")
			assert(not hero.transfer_arrived, "unwanted landing")
			assert(hero.unit.damage_factor == 2)
		end
	end
end
tick(3 * simulation_fps)
assert(hero.pos == dragon.pos)
tick(120 * simulation_fps, true)
assert(shots > 200 and aborted == 0, "shots stalled or were interrupted")
local retarget = TEST_RETARGET or { x = 120, y = 20 }
hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = V.vclone(retarget), V.vclone(retarget), true
tick(60 * simulation_fps, true)
assert(M.states[hero].anchor.x == retarget.x)
if TEST_BEFORE_DISABLE then TEST_BEFORE_DISABLE(M, hero, dragon, store, tick) end
M.enabled = false
M:stop(hero, M.states[hero])
for i = 1, 8 * simulation_fps do
	tick(1)
	if hero.pos ~= dragon.pos and hero.render.sprites[1].name == "walk_2_out" then break end
end
assert(hero.pos ~= dragon.pos and hero.unit.damage_factor == 1, "normal landing did not restore stats")
assert(hero.transfer.min_distance == 160)
print(string.format("PASS: original coroutines flew 180 seconds with %d completed shots; retarget stayed airborne; cleanup landed and restored damage", shots))
return { hero = hero_template, dragon = dragon_template, store = store, paths = paths,
	U = U, SU = SU, E = E, GR = GR, M = M, scripts = scripts }
