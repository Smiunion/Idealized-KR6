local config = require("mods.illiana_patrol.config")
local Road = require("mods.illiana_patrol.road")
local Airspace = require("mods.illiana_patrol.airspace")
local F = require("mods.illiana_patrol.forecast")
local Economy = require("mods.illiana_patrol.economy")
local Tactics = require("mods.illiana_patrol.tactics")
local Embers = require("mods.illiana_patrol.embers")
local Mark = require("mods.illiana_patrol.mark")
local Melee = require("mods.illiana_patrol.melee")
local bit = require("bit")
local Planner = {}
local priority = { mark = 3, breath = 2, stun = 1 }
local function preferred(plan, score, best, best_score)
	if best and plan.kind == "mark" and best.kind == "mark" and plan.safe ~= best.safe then return plan.safe end
	return not best or priority[plan.kind] > priority[best.kind] or
		priority[plan.kind] == priority[best.kind] and score > best_score
end

local template, average = Economy.template, Economy.average

local function checkpoint(snapshot)
	if snapshot.checkpoint then snapshot.checkpoint() end
end

local function threat_range(value)
	if value == nil then return 0 end
	if type(value) == "number" and value >= 0 then return value end
	if type(value) == "table" then
		-- Some native attacks retain a difficulty table at runtime. Use its
		-- largest range for safety without mutating the native attack fields.
		local maximum
		for key, item in pairs(value) do
			if type(key) == "number" then
				if type(item) ~= "number" or not (item >= 0) then return math.huge end
				maximum = math.max(maximum or 0, item)
			end
		end
		if maximum then return maximum end
	end
	-- An unknown shape cannot establish a safe landing; do not treat it as 0.
	return math.huge
end

function Planner.safe(hero, pos, snapshot, until_time, margin, from_time, neutralized)
	local radius = threat_range(hero.melee and hero.melee.range or 72) + margin
	for _, projectile in ipairs(snapshot.projectiles or {}) do
		local bullet = projectile.bullet
		if hero.id and bullet.target_id == hero.id then return false end
		local area = threat_range(bullet.damage_radius or bullet.radius)
		if area > 0 and bullet.to and F.inside(bullet.to, pos, area + margin) then return false end
	end
	for _, enemy in ipairs(snapshot.enemies) do
		checkpoint(snapshot)
		local melee = F.allowed(enemy, F_BLOCK, F_CLIFF) and
			(not hero.melee or not hero.melee.fn_can_pick or hero.melee.fn_can_pick(hero, enemy))
		local ranged = 0
		for _, component in pairs({ enemy.ranged, enemy.timed_attacks }) do
			for _, attack in pairs(component.attacks or component.list or {}) do
				-- The native Dark Disciple book searches towers, never heroes.
				if not attack.disabled and attack.bullet ~= "bullet_dark_disciple_tower_stun" and
					(attack.bullet or attack.damage_min or component == enemy.ranged) and
					bit.band(attack.vis_bans or attack.bans or 0, F_HERO or 0) == 0 then
					ranged = math.max(ranged, threat_range(attack.max_range or attack.detection_range or attack.radius))
				end
			end
		end
		if melee or ranged > 0 then
			local speed = enemy.motion and enemy.motion.speed or { x = 0, y = 0 }
			local padding = math.sqrt(speed.x ^ 2 + (speed.y / 0.7) ^ 2) * 0.2
			for step = math.floor((from_time or 0) * 5), math.ceil(until_time * 5) do
				if neutralized and neutralized[enemy] and step / 5 >= neutralized[enemy] then break end
				if step % 4 == 0 then checkpoint(snapshot) end
				local predicted = snapshot:at(enemy, step / 5).pos
				if ranged > 0 and F.inside(predicted, pos, ranged + margin + padding) then return false end
				-- Blockers may release during the window, so keep those enemies in
				-- the threat set even when max_blockers currently prevents a pick.
				if melee and F.inside(predicted, pos, radius + padding) then
					local grid = package.loaded.grid_db
					local terrain = grid and grid.cell_type and grid:cell_type(predicted.x, predicted.y) or 0
					if bit.band(terrain or 0, TERRAIN_NOWALK) == 0 then return false end
				end
			end
		end
	end
	return true
end

local function collect(snapshot, pos, at, range, flags, bans, filter)
	local list = {}
	for index, enemy in ipairs(snapshot.enemies) do
		if index % 16 == 0 then checkpoint(snapshot) end
		local predicted = snapshot:at(enemy, at)
		if F.allowed(enemy, flags, bans) and F.inside(predicted.pos, pos, range) and
			(not filter or filter(enemy, predicted)) then list[#list + 1] = enemy end
	end
	return list
end

local function breath_targets(owner, hero, snapshot, pos, at)
	local attack = hero.timed_attacks.list[3]
	local dragon_attack = hero.dragon.timed_attacks and hero.dragon.timed_attacks.list[2] or {}
	if not attack or attack.disabled or dragon_attack.disabled then return nil end
	local nearest, groups = {}, {}
	local ignored = owner.store and owner.store.level and owner.store.level.ignore_walk_backwards_paths or {}
	local targets = collect(snapshot, pos, at, attack.detection_range, attack.flags, attack.bans, function(enemy, predicted)
		local pi = predicted.pi
		for _, value in pairs(ignored) do if value == pi then return false end end
		if not nearest[pi] then
			local node = owner.paths:nearest_nodes(pos.x, pos.y, { pi })[1]
			nearest[pi] = node and node[3] or 0
		end
		return predicted.ni < nearest[pi]
	end)
	local reliable = 0
	for _, enemy in ipairs(targets) do
		if F.inside(snapshot:at(enemy, at).pos, pos, attack.detection_range - config.skill_target_margin) then reliable = reliable + 1 end
	end
	if reliable < (attack.min_targets or 3) then return nil end
	for _, enemy in ipairs(targets) do
		local pi = snapshot:at(enemy, at).pi
		groups[pi] = (groups[pi] or 0) + 1
	end
	return targets, nearest, groups
end

function Planner.breath(owner, hero, snapshot, pos, at)
	-- Feeding uses the native should_block() gate. This is cast legality at
	-- preparation time, not a threat radius or predicted incoming-damage veto.
	for _, enemy in ipairs(snapshot.enemies) do
		local blocked = enemy.enemy.max_blockers and #(enemy.enemy.blockers or {}) > 0
		if not blocked and F.allowed(enemy, F_BLOCK, F_CLIFF) and
			F.inside(snapshot:at(enemy, at).pos, pos, hero.melee and hero.melee.range or 72) and
			(not hero.melee or not hero.melee.fn_can_pick or hero.melee.fn_can_pick(hero, enemy)) then
			local grid = package.loaded.grid_db
			local point = snapshot:at(enemy, at).pos
			if not grid or not grid.cell_type or bit.band(grid:cell_type(point.x, point.y) or 0, TERRAIN_NOWALK) == 0 then return end
		end
	end
	local targets, nearest, groups = breath_targets(owner, hero, snapshot, pos, at)
	if not targets then return nil end
	local attack = hero.timed_attacks.list[3]
	local dragon_attack = hero.dragon.timed_attacks and hero.dragon.timed_attacks.list[2] or {}
	local maximum = 0
	for _, count in pairs(groups) do maximum = math.max(maximum, count) end
	local aura_template = template(owner, dragon_attack.stream_aura)
	local aura = aura_template and aura_template.aura or {}
	local damage, radius, cycle = average(aura, 70), aura.radius or 60, aura.cycle_time or 0.25
	local best
	for pi, count in pairs(groups) do
		if count == maximum then
			local ni = nearest[pi] - 3
			local start = owner.paths.get_visible_start_node and owner.paths:get_visible_start_node(pi) or 1
			local span = math.min(ni - start, (dragon_attack.distance or attack.distance or 50) - 9)
			if span >= 3 then
				local offset = hero.dragon.offset or { x = 0, y = 0 }
				local previous = { x = pos.x + offset.x, y = pos.y + offset.y }
				local elapsed, totals = at + (attack.shoot_time or 0.7) + config.breath_dragon_setup, {}
				local sweep_start, fires, last_fire = elapsed, 0, -math.huge
				local embers, neutralized, minimum_damage = {}, {}, {}
				local speed = config.dragon_breath_speed
				for step = 0, span, 3 do
					checkpoint(snapshot)
					local point = owner.paths:node_pos(pi, 1, ni - step)
					local dt = F.distance(previous, point) / speed
					local hit_offset = dragon_attack.fire_stream_hit_offset or { x = 70, y = 0 }
					local hit_x = (previous.x + point.x) / 2 + hit_offset.x * (point.x < previous.x and -1 or 1)
					local hit_y = (previous.y + point.y) / 2 + hit_offset.y
					-- Adjacent landing candidates trace many identical path segments.
					-- Cache only exact hit coordinates within this planning snapshot.
					snapshot.breath_hit_nodes = snapshot.breath_hit_nodes or {}
					local key = string.format("%d:%.9f:%.9f", pi, hit_x, hit_y)
					local node = snapshot.breath_hit_nodes[key]
					if node == nil then
						node = owner.paths:nearest_nodes(hit_x, hit_y, { pi })[1] or false
						snapshot.breath_hit_nodes[key] = node
					end
					local hit = node and owner.paths:node_pos(node[1], node[2], node[3]) or point
					elapsed = elapsed + dt
					for _, enemy in ipairs(snapshot.enemies) do
						if F.allowed(enemy, aura.vis_flags or F_AREA, aura.vis_bans or F_FLYING) and
							F.inside(snapshot:at(enemy, elapsed - dt / 2).pos, hit, radius) then
							totals[enemy] = (totals[enemy] or 0) + Economy.damage(enemy, damage, aura.damage_type or DAMAGE_TRUE) * dt / cycle
							minimum_damage[enemy] = (minimum_damage[enemy] or 0) +
								Economy.damage(enemy, aura.damage_min or damage, aura.damage_type or DAMAGE_TRUE) * dt / cycle
							if enemy.health.hp and minimum_damage[enemy] >= enemy.health.hp and not enemy.regen and not neutralized[enemy] then
								neutralized[enemy] = elapsed + cycle
							end
						end
					end
					local node = ni - step
					if elapsed - sweep_start >= 7 / 30 and math.abs(node - last_fire) >= (dragon_attack.distance_between_nodes or 4) then
						Embers.add(owner, hero, snapshot, pi, node - 2, elapsed, fires, embers)
						last_fire, fires = node, fires + 1
					end
					previous = point
				end
				local stream_damage = Economy.total(totals)
				for enemy, amount in pairs(embers) do totals[enemy] = (totals[enemy] or 0) + amount end
				local value, hits = 0, 0
				for enemy, amount in pairs(totals) do
					value, hits = value + math.max(0, math.min(enemy.health.hp or amount, amount)), hits + 1
				end
				local result = { damage = value, hits = hits, pi = pi, finish = elapsed + config.breath_recovery,
					ledger = totals, end_pos = previous, neutralized = neutralized,
					stream_damage = stream_damage, fire_damage = math.max(0, value - stream_damage) }
				-- Native selection breaks equal path populations by iteration order.
				-- Score the weaker tied path instead of assuming the best one wins.
				if not best or result.damage < best.damage then best = result end
			else
				return nil
			end
		end
	end
	return best and best.hits > 0 and best or nil
end

local function curve_candidates(owner, hero, state, store, snapshot, only_kind)
	local ranked, spatial = {}, {}
	local speed = hero.dragon.force_motion and hero.dragon.force_motion.max_v or 540
	local list = hero.timed_attacks.list
	for _, pos in ipairs(state.route.landings) do
		checkpoint(snapshot)
		if F.distance(pos, state.anchor) <= config.landing_search_radius and
			owner.paths:is_node_valid(pos.pi, pos.ni, NF_RALLY) and Road.walkable(hero, pos) then
			local x, y = math.floor(pos.x / 20), math.floor(pos.y / 20)
			local key = pos.pi .. ":" .. x .. ":" .. y .. ":" .. (pos.edge and pos.side or 0)
			local distance = (pos.x - (x * 20 + 10)) ^ 2 + (pos.y - (y * 20 + 10)) ^ 2
			if pos.edge then distance = -math.abs(pos.lateral or 0) * 1000 + distance / 1000 end
			if not spatial[key] or distance < spatial[key].distance then spatial[key] = { pos = pos, distance = distance } end
		end
	end
	for _, sample in pairs(spatial) do
		checkpoint(snapshot)
		local pos = sample.pos
		local arrival = F.distance(hero.pos, pos) / math.max(1, speed) + config.landing_setup_time
		local score, possible, mark_possible = -arrival * config.landing_time_cost, false, false
		local mark_attack = hero.dragon.ranged and hero.dragon.ranged.attacks[2]
		if Tactics.remaining(mark_attack, state, store.tick_ts) == 0 then
			local offset = hero.dragon.offset or { x = 10, y = 0 }
			local origin = { x = pos.x + offset.x, y = pos.y + offset.y }
			local targets = collect(snapshot, origin, arrival, mark_attack.max_range or 165, mark_attack.vis_flags, mark_attack.vis_bans)
			if #targets >= (mark_attack.min_targets or 3) then
				possible, mark_possible, score = true, true, score + config.mark_priority_bonus
			end
		end
		for _, index in ipairs(only_kind == "mark" and {} or { 3, 2 }) do
			local attack = list[index]
			local remaining = F.remaining(attack, store.tick_ts)
			if remaining <= math.min(config.skill_preposition_window, arrival + config.skill_preposition_margin) then
				local targets = collect(snapshot, pos, math.max(arrival, remaining),
					attack.detection_range or attack.max_range, attack.flags, attack.bans)
				if #targets >= (attack.min_targets or 3) then
					possible = true
					score = score + math.min(#targets, 12) * (index == 2 and config.stun_control_weight or 4)
				end
			end
		end
		if possible then
			local safe, clearance = Melee.assess(hero, pos, snapshot, arrival + config.landing_melee_window, arrival)
			if safe or mark_possible then
				ranked[#ranked + 1] = { pos = pos, mark = mark_possible, safe = safe, score = score + Melee.bonus(clearance) }
			end
		end
	end
	table.sort(ranked, function(a, b)
		if a.mark ~= b.mark then return a.mark end
		if a.safe ~= b.safe then return a.safe end
		if a.score ~= b.score then return a.score > b.score end
		if a.pos.pi ~= b.pos.pi then return a.pos.pi < b.pos.pi end
		if a.pos.x ~= b.pos.x then return a.pos.x < b.pos.x end
		return a.pos.y < b.pos.y
	end)
	-- Preserve each road's two edges independently of its interior samples.
	-- A central representative must not erase the only safe side of a cell.
	local candidates, used, per_path = {}, {}, {}
	local limit = math.max(1, config.landing_candidate_limit)
	for _, item in ipairs(ranked) do
		local pi = item.pos.pi .. ":" .. (item.pos.edge and item.pos.side or 0)
		if (per_path[pi] or 0) < 3 and #candidates < limit then
			candidates[#candidates + 1], used[item], per_path[pi] = item.pos, true, (per_path[pi] or 0) + 1
		end
	end
	for _, item in ipairs(ranked) do
		if #candidates >= limit then break end
		if not used[item] then candidates[#candidates + 1] = item.pos end
	end
	return candidates
end

Planner.candidates = curve_candidates

local function evaluate_point(owner, hero, state, store, snapshot, pos, only_kind)
	local list = hero.timed_attacks and hero.timed_attacks.list or {}
	local speed = hero.dragon.force_motion and hero.dragon.force_motion.max_v or 540
	local arrival = F.distance(hero.pos, pos) / math.max(1, speed) + config.landing_setup_time
	local ready_window = math.min(config.skill_preposition_window, arrival + config.skill_preposition_margin)
	if F.distance(pos, state.anchor) > config.landing_search_radius or not Road.landable(hero, pos, owner.paths) then return nil end
	local best, best_score
	local function accept(kind, value, at, economy, duration, score)
		local rejected = state.rejected_landing
		if rejected and rejected.kind == kind and store.tick_ts < rejected.until_ts and F.distance(pos, rejected.pos) < 24 then return end
		local safe, clearance = Melee.assess(hero, pos, snapshot, math.max(at + config.landing_melee_window, duration), at)
		if not safe and kind ~= "mark" then return end
		score = score + Melee.bonus(clearance) - F.distance(pos, state.anchor) * 0.002
		if preferred({ kind = kind, safe = safe }, score, best, best_score) then
			local name = kind == "breath" and "ultimate" or kind == "mark" and "skill_a" or "skill_b"
			best, best_score = { pos = { x = pos.x, y = pos.y }, kind = kind, safe = safe,
				goals = { [name] = state.completed and state.completed[name] or 0 },
				due_at = store.tick_ts + at, economy = economy, duration = duration,
				breath = kind == "breath" and value or nil, stun = kind == "stun" and value or nil }, score
		end
	end
	if (not only_kind or only_kind == "mark") and
		Tactics.remaining(hero.dragon.ranged and hero.dragon.ranged.attacks[2], state, store.tick_ts) == 0 then
		local mark = Mark.predict(owner, hero, snapshot, pos, arrival)
		if mark then
			local duration = arrival + Mark.interval(hero, store) + 10 / 30 + config.skill_ground_min
			accept("mark", mark, arrival, nil, duration, mark.damage / math.max(0.01, duration))
		end
	end
	local remaining = Tactics.remaining(list[3], state, store.tick_ts)
	if (not only_kind or only_kind == "breath") and remaining <= ready_window then
		local at = math.max(arrival, remaining)
		local breath = Planner.breath(owner, hero, snapshot, pos, at)
		if breath then
			local economy = Economy.evaluate(owner, hero, state, snapshot, store, pos, breath, nil)
			if economy.worthwhile then
				local followup = Tactics.stun(owner, hero, state, snapshot, pos, breath.finish, true, store.tick_ts, breath.ledger)
				local control = followup and followup.score / math.max(1, economy.duration) or 0
				accept("breath", breath, at, economy, economy.duration,
					economy.net / math.max(1, economy.duration) + config.breath_priority_bonus + control)
			end
		end
	end
	remaining = Tactics.remaining(list[2], state, store.tick_ts)
	if (not only_kind or only_kind == "stun") and remaining <= ready_window then
		local at = math.max(arrival, remaining)
		local stun = Tactics.stun(owner, hero, state, snapshot, pos, at, false, store.tick_ts)
		if stun then
			local duration = stun.finish + 1
			accept("stun", stun, at, nil, duration, stun.score / math.max(1, duration))
		end
	end
	return best, best_score
end

function Planner.select(owner, hero, state, store, yield_work)
	local list = hero.timed_attacks and hero.timed_attacks.list or {}
	local only_kind = owner.mode == "mark" and "mark" or nil
	local mark_remaining = Tactics.remaining(hero.dragon.ranged and hero.dragon.ranged.attacks[2], state, store.tick_ts)
	if only_kind then
		if mark_remaining > 0 then return nil end
	elseif math.min(F.remaining(list[3], store.tick_ts), F.remaining(list[2], store.tick_ts),
		mark_remaining) > config.skill_preposition_window then return nil end
	local snapshot = F.snapshot(owner, store)
	snapshot.checkpoint = yield_work
	if #snapshot.enemies == 0 then return nil end
	local best, best_score
	local function consider(pos)
		checkpoint(snapshot)
		local plan, score = evaluate_point(owner, hero, state, store, snapshot, pos, only_kind)
		if plan and preferred(plan, score, best, best_score) then best, best_score = plan, score end
	end
	if state.route.pending_landings then
		local route = state.route
		local scan = Airspace.scan(owner.paths, state.anchor, config, NF_RALLY, route.landing_accept, yield_work)
		route.landings, route.pending_landings = scan and scan.landings or route.targets, nil
	end
	if state.route.landings then
		for _, pos in ipairs(curve_candidates(owner, hero, state, store, snapshot, only_kind)) do consider(pos) end
	else
		consider(state.anchor)
		for ni = state.route.first, state.route.last, 2 do
			if owner.paths:is_node_valid(state.route.pi, ni, NF_RALLY) then
				for _, pos in ipairs(Road.landing_candidates(owner.paths, state.route.pi, ni, config,
					function(point) return Road.walkable(hero, point) end)) do consider(pos) end
			end
		end
	end
	return best
end

-- A sliced search can span several simulation ticks. Recheck the chosen point
-- against current targets, full exposure and damage comparison before landing.
-- Only this point is evaluated; map geometry and other candidates are reused.
function Planner.validate(owner, hero, state, store, plan, yield_work)
	if not plan or not state.route or not plan.goals or not plan.pos then return nil end
	local kind = plan.kind or (plan.goals.ultimate ~= nil and "breath" or "stun")
	if owner.mode == "mark" and kind ~= "mark" then return nil end
	local snapshot = F.snapshot(owner, store)
	snapshot.checkpoint = yield_work
	return evaluate_point(owner, hero, state, store, snapshot, plan.pos, kind)
end

return Planner
