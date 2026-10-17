local bit = require("bit")
local Forecast = {}

function Forecast.distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + (a.y - b.y) ^ 2)
end

function Forecast.inside(a, b, radius)
	return (a.x - b.x) ^ 2 + ((a.y - b.y) / 0.7) ^ 2 <= radius * radius
end

function Forecast.position(paths, enemy, seconds)
	local pos = { x = enemy.pos.x, y = enemy.pos.y }
	local nav, motion = enemy.nav_path, enemy.motion or {}
	local speed = motion.speed or { x = 0, y = 0 }
	local magnitude = math.sqrt(speed.x ^ 2 + speed.y ^ 2)
	if seconds <= 0 or magnitude < 0.001 or (enemy.unit and enemy.unit.is_stunned) or
		(enemy.enemy and enemy.enemy.blockers and #enemy.enemy.blockers > 0) then
		return pos, nav and nav.pi, nav and nav.ni
	end
	if not nav or not paths.path or motion.forced_waypoint then
		return { x = pos.x + speed.x * seconds, y = pos.y + speed.y * seconds }, nav and nav.pi, nav and nav.ni
	end
	local pi, spi, ni, direction = nav.pi, nav.spi or 1, nav.ni, nav.dir or 1
	local remaining = magnitude * seconds
	for _ = 1, 512 do
		local path = paths:path(pi, spi)
		local next_node = path and path[ni + direction]
		if not next_node then
			local connection = direction > 0 and paths.path_connections and paths.path_connections[pi]
			if not connection then return pos, pi, ni end
			local next_path = paths:nearest_nodes(pos.x, pos.y, { connection }, { spi })[1]
			if not next_path then return pos, pi, ni end
			pi, spi, ni = next_path[1], next_path[2], next_path[3]
		else
			local distance = Forecast.distance(pos, next_node)
			if distance > remaining then
				pos.x = pos.x + (next_node.x - pos.x) * remaining / distance
				pos.y = pos.y + (next_node.y - pos.y) * remaining / distance
				return pos, pi, ni
			end
			pos, ni, remaining = { x = next_node.x, y = next_node.y }, ni + direction, remaining - distance
			if remaining <= 0 then return pos, pi, ni end
		end
	end
	return pos, pi, ni
end

function Forecast.snapshot(owner, store)
	local snapshot = { enemies = {}, projectiles = {}, cache = {}, origins = {}, paths = owner.paths,
		entities = store.entities }
	for _, entity in pairs(store.entities) do
		local bullet = entity.bullet
		local source = bullet and store.entities[bullet.source_id]
		if bullet and not entity.pending_removal and source and source.enemy then
			snapshot.projectiles[#snapshot.projectiles + 1] = entity
		end
	end
	for _, enemy in owner.entities:filter_iter(store.entities, "enemy", "nav_path") do
		if enemy.enemy and enemy.pos and enemy.health and not enemy.health.dead and not enemy.pending_removal and
			enemy.vis and owner.paths:is_node_valid(enemy.nav_path.pi, enemy.nav_path.ni) then
			snapshot.enemies[#snapshot.enemies + 1] = enemy
			local nav, motion = enemy.nav_path, enemy.motion or {}
			local speed = motion.speed or { x = 0, y = 0 }
			snapshot.origins[enemy] = {
				pos = { x = enemy.pos.x, y = enemy.pos.y },
				nav_path = { pi = nav.pi, spi = nav.spi, ni = nav.ni, dir = nav.dir },
				motion = { speed = { x = speed.x, y = speed.y }, forced_waypoint = motion.forced_waypoint },
				unit = { is_stunned = enemy.unit and enemy.unit.is_stunned },
				enemy = { blockers = enemy.enemy.blockers and #enemy.enemy.blockers > 0 and { true } or nil }
			}
		end
	end
	function snapshot:at(enemy, seconds)
		local bucket = math.floor(math.max(0, seconds) * 5 + 0.5)
		local cache = self.cache[enemy]
		if not cache then cache = {}; self.cache[enemy] = cache end
		if not cache[bucket] then
			local pos, pi, ni = Forecast.position(self.paths, self.origins[enemy] or enemy, bucket / 5)
			cache[bucket] = { pos = pos, pi = pi, ni = ni }
		end
		return cache[bucket]
	end
	return snapshot
end

function Forecast.allowed(enemy, flags, bans)
	return bit.band(enemy.vis.flags or 0, bans or 0) == 0 and bit.band(enemy.vis.bans or 0, flags or 0) == 0
end

function Forecast.remaining(attack, now)
	if not attack or attack.disabled or type(attack.ts) ~= "number" or type(attack.cooldown) ~= "number" then return math.huge end
	return math.max(0, attack.cooldown - (now - attack.ts))
end

return Forecast
