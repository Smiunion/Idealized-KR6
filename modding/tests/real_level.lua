local Level = {}

function Level.load(number, grid_name)
	local prefix = string.format("modding/scratch/runtime/maps/level%02d_", number)
	local terrain = assert(loadfile(prefix .. (grid_name or "grid") .. ".lua"))()
	local data = assert(loadfile(prefix .. "data.lua"))()
	local grid = package.loaded.grid_db or {}
	function grid:cell_type(x, y)
		local i, j = math.ceil((x - terrain.ox) / 16), math.ceil((y - terrain.oy) / 16)
		return terrain.grid[i] and terrain.grid[i][j] or TERRAIN_NONE
	end
	package.loaded.grid_db = grid
	local log = setmetatable({}, { __index = function() return function() end end })
	function log:new() return self end
	package.loaded["klua.log"], package.loaded.serpent = log, {}
	love = love or {}
	love.filesystem = {
		isFile = function() return true end,
		load = function() return loadfile(prefix .. "paths.lua") end
	}
	KR_PATH_GAME = "kr6"
	local paths = assert(loadfile("modding/originals/all/path_db.lua"))()
	local pan = data.pan_extension or {}
	local bounds = { left = (1024 - math.ceil(768 * 16 / 9)) / 2, right = (1024 + math.ceil(768 * 16 / 9)) / 2,
		bottom = pan.bottom or 0, top = 768 + (pan.top or 0) }
	paths:load(string.format("level%02d", number), bounds)
	return paths, grid, bounds, terrain, data
end

return Level
