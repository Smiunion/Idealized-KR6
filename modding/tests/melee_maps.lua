package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Level = require("modding.tests.real_level")
local Airspace = require("mods.illiana_patrol.airspace")
local Road = require("mods.illiana_patrol.road")
local Planner = require("mods.illiana_patrol.planner")
local Melee = require("mods.illiana_patrol.melee")
local F = require("mods.illiana_patrol.forecast")
local config = require("mods.illiana_patrol.config")
for _, level in ipairs({ 14, 15 }) do
	local paths = Level.load(level)
	local anchor = level == 14 and { x = 461, y = 356 } or { x = 508, y = 465 }
	local hero = { pos = anchor, melee = { range = 72 }, nav_grid = { valid_terrains = TERRAIN_LAND },
		timed_attacks = { list = { {}, { disabled = true }, { disabled = true } } },
		dragon = { pos = anchor, force_motion = { max_v = 540 }, offset = { x = 10, y = 0 },
			ranged = { attacks = { {}, { ts = -100, cooldown = 12, bullet = "mark", min_targets = 3, max_range = 165 } } } } }
	local store = { tick_ts = 10, tick_length = 1 / 30, entities = {} }
	local nearest = paths:nearest_nodes(anchor.x, anchor.y)[1]
	for i = 1, 3 do
		local ni = math.max(paths:get_visible_start_node(nearest[1]), nearest[3] - i * 2 - 2)
		store.entities[i] = { enemy = {}, health = { hp = 1000 }, unit = {}, vis = { flags = 0, bans = 0 },
			pos = paths:node_pos(nearest[1], 1, ni), nav_path = { pi = nearest[1], spi = 1, ni = ni } }
	end
	local owner = { paths = paths, store = store, entities = {
		filter_iter = function(self, entities) return pairs(entities) end,
		get_template = function() return { bullet = { damage_min = 75, damage_max = 105, damage_type = DAMAGE_TRUE }, max_bounces = 2 } end
	} }
	local scan = assert(Airspace.scan(paths, anchor, config, NF_RALLY, function(pos) return Road.walkable(hero, pos) end))
	local state = { anchor = anchor, route = { landings = scan.landings } }
	local plan = assert(Planner.select(owner, hero, state, store), "map " .. level .. " found no safe mark point")
	local safe, clearance = Melee.assess(hero, plan.pos, F.snapshot(owner, store), 2)
	assert(safe and clearance > 0 and Road.landable(hero, plan.pos, paths))
	assert(Planner.validate(owner, hero, state, store, plan))
	print(string.format("PASS: map %d native roads, mark landing (%.1f, %.1f), melee clearance %.1f, fresh validation passed",
		level, plan.pos.x, plan.pos.y, clearance))
	hero.pos, hero.motion = plan.pos, { max_speed = 70 }
	hero.dragon.pos = { x = plan.pos.x + 10, y = plan.pos.y }
	store.entities[1].pos = { x = plan.pos.x - 10, y = plan.pos.y }
	local point = assert(require("mods.illiana_patrol.kite").point(owner, hero, F.snapshot(owner, store)),
		"no legal local walking point on map " .. level)
	assert(Road.landable(hero, point, paths) and Road.segment_valid(hero.pos, point, function(pos) return Road.walkable(hero, pos) end))
	print(string.format("PASS: map %d local kite step follows connected walkable ground to (%.1f, %.1f)", level, point.x, point.y))
end
