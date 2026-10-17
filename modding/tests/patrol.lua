package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
local Route = require("mods.illiana_patrol.route")
local config = { patrol_radius = 220, minimum_path_length = 80 }
local function near(a, b) assert(math.abs(a - b) < 0.0001, tostring(a) .. " ~= " .. tostring(b)) end
local paths = { points = {}, invalid = {} }
for i = 1, 61 do paths.points[i] = { x = (i - 1) * 10, y = 0 } end
function paths:nearest_nodes(x, y)
	return { { 1, 1, math.max(1, math.min(#self.points, math.floor(x / 10) + 1)) } }
end
function paths:is_node_valid(pi, ni) return self.points[ni] ~= nil and not self.invalid[ni] end
function paths:node_pos(pi, spi, ni) return self.points[ni] end
local route = assert(Route.build(paths, { x = 300, y = 0 }, config, 1))
near(route.length, 440)
local p = route:advance({ x = 300, y = 60 }, 20)
near(p.x, 300); near(p.y, 40)
p = route:advance(p, 40)
near(p.y, 0)
for i = 1, 10000 do
	p = route:advance(p, 18)
	assert(p.x >= 80 and p.x <= 520)
	near(p.y, 0)
	local target, gap = route:flight_target(p)
	assert(gap >= 220 and target ~= p)
end
paths.invalid[20] = true
assert(not route:valid(paths))
route = assert(Route.build(paths, { x = 300, y = 0 }, config, 1))
assert(route.first == 21)
paths.invalid = {}
local tiny = setmetatable({ points = { { x = 0, y = 0 }, { x = 10, y = 0 } }, invalid = {} }, { __index = paths })
assert(not Route.build(tiny, { x = 0, y = 0 }, config, 1))
local absent = { nearest_nodes = function() return {} end }
assert(not Route.build(absent, { x = 0, y = 0 }, config, 1))
print("PASS: road bounds, 10,000 turn steps, smooth approach, invalid gaps, short/absent paths")

NF_RALLY = 1
local M = require("mods.illiana_patrol.main")
assert(M.enabled and M.bolin_enabled and M.mode == "patrol", "default flight and Bolin automation must be enabled, skills off")
M.paths = paths
M.entities = { filter_iter = function(self, entities) return pairs(entities) end }
local hero = {
	id = 1, template_name = "hero_illiana", health = { dead = false }, ui = { can_click = true },
	hero = {}, pos = { x = 300, y = 0 }, transfer = { min_distance = 160 },
	nav_rally = { new = true, pos = { x = 300, y = 0 }, center = { x = 300, y = 0 } }
}
local dragon = {
	pos = { x = 300, y = 0 }, render = { sprites = { {} } },
	force_motion = { max_v = 540, v = { x = 0, y = 0 }, a = { x = 0, y = 0 } }
}
hero.dragon = dragon
local store = { entities = { hero }, tick_ts = 0 }
M:before_tick(store)
assert(hero.transfer.min_distance == 0)
local target = hero.nav_rally.pos
hero.pos = dragon.pos
dragon.carry_to = target
hero.nav_rally.new = false
for i = 1, 3600 do
	M:before_tick(store)
	local dest = { x = target.x, y = target.y }
	assert(M:flight_step(dragon, 1 / 30, dest))
	assert(math.abs(dest.x - dragon.pos.x) >= config.minimum_path_length / 2)
	assert(hero.nav_rally.pos == target and not hero.nav_rally.new)
end
hero.nav_rally.pos = { x = 100, y = 0 }
hero.nav_rally.center = { x = 100, y = 0 }
hero.nav_rally.new = true
M:before_tick(store)
assert(M.states[hero].anchor.x == 100)
assert(hero.nav_rally.pos == target)
hero.nav_rally.new = false
M:stop(hero, M.states[hero])
assert(hero.transfer.min_distance == 160 and not dragon._illiana_patrol)
assert(not M:flight_step(dragon, 1 / 30, {}))
M:request(hero, M.states[hero], M.states[hero].anchor)
assert(M.enabled and M.states[hero].route)
hero.health.dead = true
M:before_tick(store)
assert(not M.states[hero].route and dragon.cancel_transfer)
hero.health.dead = false
hero.pos = { x = 100, y = 0 }
dragon.cancel_transfer = false
M:before_tick(store)
assert(M.states[hero].route)
print("PASS: default automation, 120 seconds of flight, stable attack target, retarget, cleanup restore, death/respawn")

local called = 0
local sys = { main_script = { on_update = function() called = called + 1 end } }
local U = { force_motion_step = function() called = called + 1 end }
package.loaded.systems, package.loaded.utils = sys, U
package.loaded.path_db, package.loaded.entity_db = paths, M.entities
M:install_hooks()
local hook = sys.main_script.on_update
M:install_hooks()
assert(sys.main_script.on_update == hook)
U.force_motion_step({ pos = {} }, 1, {})
assert(called == 1)
sys.main_script:on_update(1 / 30, 0, { entities = {} })
assert(called == 2)
print("PASS: hooks install once and delegate other entities unchanged")

local clicks, releases, labels, buttons, icons = 0, 0, {}, 0, {}
local UI = require("mods.illiana_patrol.ui")
local Artwork = require("mods.illiana_patrol.artwork")
function Artwork.load() return { on = {}, off = {} } end
function Artwork.draw(g, button) g.draw(button) end
function Artwork.cooldown(g, pair, bounds, active) g.draw(pair[active and "on" or "off"]) end
hero.timed_attacks = { list = { {}, {}, { ts = -35, cooldown = 35 } } }
local portrait = { hero_entity = hero, size = { x = 100, y = 100 },
	view_to_screen = function(self, x, y) return 80 + x, 600 + y end }
package.loaded.game_gui = { window = { ci = function() return { children = { portrait } } end } }
love = {
	draw = function() end,
	mousepressed = function() clicks = clicks + 1 end,
	mousereleased = function() releases = releases + 1 end,
	mouse = { getPosition = function() return 0, 0 end },
	graphics = {
		push = function() end, pop = function() end, origin = function() end,
		setLineWidth = function() end, polygon = function() end, circle = function() end, line = function() end,
		setFont = function() end, setColor = function() end, rectangle = function() buttons = buttons + 1 end,
		print = function(text) labels[#labels + 1] = text end,
		getWidth = function() return 1280 end, getHeight = function() return 720 end,
		draw = function(image) icons[#icons + 1] = image end,
		newFont = function() return { getWidth = function(self, text) return #text * 7 end } end
	}
}
M:init()
M.enabled, M.mode = true, "patrol"
love.draw()
assert(buttons == 0 and not M.status_bounds and not M.bolin_bounds and not M.geometry_bounds, "UI contains extra controls")
assert(#labels == 0 and icons[#icons] == M.ui_images.skills.off)
local bounds = UI.bounds(M)
assert(bounds.x < 180 and bounds.y < 600 and not M.mode_bounds)
local state, previous_bolin = M.states[hero], M.bolin_enabled
assert(not state, "a finished level retained hero planning state")
M:before_tick(store)
M:request(hero, M.states[hero], { x = 100, y = 0 })
state = M.states[hero]
local route, target = state.route, hero.nav_rally.pos
love.mousepressed(bounds.x + 2, bounds.y + 2, 1)
assert(M.enabled and M.mode == "patrol" and clicks == 0)
love.mousereleased(400, 300, 1)
assert(releases == 0, "button release leaked onto the game map")
assert(state.route == route and hero.nav_rally.pos == target and M.bolin_enabled == previous_bolin)
M:keypressed("f7", true)
assert(M.enabled and M.mode == "patrol", "retired F7 changed flight mode")
state.manual_ground = true
labels, buttons = {}, 0
love.draw()
assert(buttons == 0 and #labels == 0 and icons[#icons] == M.ui_images.skills.on)
M:keypressed("f7", false)
assert(M.enabled and M.mode == "patrol" and state.route == route and hero.nav_rally.pos == target,
	"retired F7 changed flight or its target")
assert(state.manual_ground, "retired F7 cleared V state")
state.manual_ground = nil
for _, key in ipairs({ "f6", "f8", "f9", "space" }) do M:keypressed(key, false) end
assert(M.enabled and M.bolin_enabled == previous_bolin and M.mode == "patrol", "retired keys still control automation")
love.mousepressed(300, 200, 1)
assert(clicks == 1)
M.enabled = false
M:keypressed("f7", false)
assert(not M.enabled and M.mode == "patrol", "skill key bypassed disabled automation")
labels = {}
love.draw()
assert(#labels == 0 and icons[#icons] == M.ui_images.skills.off)
print("PASS: read-only Illiana UI, V status brightness, ignored F7, unchanged flight/Bolin, map click passthrough and disabled-state guard")

local bolin_hero = { template_name = "hero_bolin" }
local bolin_portrait = { hero_entity = bolin_hero, size = { x = 100, y = 100 },
    view_to_screen = function(self, x, y) return 200 + x, 600 + y end }
package.loaded.game_gui.window.ci = function() return { children = { bolin_portrait, portrait } } end
M.enabled, M.bolin_enabled, M.compatible = true, true, true
M.bolin_states[bolin_hero] = { shot = {} }
local before_route = M.states[hero].route
local bolin_bounds = assert(UI.bounds(M, "hero_bolin"))
love.mousepressed(bolin_bounds.x + 2, bolin_bounds.y + 2, 1)
assert(not M.bolin_enabled and not next(M.bolin_states), "Bolin off retained a pending shot")
assert(M.mode == "patrol" and M.enabled and M.states[hero].route == before_route)
love.mousereleased(500, 300, 1)
assert(releases == 0)
love.draw()
assert(icons[#icons] == M.ui_images.bolin.off and #labels == 0)
love.mousepressed(bolin_bounds.x + 2, bolin_bounds.y + 2, 1)
love.mousereleased(bolin_bounds.x + 2, bolin_bounds.y + 2, 1)
assert(M.bolin_enabled and M.mode == "patrol")
love.draw()
assert(icons[#icons] == M.ui_images.bolin.on and #labels == 0)
M.enabled = false
M:toggle_bolin()
assert(not M.bolin_enabled and not M.enabled)
M:toggle_bolin()
assert(M.bolin_enabled and not M.enabled, "Bolin toggle depends on Illiana being enabled")
M.compatible, M.bolin_enabled = false, false
love.mousepressed(bolin_bounds.x + 2, bolin_bounds.y + 2, 1)
assert(not M.bolin_enabled, "Bolin button bypassed version guard")
love.mousereleased(500, 300, 1)
print("PASS: independent Bolin mouse toggle, pending-shot cleanup, unchanged Illiana route and version guard")
