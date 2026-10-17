package.path = "./?.lua;" .. package.path
local Artwork = require("mods.illiana_patrol.artwork")
local pair = {}
for _, name in ipairs({ "on", "off" }) do
	pair[name] = { width = 157, height = 141,
		layers = { { image = name .. "-icon", x = 19, y = 19 }, { image = name .. "-frame", x = 0, y = 0 } } }
end
local vertices, draws, clipping, clips = {}, {}, false, 0
local g = {
	draw = function(image) draws[#draws + 1] = { image, clipping } end,
	stencil = function(fn, action, value) assert(action == "replace" and value == 1); clips = clips + 1; fn() end,
	setStencilTest = function(compare, value) clipping = compare ~= nil; if clipping then assert(compare == "greater" and value == 0) end end,
	polygon = function(mode, ...) assert(mode == "fill"); vertices[#vertices + 1] = { ... }; assert(#vertices[#vertices] == 6) end
}
local bounds = { x = 100, y = 200, width = 48, image_height = 48 * 141 / 157 }
for _, progress in ipairs({ 0, 0.25, 0.5, 0.75, 1 }) do
	draws, vertices = {}, {}
	local before = clips
	Artwork.cooldown(g, pair, bounds, true, progress)
	assert(draws[1][1] == "on-icon" and draws[2][1] == "off-frame")
	assert(not draws[1][2] and not draws[2][2] and not clipping)
	if progress == 0 then assert(#draws == 2 and clips == before)
	else assert(#draws == 3 and draws[3][1] == "on-frame") end
	if progress > 0 and progress < 1 then
		assert(draws[3][2] and #vertices > 0 and clips == before + 1)
		local cx, cy = bounds.x + bounds.width / 2, bounds.y + bounds.image_height / 2
		local first, last = vertices[1], vertices[#vertices]
		assert(first[1] == cx and first[2] == cy and math.abs(first[3] - cx) < 0.001 and first[4] < cy)
		local angle = -math.pi / 2 + progress * math.pi * 2
		local radius = math.sqrt(bounds.width ^ 2 + bounds.image_height ^ 2)
		assert(math.abs(last[5] - cx - radius * math.cos(angle)) < 0.001)
		assert(math.abs(last[6] - cy - radius * math.sin(angle)) < 0.001)
	end
end
draws = {}
Artwork.cooldown(g, pair, bounds, false, 1)
assert(draws[1][1] == "off-icon" and draws[3][1] == "on-frame", "F7 state replaced actual cooldown progress")
print("PASS: native frame only, clockwise 0/25/50/75/100 percent clips, convex triangles and independent F7 icon brightness")
