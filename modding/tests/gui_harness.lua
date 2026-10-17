package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
require("klua.table")
local V = require("klua.vector")
local function stub(name, value) package.loaded[name] = value or {}; return package.loaded[name] end
local log = setmetatable({}, { __index = function() return function() end end })
function log:new() return self end
stub("klua.log", log)
for _, name in ipairs({ "klove.kui", "klove.kui_db", "klove.utf8_string", "achievements", "klove.font_db",
	"klove.image_db", "klove.input_state_machine", "level_utils", "sound_db", "klove.shader_db",
	"screen_utils", "script_utils", "entity_db", "utils", "path_db", "grid_db", "game_settings",
	"gui_utils", "storage", "remote_config", "upgrades", "wave_db", "klove.sso", "features",
	"data.balance.balance", "kviews_gg_sequels", "kviews_game_gui_sequels", "kviews_game_gui_game",
	"platform_services", "data.game_gui_data" }) do stub(name) end
stub("hump.timer", { new = function() return {} end })
stub("klove.tween", { new = function() return {} end })
stub("hump.signal", { emit = function() end })
stub("middleclass", function(name, base) return { static = {}, super = base } end)
package.loaded["klove.input_state_machine"].skip_rate_limit = {}
love = { graphics = {} }
IS_MOBILE, IS_KR5, IS_TRILOGY, IS_SEQUEL, DEBUG = false, false, false, true, false
OVT = function(value) return value end
TEXTURE_SIZE_ALIAS = { ipad = "ipad" }
FPS = 30
assert(loadfile("modding/originals/all/constants.lua"))()
stub("constants")
local gui = assert(loadfile("modding/originals/sequels/game_gui.lua"))()
package.loaded.game_gui = gui
return { gui = gui, vector = V }
