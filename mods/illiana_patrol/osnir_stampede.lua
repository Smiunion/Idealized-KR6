local V = require("klua.vector")
local bit = require("bit")
local Stampede = {}

local function trace_lane(paths, cfg, route, lane, start)
	local U, tick = package.loaded.utils, route.tick
	local walker = {
		nav_path = { pi = route.pi, spi = lane, ni = start, dir = -1 },
		pos = paths:node_pos(route.pi, lane, start),
		motion = { max_speed = cfg.unit_speed, speed = { x = 0, y = 0 } }
	}
	-- The native spawn animation asks for a waypoint once before the movement loop.
	if not paths:next_entity_node(walker, tick) then return end
	local distance, next_hit, samples = 0, 0, {}
	for frame = 0, math.ceil(cfg.unit_duration / tick) - 1 do
		local dest = paths:next_entity_node(walker, tick)
		if not dest then break end
		local ni = walker.nav_path.ni - 1
		if route.checked[ni] == nil then
			route.checked[ni] = paths:is_node_valid(route.pi, ni, NF_NO_BACKWARDS)
		end
		if not route.checked[ni] then break end
		local x, y = walker.pos.x, walker.pos.y
		U.set_destination(walker, dest)
		U.walk(walker, tick)
		distance = distance + V.dist(x, y, walker.pos.x, walker.pos.y)
		local elapsed = frame * tick
		if elapsed + 1e-9 >= next_hit then
			samples[#samples + 1] = V.vclone(walker.pos)
			next_hit = elapsed + cfg.attack_cooldown
		end
	end
	if distance + 1e-6 >= cfg.unit_speed * cfg.unit_duration / 2 then return samples end
end

local function cast_route(paths, cfg, origin, tick, state)
	local pi = origin[1]
	local base = origin[3] - cfg.spawn_back_nodes
	local _, lead = paths:find_valid_node(pi, base - cfg.subpath1_lead_nodes, 1, NF_NO_BACKWARDS)
	local _, side = paths:find_valid_node(pi, base, 1, NF_NO_BACKWARDS)
	if not lead or not side then return end
	local route = state and state.stampede_route
	if route and route.paths == paths.paths and route.pi == pi and route.lead == lead and route.side == side
		and route.tick == tick and route.speed == cfg.unit_speed and route.duration == cfg.unit_duration
		and route.interval == cfg.attack_cooldown then
		local unchanged = true
		for ni, valid in pairs(route.checked) do
			if paths:is_node_valid(pi, ni, NF_NO_BACKWARDS) ~= valid then unchanged = false; break end
		end
		if unchanged then return route.lanes end
	end
	route = { paths = paths.paths, pi = pi, lead = lead, side = side, tick = tick, speed = cfg.unit_speed,
		duration = cfg.unit_duration, interval = cfg.attack_cooldown, checked = {}, lanes = {} }
	for lane = 1, 3 do
		local samples = trace_lane(paths, cfg, route, lane, lane == 1 and lead or side)
		if not samples then route.lanes = nil; break end
		route.lanes[lane] = samples
	end
	if state then state.stampede_route = route end
	return route.lanes
end

function Stampede.hits(paths, cfg, origin, store, state)
	local lanes = cast_route(paths, cfg, origin, store.tick_length, state)
	if not lanes then return end
	local hits = {}
	local U = package.loaded.utils
	local x1, y1, x2, y2 = math.huge, math.huge, -math.huge, -math.huge
	for _, samples in ipairs(lanes) do
		for _, p in ipairs(samples) do
			x1, y1, x2, y2 = math.min(x1, p.x), math.min(y1, p.y), math.max(x2, p.x), math.max(y2, p.y)
		end
	end
	local center = { x = (x1+x2)/2, y = (y1+y2)/2 }
	local radius = V.dist(center.x, center.y/0.7, x2, y2/0.7) + cfg.damage_radius
	local enemies = U.find_enemies_in_range(store.entities, center, 0, radius, F_AREA, bit.bor(F_FLYING, F_CLIFF, F_WATER))
	for _, enemy in ipairs(enemies or {}) do
		for _, samples in ipairs(lanes) do
			for _, p in ipairs(samples) do
				if U.is_inside_ellipse(enemy.pos, p, cfg.damage_radius) then
					hits[enemy] = (hits[enemy] or 0) + 1
					break
				end
			end
		end
	end
	return hits
end

return Stampede
