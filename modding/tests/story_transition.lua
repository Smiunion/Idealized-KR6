local H = dofile("modding/tests/gui_harness.lua")
local gui, V = H.gui, H.vector
local bit = require("bit")
local Level = dofile("modding/tests/real_level.lua")
local paths, grid, bounds, terrain = Level.load(18)
grid.grid, grid.ox, grid.oy = terrain.grid, terrain.ox or 0, terrain.oy or 0
function grid:cell_type(x, y)
	local i, j = math.ceil((x - self.ox) / 16), math.ceil((y - self.oy) / 16)
	return self.grid[i] and self.grid[i][j] or TERRAIN_NONE
end
function grid:cell_is_only(x, y, mask)
	local cell = self:cell_type(x, y)
	return cell ~= TERRAIN_NONE and bit.band(cell, bit.bnot(mask)) == 0
end
local E = package.loaded.entity_db
function E:filter_iter(entities, ...)
	local names, key = { ... }, nil
	return function()
		while true do
			local e
			key, e = next(entities, key)
			if not key then return end
			local matches = true
			for _, name in ipairs(names) do if not e[name] then matches = false; break end end
			if matches then return key, e end
		end
	end
end
function E:create_entity() return {} end
package.loaded.path_db = paths
package.loaded.utils.animation_finished = function() return false end
function package.loaded.utils.is_inside_ellipse(point, center, range)
	return (point.x - center.x)^2 + ((point.y - center.y) / 0.7)^2 <= range^2
end
function package.loaded.sound_db:queue() end
local M = require("mods.illiana_patrol.main")
local Flight = require("mods.illiana_patrol.flight")
local Bolin = require("mods.illiana_patrol.bolin")
local Road = require("mods.illiana_patrol.road")
local store = { entities = {}, tick_ts = 0, tick_length = 1 / 60, visible_coords = bounds,
	wave_group_number = 5, level_idx = 18, ephemeral = {} }
M.paths, M.entities, M.store = paths, E, store
M.enabled, M.bolin_enabled, M.mode = true, true, "patrol"
local function copy(p) return V.v(p.x, p.y) end
local function equal(a, b) return math.abs(a.x - b.x) < 0.001 and math.abs(a.y - b.y) < 0.001 end
local hero = { id = 11, template_name = "hero_illiana", hero = { skills = {} }, pos = V.v(512, 200),
	health = { hp = 400, hp_max = 400, dead = false }, health_bar = {}, ui = { can_click = true, can_select = true },
	unit = { damage_factor = 2 }, soldier = {}, transfer = { min_distance = 160 },
	teleport = { min_distance = 160, disabled = false }, vis = { flags = F_HERO, bans = 0 },
	nav_grid = { valid_terrains = TERRAIN_LAND, valid_terrains_dest = TERRAIN_LAND, waypoints = {} },
	nav_rally = { new = false, pos = V.v(512, 200), center = V.v(512, 200), requires_node_nearby = true },
	motion = { arrived = true, speed = V.v(0, 0), max_speed = 70 },
	render = { sprites = { { name = "walk_2", ts = 0, flip_x = false } } },
	ranged = { attacks = { { animation = "walk_2_attack", bullet = "bullet_illiana", min_range = 0,
		max_range = 180, cooldown = 1, vis_flags = 0, vis_bans = 0 } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true }, { disabled = true } } } }
local dragon = { id = 12, template_name = "decal_illiana_dragon", pos = hero.pos, flight_height = 60,
	render = { sprites = { { name = "walk_1", ts = 0 } } },
	ranged = { attacks = { { cooldown = 1 }, { cooldown = 12, ts = 0, disabled = false } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true } } },
	force_motion = { max_v = 540, a_step = 20, max_a = 600, fr = 0.05, v = V.v(0, 0), a = V.v(0, 0) } }
hero.dragon = dragon
local bolin = { id = 22, template_name = "hero_bolin", hero = {}, pos = V.v(512, 200),
	health = { hp = 400, dead = false }, ui = { can_select = true, can_click = true }, unit = {}, soldier = {},
	nav_grid = { valid_terrains = TERRAIN_LAND, valid_terrains_dest = TERRAIN_LAND, waypoints = {} },
	nav_rally = { new = false, pos = V.v(512, 200), center = V.v(512, 200) },
	motion = { arrived = true, speed = V.v(0, 0), max_speed = 60 },
	render = { sprites = { { name = "shoot", ts = 0 } } },
	ranged = { attacks = { { animation = "shoot", bullet = "bullet_bolin", max_range = 200 } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true }, { disabled = true } } } }
store.entities[11], store.entities[12], store.entities[22] = hero, dragon, bolin
local widgets = { infobar_view = { show = function() end, hide = function() end },
	touch_view = { enable = function() end }, hero_portraits_view = { children = {} },
	stage_hero_portraits_view = { children = {} } }
gui.game = { store = store, simulation = { store = store, insert_entity = function() end } }
game, main = gui.game, { params = {} }
gui.window = { ci = function(self, name) return widgets[name] end }
gui.touch_view = { disable_drag_line = function() end }
gui.mouse_pointer = { refresh_hero_pointers = function() end, update_pointer = function() end }
gui.mode, gui.ism_heroes_order = GUI_MODE_IDLE, {}
gui.refresh_bar_positions = function() end
gui.get_pos_from_ctx = function(ctx) return ctx.x, ctx.y, ctx.x, ctx.y end
gui.show_feedback = function() end
local function add_portrait(e, index, stage)
	local p = { hero_idx = index, hidden = false }
	function p:isInstanceOf(cls) return cls == (stage and StageHeroPortrait or HeroPortrait) end
	function p:is_disabled() return false end
	function p:set_hero_entity(entity) self.hero_entity, self.hero_id = entity, entity.id end
	function p:select() end
	function p:deselect() end
	widgets["hero_portrait_" .. index] = p
	local list = widgets[stage and "stage_hero_portraits_view" or "hero_portraits_view"].children
	list[#list + 1] = p
	gui:add_hero(e)
end
add_portrait(hero, 1)
add_portrait(bolin, 2)
M:install_hooks()
local function phase(ids)
	for pi in pairs(paths.paths) do paths:deactivate_path(pi) end
	for _, pi in ipairs(ids) do paths:activate_path(pi) end
end
phase({ 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 17, 18, 19, 20, 21, 22 })
local anchor, route
for pi, nodes in ipairs(paths.paths) do
	for ni = 20, #nodes[1] - 20, 10 do
		local point = nodes[1][ni]
		if paths:is_node_valid(pi, ni, NF_RALLY) and Road.walkable(hero, point) then
			route = Flight.build(M, hero, point)
			if route and route.closed then anchor = copy(point); break end
		end
	end
	if anchor then break end
end
assert(anchor and route, "level 18 lacks a valid initial curve fixture")
hero.pos.x, hero.pos.y = anchor.x, anchor.y
bolin.pos, bolin.nav_rally.pos, bolin.nav_rally.center = copy(anchor), copy(anchor), copy(anchor)
local state = {}
M.states[hero] = state
assert(M:begin(hero, state, anchor, route))
hero.nav_rally.new = false
local function tick()
	store.tick_ts = store.tick_ts + store.tick_length
	M:before_tick(store)
end
local function wait_request()
	for i = 1, 1200 do
		tick()
		if not state.request_job then return end
	end
	error("transition route planning did not complete")
end
tick()
assert(M.bolin_states[bolin] and state.route)
local old_revision, old_route = Flight.revision(M, store), state.route
local attack = dragon.ranged.attacks[2]
state.reservations, attack.cooldown = { [attack] = attack.cooldown }, math.huge
M.bolin_states[bolin].shot = { animation_ts = bolin.render.sprites[1].ts }
gui.signal_handlers["start-cinematic"]()
assert(gui.mode == GUI_MODE_CINEMATIC_LOCK)
local previous_pos, previous_target = copy(hero.pos), hero.nav_rally.pos
local bolin_target = bolin.nav_rally.pos
tick()
assert(state.cinematic and not state.route and not state.request_job and not dragon._illiana_patrol)
assert(attack.cooldown == 12 and not state.reservations and hero.transfer.min_distance == 160)
assert(hero.nav_rally.pos == previous_target and not hero.nav_rally.new and equal(hero.pos, previous_pos))
assert(not M:flight_step(dragon, store.tick_length, copy(previous_target)))
assert(not next(M.bolin_states) and bolin.nav_rally.pos == bolin_target and not bolin.nav_rally.new)
Bolin.record(M, { template_name = "bullet_bolin", bullet = { source_id = bolin.id } }, store)
assert(not bolin.nav_rally.new, "cinematic native projectile triggered a step")

local phase2 = terrain.grids and assert(terrain.grids.level18_fase_2) or
	assert(loadfile("modding/scratch/runtime/maps/level18_fase_2_grid.lua"))()
grid.grid, grid.ox, grid.oy = phase2.grid, phase2.ox or 0, phase2.oy or 0
phase({ 1, 4, 5, 8, 9, 10, 13, 14, 15, 16, 17, 20, 21, 22 })
assert(Flight.revision(M, store) ~= old_revision, "phase 2 terrain/path revision was unchanged")
local relocation
for pi, nodes in ipairs(paths.paths) do
	for ni = 20, #nodes[1] - 20, 10 do
		local point = nodes[1][ni]
		if paths:is_node_valid(pi, ni, NF_RALLY) and Road.walkable(hero, point) and Flight.build(M, hero, point) then
			relocation = copy(point); break
		end
	end
	if relocation then break end
end
assert(relocation, "phase 2 lacks a legal relocation fixture")
-- The stage script can replace a rally before or during the locked scene;
-- the native hero may consume new=false before the GUI is unlocked.
local scripted_pos, scripted_center = copy(relocation), copy(relocation)
hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = scripted_pos, scripted_center, true
tick()
assert(hero.nav_rally.pos == scripted_pos and hero.nav_rally.center == scripted_center and hero.nav_rally.new)
hero.pos.x, hero.pos.y = relocation.x, relocation.y
hero.nav_rally.new = false
for i = 1, 30 do
	tick()
	assert(hero.nav_rally.pos == scripted_pos and not hero.nav_rally.new and equal(hero.pos, relocation))
	assert(not state.request_job and not next(M.bolin_states))
end
local denas = { id = 99, template_name = "hero_stage_18_denas", pos = copy(relocation),
	hero = { stage_hero = true, stage_hero_w_portrait = true }, health = { dead = false },
	ui = { can_select = true, can_click = true }, nav_rally = { pos = copy(relocation), center = copy(relocation) } }
store.entities[denas.id] = denas
add_portrait(denas, 101, true)
gui.signal_handlers["end-cinematic"]()
wait_request()
assert(not state.cinematic and state.route and equal(state.anchor, relocation), "consumed native relocation was lost on resume")
assert(state.route.cache_revision == Flight.revision(M, store) and state.route ~= old_route)
assert(M.bolin_states[bolin] and not M.cinematic and hero.transfer.min_distance == 0)
for _, point in ipairs(state.route.landings or state.route.targets or {}) do
	assert(Road.walkable(hero, point) and paths:is_node_valid(point.pi, point.ni, NF_RALLY), "old terrain landing survived rebuild")
end
gui.c_select_hero({}, 101)
assert(gui.selected_entity == denas)
gui.c_select_hero({}, 1)
assert(gui.selected_entity == hero)
local ctx = { x = relocation.x, y = relocation.y }
assert(gui.q_can_set_hero_rally(ctx), "post-story managed hero cannot accept a legal click")
gui.c_set_rally(ctx)
wait_request()
assert(state.route and equal(state.anchor, relocation))
print("PASS: level-18 phase 2 map swap, cinematic suspension, consumed native rally recovery, fresh landings and Denas/Illiana click selection")

-- A hero already on valid terrain may receive no scripted rally at all.
-- Its current carrier target is only a distant placeholder, not the center.
hero.nav_rally.new = false
local chosen_anchor = copy(state.anchor)
local carrier_target = copy(hero.nav_rally.center)
assert(not equal(chosen_anchor, carrier_target), "fixture failed to separate center from carrier destination")
gui.signal_handlers["start-cinematic"]()
tick()
gui.signal_handlers["end-cinematic"]()
wait_request()
assert(state.route and equal(state.anchor, chosen_anchor), "unmoved hero's patrol center drifted to the carrier placeholder after cinematic")
print("PASS: no-relocation cinematic preserves the commanded patrol center")

-- Phase 2 applies terrain/relocation before emitting start-cinematic. A
-- replacement rally must also survive when native movement consumes it in
-- that same simulation step, before the plugin observes the GUI lock.
local next_center
for _, point in ipairs(state.route.landings or state.route.targets) do
	if (point.x - state.anchor.x)^2 + (point.y - state.anchor.y)^2 > 1600 then
		next_center = copy(point); break
	end
end
assert(next_center, "fixture needs a second legal native relocation")
local next_rally = copy(next_center)
hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = next_rally, copy(next_center), false
hero.pos = copy(next_center)
gui.signal_handlers["start-cinematic"]()
tick()
assert(hero.nav_rally.pos == next_rally and not hero.nav_rally.new, "already consumed stage rally was overwritten")
gui.signal_handlers["end-cinematic"]()
wait_request()
assert(state.route and equal(state.anchor, next_center), "pre-cinematic native relocation was ignored")
print("PASS: phase-2 ordering retains a replacement rally consumed before the cinematic lock, including an unmounted hero")

local Rest = require("mods.illiana_patrol.rest")
hero.health.hp = 200
-- The preceding ordinary movement explicitly selected flight. Start this
-- legacy recovery scenario with automatic recovery enabled again.
state.rest_suppressed = nil
Rest.request(M, hero, state, next_center)
assert(state.recovering and not state.route)
gui.signal_handlers["start-cinematic"]()
tick()
assert(state.cinematic_rest and not state.recovering and not state.reservations)
local rest_relocation = copy(chosen_anchor)
hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = copy(rest_relocation), copy(rest_relocation), false
hero.pos = copy(rest_relocation)
gui.signal_handlers["end-cinematic"]()
tick()
assert(state.recovering and equal(state.rest_anchor, rest_relocation) and not state.route,
	"story relocation restarted flight before healing completed")
print("PASS: cinematic migration preserves recovery intent and adopts the new legal healing point")

gui.signal_handlers["start-cinematic"]()
tick()
assert(not state.recovering and not state.reservations)
hero.health.hp = hero.health.hp_max
gui.signal_handlers["end-cinematic"]()
wait_request()
assert(state.route and not state.recovering and equal(state.defense_anchor, rest_relocation),
	"native full healing in cinematic retained a needless recovery window")

state.rest_suppressed = true
state.defense_anchor = copy(next_center)
local held_defense = copy(state.defense_anchor)
gui.signal_handlers["start-cinematic"]()
tick()
hero.health.hp = hero.health.hp_max
gui.signal_handlers["end-cinematic"]()
wait_request()
hero.health.hp = 200
tick()
assert(state.rest_suppressed and not state.recovering, "cinematic rearmed a manually cancelled recovery")
assert(equal(state.defense_anchor, held_defense), "unmoved cinematic replaced the saved defense point with the patrol center")
print("PASS: native cinematic full healing resumes flight, preserves manual suppression and updates the defense point")
