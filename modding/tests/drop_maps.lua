package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
require("klua.table")
local Level = dofile("modding/tests/real_level.lua")
local Drop = require("mods.illiana_patrol.drop")
local Road = require("mods.illiana_patrol.road")
for _, number in ipairs({ 14, 15 }) do
	local paths = Level.load(number)
	local owner = { paths = paths }
	local hero = { nav_grid = { valid_terrains = TERRAIN_LAND }, dragon = { pos = {} } }
	local checked = 0
	for pi, lanes in ipairs(paths.paths) do
		for ni = 20, #lanes[1] - 20, 40 do
			if paths:is_node_valid(pi, ni, NF_RALLY) then
				local base = lanes[1][ni]
				for _, dy in ipairs({ -60, 60 }) do
					hero.dragon.pos = { x = base.x, y = base.y + dy }
					local point = Drop.ground_point(owner, hero)
					if point then
						assert(Road.landable(hero, point, paths), "human placement selected illegal map terrain")
						assert(hero.dragon.pos.x == base.x and hero.dragon.pos.y == base.y + dy,
							"legal ground projection moved the dragon")
						checked = checked + 1
					end
				end
			end
		end
	end
	assert(checked > 12, "too few real-map ground projections")
	print(string.format("PASS: level %d, %d nearby legal human placements without dragon movement or enemy scoring", number, checked))
end
