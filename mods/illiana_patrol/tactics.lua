local F = require("mods.illiana_patrol.forecast")
local Economy = require("mods.illiana_patrol.economy")
local config = require("mods.illiana_patrol.config")
local Defense = require("mods.illiana_patrol.defense")
local bit = require("bit")
local Tactics = {}

function Tactics.remaining(attack, state, now)
	if not attack then return math.huge end
	local saved = state.reservations and state.reservations[attack]
	if not saved then return F.remaining(attack, now) end
	return attack.disabled and math.huge or math.max(0, saved - (now - attack.ts))
end

function Tactics.stun(owner, hero, state, snapshot, pos, at, followup, now, prior_damage)
	local attack = hero.timed_attacks and hero.timed_attacks.list[2]
	if Tactics.remaining(attack, state, now) > at then return nil end
	local function remaining_health(enemy)
		return (enemy.health.hp or math.huge) - (prior_damage and prior_damage[enemy] or 0)
	end
	local targets = {}
	for _, enemy in ipairs(snapshot.enemies) do
		if remaining_health(enemy) > 0 and F.allowed(enemy, attack.flags, attack.bans) and
			F.inside(snapshot:at(enemy, at).pos, pos, attack.max_range) then targets[#targets + 1] = enemy end
	end
	if #targets < (attack.min_targets or 3) then return nil end
	local bullet = Economy.template(owner, attack.bullet)
	bullet = bullet and bullet.bullet or {}
	local aura = Economy.template(owner, bullet.hit_payload or "aura_illiana_skill_b_stun")
	aura = aura and aura.aura or {}
	local mod = Economy.template(owner, aura.mod or "mod_illiana_skill_b_stun")
	mod = mod and mod.modifier or {}
	local impact = at + (attack.shoot_time or 0.9) + (bullet.flight_time or 2 / 3)
	local center = { x = 0, y = 0 }
	-- Native targeting averages every selected enemy, including immune units.
	-- Count actual useful hits around that center instead of choosing a cluster
	-- the original grenade will never aim at.
	for _, enemy in ipairs(targets) do
		local point = snapshot:at(enemy, impact).pos
		center.x, center.y = center.x + point.x / #targets, center.y + point.y / #targets
	end
	local hits, defenders, health = 0, 0, 0
	for _, enemy in ipairs(snapshot.enemies) do
		local point = snapshot:at(enemy, impact).pos
		if remaining_health(enemy) > 0 and not (enemy.unit and enemy.unit.is_stunned) and
			F.allowed(enemy, aura.vis_flags or F_AREA, aura.vis_bans or F_FLYING) and
			F.allowed(enemy, mod.vis_flags or bit.bor(F_MOD, F_STUN), mod.vis_bans or F_BOSS) and
			F.inside(point, center, aura.radius or 100) then
			hits, health = hits + 1, health + remaining_health(enemy)
			local anchor = state.defense_anchor or state.anchor
			if Defense.threatened(owner, owner.store or { tick_ts = now, entities = {} }, point, anchor) then defenders = defenders + 1 end
		end
	end
	local minimum = followup and config.stun_followup_targets or (attack.min_targets or 3)
	if hits < minimum or health < config.skill_min_damage or not followup and defenders == 0 then return nil end
	return { hits = hits, defenders = defenders, center = center, impact = impact,
		finish = at + math.max(44 / 30, attack.shoot_time or 0.9),
		score = (hits + defenders * 2) * config.stun_control_weight }
end

return Tactics
