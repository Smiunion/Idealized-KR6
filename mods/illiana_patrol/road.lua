local bit = require("bit")
local Road = {}

function Road.lanes(config)
	local count = math.max(3, math.min(17, math.floor(config.road_width_samples or 9)))
	if count % 2 == 0 then count = count + 1 end
	local lanes = { 0 }
	for i = 1, (count - 1) / 2 do
		local lane = i * 2 / (count - 1)
		lanes[#lanes + 1], lanes[#lanes + 2] = -lane, lane
	end
	return lanes
end

function Road.walkable(hero, pos)
	local grid = package.loaded.grid_db
	if not hero or not hero.nav_grid or not grid or not grid.cell_type then return false end
	local terrain = grid:cell_type(pos.x, pos.y)
	local allowed = hero.nav_grid.valid_terrains_dest or hero.nav_grid.valid_terrains
	return terrain and allowed and bit.band(terrain, TERRAIN_NOWALK) == 0 and
		bit.band(terrain, allowed) ~= 0 and bit.band(terrain, bit.bnot(allowed)) == 0
end

local function cross_section(paths, pi, ni)
	local center = paths:node_pos(pi, 1, ni)
	local left, right = paths:node_pos(pi, 2, ni), paths:node_pos(pi, 3, ni)
	local dx, dy = left.x - right.x, left.y - right.y
	local span = math.sqrt(dx * dx + dy * dy)
	local width = paths.path_width and paths:path_width(pi, 1, ni) or span / 2
	if span < 0.001 then
		local before = paths:node_pos(pi, 1, math.max(1, ni - 1)) or center
		local after = paths:node_pos(pi, 1, ni + 1) or center
		dx, dy = -(after.y - before.y), after.x - before.x
		span = math.sqrt(dx * dx + dy * dy)
	end
	return center, dx / math.max(0.001, span), dy / math.max(0.001, span), width
end

function Road.point(paths, pi, ni, lane, config, accept)
	local center, dx, dy, width = cross_section(paths, pi, ni)
	local offset = width * math.max(0, math.min(0.95, config.road_width_fraction or 0.9)) * lane
	for attempt = 0, 5 do
		local scale = attempt == 5 and 0 or 1 - attempt / 5
		local point = { x = center.x, y = center.y }
		point.x, point.y = point.x + dx * offset * scale, point.y + dy * offset * scale
		if not accept or accept(point) then return point end
	end
	return nil
end

function Road.candidates(paths, pi, ni, config, accept)
	local points, seen = {}, {}
	for _, lane in ipairs(Road.lanes(config)) do
		local pos = Road.point(paths, pi, ni, lane, config, accept)
		if pos then
			local key = string.format("%.2f,%.2f", pos.x, pos.y)
			if not seen[key] then points[#points + 1], seen[key] = pos, true end
		end
	end
	return points
end

function Road.landable(hero, pos, paths)
	return Road.walkable(hero, pos) and (not paths.valid_node_nearby or
		paths:valid_node_nearby(pos.x, pos.y, nil, NF_RALLY))
end

-- Landing uses the full legal cross section, independently of flight lanes.
-- Search inward at blocked terrain, then refine the outer valid boundary.
function Road.landing_candidates(paths, pi, ni, config, accept)
	local center, dx, dy, width = cross_section(paths, pi, ni)
	local points, seen = {}, {}
	local function point(offset)
		return { x = center.x + dx * offset, y = center.y + dy * offset,
			pi = pi, ni = ni, lateral = offset / math.max(width, 0.001) }
	end
	local function valid(pos)
		return (not accept or accept(pos)) and (not paths.valid_node_nearby or
			paths:valid_node_nearby(pos.x, pos.y, nil, NF_RALLY))
	end
	local function add(pos)
		local key = string.format("%.2f,%.2f", pos.x, pos.y)
		if not seen[key] then points[#points + 1], seen[key] = pos, true end
	end
	local inset, step = math.max(0.1, config.landing_edge_inset), math.max(0.25, config.landing_edge_step)
	for _, side in ipairs({ -1, 1 }) do
		local outer = math.max(0, width - inset)
		for offset = outer, 0, -step do
			local pos = point(side * offset)
			if valid(pos) then
				if offset < outer then
					local lo, hi = offset, math.min(outer, offset + step)
					for _ = 1, 5 do
						local mid = (lo + hi) / 2
						if valid(point(side * mid)) then lo = mid else hi = mid end
					end
					pos = point(side * math.max(offset, lo - inset))
				end
				pos.edge, pos.side = true, side
				add(pos)
				break
			end
		end
	end
	for _, pos in ipairs(Road.candidates(paths, pi, ni, config, valid)) do
		pos.pi, pos.ni = pi, ni
		pos.lateral = ((pos.x - center.x) * dx + (pos.y - center.y) * dy) / math.max(width, 0.001)
		add(pos)
	end
	return points
end

function Road.segment_valid(a, b, accept)
	if not accept then return true end
	local dx, dy = b.x - a.x, b.y - a.y
	local steps = math.max(1, math.ceil(math.sqrt(dx * dx + dy * dy) / 4))
	for i = 0, steps do
		if not accept({ x = a.x + dx * i / steps, y = a.y + dy * i / steps }) then return false end
	end
	return true
end

return Road
