local config = require("mods.illiana_patrol.config")
local Input = {}

local function available(gui)
	local store = gui and gui.game and gui.game.store
	return store and not store.paused and not store.game_outcome and
		gui.mode ~= GUI_MODE_CINEMATIC_LOCK and gui.mode ~= GUI_MODE_TUTORIAL_LOCK and
		gui.mode ~= GUI_MODE_DISABLED
end

function Input.clear(owner)
	owner.ground_selection = nil
end

function Input.keypressed(owner, key, isrepeat)
	if key == "escape" then Input.clear(owner) end
	local osnir = key == config.osnir_hold_command_key
	if key ~= config.ground_command_key and not osnir then return false end
	if isrepeat then return true end
	Input.clear(owner)
	if osnir and not owner.osnir_enabled or not osnir and not owner.enabled then return true end
	local gui = package.loaded.game_gui
	if not available(gui) or not gui.window or not gui.c_select_hero then return true end
	for _, name in ipairs({ "hero_portraits_view", "stage_hero_portraits_view" }) do
		local view = gui.window:ci(name)
		for _, portrait in ipairs(view and not view.hidden and view.children or {}) do
			local hero = portrait.hero_entity
			if hero and hero.template_name == (osnir and "hero_osnir" or "hero_illiana") and not hero.pending_removal and
				hero.ui and hero.ui.can_select and not (hero.health and hero.health.dead) and
				gui.q_is_hero_active({}, portrait.hero_idx) then
				gui.c_select_hero({ hero_id = hero.id }, portrait.hero_idx)
				if gui.selected_entity == hero and gui.mode == GUI_MODE_RALLY_HERO then
					owner.ground_selection = { hero = hero, store = gui.game.store }
				end
				return true
			end
		end
	end
	return true
end

local function managed(owner, hero)
	if not owner.enabled or not hero or hero.template_name ~= "hero_illiana" or
		not hero.nav_rally or not hero.nav_grid or not hero.dragon then return false end
	local state = owner.states[hero]
	return state and (state.route or state.recovering or state.manual_ground or state.escape or hero.pos == hero.dragon.pos)
end

function Input.install(owner)
	local gui = package.loaded.game_gui
	local paths, grid = package.loaded.path_db, package.loaded.grid_db
	if not gui or not gui.q_can_set_rally or not paths or not grid or gui._illiana_input_hook then return end
	local original = gui.q_can_set_rally
	local function can_set_rally(ctx, ...)
		local hero = gui.selected_entity
		if not managed(owner, hero) then return original(ctx, ...) end
		local store = gui.game and gui.game.store
		if not ctx or (store and (store.paused or store.game_outcome)) or
			(GUI_MODE_CINEMATIC_LOCK and gui.mode == GUI_MODE_CINEMATIC_LOCK) or
			(hero.health and hero.health.dead) or (hero.ui and hero.ui.can_select == false) then return false end
		local x, y, wx, wy = gui.get_pos_from_ctx(ctx)
		if not wx then return false end
		-- An airborne curve point need not be walkable. Validate the destination
		-- with the native road/terrain rules; the carrier handles the approach.
		if (not hero.nav_rally.requires_node_nearby or paths:valid_node_nearby(wx, wy, nil, NF_RALLY)) and
			grid:cell_is_only(wx, wy, hero.nav_grid.valid_terrains_dest) then
			ctx.cached_waypoints, ctx.rally_point_snap = nil, nil
			return true
		end
		gui:show_feedback("error", x, y, wx, wy)
		return false
	end
	gui.q_can_set_rally = can_set_rally
	local original_set = gui.c_set_rally
	local function set_rally(ctx, ...)
		local hero = gui.selected_entity
		local state = hero and owner.states[hero]
		local tracked = owner.enabled and state and hero.template_name == "hero_illiana"
		local osnir = owner.osnir_enabled and hero and hero.template_name == "hero_osnir"
		local selection = owner.ground_selection
		local ground = selection and selection.hero == hero and selection.store == gui.game.store
		local previous = (tracked or osnir) and hero.nav_rally.pos
		local result = original_set(ctx, ...)
		if (tracked or osnir) and hero.nav_rally.new and hero.nav_rally.pos ~= previous then
			if osnir then require("mods.illiana_patrol.osnir").set_hold(owner, hero, ground == true)
			else state.input_command = { target = hero.nav_rally.pos, mode = ground and "ground" or "flight" } end
			Input.clear(owner)
		end
		return result
	end
	if original_set then gui.c_set_rally = set_rally end
	local replacements = { [original] = can_set_rally }
	if original_set then replacements[original_set] = set_rally end
	for _, name in ipairs({ "c_select_hero", "c_deselect", "c_deselect_heros" }) do
		local previous = gui[name]
		if previous then
			local function wrapped(...)
				Input.clear(owner)
				return previous(...)
			end
			gui[name], replacements[previous] = wrapped, wrapped
		end
	end
	-- Starting a drag deselects natively. Keep the one-shot intent only when
	-- dragging the same hero that was just selected with the dedicated key.
	local drag = gui.c_drag_entity
	if drag then
		local function wrapped(...)
			local selection = owner.ground_selection
			local same = selection and selection.hero == gui.pressed_entity
			local result = drag(...)
			if same then owner.ground_selection = selection end
			return result
		end
		gui.c_drag_entity, replacements[drag] = wrapped, wrapped
	end
	-- Some input-state rules retain function references rather than looking up
	-- the predicate through game_gui when an event arrives.
	for _, rules in pairs(gui.ism_data or {}) do
		for _, rule in ipairs(rules) do
			if replacements[rule[2]] then rule[2] = replacements[rule[2]] end
			if replacements[rule[4]] then rule[4] = replacements[rule[4]] end
		end
	end
	gui._illiana_input_hook = true
end

return Input
