local bit = require("bit")
local Stampede = require("mods.illiana_patrol.osnir_stampede")
local Skills = {}
-- Native 2.00.022 skeleton lengths; damage remains owned by the native scripts.
local frames = { stampede = 46, slam = 47 }
local function physical(enemy, amount)
	if bit.band(enemy.health.immune_to or 0, DAMAGE_PHYSICAL) ~= 0 then return 0 end
	return amount * (1 - (enemy.health.armor or 0))
end
local function running_damage(hero, targets, seconds, tick)
	local skill = hero.hero.skills.skill_a
	if skill.level <= 0 then return 0 end
	local average = (skill.damage_min[skill.level] + skill.damage_max[skill.level]) / 2
	-- Recovery cancellation retains native windup plus up to two rally handoff ticks.
	local period = hero.walk_attack.hit_time + 2 * tick
	local damage = 0
	for _, enemy in ipairs(targets or {}) do
		damage = damage + math.min(enemy.health.hp, physical(enemy, average * seconds / period))
	end
	return damage
end
local function path_group(owner, hero, store, cfg, upstream)
	local info = package.loaded.utils.find_enemies_in_paths(store.entities, hero.pos,
		cfg.range_nodes_min, cfg.range_nodes_max, cfg.max_path_dist, F_RANGED,
		bit.bor(F_FLYING, F_WATER, F_CLIFF), upstream,
		upstream == nil and function(e) return owner.paths:is_node_valid(e.nav_path.pi, e.nav_path.ni) end or nil,
		upstream and NF_NO_BACKWARDS or nil)
	if not info then return end
	local groups, order = {}, {}
	for _, item in ipairs(info) do
		local group = groups[item.origin]
		if not group then
			group = { origin = item.origin, count = 0 }
			groups[item.origin], order[#order + 1] = group, group
		end
		group.count = group.count + 1
	end
	local best = order[1]
	for _, group in ipairs(order) do if group.count > best.count then best = group end end
	return best
end

-- Control is valued separately from physical damage. Three ordinary enemies
-- or one exceptional enemy can pass the control threshold.
local function bonus(value, low, high)
	return 2 * math.max(0, math.min(1, (value - low) / (high - low)))
end

local function slam_value(hero, flip, attack, store)
	local U = package.loaded.utils
	local hit = { x = hero.pos.x + (flip and -1 or 1) * attack.hit_offset.x, y = hero.pos.y + attack.hit_offset.y }
	local enemies = U.find_enemies_in_range(store.entities, hit, 0, attack.damage_radius, attack.damage_flags, attack.damage_bans)
	local damage, weight, stuns = 0, 0, 0
	for _, enemy in ipairs(enemies or {}) do
		local velocity = enemy.motion and enemy.motion.speed
		local pos = enemy.pos
		if velocity and (velocity.x ~= 0 or velocity.y ~= 0) then
			pos = { x = pos.x + velocity.x * attack.hit_time, y = pos.y + velocity.y * attack.hit_time }
		end
		if U.is_inside_ellipse(pos, hit, attack.damage_radius) then
			local dealt = physical(enemy, (attack.damage_min + attack.damage_max) / 2)
			damage = damage + math.min(enemy.health.hp, dealt)
			if enemy.health.hp > dealt and bit.band(enemy.vis.flags, F_BOSS) == 0
				and bit.band(enemy.vis.bans, bit.bor(F_MOD, F_STUN)) == 0 and not enemy.unit.is_stunned then
				stuns = stuns + 1
				weight = weight + 1 + bonus(enemy.health.hp, 250, 1250)
					+ bonus(enemy.health.armor or 0, 0.25, 0.8) + bonus(enemy.motion and enemy.motion.max_speed or 0, 60, 120)
			end
		end
	end
	return damage, weight, stuns
end

function Skills.choose(owner, hero, store, targets)
	local U, now = package.loaded.utils, store.tick_ts
	local skills, tick = hero.hero.skills, store.tick_length
	local ulti_targets = skills.ultimate.active and
		now + hero.stampede.spawn_time + 2 * tick - 0.75 * hero.ulti.cooldown > hero.ulti_ts and
		path_group(owner, hero, store, hero.ulti, nil)
	if ulti_targets and now - hero.ulti_ts > hero.ulti.cooldown then return { kind = "ulti" } end
	local best
	local function consider(kind, damage, control_credit, stuns, target)
		local window = frames[kind] / 30 + 2 * tick + hero.walk_attack.hit_time
		if ulti_targets and now + window - hero.walk_attack.hit_time > hero.ulti_ts + hero.ulti.cooldown then return end
		local net = (damage - running_damage(hero, targets, window, tick)) / window
		local score = net + (control_credit or 0) / window
		if score > 0 and (not best or score > best.score) then
			best = { kind = kind, net = net, score = score, stuns = stuns, target = target, scored_at = now }
		end
	end
	if skills.skill_c.level > 0 and not hero.soldier.target_id and now - hero.stampede_ts > hero.stampede.cooldown then
		-- Stampede enforces a quarter-ultimate-CD lock at spawn. Do not delay a readying ultimate.
		local blocks_ulti = ulti_targets and
			now + hero.stampede.spawn_time + 2 * tick - 0.75 * hero.ulti.cooldown > hero.ulti_ts
		if not blocks_ulti then
			local group = path_group(owner, hero, store, hero.stampede, true)
			if group then
				local hits = Stampede.hits(owner.paths, hero.stampede, group.origin, store, owner.osnir_states[hero])
				if hits then
					local damage = 0
					for enemy, count in pairs(hits) do
						damage = damage + math.min(enemy.health.hp, physical(enemy, skills.skill_c.damage[skills.skill_c.level] * count))
					end
					consider("stampede", damage)
				end
			end
		end
	end
	local attack = hero.melee.attacks[2]
	if skills.skill_b.level > 0 and not attack.disabled and now - attack.ts > attack.cooldown then
		local candidates = U.find_enemies_in_range(store.entities, hero.pos, 0, hero.melee.range, attack.vis_flags, attack.vis_bans)
		local faced = {}
		for _, target in ipairs(candidates or {}) do
			local _, flip = U.animation_name_facing_point(hero, attack.animation, target.pos)
			flip = flip == true
			if not faced[flip] then
				faced[flip] = true
				local damage, weight, stuns = slam_value(hero, flip, attack, store)
				if weight >= 3 then
					local duration = skills.skill_b.stun_duration[skills.skill_b.level]
					consider("slam", damage, 45 * duration * weight, stuns, target)
				end
				if faced[true] and faced[false] then break end
			end
		end
	end
	return best
end

function Skills.install(owner)
	local scripts, SU = package.loaded.scripts, package.loaded.script_utils
	local native = scripts and scripts.hero_osnir
	if not native or not native.y_stampede or not native.y_ulti_summon or not SU or native._osnir_skills_hook then return end
	local stampede, ulti = native.y_stampede, native.y_ulti_summon
	local move_to_slot = SU.soldier_move_to_slot_step
	local melee_target = SU.soldier_pick_melee_target
	local pick, area = SU.soldier_pick_melee_attack, SU.y_soldier_do_single_area_attack
	local function state_for(hero)
		return owner.osnir_enabled and owner.compatible ~= false and owner.osnir_states[hero]
	end
	local function cast(fn, store, hero, ...)
		local state = state_for(hero)
		local plan = state and state.plan
		if plan then plan.started = true end
		local result = fn(store, hero, ...)
		if plan and state.plan == plan then plan.done = true; state.next_check = nil end
		return result
	end
	-- The native hero update walks to a melee slot before it chooses the attack.
	-- A planned slam uses its original hitbox and cast without that approach.
	local function refresh_plan(store, hero, state)
		if state.plan.scored_at ~= store.tick_ts then
			local targets
			if not state.hold then
				targets = package.loaded.utils.find_targets_in_range(store.entities, hero.pos, 0,
					hero.walk_attack.radius, F_RANGED, bit.bor(F_FRIEND, F_FLYING))
			end
			state.plan = Skills.choose(owner, hero, store, targets)
		end
		return state.plan
	end
	SU.soldier_pick_melee_target = function(store, hero)
		local state = state_for(hero)
		if state and state.plan and state.plan.kind == "slam" then
			local plan = state.plan
			if not plan.done then plan = refresh_plan(store, hero, state) end
			if plan and plan.kind == "slam" and not plan.done then return plan.target end
		end
		if state and not state.manual and not state.hold then return nil end
		return melee_target(store, hero)
	end
	SU.soldier_move_to_slot_step = function(store, hero, target)
		local state = state_for(hero)
		if state and state.plan and state.plan.kind == "slam" and state.plan.target == target then return false end
		return move_to_slot(store, hero, target)
	end
	native.y_stampede = function(store, hero)
		local state = state_for(hero)
		if state then
			if not state.plan then return false end
			if state.plan.kind == "stampede" then refresh_plan(store, hero, state) end
			if not state.plan then return false end
			if state.plan.kind == "ulti" then return cast(ulti, store, hero) end
			if state.plan.kind ~= "stampede" then return false end
		end
		return cast(stampede, store, hero)
	end
	native.y_ulti_summon = function(store, hero)
		local state = state_for(hero)
		if state and not state.manual and (not state.plan or state.plan.kind ~= "ulti") then return false end
		return cast(ulti, store, hero)
	end
	SU.soldier_pick_melee_attack = function(store, hero, target)
		local state = state_for(hero)
		if state and state.plan then
			if state.plan.kind ~= "slam" or state.plan.done then return nil end
			local order = hero.melee.order
			hero.melee.order = { 2 }
			local result = pick(store, hero, target)
			hero.melee.order = order
			return result
		end
		if state then
			local order = hero.melee.order
			hero.melee.order = { 1 } -- Evaluate control and lost run damage before starting an antler cast.
			local result = pick(store, hero, target)
			hero.melee.order = order
			return result
		end
		return pick(store, hero, target)
	end
	SU.y_soldier_do_single_area_attack = function(store, hero, target, attack)
		return cast(area, store, hero, target, attack)
	end
	native._osnir_skills_hook = true
end
return Skills
