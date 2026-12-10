local config = require("mods.illiana_patrol.config")
local Artwork = require("mods.illiana_patrol.artwork")
local UI = {}
local controls = {
	{ template = "hero_illiana", artwork = "mark", read_only = true },
	{ template = "hero_illiana", artwork = "skills", read_only = true },
	{ template = "hero_bolin", artwork = "bolin" },
	{ template = "hero_osnir", artwork = "osnir" },
	{ template = "hero_faustus", artwork = "faustus" }
}

local function visible(view)
	while view do
		if view.hidden or view.alpha == 0 then return false end
		view = view.parent
	end
	return true
end

function UI.bounds(owner, template, artwork)
	template = template or "hero_illiana"
	artwork = artwork or (template == "hero_illiana" and "skills" or "bolin")
	local gui, store = package.loaded.game_gui, owner.store
	if not config.show_status or not gui or not gui.window or not store or store.paused or
		store.game_over or store.game_won or owner.cinematic or
		(GUI_MODE_CINEMATIC_LOCK ~= nil and gui.mode == GUI_MODE_CINEMATIC_LOCK) then return end
	local group = gui.window:ci("hero_portraits_view")
	for _, portrait in ipairs(group and group.children or {}) do
		local hero = portrait.hero_entity
		if hero and hero.template_name == template and not hero.pending_removal and
			portrait.view_to_screen and portrait.size and visible(portrait) then
			local left, top = portrait:view_to_screen(0, 0)
			local right = portrait:view_to_screen(portrait.size.x, 0)
			local width = math.max(32, math.min(48, (right - left) * 0.48))
			local span, gap = width, math.min(6, (right - left) * 0.06)
			if template == "hero_illiana" then
				width = math.min(48, (right - left - gap - 4) / 2)
				span = width * 2 + gap
			end
			local height = width * 141 / 157
			local sw, sh = love.graphics.getWidth(), love.graphics.getHeight()
			if top < 0 or top > sh or right < 0 or left > sw or right <= left then return end
			local x = math.max(4, math.min(sw - span - 4, (left + right - span) / 2))
			if template == "hero_illiana" and artwork == "skills" then x = x + width + gap end
			return { x = x,
				y = math.max(4, top - height - 6), width = width, height = height,
				image_height = height, hero = hero }
		end
	end
end

local function inside(bounds, x, y)
	return bounds and x >= bounds.x and x <= bounds.x + bounds.width and
		y >= bounds.y and y <= bounds.y + bounds.height
end

function UI.mousepressed(owner, x, y, button)
	local left, right = button == 1 or button == "l", button == 2 or button == "r"
	if not left and not right then return false end
	for _, control in ipairs(controls) do
		if inside(UI.bounds(owner, control.template, control.artwork), x, y) then
			owner.ui_pressed = left and 1 or 2
			if control.read_only then return true
			elseif control.template == "hero_osnir" then
				if left then owner:toggle_osnir() end
			elseif control.template == "hero_faustus" then
				if left then owner:toggle_faustus() end
			elseif right then owner:keypressed(config.bolin_mode_key, false)
			else owner:toggle_bolin() end
			return true
		end
	end
	return false
end

function UI.ground_active(owner, hero)
	local state = owner.states and owner.states[hero]
	if not owner.enabled or owner.compatible == false or not state or hero.pending_removal or
		hero.health and hero.health.dead then return false end
	if state.escape then return state.escape.mode == "ground" end
	return state.manual_ground == true
end

function UI.mark_active(owner, hero)
	return owner.enabled and owner.compatible ~= false and not hero.pending_removal and
		not (hero.health and hero.health.dead)
end

function UI.progress(owner, hero, name)
	local attack = name == "mark" and hero.dragon and hero.dragon.ranged and hero.dragon.ranged.attacks[2] or
		name == "skills" and hero.timed_attacks and hero.timed_attacks.list[3]
	if not attack or attack.disabled or type(attack.ts) ~= "number" then return 0, false end
	local state = owner.states and owner.states[hero]
	local cooldown = state and state.reservations and state.reservations[attack] or attack.cooldown
	if type(cooldown) ~= "number" or cooldown == math.huge then return 0, false end
	if cooldown <= 0 then return 1, true end
	return math.max(0, math.min(1, ((owner.store.tick_ts or 0) - attack.ts) / cooldown)), true
end

function UI.mousereleased(owner, button)
	local released = (button == 1 or button == "l") and 1 or (button == 2 or button == "r") and 2
	if released and owner.ui_pressed == released then
		owner.ui_pressed = nil
		return true
	end
	return false
end

local function images(owner, name)
	owner.ui_images = owner.ui_images or {}
	if owner.ui_images[name] == nil then
		local ok, images = pcall(Artwork.load, name)
		owner.ui_images[name] = ok and images or false
		if not ok then
			print("[Idealized KR6] UI artwork unavailable (" .. name .. "): " .. tostring(images))
			owner.ui_asset_error = true
		end
	end
	return owner.ui_images[name]
end

local function draw_rapid_mode(g, bounds, active)
	local x, y, w, h = bounds.x, bounds.y, bounds.width, bounds.height
	local alpha = active and 255 or 120
	g.setLineWidth(math.max(1, w / 30))
	g.setColor(255, 226, 110, alpha)
	g.polygon("line", x + w * 0.27, y + 1, x + w * 0.73, y + 1,
		x + w - 1, y + h / 2, x + w * 0.73, y + h - 1,
		x + w * 0.27, y + h - 1, x + 1, y + h / 2)
	local r = w * 0.15
	local cx, cy = x + w - r - 1, y + r + 1
	g.setColor(15, 24, 31, alpha)
	g.circle("fill", cx, cy, r)
	g.setColor(255, 226, 110, alpha)
	g.circle("line", cx, cy, r)
	for _, dx in ipairs({ -r * 0.45, r * 0.1 }) do
		g.line(cx + dx, cy - r * 0.4, cx + dx + r * 0.35, cy, cx + dx, cy + r * 0.4)
	end
end

function UI.draw(owner)
	local g = love.graphics
	for _, control in ipairs(controls) do
		local bounds = UI.bounds(owner, control.template, control.artwork)
		if bounds then
			local available, active
			if control.template == "hero_faustus" then
				available, active = owner.compatible ~= false, owner.faustus_enabled
			elseif control.template == "hero_bolin" then
				available, active = owner.compatible ~= false, owner.bolin_enabled
			elseif control.template == "hero_osnir" then
				available = owner.compatible ~= false
				local skill = bounds.hero.hero and bounds.hero.hero.skills.skill_a
				active = owner.osnir_enabled and skill and skill.level > 0 and
					not (bounds.hero.health and bounds.hero.health.dead)
			elseif control.artwork == "mark" then
				available, active = owner.enabled, UI.mark_active(owner, bounds.hero)
			else
				available, active = owner.enabled, UI.ground_active(owner, bounds.hero)
			end
			local pair = images(owner, control.artwork)
			local image = pair and pair[available and active and "on" or "off"]
			if image then
				g.push("all")
				g.origin()
				g.setColor(255, 255, 255, available and 255 or 140)
				if control.template == "hero_illiana" then
					local progress, learned = UI.progress(owner, bounds.hero, control.artwork)
					Artwork.cooldown(g, pair, bounds, available and active and learned, progress)
				elseif control.template == "hero_osnir" then
					local state = owner.osnir_states and owner.osnir_states[bounds.hero]
					local running = available and active and not (state and state.hold)
					Artwork.cooldown(g, pair, bounds, available and active, running and 1 or 0)
				else Artwork.draw(g, image, bounds) end
				if control.template == "hero_bolin" and available and owner.bolin_rapid_only then
					draw_rapid_mode(g, bounds, owner.bolin_enabled)
				end
				g.pop()
			end
		end
	end
end

return UI
