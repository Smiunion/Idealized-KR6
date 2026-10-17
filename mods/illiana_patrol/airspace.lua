local Road = require("mods.illiana_patrol.road")
local Route = require("mods.illiana_patrol.route")
local Airspace = {}

local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

-- Terrain flags describe landing, not air collisions. The native carrier can
-- cross water and scenery; keep its ground projection and sprite on the map.
function Airspace.accept(bounds, height, margin)
	if not bounds then return nil end
	return function(pos)
		return pos.x >= bounds.left + margin and pos.x <= bounds.right - margin and
			pos.y >= bounds.bottom + margin and pos.y <= bounds.top - height - margin
	end
end

function Airspace.scan(paths, anchor, config, flags, accept, checkpoint)
	if not paths.paths or not accept then return nil end
	local landings, seen = {}, {}
	local radius = math.max(config.patrol_radius, config.landing_search_radius)
	local ids = {}
	for pi in pairs(paths.paths) do ids[#ids + 1] = pi end
	table.sort(ids)
	for _, pi in ipairs(ids) do
		local nodes = paths.paths[pi][1]
		for ni = 1, #nodes, 2 do
			if paths:is_node_valid(pi, ni, flags) and distance(nodes[ni], anchor) <= radius + 42 then
				for _, point in ipairs(Road.landing_candidates(paths, pi, ni, config, accept)) do
					local key = string.format("%.1f,%.1f", point.x, point.y)
					if distance(point, anchor) <= radius and not seen[key] then
						point.pi, point.ni = pi, ni
						landings[#landings + 1], seen[key] = point, true
					end
				end
			end
			if checkpoint then checkpoint() end
		end
	end
	if #landings < 2 then return nil end
	local function farthest(origin)
		local best, span = landings[1], -1
		for _, point in ipairs(landings) do
			local d = distance(origin, point)
			if d > span then best, span = point, d end
		end
		return best, span
	end
	local a = farthest(landings[1])
	local b, span = farthest(a)
	if span < config.minimum_path_length then return nil end
	return { landings = landings, targets = { a, b } }
end

local function ellipse(center, major, minor, angle, accept, step)
	local points, lengths, length = {}, { 0 }, 0
	local count = math.max(48, math.ceil(2 * math.pi * major / step))
	local ca, sa = math.cos(angle), math.sin(angle)
	for i = 0, count do
		local t = 2 * math.pi * (i % count) / count
		local x, y = major * math.cos(t), minor * math.sin(t)
		local point = { x = center.x + x * ca - y * sa, y = center.y + x * sa + y * ca }
		if not accept(point) then return nil end
		points[#points + 1] = point
		if i > 0 then
			length = length + distance(points[i], point)
			lengths[i + 1] = length
		end
	end
	return setmetatable({ points = points, lengths = lengths, length = length, closed = true,
		direction = 1, kind = "curve" }, Route)
end

local function hover(paths, anchor, config, flags, options)
	if not paths.paths or not options.air_accept(anchor) or options.accept and not options.accept(anchor) then return nil end
	local nearest = paths:nearest_nodes(anchor.x, anchor.y, nil, { 1 }, true, flags)[1]
	if not nearest then return nil end
	local pi, center = nearest[1], nearest[3]
	local targets = {}
	for _, direction in ipairs({ -1, 1 }) do
		local ni, length = center, 0
		local previous = paths:node_pos(pi, 1, ni)
		local selected
		while previous and paths:is_node_valid(pi, ni, flags) do
			if not options.accept or options.accept(previous) then
				selected = { x = previous.x, y = previous.y, pi = pi, ni = ni }
			end
			if not paths:is_node_valid(pi, ni + direction, flags) then break end
			local point = paths:node_pos(pi, 1, ni + direction)
			length = length + distance(previous, point)
			if length > config.patrol_radius then break end
			ni, previous = ni + direction, point
		end
		if not selected then return nil end
		targets[#targets + 1] = selected
	end
	local span = distance(targets[1], targets[2])
	if span < config.minimum_path_length then return nil end
	-- Two valid remote rally targets keep the native carrier airborne. Hover
	-- needs neither an ellipse catalogue nor enemy coverage scoring to move.
	return setmetatable({ kind = "hover", key = "hover:" .. pi .. ":" .. center,
		closed = true, hover_pos = { x = anchor.x, y = anchor.y }, flags = flags,
		targets = targets, points = targets, lengths = { 0, span }, length = span,
		landing_accept = options.accept, pending_landings = true }, Route)
end

function Airspace.build(paths, anchor, config, flags, options)
	if not options.air_accept then return nil end
	if config.flight_style == "hover" then
		local route = hover(paths, anchor, config, flags, options)
		if route then return route end
	end
	local scan = Airspace.scan(paths, anchor, config, flags, options.accept, options.checkpoint)
	if not scan then return nil end
	local centers = { anchor }
	-- Add a center towards the nearby road population. It can sit between roads.
	local mean = { x = 0, y = 0 }
	for _, point in ipairs(scan.landings) do mean.x, mean.y = mean.x + point.x, mean.y + point.y end
	mean.x, mean.y = mean.x / #scan.landings, mean.y / #scan.landings
	local d = distance(mean, anchor)
	if d > 12 then
		local scale = math.min(0.5, 50 / d)
		centers[#centers + 1] = { x = anchor.x + (mean.x - anchor.x) * scale, y = anchor.y + (mean.y - anchor.y) * scale }
	end
	local function accept(pos)
		return distance(pos, anchor) <= config.patrol_radius and options.air_accept(pos)
	end
	local best, best_score, catalog = nil, nil, {}
	for ci, center in ipairs(centers) do
		for si, scale in ipairs({ 0.45, 0.65, 0.85 }) do
			for ai = 0, 3 do
				for ri, ratio in ipairs({ 0.55, 0.85 }) do
					local major = config.patrol_radius * scale
					local route = ellipse(center, major, major * ratio, ai * math.pi / 4, accept, config.curve_sample_step)
					if route and route.length >= config.minimum_path_length then
						route.flags, route.landings, route.targets = flags, scan.landings, scan.targets
						route.landing_accept = options.accept
						route.key = string.format("curve:%d:%d:%d:%d", ci, si, ai, ri)
						local score = options.score and options.score(route) or -distance(anchor, route:sample(route:project(anchor)))
						if not best_score or score > best_score + 0.00001 then best, best_score = route, score end
						catalog[#catalog + 1] = route
					end
					if options.checkpoint then options.checkpoint() end
				end
			end
		end
	end
	if best then
		for _, route in ipairs(catalog) do route.catalog = catalog end
	end
	return best
end

return Airspace
