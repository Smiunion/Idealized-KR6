local config = require("mods.illiana_patrol.config")
local Cycle = require("mods.illiana_patrol.cycle")
local Flight = require("mods.illiana_patrol.flight")
local Bolin = require("mods.illiana_patrol.bolin")
local Faustus = require("mods.illiana_patrol.faustus")
local Osnir = require("mods.illiana_patrol.osnir")
local Work = require("mods.illiana_patrol.work")
local Input = require("mods.illiana_patrol.input")
local Ground = require("mods.illiana_patrol.ground")
local Escape = require("mods.illiana_patrol.escape")
local Rest = require("mods.illiana_patrol.rest")
local Defense = require("mods.illiana_patrol.defense")
local Route = require("mods.illiana_patrol.route")
local Rider = require("mods.illiana_patrol.rider")
local UI = require("mods.illiana_patrol.ui")
local Repeat = require("mods.illiana_patrol.mark_repeat")
local Kite = require("mods.illiana_patrol.kite")
local Drop = require("mods.illiana_patrol.drop")
local M = {
	compatible = true,
	enabled = config.enabled,
	bolin_enabled = config.bolin_enabled,
	osnir_enabled = config.osnir_enabled,
	faustus_enabled = config.faustus_enabled,
	osnir_states = setmetatable({}, { __mode = "k" }),
	bolin_rapid_only = config.bolin_rapid_only,
	bolin_states = setmetatable({}, { __mode = "k" }),
	bolin_status = "Bolin: waiting for a basic shot",
	-- Automatic drop uses the dragon's current targets; V leaves ground AI native.
	mode = "mark",
	geometry = "curve",
	states = setmetatable({}, { __mode = "k" }),
	status = "Ready - select Illiana and move her",
	version = "1.28.1"
}

local function copy(pos)
	return { x = pos.x, y = pos.y }
end

local function mounted(hero)
	return hero.dragon and hero.pos == hero.dragon.pos
end

function M:stop(hero, state)
	Rider.clear(hero, state)
	Kite.clear(hero, state)
	Drop.clear(hero, state)
	state.next_kite_check = nil
	state.kite_hp, state.kite_last_hit, state.kite_hit_until = nil, nil, nil
	Cycle.release(state)
	state.melee_retreat, state.next_melee_check = nil, nil
	state.mark_shot, state.mark_seen_ts = nil, nil
	state.escape = nil
	state.after_mark_command = nil
	state.death_ground = nil
	state.rotation, state.mark_open, state.next_ground_check = nil, nil, nil
	state.manual_ground, state.pending_ground, state.ground_arrived, state.ground_adjusted = nil, nil, nil, nil
	if state.original_min_distance ~= nil then
		hero.transfer.min_distance = state.original_min_distance
		state.original_min_distance = nil
	end
	state.route = nil
	state.phase, state.pending_anchor, state.relocation_target = nil, nil, nil
	state.waiting_for_shot, state.air_shot_ts = nil, nil
	state.economy = nil
	state.flight_job, state.skill_job, state.skill_plan, state.request_job = nil, nil, nil, nil
	state.command_pos, state.pending_route = nil, nil
	state.recovering, state.rest_pending, state.rest_anchor, state.input_command = nil, nil, nil, nil
	state.breath_window, state.cast_kind, state.stun_open, state.followup = nil, nil, nil, nil
	state.rest_adjusted = nil
	state.rest_job, state.rest_zone, state.rest_return_anchor, state.next_rest_check = nil, nil, nil, nil
	state.breath_open, state.cast_committed = nil, nil
	state.ready_plan, state.confirmed_at, state.next_confirm_check, state.rejected_landing = nil, nil, nil, nil
	if hero.dragon then hero.dragon._illiana_patrol = nil end
end

function M:build_route(hero, anchor)
	return Flight.build(self, hero, anchor)
end

function M:restore_target(hero, state)
	state.target = state.target or copy(hero.pos)
	hero.nav_rally.pos = state.target
	hero.nav_rally.center = copy(state.target)
	hero.nav_rally.new = false
end

function M:notice(message)
	self.notice_text = message
	self.notice_until = (self.store and self.store.tick_ts or 0) + 4
	self.status = message
end

function M:begin(hero, state, anchor, route)
	Kite.clear(hero, state)
	Drop.clear(hero, state)
	state.next_kite_check = nil
	state.melee_retreat, state.next_melee_check = nil, nil
	state.rotation, state.mark_open, state.breath_open, state.stun_open = nil, nil, nil, nil
	route = route or self:build_route(hero, anchor)
	if not route then
		if state.route and state.route:valid(self.paths) then
			route, anchor = state.route, state.anchor
		else
			self:stop(hero, state)
			self:notice("No suitable road here - normal movement")
			return false
		end
	end
	if not state.breath_window then Cycle.release(state) end
	state.due_at, state.goals, state.relocation_target, state.cast_committed = nil, nil, nil, nil
	state.ready_plan, state.confirmed_at, state.next_confirm_check = nil, nil, nil
	state.waiting_for_shot, state.air_shot_ts = nil, nil
	state.economy = nil
	state.flight_job, state.skill_job, state.skill_plan = nil, nil, nil
	state.anchor = copy(anchor)
	state.defense_anchor = state.defense_anchor or copy(anchor)
	state.route = route
	state.phase, state.next_cycle_check = "patrol", 0
	state.next_lane_check = (self.store and self.store.tick_ts or 0) + config.lane_check_interval
	state.target = state.target or hero.nav_rally.pos
	state.original_min_distance = state.original_min_distance or hero.transfer.min_distance
	state.was_dead = false
	hero.transfer.min_distance = 0

	local target = route:flight_target(hero.pos)
	state.target.x, state.target.y = target.x, target.y
	hero.nav_rally.pos = state.target
	hero.nav_rally.center = copy(state.target)
	-- Let the original rider coroutine observe a new rally once. Subsequent road
	-- movement mutates this target in place and never interrupts ranged attacks.
	hero.nav_rally.new = true
	if hero.dragon then
		hero.dragon._illiana_patrol = { hero = hero, state = state }
		if mounted(hero) then
			hero.dragon.ride_to = state.target
			hero.dragon.carry_to = state.target
		end
	end
	self.status = route.hover_pos and "Hovering - move Illiana to change position" or
		(route.closed and "Curve patrol - move Illiana to change area" or "Road patrol - move Illiana to change area")
	return true
end

function M:finish_request(hero, state, anchor, route)
	if not route then
		if state.pending_anchor or (state.route and state.route:valid(self.paths)) then
			self:restore_target(hero, state)
			self:notice(state.pending_anchor and "Point unavailable - keeping queued destination" or
				"Point unavailable - keeping previous patrol")
		else
			self:stop(hero, state)
			self:notice("No suitable road here - normal movement")
		end
		return false
	end
	if Cycle.busy(hero) then
		state.pending_anchor = copy(anchor)
		state.pending_route = route
		-- Finish the current skill before applying a new patrol center.
		self:restore_target(hero, state)
		self.status = "New patrol point queued - finishing current skill"
	else
		state.pending_anchor = nil
		self:begin(hero, state, anchor, route)
		state.relocation_target = copy(route.hover_pos or route:sample(route:project(anchor)))
		self.status = "Moving to new patrol center - skills deferred"
	end
	return true
end

function M:advance_request(hero, state)
	local request = state.request_job
	if not request then return end
	local done, route = Work.step(self, self.store, request)
	if not done then return true end
	state.request_job = nil
	return self:finish_request(hero, state, request.anchor, route)
end

function M:request(hero, state, anchor)
	Kite.clear(hero, state)
	Drop.clear(hero, state)
	state.kite_hit_until = nil
	state.after_mark_command = nil
	if self.mode == "mark" and Repeat.busy(hero) then
		state.manual_ground, state.pending_ground, state.pending_anchor, state.pending_route = nil, nil, nil, nil
		state.request_job, state.flight_job, state.skill_job, state.skill_plan = nil, nil, nil, nil
		state.rotation, state.mark_open, state.breath_open, state.stun_open = nil, nil, nil, nil
		state.after_mark_command, state.breath_window = copy(anchor), true
		Cycle.reserve(hero, state)
		self:restore_target(hero, state)
		self.status = "Flight command queued - finishing mark cancellation"
		return true
	end
	if Escape.active(hero) then return Escape.request(self, hero, state, anchor, "flight") end
	anchor = copy(anchor)
	if self.mode == "mark" and hero.pos ~= hero.dragon.pos then state.breath_window = true end
	state.rotation, state.mark_open, state.breath_open, state.stun_open = nil, nil, nil, nil
	Cycle.reserve(hero, state)
	state.manual_ground, state.pending_ground, state.ground_arrived, state.ground_adjusted = nil, nil, nil, nil
	state.rest_job, state.rest_zone, state.rest_return_anchor = nil, nil, nil
	if state.cast_committed and not Cycle.busy(hero) then
		state.breath_open, state.stun_open = nil, nil
		Cycle.reserve(hero, state)
	end
	-- Keep recovery reservations until pickup, including while the replacement
	-- route is being prepared, so a ready ground skill cannot delay departure.
	if state.recovering and state.reservations then state.breath_window = true end
	state.recovering, state.rest_pending, state.rest_anchor = nil, nil, nil
	state.rest_adjusted = nil
	state.rejected_landing = nil
	state.flight_job, state.skill_job, state.skill_plan = nil, nil, nil
	state.command_pos = hero.nav_rally.pos
	state.request_job = Work.start(function(checkpoint)
		local options = Flight.options(self, hero, anchor, self.store)
		options.checkpoint = checkpoint
		return Flight.build(self, hero, anchor, options)
	end)
	state.request_job.anchor = anchor
	-- Keep the existing flight or cast while preparing a replacement. A first
	-- rally can use normal native movement until its geometry is ready.
	if state.route or Cycle.busy(hero) then self:restore_target(hero, state) end
	return self:advance_request(hero, state)
end

function M:before_tick(store)
	if self.store ~= store then
		Faustus.clear()
		Input.clear(self)
		for hero, state in pairs(self.states) do self:stop(hero, state) end
		self.states = setmetatable({}, { __mode = "k" })
		self.defense_cache = nil
		Bolin.clear(self)
		Osnir.clear(self)
	end
	self.store = store
	Work.begin(self, store)
	if store.game_outcome then
		Faustus.clear()
		Input.clear(self)
		for hero, state in pairs(self.states) do self:stop(hero, state) end
		Bolin.clear(self)
		Osnir.clear(self)
		return
	end
	if store.paused then Input.clear(self); return end
	local gui = package.loaded.game_gui
	self.cinematic = gui and GUI_MODE_CINEMATIC_LOCK ~= nil and gui.mode == GUI_MODE_CINEMATIC_LOCK
	if self.cinematic then
		Faustus.clear()
		Input.clear(self)
		self.defense_cache = nil
		for hero, state in pairs(self.states) do
			if not state.cinematic then
				local rest = state.recovering and copy(state.rest_anchor)
				local resume = rest and copy(state.rest_return_anchor or state.rest_anchor)
				local ground = state.manual_ground
				self:stop(hero, state)
				state.cinematic_ground = ground
				state.cinematic, state.cinematic_rest, state.cinematic_return = true, rest, resume
			end
		end
		Bolin.clear(self)
		Osnir.clear(self)
		return
	end
	Bolin.update(self, store)
	Osnir.update(self, store)
	if not self.enabled then return end
	for _, hero in self.entities:filter_iter(store.entities, "hero", "nav_rally") do
		if hero.template_name == "hero_illiana" and hero.transfer and not hero.pending_removal then
			local state = self.states[hero]
			if not state then
				state = {}
				self.states[hero] = state
			end
			Kite.observe(hero, state, store.tick_ts)
			if state.cinematic then
				state.cinematic = nil
				if state.cinematic_ground and not hero.health.dead then
					-- Story migration owns its destination; keep ground mode without
					-- restoring the old point or replaying an unconsumed command.
					state.manual_ground, state.phase, state.ground_arrived = true, "manual_ground", true
					state.anchor = copy(hero.nav_rally.center or hero.pos)
					state.target, state.defense_anchor = hero.nav_rally.pos, copy(state.anchor)
				elseif (state.anchor or state.cinematic_rest) and not hero.health.dead then
					local relocated = hero.nav_rally.pos ~= state.target
					local anchor = relocated and hero.nav_rally.center or state.cinematic_rest or state.anchor
					local resume = relocated and anchor or state.cinematic_return or anchor
					-- Stage relocation replaces the defense point; native cinematic
					-- healing completes independently of the manual recovery latch.
					if relocated or not state.defense_anchor then state.defense_anchor = copy(anchor) end
					if state.cinematic_rest and Rest.injured(hero) and not state.rest_suppressed then
						if #Defense.zones(self, store) > 0 then Rest.plan(self, hero, state, nil, nil, resume)
						else Rest.request(self, hero, state, anchor, nil, resume) end
					else
						self:request(hero, state, resume)
					end
				end
				state.cinematic_rest, state.cinematic_return = nil, nil
				state.cinematic_ground = nil
			end
			if hero.health.dead then
				if not state.was_dead then
					if self.ground_selection and self.ground_selection.hero == hero then Input.clear(self) end
					local ground = self.mode == "mark" and state.manual_ground
					self:stop(hero, state)
					state.death_ground = ground
					state.was_dead = true
					if mounted(hero) then
						hero.dragon.cancel_transfer = true
					end
				end
			elseif state.was_dead and state.anchor and hero.ui.can_click and not state.request_job then
				if state.death_ground then
					state.was_dead, state.death_ground = false, nil
					state.manual_ground, state.phase = true, "manual_ground"
					state.anchor, state.target = copy(hero.nav_rally.center or hero.pos), hero.nav_rally.pos
				else self:request(hero, state, state.anchor) end
			elseif hero.nav_rally.new and hero.nav_rally.pos ~= state.target and hero.nav_rally.pos ~= state.command_pos then
				local command = state.input_command
				state.input_command = nil
				local anchor = hero.nav_rally.center or hero.nav_rally.pos
				if command and command.target == hero.nav_rally.pos then
					if command.mode == "ground" then
						Ground.request(self, hero, state, anchor)
					elseif command.mode == "flight" then
						state.rest_suppressed = true
						state.defense_anchor = copy(anchor)
						self:request(hero, state, anchor)
					else Rest.command(self, hero, state, anchor) end
				else
					state.defense_anchor = copy(anchor)
					self:request(hero, state, anchor)
				end
			elseif state.after_mark_command and not Repeat.busy(hero) then
				local anchor = state.after_mark_command
				state.after_mark_command = nil
				self:request(hero, state, anchor)
			elseif state.pending_anchor and not state.request_job and not Cycle.busy(hero) then
				local pending = state.pending_anchor
				state.pending_anchor = nil
				local route = state.pending_route
				state.pending_route = nil
				self:finish_request(hero, state, pending, route)
			elseif state.route and not state.manual_ground and not state.recovering and not state.cast_committed and not state.route:valid(self.paths) then
				local anchor = state.anchor
				self:stop(hero, state)
				self:request(hero, state, anchor)
			end
			if state.request_job and not hero.health.dead then self:advance_request(hero, state) end
			if self.mode ~= "mark" and not hero.health.dead and hero.dragon and not state.manual_ground and not state.escape and not state.mark_kite then
				Rest.check(self, hero, state)
			end
			if state.escape and not hero.health.dead then
				local command = Escape.update(self, hero, state)
				if command then
					if command.mode == "ground" then Ground.request(self, hero, state, command.anchor)
					else self:request(hero, state, command.anchor) end
				end
			elseif state.manual_ground and not hero.health.dead and hero.dragon then
				Ground.update(self, hero, state)
			elseif state.recovering and not hero.health.dead then
				Rest.update(self, hero, state)
			elseif state.route and hero.dragon then
				hero.dragon._illiana_patrol = hero.dragon._illiana_patrol or { hero = hero, state = state }
				if not state.after_mark_command and not state.pending_anchor and not state.request_job and not state.rest_job then
					if self.mode == "mark" then Drop.update(self, hero, state, store)
					else Cycle.update(self, hero, state, store) end
					Flight.update(self, hero, state, store)
				else
					self.status = state.rest_job and "Finding a safe healing area near map exits" or
						(state.request_job and "Planning new patrol center" or "New patrol point queued - finishing current skill")
				end
			elseif self.mode ~= "mark" and hero.dragon and not hero.health.dead and not hero.nav_rally.new then
				if Kite.update(self, hero, state, store, Cycle, true) == "done" then
					Cycle.release(state)
					state.breath_window, state.mark_open = nil, nil
				end
			end
		end
	end
end

function M:after_tick(store)
	Rider.after_tick()
	Repeat.after_tick(store)
end

function M:flight_step(dragon, dt, dest)
	local entry = dragon._illiana_patrol
	if not self.enabled or self.cinematic or not entry or not entry.state.route or
		(entry.state.phase ~= "patrol" and entry.state.phase ~= "approach") or
		not dragon.carry_to or dragon.cancel_transfer then return false end
	local hero, state = entry.hero, entry.state
	if hero.health.dead or not mounted(hero) or dt <= 0 then return false end

	local travel = dragon.force_motion.max_v * dt
	local pos = state.phase == "approach" and Route.towards(dragon.pos, state.landing, travel) or state.route:advance(dragon.pos, travel)
	local dx, dy = pos.x - dragon.pos.x, pos.y - dragon.pos.y
	dragon.pos.x, dragon.pos.y = pos.x, pos.y
	dragon.force_motion.v.x, dragon.force_motion.v.y = dx / dt, dy / dt
	dragon.force_motion.a.x, dragon.force_motion.a.y = 0, 0
	if math.abs(dx) > 0.001 then dragon.render.sprites[1].flip_x = dx < 0 end

	-- The original dragon checks this local destination after yielding. Keep it
	-- away from the rider while road progress is driven by arc length above.
	local target = state.route:flight_target(pos)
	state.target.x, state.target.y = target.x, target.y
	dest.x, dest.y = target.x, target.y
	dragon.ride_to, dragon.carry_to = state.target, state.target
	hero.nav_rally.center.x, hero.nav_rally.center.y = target.x, target.y
	return true
end

function M:install_hooks()
	Input.install(self)
	Rider.install(self)
	Bolin.install(self)
	Osnir.install(self)
	Faustus.install(self)
	Kite.install(self)
	Repeat.install(self)
	Drop.install(self)
	local systems, utils = package.loaded.systems, package.loaded.utils
	if not systems or not utils or not systems.main_script then return end
	self.paths = require("path_db")
	self.entities = require("entity_db")
	if systems.main_script.on_queue and not systems.main_script._bolin_step_hook then
		local original = systems.main_script.on_queue
		systems.main_script.on_queue = function(system, entity, store, insertion)
			local result = original(system, entity, store, insertion)
			if insertion then
				Faustus.record(M, entity, store)
				Bolin.record(M, entity, store)
				Cycle.record_projectile(M, entity, store)
				Repeat.record(M, entity, store)
				Rider.record(M, entity, store)
			end
			return result
		end
		systems.main_script._bolin_step_hook = true
	end
	if not systems.main_script._illiana_patrol_hook then
		local original = systems.main_script.on_update
		systems.main_script.on_update = function(system, dt, ts, store)
			M:before_tick(store)
			Repeat.before_tick(M, store)
			Rider.before_tick(M, store)
			local result = original(system, dt, ts, store)
			M:after_tick(store)
			return result
		end
		systems.main_script._illiana_patrol_hook = true
	end
	if not utils._illiana_patrol_hook then
		local original = utils.force_motion_step
		utils.force_motion_step = function(entity, dt, dest)
			if not Drop.dragon_step(entity, dest) and not Kite.dragon_step(entity, dest) and not M:flight_step(entity, dt, dest) then
				return original(entity, dt, dest)
			end
		end
		utils._illiana_patrol_hook = true
	end
	local su = package.loaded.script_utils
	if su and su.hero_gain_xp_from_skill and not su._illiana_cycle_hook then
		local original = su.hero_gain_xp_from_skill
		su.hero_gain_xp_from_skill = function(hero, skill, ...)
			local result = original(hero, skill, ...)
			local state = M.states[hero]
			if state and M.store then Cycle.record(hero, state, skill, M.store.tick_ts) end
			return result
		end
		su._illiana_cycle_hook = true
	end
end

function M:game_init()
	self:install_hooks()
end

function M:update()
	self:install_hooks()
end

function M:keypressed(key, isrepeat)
	if Input.keypressed(self, key, isrepeat) then return end
	if not isrepeat and key == config.bolin_mode_key and self.compatible then
		self.bolin_rapid_only = not self.bolin_rapid_only
		self:notice(self.bolin_rapid_only and "Bolin F6 ON - rapid fire only" or "Bolin F6 OFF - smoke mortar allowed")
		return
	end
end

function M:draw_status()
	UI.draw(self)
end

function M:toggle_faustus()
	if not self.compatible then return end
	self.faustus_enabled = not self.faustus_enabled
	Faustus.clear()
end

function M:toggle_osnir()
	if not self.compatible then return end
	self.osnir_enabled = not self.osnir_enabled
	Osnir.clear(self)
end

function M:toggle_bolin()
	if not self.compatible then return end
	self.bolin_enabled = not self.bolin_enabled
	Bolin.clear(self)
	print("[Idealized KR6] " .. self.bolin_status)
end

local supported_versions = {
	["1.01.008"] = true,
	["1.02.004"] = true,
	["2.00.022"] = true,
	["3.00.014"] = true,
}

function M:init()
	require("mods.illiana_patrol.osnir_audio").start_log(self.version)
	self.compatible = not version or supported_versions[version.string_short] == true
	if not self.compatible then
		self.enabled = false
		self.bolin_enabled = false
		self.osnir_enabled = false
		self.faustus_enabled = false
		Faustus.clear()
		Bolin.clear(self)
		Osnir.clear(self)
		self.status = "Unverified game version - automatic controls unavailable"
	end
	local draw = love.draw
	love.draw = function(...)
		draw(...)
		M:draw_status()
	end
	local mousepressed, mousereleased = love.mousepressed, love.mousereleased
	love.mousepressed = function(x, y, button, ...)
		if UI.mousepressed(M, x, y, button) then return end
		if mousepressed then return mousepressed(x, y, button, ...) end
	end
	love.mousereleased = function(x, y, button, ...)
		if UI.mousereleased(M, button) then return end
		if mousereleased then return mousereleased(x, y, button, ...) end
	end
	self:install_hooks()
	print("[Idealized KR6] Loaded " .. self.version .. " / " .. tostring(version and version.string_short))
end

custom_script = M
return M
