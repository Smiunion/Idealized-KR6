local config = require("mods.illiana_patrol.config")
local F = require("mods.illiana_patrol.forecast")
local Economy = require("mods.illiana_patrol.economy")
local Embers = {}

-- Every native fire spawn creates an aura; randomness changes its road node.
-- Integrate all possible node offsets, then discount the expected contribution
-- because a three-second movement forecast cannot account for future blockers.
function Embers.add(owner, hero, snapshot, pi, ni, at, sequence, ledger)
	local attack = hero.dragon.timed_attacks.list[2]
	local template = Economy.template(owner, attack.decal_fire_ground_aura)
	local aura = template and template.aura
	if not aura or not aura.damage_min or not aura.radius or not aura.duration or not aura.cycle_time then return end
	local bucket = math.floor(at * 5 + 0.5)
	local key = string.format("%d:%d:%d:%d", pi, ni, bucket, sequence % 2)
	snapshot.embers = snapshot.embers or {}
	local contribution = snapshot.embers[key]
	if not contribution then
		contribution = {}
		local radius, spread = aura.radius, math.max(0, math.floor(attack.random_for_node or 4))
		local first, last = sequence % 2 == 0 and 1 or 2, sequence % 2 == 0 and 1 or 3
		local points = {}
		for spi = first, last do
			for offset = -spread, spread do points[#points + 1] = owner.paths:node_pos(pi, spi, ni + offset) end
		end
		local min_x, max_x, min_y, max_y = math.huge, -math.huge, math.huge, -math.huge
		for _, point in ipairs(points) do
			min_x, max_x = math.min(min_x, point.x), math.max(max_x, point.x)
			min_y, max_y = math.min(min_y, point.y), math.max(max_y, point.y)
		end
		local interval = math.max(0.5, aura.cycle_time)
		local ticks = math.ceil(aura.duration / interval)
		for tick = 1, ticks do
			local dt = math.min(interval, aura.duration - (tick - 1) * interval)
			for index, enemy in ipairs(snapshot.enemies) do
				if index % 8 == 0 and snapshot.checkpoint then snapshot.checkpoint() end
				if F.allowed(enemy, aura.vis_flags or F_AREA, aura.vis_bans or F_FLYING) then
					local pos, hits = snapshot:at(enemy, bucket / 5 + (tick - 0.5) * interval).pos, 0
					if pos.x >= min_x - radius and pos.x <= max_x + radius and
						pos.y >= min_y - radius * 0.7 and pos.y <= max_y + radius * 0.7 then
						for _, point in ipairs(points) do if F.inside(pos, point, radius) then hits = hits + 1 end end
					end
					if hits > 0 then
						local amount = Economy.damage(enemy, Economy.average(aura, 0), aura.damage_type or DAMAGE_TRUE)
						contribution[enemy] = (contribution[enemy] or 0) + amount * hits / (2 * spread + 1) *
							dt / aura.cycle_time * config.breath_fire_credit
					end
				end
			end
		end
		snapshot.embers[key] = contribution
	end
	for enemy, amount in pairs(contribution) do ledger[enemy] = (ledger[enemy] or 0) + amount end
end

return Embers
