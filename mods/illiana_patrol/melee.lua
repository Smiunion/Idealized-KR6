local F = require("mods.illiana_patrol.forecast")
local config = require("mods.illiana_patrol.config")
local bit = require("bit")
local Melee = {}

local function radius(value)
	if value == nil then return 0 end
	if type(value) == "number" and value >= 0 then return value end
	if type(value) == "table" then
		local maximum
		for key, item in pairs(value) do
			if type(key) == "number" then
				if type(item) ~= "number" or item < 0 then return math.huge end
				maximum = math.max(maximum or 0, item)
			end
		end
		if maximum then return maximum end
	end
	return math.huge
end

local function held_by_other(hero, enemy, snapshot)
	-- The native hero picker excludes an occupied enemy only when max_blockers
	-- is set. An unlimited enemy can still enlist the hero as another blocker.
	if not enemy.enemy.max_blockers then return false end
	local held = false
	for _, id in ipairs(enemy.enemy.blockers or {}) do
		if id == hero.id then return false end
		local blocker = snapshot.entities and snapshot.entities[id]
		if blocker and blocker.health and not blocker.health.dead and (blocker.health.hp or 1) > 0 and
			not blocker.pending_removal then held = true end
	end
	return held
end

local function area_radius(hero, enemy)
	local maximum = 0
	for _, attack in pairs(enemy.melee and enemy.melee.attacks or {}) do
		-- Riding temporarily sets the hero's bans to F_ALL. That immunity ends
		-- on landing, so only the attack's explicit hero exclusion is permanent.
		if not attack.disabled and attack.type == "area" and
			bit.band(attack.vis_bans or 0, F_HERO) == 0 then
			local offset = attack.hit_offset or { x = 0, y = 0 }
			maximum = math.max(maximum, radius(attack.damage_radius) +
				math.sqrt(offset.x ^ 2 + (offset.y / 0.7) ^ 2))
		end
	end
	return maximum
end

local function distance(a, b)
	return math.sqrt((a.x - b.x) ^ 2 + ((a.y - b.y) / 0.7) ^ 2)
end

-- Only contact and melee splash are screened here. Ranged targeting belongs
-- to its own policy; a distant archer must not veto every legal road edge.
function Melee.assess(hero, pos, snapshot, until_time, from_time, rally, after_unblock)
	if not config.landing_melee_safety then return true, math.huge end
	local margin = config.landing_margin
	local contact_radius = radius(hero.melee and hero.melee.range or 72) + margin
	local clearance = math.huge
	for _, enemy in ipairs(snapshot.enemies) do
		if snapshot.checkpoint then snapshot.checkpoint() end
		if not after_unblock and hero.soldier and hero.soldier.target_id == enemy.id then
			for _, id in ipairs(enemy.enemy.blockers or {}) do
				if id == hero.id then return false, -math.huge end
			end
		end
		local contact = F.allowed(enemy, F_BLOCK, F_CLIFF) and not held_by_other(hero, enemy, snapshot) and
			(not hero.melee or not hero.melee.fn_can_pick or hero.melee.fn_can_pick(hero, enemy))
		local area = area_radius(hero, enemy)
		if contact or area > 0 then
			local speed = enemy.motion and enemy.motion.speed or { x = 0, y = 0 }
			local padding = math.sqrt(speed.x ^ 2 + (speed.y / 0.7) ^ 2) * 0.2
			for step = math.floor((from_time or 0) * 5), math.ceil(until_time * 5) do
				local predicted = snapshot:at(enemy, step / 5).pos
				if contact then
					local grid = package.loaded.grid_db
					local terrain = grid and grid.cell_type and grid:cell_type(predicted.x, predicted.y) or 0
					if bit.band(terrain or 0, TERRAIN_NOWALK) == 0 then
						clearance = math.min(clearance, distance(predicted, rally or pos) - contact_radius - padding)
					end
				end
				if area > 0 then clearance = math.min(clearance, distance(predicted, pos) - area - margin - padding) end
				if clearance <= 0 then return false, clearance end
			end
		end
	end
	return true, clearance
end

function Melee.bonus(clearance)
	return math.min(40, math.max(0, clearance)) * config.landing_melee_clearance_weight
end

return Melee
