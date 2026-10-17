local config = require("mods.illiana_patrol.config")
local Road = require("mods.illiana_patrol.road")
local F = require("mods.illiana_patrol.forecast")
local Defense = {}

local function visible(entity)
	local sprite = entity.render and entity.render.sprites[1]
	return not entity.pending_removal and not (sprite and sprite.hidden)
end

function Defense.contains(zone, pos)
	return ((pos.x - zone.pos.x) / zone.rx)^2 + ((pos.y - zone.pos.y) / zone.ry)^2 <= 1
end

function Defense.zones(owner, store)
	local cache = owner.defense_cache
	local grid = package.loaded.grid_db
	local terrain = grid and grid.grid
	if cache and cache.store == store and cache.terrain == terrain and store.tick_ts < cache.until_ts then return cache.zones end
	local zones, seen = {}, {}
	local images = package.loaded["klove.image_db"]
	local image = images and images.db_atlas and images.db_atlas.defense_point_decal
	-- Use reference coordinates, not screen pixels. The fallback corresponds to
	-- the 220 x 164 UHD decal at half scale until the atlas has been loaded.
	local width = image and image.size and image.size[1] * (image.ref_scale or 1) or 110
	local height = image and image.size and image.size[2] * (image.ref_scale or 1) or 82
	local seals, replacements = {}, {}
	for _, entity in pairs(store.entities or {}) do
		if entity.template_name == "controller_upgrades_alliance" and entity.seal then seals[entity.seal] = true end
	end
	for _, entity in pairs(store.entities or {}) do
		if seals[entity.template_name] and entity.pos and visible(entity) then
			replacements[string.format("%.1f:%.1f", entity.pos.x, entity.pos.y)] = true
		end
	end
	local function add(pos, entity)
		if not pos then return end
		local key = string.format("%.1f:%.1f", pos.x, pos.y)
		if seen[key] then return end
		seen[key] = true
		local zone = { pos = { x = pos.x, y = pos.y }, rx = width / 2 + config.rest_zone_padding,
			ry = height / 2 + config.rest_zone_padding, entity = entity }
		-- Hidden phase exits can remain in locations.exits. Require a nearby
		-- currently active rally path, independently of duplicate editor exit IDs.
		local paths = owner.paths
		local nearest = paths and paths.nearest_nodes and paths:nearest_nodes(pos.x, pos.y, nil, { 1 }, true, NF_RALLY)[1]
		if paths and paths.nearest_nodes and not nearest then return end
		if nearest then
			local node = paths:node_pos(nearest[1], nearest[2], nearest[3])
			if F.distance(node, pos) > math.max(zone.rx, zone.ry) + 42 then return end
		end
		zones[#zones + 1] = zone
	end
	local decals = false
	for _, entity in pairs(store.entities or {}) do
		if entity.template_name == "decal_defend_point5" or entity.template_name == "decal_defend_point" then
			decals = true
			local replaced = entity.pos and replacements[string.format("%.1f:%.1f", entity.pos.x, entity.pos.y)]
			if visible(entity) or replaced and not entity.pending_removal then add(entity.pos, entity) end
		end
	end
	if not decals then
		for _, exit in pairs(store.level and store.level.locations and store.level.locations.exits or {}) do add(exit.pos) end
	end
	table.sort(zones, function(a, b) return a.pos.x == b.pos.x and a.pos.y < b.pos.y or a.pos.x < b.pos.x end)
	owner.defense_cache = { store = store, terrain = terrain, until_ts = store.tick_ts + 0.5, zones = zones }
	return zones
end

function Defense.at(owner, store, pos)
	for _, zone in ipairs(Defense.zones(owner, store)) do if Defense.contains(zone, pos) then return zone end end
end

function Defense.threatened(owner, store, pos, fallback)
	local zones = Defense.zones(owner, store)
	for _, zone in ipairs(zones) do
		if F.inside(pos, zone.pos, math.max(config.defense_radius, zone.rx)) then return true end
	end
	return #zones == 0 and fallback and F.inside(pos, fallback, config.defense_radius) or false
end

function Defense.candidates(owner, hero, store, zone, preferred, checkpoint)
	local result, seen = {}, {}
	local bounds = store.visible_coords
	local function add(pos)
		if not Defense.contains(zone, pos) or not Road.landable(hero, pos, owner.paths) then return end
		if bounds and (pos.x < bounds.left or pos.x > bounds.right or pos.y < bounds.bottom or pos.y > bounds.top) then return end
		local key = string.format("%.1f:%.1f", pos.x, pos.y)
		if not seen[key] then seen[key] = true; result[#result + 1] = { x = pos.x, y = pos.y } end
	end
	if preferred then add(preferred) end
	add(hero.pos)
	add(zone.pos)
	for _, scale in ipairs({ 0.45, 0.8, 0.96 }) do
		for i = 0, 15 do
			if checkpoint and i % 4 == 0 then checkpoint() end
			local angle = i * math.pi / 8
			add({ x = zone.pos.x + math.cos(angle) * zone.rx * scale,
				y = zone.pos.y + math.sin(angle) * zone.ry * scale })
		end
	end
	return result
end

return Defense
