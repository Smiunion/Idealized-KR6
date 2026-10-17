local Artwork = {}
local icons = { skills = "hero_illiana_skill_icon_06", bolin = "hero_bolin_skill_icon_04" }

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

function Artwork.draw(g, button, bounds)
	local sx, sy = bounds.width / button.width, bounds.image_height / button.height
	for _, layer in ipairs(button.layers) do
		g.draw(layer.image, bounds.x + layer.x * sx, bounds.y + layer.y * sy, 0, sx, sy)
	end
end

return Artwork
