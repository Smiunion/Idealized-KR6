package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local Defense = require("mods.illiana_patrol.defense")
local Road = require("mods.illiana_patrol.road")
local Tactics = require("mods.illiana_patrol.tactics")
local F = require("mods.illiana_patrol.forecast")
local config = require("mods.illiana_patrol.config")
package.loaded["klove.image_db"] = { db_atlas = { defense_point_decal = { size = { 220, 164 }, ref_scale = 0.5 } } }
for _, level in ipairs({ 14, 15, 18 }) do
	local paths, grid, bounds, terrain, data = require("modding.tests.real_level").load(level)
	local store = { tick_ts = 0, visible_coords = bounds, entities = {}, level = { locations = { exits = {} } } }
	for _, entity in ipairs(data.entities_list) do
		if entity.template == "decal_defend_point5" then
			store.entities[#store.entities + 1] = { template_name = entity.template, pos = entity.pos,
				editor = { exit_id = entity["editor.exit_id"] }, render = { sprites = { {} } } }
			store.level.locations.exits[#store.level.locations.exits + 1] = { pos = entity.pos, exit_id = 1 }
		end
	end
	local owner = { store = store, paths = paths }
	local hero = { pos = { x = 512, y = 400 }, nav_grid = { valid_terrains = TERRAIN_LAND } }
	local zones = Defense.zones(owner, store)
	assert(#zones == 2, "multiple map exits with the same ID were merged or lost")
	for _, zone in ipairs(zones) do
		assert(zone.rx == 79 and zone.ry == 65, "healing area did not expand the reference-scaled decal")
		local outer = { x = zone.pos.x + zone.rx - 1, y = zone.pos.y }
		assert(Defense.at(owner, store, outer) == zone and not Defense.contains(zone, { x = zone.pos.x, y = zone.pos.y + zone.ry + 1 }))
		local candidates = Defense.candidates(owner, hero, store, zone)
		assert(#candidates > 0, "real exit area has no legal healing destination")
		for _, pos in ipairs(candidates) do assert(Defense.contains(zone, pos) and Road.landable(hero, pos, paths)) end
		assert(Defense.threatened(owner, store, zone.pos, { x = 0, y = -1000 }), "map defense ignored another exit")
	end
	store.entities[1].render.sprites[1].hidden = true
	store.tick_ts = 1
	assert(#Defense.zones(owner, store) == 1, "hidden stage exit was retained through locations fallback")
	store.entities[3] = { template_name = "controller_upgrades_alliance", seal = "test_seal" }
	store.entities[4] = { template_name = "test_seal", pos = store.entities[1].pos }
	store.tick_ts = 1.5
	assert(#Defense.zones(owner, store) == 2, "upgrade replacement erased an active exit")
	store.entities[3], store.entities[4] = nil, nil
	store.entities[1].render.sprites[1].hidden = false
	store.tick_ts = 2
	assert(#Defense.zones(owner, store) == 2, "reactivated stage exit did not return")
	print(string.format("PASS: map %d two distinct exits, expanded footprint, legal healing points and phase visibility", level))
end

local store = { tick_ts = 1, entities = { { template_name = "decal_defend_point5", pos = { x = 500, y = 0 } } } }
local owner = { store = store, paths = {}, entities = { get_template = function() end } }
local enemies = {}
for i = 1, 3 do enemies[i] = { pos = { x = 500 + i, y = 0 }, health = { hp = 100 }, vis = { flags = 0, bans = 0 } } end
local snapshot = { enemies = enemies, at = function(self, e) return { pos = e.pos } end }
local hero = { timed_attacks = { list = { [2] = { ts = -100, cooldown = 15, max_range = 165, min_targets = 3 } } } }
local stun = Tactics.stun(owner, hero, { anchor = { x = 0, y = 0 }, defense_anchor = { x = 0, y = 0 } }, snapshot, { x = 500, y = 90 }, 0, false, 1)
assert(stun and stun.defenders == 3, "independent stun only guarded the last clicked location")
print("PASS: independent stun protects a real map exit away from the hover anchor")
