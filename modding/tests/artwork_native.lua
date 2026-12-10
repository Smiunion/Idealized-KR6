package.path = "./?.lua;" .. package.path
local Artwork = require("mods.illiana_patrol.artwork")
local root = "_assets/kr6-desktop/images/ipad/"
local sprites = assert(loadfile("modding/scratch/runtime/ui/room_tower.lua"))()
local reads, uploads, draws = 0, 0, {}
local manifest = assert(io.open("modding/scratch/artwork-crops.tsv", "w"))
love = {
	filesystem = { load = function(path)
		assert(path == root .. "room_tower.lua")
		return function() return sprites end
	end },
	image = { newImageData = function(w, h)
		if type(w) == "string" then
			assert(w == root .. "room_tower-1.png")
			reads = reads + 1
			return { path = w }
		end
		assert(w > 0 and h > 0 and w < 200 and h < 200, "uploaded a full atlas")
		return { width = w, height = h, paste = function(self, sheet, dx, dy, x, y, cw, ch)
			assert(dx == 0 and dy == 0 and cw == w and ch == h)
			self.source, self.crop = sheet.path, { x, y, cw, ch }
		end }
	end },
	graphics = { newImage = function(data) uploads = uploads + 1; return data end }
}
local names = { "mark", "skills", "bolin", "osnir" }
if sprites.hero_faustus_skill_icon_03 then
	names[#names + 1] = "faustus"
else print("SKIP: this installed build has no Faustus native atlas") end
for _, name in ipairs(names) do
	local pair = Artwork.load(name)
	for _, mode in ipairs({ "on", "off" }) do
		local button = pair[mode]
		assert(button.width == 157 and button.height == 141 and #button.layers == 2)
		assert(button.layers[1].x == 19 and button.layers[1].y == 19)
		assert(button.layers[2].x == 0 and button.layers[2].y == 0)
		for _, layer in ipairs(button.layers) do
			local q = layer.image.crop
			manifest:write(table.concat({ name .. "-" .. mode, layer.image.source,
				q[1], q[2], q[3], q[4], layer.x, layer.y }, "\t"), "\n")
		end
		Artwork.draw({ draw = function(image, x, y, angle, sx, sy)
			draws[#draws + 1] = { image = image, x = x, y = y }
			assert(angle == 0 and sx == 0.5 and sy == 0.5)
		end }, button, { x = 20, y = 30, width = 78.5, image_height = 70.5 })
		assert(draws[#draws - 1].x == 29.5 and draws[#draws - 1].y == 39.5)
		assert(draws[#draws].x == 20 and draws[#draws].y == 30)
	end
end
manifest:close()
assert(reads == #names and uploads == #names * 4 and #draws == #names * 4)
assert(not pcall(Artwork.load, "unknown"))
local native_load = love.filesystem.load
love.filesystem.load = function() return nil, "missing native atlas" end
assert(not pcall(Artwork.load, "skills"), "missing atlas was silently accepted")
love.filesystem.load = native_load
print("PASS: installed native atlas; original sprite placement; small texture uploads; two layers per control; missing-asset failure")
