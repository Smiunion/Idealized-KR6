local bit = require("bit")
local F = require("mods.illiana_patrol.forecast")
local config = require("mods.illiana_patrol.config")
local Economy = {}

function Economy.template(owner, name)
	return name and owner.entities.get_template and owner.entities:get_template(name) or nil
end

function Economy.average(component, fallback)
	return component and component.damage_min and component.damage_max and
		(component.damage_min + component.damage_max) / 2 or fallback
end

-- Expected effective damage follows native armor and health multipliers.
-- Keep fractional values here because stream exposure is integrated over time.
function Economy.damage(enemy, amount, kind)
	local health = enemy.health or {}
	kind = kind or DAMAGE_PHYSICAL
	if health.ignore_damage or kind == DAMAGE_NONE or bit.band(health.immune_to or 0, kind) ~= 0 then return 0 end
	local armor = 0
	if bit.band(kind, DAMAGE_TRUE) == 0 then
		if bit.band(kind, DAMAGE_PHYSICAL) ~= 0 then armor = health.armor or 0
		elseif bit.band(kind, DAMAGE_MAGICAL) ~= 0 then armor = health.magic_armor or 0
		elseif bit.band(kind, bit.bor(DAMAGE_EXPLOSION, DAMAGE_ELECTRICAL)) ~= 0 then armor = (health.armor or 0) * 0.5
		elseif bit.band(kind, DAMAGE_POISON) ~= 0 then armor = health.poison_armor or 0 end
	end
	local factor = health.damage_factor or 1
	if bit.band(kind, DAMAGE_MAGICAL) ~= 0 then factor = factor * (health.damage_factor_magical or 1) end
	return math.max(0, amount * factor * (1 - math.max(0, math.min(1, armor))))
end

function Economy.total(ledger)
	local total = 0
	for enemy, amount in pairs(ledger) do total = total + math.max(0, math.min(enemy.health.hp or amount, amount)) end
	return total
end

-- Stun itself deals no damage. Credit at most one reachable bite, using the
-- weakest eligible target because native iteration order is not a DPS selector.
function Economy.stun(owner, hero, snapshot, pos, at, targets, now)
	local attack = hero.timed_attacks.list[2]
	local bullet = Economy.template(owner, attack.bullet)
	bullet = bullet and bullet.bullet or {}
	local aura = Economy.template(owner, bullet.hit_payload or "aura_illiana_skill_b_stun")
	aura = aura and aura.aura or {}
	local mod = Economy.template(owner, aura.mod or "mod_illiana_skill_b_stun")
	mod = mod and mod.modifier or {}
	local impact = at + (attack.shoot_time or 0.9) + (bullet.flight_time or 2 / 3)
	local center = { x = 0, y = 0 }
	for _, enemy in ipairs(targets) do
		local p = snapshot:at(enemy, impact).pos
		center.x, center.y = center.x + p.x / #targets, center.y + p.y / #targets
	end
	local result = { damage = 0, controlled_targets = 0, controlled_health = 0, finish = math.max(at + 44 / 30,
		at + (attack.shoot_time or 0.9) + (config.skill_followup_wait or 1.5)), impact = impact,
		expires = impact + (mod.duration or 2), ledger = {} }
	local bite = hero.dragon.timed_attacks and hero.dragon.timed_attacks.list[1]
	local bite_ready = bite and F.remaining(bite, now) <= impact
	local offset = hero.dragon.offset or { x = 0, y = 0 }
	local dragon_pos = { x = pos.x + offset.x, y = pos.y + offset.y }
	local chosen, weakest
	for _, enemy in ipairs(snapshot.enemies) do
		local p = snapshot:at(enemy, impact).pos
		if F.allowed(enemy, aura.vis_flags or F_AREA, aura.vis_bans or F_FLYING) and
			F.allowed(enemy, mod.vis_flags or bit.bor(F_MOD, F_STUN), mod.vis_bans or F_BOSS) and
			F.inside(p, center, aura.radius or 100) then
			result.controlled_targets = result.controlled_targets + 1
			result.controlled_health = result.controlled_health + math.max(0, enemy.health.hp or math.huge)
			if bite_ready and F.inside(p, dragon_pos, (bite.detection_range or 165) - config.skill_target_margin) then
				local approach = F.distance(dragon_pos, p) / (config.dragon_breath_speed * 2)
				local hit = impact + approach + (bite.lower_time or 17 / 30) + (bite.bite_time or 2 / 30)
				if hit <= result.expires then
					local damage = Economy.damage(enemy, Economy.average(bite, 0), bite.damage_type)
					damage = math.min(enemy.health.hp or damage, damage)
					if not weakest or damage < weakest then
						weakest, chosen, result.end_pos = damage, enemy, p
					end
					result.finish = math.max(result.finish, impact + approach + 56 / 30)
				end
			end
		end
		if snapshot.checkpoint then snapshot.checkpoint() end
	end
	if chosen then result.ledger[chosen], result.damage = weakest, weakest end
	return result
end

-- Cache the continued-flight baseline for all landing candidates in a single
-- snapshot. The copied route owns its cursor; forecasting never moves the rider.
function Economy.airborne(owner, hero, state, snapshot, store, duration)
	local attack = hero.ranged and hero.ranged.attacks[1]
	if not attack or not attack.bullet then return 0 end
	local bullet = Economy.template(owner, attack.bullet)
	bullet = bullet and bullet.bullet
	if not bullet or type(bullet.damage_min) ~= "number" or type(bullet.damage_max) ~= "number" or
		not attack.max_range then return math.huge end
	local damage = Economy.average(bullet, 0)
	if damage <= 0 then return 0 end
	if bullet.use_unit_damage_factor then
		local factor = hero.unit and hero.unit.damage_factor or 1
		local talent = hero.hero and hero.hero.skills and hero.hero.skills.talent_2
		if hero.pos ~= hero.dragon.pos and talent and not talent.disabled then factor = talent.damage_factor or factor end
		damage = damage * factor
	end
	local cache = snapshot.airborne
	if not cache then
		local route = {}
		for key, value in pairs(state.route) do route[key] = value end
		setmetatable(route, getmetatable(state.route))
		cache = { route = route, pos = { x = hero.pos.x, y = hero.pos.y }, ledger = {}, totals = { [0] = 0 }, count = 0 }
		snapshot.airborne = cache
	end
	local count = math.ceil(duration * 5)
	local speed = hero.dragon.force_motion and hero.dragon.force_motion.max_v or 540
	local cadence = 18 / 30 + (store.tick_length or 1 / 60)
	local minimum = state.route.hover_pos and 0 or (attack.min_range or 0)
	local prediction = attack.node_prediction == true and 1 or attack.node_prediction or 0
	for i = cache.count + 1, count do
		if snapshot.checkpoint then snapshot.checkpoint() end
		cache.pos = cache.route:advance(cache.pos, speed / 5)
		local chosen, nearest, value_chosen = nil, nil, 0
		for _, enemy in ipairs(snapshot.enemies) do
			local current = snapshot:at(enemy, i / 5)
			local future = snapshot:at(enemy, i / 5 + prediction)
			local p = future.pos
			if F.allowed(enemy, attack.vis_flags or attack.flags, attack.vis_bans or attack.bans) and
				F.inside(p, cache.pos, attack.max_range) and
				(minimum == 0 or bit.band(enemy.vis.flags or 0, F_FLYING) ~= 0 or not F.inside(p, cache.pos, minimum)) and
				(not future.pi or owner.paths:is_node_valid(future.pi, future.ni)) and
				(not attack.filter_fn or attack.filter_fn(enemy, cache.pos)) and
				(enemy.health.hp or math.huge) > (cache.ledger[enemy] or 0) then
				local value = Economy.damage(enemy, damage, bullet.damage_type) / cadence / 5
				value = math.max(0, math.min(value, (enemy.health.hp or math.huge) - (cache.ledger[enemy] or 0)))
				local nav = enemy.nav_path or {}
				local distance = owner.paths.nodes_to_goal and current.pi and
					owner.paths:nodes_to_goal(current.pi, nav.spi or 1, current.ni) or -(current.ni or 0)
				-- Native selection ranks remaining road nodes, not post-armor DPS.
				-- Equal progress is unspecified; use the higher damage as a bound.
				if not chosen or distance < nearest or distance == nearest and value > value_chosen then
					chosen, nearest, value_chosen = enemy, distance, value
				end
			end
		end
		if chosen then cache.ledger[chosen] = (cache.ledger[chosen] or 0) + value_chosen end
		cache.totals[i] = cache.totals[i - 1] + value_chosen
	end
	cache.count = math.max(cache.count, count)
	return cache.totals[count]
end

function Economy.evaluate(owner, hero, state, snapshot, store, pos, breath, stun)
	local finish = math.max(breath and breath.finish or 0, stun and stun.finish or 0)
	-- Dragon bite is reserved during scheduled casts, so concurrent stun does
	-- not add another dragon animation after the breath.
	local end_pos = breath and breath.end_pos or stun and stun.end_pos or pos
	local return_distance = F.distance(end_pos, pos)
	if stun and stun.end_pos then return_distance = math.max(return_distance, F.distance(stun.end_pos, pos)) end
	local return_time = return_distance / config.dragon_breath_speed
	local duration = finish + return_time + 10 / 30 + config.skill_ground_min
	local ledger = {}
	for enemy, amount in pairs(breath and breath.ledger or stun and stun.ledger or {}) do ledger[enemy] = amount end
	local skill_damage = Economy.total(ledger)
	local flight_damage = Economy.airborne(owner, hero, state, snapshot, store, duration)
	local net = skill_damage - flight_damage
	-- Compare effective damage over the same occupied time, including pickup.
	-- The ledger includes discounted persistent fire. Ground attacks and tower
	-- control gains are omitted; the ratio permits a small estimation tolerance.
	local minimum = config.skill_min_damage or 8
	local control = stun and (stun.controlled_targets or 0) >= (hero.timed_attacks.list[2].min_targets or 3) and
		(stun.controlled_health or 0) >= minimum
	local comparable = flight_damage < math.huge and skill_damage >= flight_damage * config.breath_flight_ratio
	return { skill_damage = skill_damage, flight_damage = flight_damage, net = net,
		controlled_targets = stun and stun.controlled_targets or 0,
		duration = duration, finish = finish,
		worthwhile = breath and skill_damage >= minimum and comparable or not breath and (skill_damage >= minimum or control) or false }
end

return Economy
