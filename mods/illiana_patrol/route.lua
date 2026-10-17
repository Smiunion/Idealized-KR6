local Road = require("mods.illiana_patrol.road")
local Route = {}
Route.__index = Route

local function distance(a, b)
	local dx, dy = a.x - b.x, a.y - b.y
	return math.sqrt(dx * dx + dy * dy)
end

function Route.build(paths, anchor, config, flags, options)
	options = options or {}
	local nearest = paths:nearest_nodes(anchor.x, anchor.y, nil, { 1 }, true, flags)[1]
	if not nearest then
		return nil
	end

	local pi, spi, center = nearest[1], nearest[2], nearest[3]
	local first, last = center, center
	for _, direction in ipairs({ -1, 1 }) do
		local ni, length = center, 0
		while paths:is_node_valid(pi, ni + direction, flags) do
			local segment = distance(paths:node_pos(pi, spi, ni), paths:node_pos(pi, spi, ni + direction))
			if length + segment > config.patrol_radius then
				break
			end
			length = length + segment
			ni = ni + direction
		end
		if direction < 0 then first = ni else last = ni end
	end

	local best, best_score, catalog = nil, nil, {}
	for _, lane in ipairs(Road.lanes(config)) do
		local middle = Road.point(paths, pi, center, lane, config, options.accept)
		local points, lengths, length = middle and { middle } or {}, { 0 }, 0
		local lane_first, lane_last = center, center
		if middle then
			-- Grow from the selected center and stop each end at the first terrain
			-- barrier. A distant blocked node must not discard the usable middle.
			for _, direction in ipairs({ -1, 1 }) do
				local previous = middle
				for ni = center + direction, direction < 0 and first or last, direction do
					local point = Road.point(paths, pi, ni, lane, config, options.accept)
					if not point or not Road.segment_valid(previous, point, options.accept) then break end
					if distance(previous, point) > 0.001 then
						if direction < 0 then table.insert(points, 1, point) else points[#points + 1] = point end
					end
					if direction < 0 then lane_first = ni else lane_last = ni end
					previous = point
				end
			end
		end
		for i = 2, #points do
			length = length + distance(points[i - 1], points[i])
			lengths[i] = length
		end
		if length >= config.minimum_path_length then
			local route = setmetatable({
				pi = pi, first = lane_first, last = lane_last, flags = flags, lane = lane,
				kind = "road", key = "road:" .. pi .. ":" .. lane,
				points = points, lengths = lengths, length = length, direction = 1
			}, Route)
			local score = options.score and options.score(route) or -distance(anchor, route:sample(route:project(anchor)))
			if not best_score or score > best_score + 0.00001 then best, best_score = route, score end
			catalog[#catalog + 1] = route
		end
		if options.checkpoint then options.checkpoint() end
	end
	if best then
		for _, route in ipairs(catalog) do route.catalog = catalog end
	end
	return best
end

function Route:copy()
	local route = {}
	for key, value in pairs(self) do route[key] = value end
	route.offset, route.joining = nil, nil
	return setmetatable(route, Route)
end

function Route:valid(paths)
	if self.closed then
		for _, point in ipairs(self.targets) do
			if not paths:is_node_valid(point.pi, point.ni, self.flags) or
				(self.landing_accept and not self.landing_accept(point)) then return false end
		end
		return true
	end
	for ni = self.first, self.last do
		if not paths:is_node_valid(self.pi, ni, self.flags) then return false end
	end
	return true
end

function Route:sample(offset)
	offset = math.max(0, math.min(self.length, offset))
	for i = 2, #self.points do
		if offset <= self.lengths[i] then
			local a, b = self.points[i - 1], self.points[i]
			local ratio = (offset - self.lengths[i - 1]) / (self.lengths[i] - self.lengths[i - 1])
			return { x = a.x + (b.x - a.x) * ratio, y = a.y + (b.y - a.y) * ratio }
		end
	end
	return self.points[#self.points]
end

function Route:project(pos)
	local best_distance, best_offset = math.huge, 0
	for i = 2, #self.points do
		local a, b = self.points[i - 1], self.points[i]
		local dx, dy = b.x - a.x, b.y - a.y
		local ratio = math.max(0, math.min(1, ((pos.x - a.x) * dx + (pos.y - a.y) * dy) / (dx * dx + dy * dy)))
		local point = { x = a.x + ratio * dx, y = a.y + ratio * dy }
		local d = distance(pos, point)
		if d < best_distance then
			best_distance = d
			best_offset = self.lengths[i - 1] + ratio * (self.lengths[i] - self.lengths[i - 1])
		end
	end
	return best_offset
end

function Route.towards(pos, target, travel)
	local d = distance(pos, target)
	local ratio = d > 0 and math.min(1, travel / d) or 0
	return { x = pos.x + (target.x - pos.x) * ratio, y = pos.y + (target.y - pos.y) * ratio }
end

function Route:advance(pos, travel)
	if self.hover_pos then return Route.towards(pos, self.hover_pos, travel) end
	if not self.offset then
		self.offset = self:project(pos)
		self.joining = true
		if not self.closed then self.direction = self.offset > self.length / 2 and -1 or 1 end
	end
	if self.joining then
		local target = self:sample(self.offset)
		local d = distance(pos, target)
		if d > travel and d > 0 then
			return { x = pos.x + (target.x - pos.x) * travel / d, y = pos.y + (target.y - pos.y) * travel / d }
		end
		travel = travel - d
		self.joining = false
	end
	if self.closed then
		self.offset = (self.offset + self.direction * travel) % self.length
		return self:sample(self.offset)
	end
	-- Fold distance into a round trip so even a long frame cannot skip an end.
	local phase = self.direction > 0 and self.offset or 2 * self.length - self.offset
	phase = (phase + travel) % (2 * self.length)
	self.direction = phase < self.length and 1 or -1
	self.offset = phase <= self.length and phase or 2 * self.length - phase
	return self:sample(self.offset)
end

function Route:flight_target(pos)
	local targets = self.targets or self.points
	local farthest, best = targets[1], -1
	for _, point in ipairs(targets) do
		local d = distance(pos, point)
		if d > best then farthest, best = point, d end
	end
	return farthest, best
end

return Route
