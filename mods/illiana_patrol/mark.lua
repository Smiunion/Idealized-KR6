local F = require("mods.illiana_patrol.forecast")
local Economy = require("mods.illiana_patrol.economy")
local Mark = {}

-- Use the dragon's actual position and the original picker while grounded.
-- Damage estimates rank landing points, never veto an otherwise legal shot.
function Mark.ready(owner, hero, state, store)
	local dragon = hero.dragon
	local attack = dragon and dragon.ranged and dragon.ranged.attacks[2]
	if not attack or attack.disabled or type(attack.ts) ~= "number" then return false end
	local cooldown = state.reservations and state.reservations[attack] or attack.cooldown
	if type(cooldown) ~= "number" or store.tick_ts - attack.ts <= cooldown then return false end
	local utils = package.loaded.utils
	if not utils or not utils.find_foremost_enemy then return false end
	local target, targets = utils.find_foremost_enemy(store.entities, dragon.pos, 0, attack.max_range,
		attack.node_prediction, attack.vis_flags, attack.vis_bans)
	return target ~= nil and not target.health.dead and
		(not attack.min_targets or targets and #targets >= attack.min_targets) or false
end

function Mark.predict(owner, hero, snapshot, pos, at)
	local attack = hero.dragon.ranged and hero.dragon.ranged.attacks[2]
	if not attack or attack.disabled then return end
	local template = Economy.template(owner, attack.bullet)
	local bullet = template and template.bullet
	if not bullet or not bullet.damage_min or not bullet.damage_max then return end
	local offset = hero.dragon.offset or { x = 10, y = 0 }
	local origin = { x = pos.x + offset.x, y = pos.y + offset.y }
	local targets = {}
	for _, enemy in ipairs(snapshot.enemies) do
		if F.allowed(enemy, attack.vis_flags, attack.vis_bans) and
			F.inside(snapshot:at(enemy, at).pos, origin, attack.max_range or 165) then
			targets[#targets + 1] = enemy
		end
	end
	if #targets < (attack.min_targets or 3) then return end
	local function progress(enemy)
		local p = snapshot:at(enemy, at)
		return owner.paths.nodes_to_goal and owner.paths:nodes_to_goal(p.pi, enemy.nav_path.spi or 1, p.ni) or -p.ni
	end
	table.sort(targets, function(a, b) return progress(a) < progress(b) end)
	local target, elapsed, ledger, used, hits = targets[1], at + (attack.shoot_time or 17 / 30), {}, {}, 0
	local speed = bullet.fixed_speed or 360
	for _ = 0, template.max_bounces or 2 do
		local point = snapshot:at(target, elapsed).pos
		elapsed = elapsed + F.distance(origin, point) / speed
		local damage = Economy.damage(target, Economy.average(bullet, 0), bullet.damage_type or DAMAGE_TRUE)
		ledger[target], used[target], hits = damage, true, hits + 1
		origin = snapshot:at(target, elapsed).pos
		local nearest, best
		for _, enemy in ipairs(snapshot.enemies) do
			local p = snapshot:at(enemy, elapsed).pos
			if not used[enemy] and F.allowed(enemy, bullet.vis_flags, bullet.vis_bans) and
				F.inside(p, origin, template.bounce_range or 75) then
				local distance = F.distance(p, origin)
				if not best or distance < best then nearest, best = enemy, distance end
			end
		end
		if not nearest then break end
		target = nearest
		if snapshot.checkpoint then snapshot.checkpoint() end
	end
	return { ledger = ledger, damage = Economy.total(ledger), hits = hits,
		finish = at + 36 / 30, start = at, end_pos = pos }
end

function Mark.interval(hero, store)
	return (hero.dragon.ranged.attacks[2].shoot_time or 17 / 30) + 4 * (store.tick_length or 1 / 30)
end

return Mark
