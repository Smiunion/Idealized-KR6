local Artwork = {}
local icons = { skills = "hero_illiana_skill_icon_06", mark = "hero_illiana_skill_icon_01", bolin = "hero_bolin_skill_icon_04", osnir = "hero_osnir_skill_icon_02", faustus = "hero_faustus_skill_icon_03" }

function Artwork.load(name)
	local icon = assert(icons[name], "unknown portrait control")
	local path = (KR_PATH_ASSETS_GAME_TARGET or "_assets/kr6-desktop") .. "/images/ipad/"
	local sprites = assert(love.filesystem.load(path .. "room_tower.lua"))()
	local sheets, cropped = {}, {}
	local function sprite(key)
		if cropped[key] then return cropped[key] end
		local item = assert(sprites[key], "missing native sprite: " .. key)
		local sheet = sheets[item.a_name]
		if not sheet then
			sheet = love.image.newImageData(path .. item.a_name)
			sheets[item.a_name] = sheet
		end
		local q = item.f_quad
		local data = love.image.newImageData(q[3], q[4])
		data:paste(sheet, 0, 0, q[1], q[2], q[3], q[4])
		local result = { image = love.graphics.newImage(data), size = item.size, trim = item.trim }
		cropped[key] = result
		return result
	end
	local function button(icon_name, frame_name)
		local art, frame = sprite(icon_name), sprite(frame_name)
		return { width = frame.size[1], height = frame.size[2], layers = {
			{ image = art.image, x = math.floor((frame.size[1] - art.size[1]) / 2) + art.trim[1],
				y = math.floor((frame.size[2] - art.size[2]) / 2) + art.trim[2] },
			{ image = frame.image, x = frame.trim[1], y = frame.trim[2] }
		} }
	end
	-- Only the small crops remain alive; full atlas pixels are not held by the UI.
	return {
		on = button(icon, "room_tower_image_frame_special_skill_ulti_"),
		off = button(icon .. "_disabled", "room_tower_image_frame_special_skill_disabled_")
	}
end

local function layer(g, button, item, bounds)
	local sx, sy = bounds.width / button.width, bounds.image_height / button.height
	g.draw(item.image, bounds.x + item.x * sx, bounds.y + item.y * sy, 0, sx, sy)
end

function Artwork.draw(g, button, bounds)
	for _, item in ipairs(button.layers) do layer(g, button, item, bounds) end
end

-- Clip only the original bright frame, clockwise from twelve o'clock.
-- Icon brightness indicates automation; frame progress independently shows CD.
function Artwork.cooldown(g, pair, bounds, active, progress)
	local icon = pair[active and "on" or "off"]
	layer(g, icon, icon.layers[1], bounds)
	layer(g, pair.off, pair.off.layers[2], bounds)
	if progress <= 0 then return end
	if progress < 1 then
		g.stencil(function()
			local cx, cy = bounds.x + bounds.width / 2, bounds.y + bounds.image_height / 2
			local radius = math.sqrt(bounds.width ^ 2 + bounds.image_height ^ 2)
			local steps = math.max(1, math.ceil(progress * 64))
			local px, py
			for i = 0, steps do
				local angle = -math.pi / 2 + math.pi * 2 * progress * i / steps
				local x, y = cx + radius * math.cos(angle), cy + radius * math.sin(angle)
				if px then g.polygon("fill", cx, cy, px, py, x, y) end
				px, py = x, y
			end
		end, "replace", 1)
		g.setStencilTest("greater", 0)
	end
	layer(g, pair.on, pair.on.layers[2], bounds)
	if progress < 1 then g.setStencilTest() end
end

return Artwork
