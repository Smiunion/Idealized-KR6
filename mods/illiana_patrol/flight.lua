local bit = require("bit")
local config = require("mods.illiana_patrol.config")
local Road = require("mods.illiana_patrol.road")
local Route = require("mods.illiana_patrol.route")
local Airspace = require("mods.illiana_patrol.airspace")
local Forecast = require("mods.illiana_patrol.forecast")
local Work = require("mods.illiana_patrol.work")
local Flight = {}

-- Path activation and scripted invalid ranges can change without replacing
-- the database. Include their contents instead of caching by table identity.
function Flight.revision(owner, store)
	local grid = package.loaded.grid_db or {}
	local values = { tostring(owner.paths.paths), tostring(store.visible_coords),
		tostring(grid.grid), tostring(grid.ox), tostring(grid.oy) }
	for pi, active in pairs(owner.paths.active_paths or {}) do
		values[#values + 1] = tostring(pi) .. ":" .. tostring(active)
	end
	for pi, ranges in pairs(owner.paths.invalid_ranges or {}) do
		for _, range in ipairs(ranges) do values[#values + 1] = pi .. ":" .. table.concat(range, ",") end
	end
	table.sort(values)
	return table.concat(values, ";")
end

function Flight.options(owner, hero, anchor, store, direction)
	local options, targets = {}, {}
	local origin = { x = hero.pos.x, y = hero.pos.y }
	options.air_accept = Airspace.accept(store and store.visible_coords,
		hero.dragon and hero.dragon.flight_height or 60, config.air_boundary_margin)
	local snapshot
	if hero.nav_grid and package.loaded.grid_db and package.loaded.grid_db.cell_type then
		local bounds = store and store.visible_coords
		-- Routes retain this predicate. A weak reference lets finished levels
		-- release their heroes through the owner's weak-key state table.
		local subject = setmetatable({ hero }, { __mode = "v" })
		options.accept = function(pos)
			if bounds and (pos.x < bounds.left or pos.x > bounds.right or pos.y < bounds.bottom or pos.y > bounds.top) then return false end
			return Road.walkable(subject[1], pos)
		end
	end
	if config.flight_style == "hover" then return options end
	local attack = hero.ranged and hero.ranged.attacks[1]
	if store and attack and attack.max_range then
		snapshot = Forecast.snapshot(owner, store)
		for _, enemy in ipairs(snapshot.enemies) do
			if Forecast.allowed(enemy, attack.vis_flags, attack.vis_bans) then targets[#targets + 1] = enemy end
		end
	end
	options.score = function(route)
		local coverage = 0
		if #targets > 0 then
			local predicted = setmetatable({ points = route.points, lengths = route.lengths, length = route.length, closed = route.closed,
				offset = route:project(origin), joining = true }, Route)
			predicted.direction = direction or (route.closed and 1 or predicted.offset > route.length / 2 and -1 or 1)
			local pos = { x = origin.x, y = origin.y }
			local speed = hero.dragon and hero.dragon.force_motion and hero.dragon.force_motion.max_v or 540
			local dt = config.flight_prediction_horizon / 16
			for i = 0, 16 do
				if i > 0 then pos = predicted:advance(pos, speed * dt) end
				for _, enemy in ipairs(targets) do
					local target = snapshot:at(enemy, dt * i).pos
					local dx, dy = target.x - pos.x, (target.y - pos.y) / 0.7
					local radius2 = dx * dx + dy * dy
					if radius2 <= attack.max_range ^ 2 and (radius2 >= (attack.min_range or 0) ^ 2 or
						bit.band(enemy.vis.flags or 0, F_FLYING or 0) ~= 0) then
						coverage = coverage + 1; break
					end
				end
			end
		end
		local nearest = route:sample(route:project(anchor))
		local dx, dy = nearest.x - anchor.x, nearest.y - anchor.y
		return coverage / 17 - math.sqrt(dx * dx + dy * dy) * 0.001
	end
	return options
end

function Flight.build(owner, hero, anchor, options)
	options = options or Flight.options(owner, hero, anchor, owner.store)
	local route
	if owner.geometry == "curve" then
		route = Airspace.build(owner.paths, anchor, config, NF_RALLY, options)
	end
	route = route or Route.build(owner.paths, anchor, config, NF_RALLY, options)
	if route then
		if config.flight_style == "hover" then
			local point = anchor
			if options.air_accept and not options.air_accept(point) then
				point = route:sample(route:project(anchor))
			end
			if not options.air_accept or options.air_accept(point) then
				route.hover_pos = { x = point.x, y = point.y }
			end
		end
		route.cache_revision = Flight.revision(owner, owner.store or {})
		route.cache_ts = owner.store and owner.store.tick_ts or 0
	end
	return route
end

function Flight.update(owner, hero, state, store)
	if config.flight_style == "hover" or state.route and state.route.hover_pos then state.flight_job = nil; return end
	if state.skill_job or state.skill_plan then return end
	if state.phase ~= "patrol" or state.relocation_target or not state.route or hero.pos ~= hero.dragon.pos then
		state.flight_job = nil
		return
	end
	if not state.flight_job then
		if store.tick_ts < (state.next_lane_check or 0) then return end
		local route = state.route
		local revision = Flight.revision(owner, store)
		state.flight_job = Work.start(function(checkpoint)
			local options = Flight.options(owner, hero, state.anchor, store, route.direction)
			options.checkpoint = checkpoint
			local next_route, score
			if route.catalog and route.cache_revision == revision and
				store.tick_ts - route.cache_ts < config.route_cache_seconds then
				for _, candidate in ipairs(route.catalog) do
					local value = options.score(candidate)
					if not score or value > score then next_route, score = candidate, value end
					checkpoint()
				end
				next_route = next_route and next_route:copy()
				if next_route then next_route.cache_revision, next_route.cache_ts = revision, route.cache_ts end
			else
				next_route = Flight.build(owner, hero, state.anchor, options)
				score = next_route and options.score(next_route)
			end
			return { route = next_route, options = options, score = score, previous_score = options.score(route) }
		end)
	end
	local done, result = Work.step(owner, store, state.flight_job)
	if not done then return end
	state.flight_job = nil
	state.next_lane_check = store.tick_ts + config.lane_check_interval
	if not result or not result.route then return end
	local next_route, options = result.route, result.options
	state.route.catalog = next_route.catalog
	state.route.cache_revision, state.route.cache_ts = next_route.cache_revision, next_route.cache_ts
	if next_route.key == state.route.key then
		return
	elseif result.score > result.previous_score + config.lane_switch_margin and next_route:valid(owner.paths) then
		next_route.offset = next_route:project(hero.pos)
		local accept = next_route.closed and options.air_accept or options.accept
		if not Road.segment_valid(hero.pos, next_route:sample(next_route.offset), accept) then return end
		next_route.joining, next_route.direction = true, state.route.direction
		state.route = next_route
	end
end

return Flight
