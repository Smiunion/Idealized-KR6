dofile("modding/tests/bolin_harness.lua")
local data = assert(loadfile("modding/scratch/runtime/ui/map_data.lua"))()
assert(data.data_upgrades.hero_bolin.ulti.img == "hero_bolin_skill_icon_04")
assert(data.data_upgrades.hero_illiana.ulti.img == "hero_illiana_skill_icon_06")
assert(data.data_upgrades.hero_illiana.skill_a.img == "hero_illiana_skill_icon_01")
local UI = require("mods.illiana_patrol.ui")
local Artwork = require("mods.illiana_patrol.artwork")
local config = require("mods.illiana_patrol.config")
local hero = { template_name = "hero_illiana", dragon = { ranged = { attacks = { {}, { ts = -12, cooldown = 12 } } } },
	timed_attacks = { list = { {}, {}, { ts = -35, cooldown = 35 } } } }
local owner = { store = { tick_ts = 0 }, enabled = true, compatible = true, bolin_enabled = true, bolin_rapid_only = false, mode = "patrol" }
local state = {}
owner.states = { [hero] = state }
local toggles, loads, draws, markers = 0, 0, {}, 0
local cooldowns={}
function owner:keypressed(key, repeated)
	if key == config.bolin_mode_key then
		if not repeated then self.bolin_rapid_only = not self.bolin_rapid_only end
		return
	end
	error("read-only Illiana UI dispatched a shortcut")
end
function owner:toggle_bolin() self.bolin_enabled = not self.bolin_enabled end
local width, height, scale, offset = 1280, 720, 1, 0
local group = { children = {} }
local function portrait(entity, slot)
	return { hero_entity = entity, parent = group, slot = slot, size = { x = 100, y = 100 },
		view_to_screen = function(self, u, v)
			return offset + scale * (20 + (self.slot - 1) * 108 + u), height - scale * (120 - v)
		end }
end
local illiana = portrait(hero, 1)
local bolin = portrait({ template_name = "hero_bolin" }, 2)
local dinas = portrait({ template_name = "hero_denas" }, 5)
local gui = { window = { ci = function(self, name) assert(name == "hero_portraits_view"); return group end } }
package.loaded.game_gui = gui
love = {
	mouse = { getPosition = function() return 0, 0 end }, graphics = {
		getWidth = function() return width end, getHeight = function() return height end,
		push = function() end, pop = function() end, origin = function() end, setColor = function() end,
		print = function() error("icon rendered text") end,
		printf = function() error("icon rendered text") end,
		rectangle = function() error("icon rendered a label or tooltip box") end,
		setLineWidth = function() end,
		polygon = function(mode) assert(mode == "line"); markers = markers + 1 end,
		circle = function() end, line = function() end,
		draw = function(image) draws[#draws + 1] = image.name end
	} }
function Artwork.load(name)
	loads = loads + 2
	return { on = { name = name .. "-on.png" }, off = { name = name .. "-off.png" } }
end
function Artwork.draw(g, button) g.draw(button) end
function Artwork.cooldown(g, pair, bounds, active, progress)
	assert(progress >= 0 and progress <= 1)
	cooldowns[pair.on.name]={active=active,progress=progress}
	g.draw(pair[active and "on" or "off"])
end
local function check(view)
	local b = assert(UI.bounds(owner, view.hero_entity.template_name))
	local left, top = view:view_to_screen(0, 0)
	local right = view:view_to_screen(view.size.x, 0)
	if view.hero_entity == hero then
		local mark = assert(UI.bounds(owner, "hero_illiana", "mark"))
		assert(mark.x + mark.width < b.x, "mark and breath overlap")
		assert(math.abs((mark.x + b.x + b.width) / 2 - (left + right) / 2) < 0.001, "skill pair not centered")
		assert(mark.x >= left and mark.y + mark.height < top, "mark left its portrait slot")
	else assert(math.abs(b.x + b.width / 2 - (left + right) / 2) < 0.001, "icon not centered above its own portrait") end
	assert(b.y + b.height < top and b.x >= left and b.x + b.width <= right, "icon overlaps another slot or the portrait")
	return b
end
group.children = { illiana, bolin }
local original, bb = check(illiana), check(bolin)
local mark_bounds = UI.bounds(owner, "hero_illiana", "mark")
assert(UI.mousepressed(owner, mark_bounds.x + 2, mark_bounds.y + 2, 1) and toggles == 0,
	"read-only mark display toggled automatic landing")
assert(UI.mousereleased(owner, 1))
assert(not UI.mousepressed(owner, 40, height - 80, 1), "portrait click consumed")
assert(UI.mousepressed(owner, original.x + 2, original.y + 2, 2), "read-only right click leaked to map")
assert(UI.mousereleased(owner, 2))
assert(UI.mousepressed(owner, original.x + 2, original.y + 2, 1) and toggles == 0 and owner.bolin_enabled)
assert(not UI.mousereleased(owner, 2))
assert(UI.mousereleased(owner, 1) and not UI.mousereleased(owner, 1))
assert(UI.mousepressed(owner, bb.x + 2, bb.y + 2, 1) and not owner.bolin_enabled and owner.mode == "patrol")
assert(UI.mousereleased(owner, 1))
owner.ground_selection = { hero = hero }
assert(not UI.ground_active(owner, hero), "V selection without a valid point lit the icons")
state.manual_ground = true
UI.draw(owner)
assert(draws[1] == "mark-on.png" and draws[2] == "skills-on.png" and draws[3] == "bolin-off.png")
state.manual_ground, owner.bolin_enabled = nil, true
love.mouse.getPosition = function() return original.x + 2, original.y + 2 end
UI.draw(owner)
assert(draws[4] == "mark-on.png" and draws[5] == "skills-off.png" and draws[6] == "bolin-on.png" and loads == 6,
	"leaving V mode dimmed the always-enabled mark icon")
assert(markers == 0)
owner:keypressed(config.bolin_mode_key, false)
UI.draw(owner)
assert(markers == 1 and draws[#draws] == "bolin-on.png" and owner.bolin_enabled,
	"F6 state was not drawn independently of walk-A enablement")
assert(UI.mousepressed(owner, bb.x + 2, bb.y + 2, 2) and not owner.bolin_rapid_only and owner.bolin_enabled)
assert(not UI.mousereleased(owner, 1) and UI.mousereleased(owner, 2))
UI.draw(owner)
assert(markers == 1, "F6 OFF left the mode marker on screen")
local roster = { illiana, bolin, portrait({ template_name = "hero_gerald" }, 3), portrait({ template_name = "hero_alleria" }, 4) }
local permutations = 0
local function permute(index)
	if index <= #roster then
		for j = index, #roster do
			roster[index], roster[j] = roster[j], roster[index]
			permute(index + 1)
			roster[index], roster[j] = roster[j], roster[index]
		end
		return
	end
	permutations = permutations + 1
	for _, zoom in ipairs({ 0.5, 1, 1.5, 2 }) do
		scale, width, height, offset = zoom, 1280 * zoom, 720 * zoom, 12 * zoom
		group.children = {}
		for slot, view in ipairs(roster) do view.slot = slot; group.children[slot] = view end
		group.children[5] = dinas
		group.children[6] = { size = {} }
		local a, b = check(illiana), check(bolin)
		assert(a.x + a.width < b.x or b.x + b.width < a.x, "two icon hit areas overlap")
		local mode, enabled = owner.mode, owner.bolin_enabled
		local rapid = owner.bolin_rapid_only
		assert(UI.mousepressed(owner, b.x + b.width / 2, b.y + b.height / 2, "r"))
		assert(owner.bolin_rapid_only ~= rapid and owner.bolin_enabled == enabled and owner.mode == mode)
		assert(UI.mousereleased(owner, "r"))
		owner.bolin_rapid_only = rapid
		assert(UI.mousepressed(owner, b.x + b.width / 2, b.y + b.height / 2, 1))
		assert(owner.bolin_enabled ~= enabled and owner.mode == mode)
		assert(UI.mousereleased(owner, 1))
		owner.bolin_enabled = enabled
		assert(UI.mousepressed(owner, a.x + a.width / 2, a.y + a.height / 2, 1))
		assert(owner.mode == mode and owner.bolin_enabled == enabled and not state.manual_ground)
		assert(UI.mousereleased(owner, 1))
		owner.mode = mode
	end
end
permute(1)
assert(permutations == 24)
scale, width, height, offset = 1, 1280, 720, 0
for _, key in ipairs({ "paused", "game_over", "game_won" }) do
	owner.store[key] = true
	assert(not UI.bounds(owner) and not UI.bounds(owner, "hero_bolin"))
	owner.store[key] = nil
end
group.hidden = true
assert(not UI.bounds(owner) and not UI.bounds(owner, "hero_bolin"))
group.hidden, group.alpha = nil, 0
assert(not UI.bounds(owner))
group.alpha = nil
hero.pending_removal = true
assert(not UI.bounds(owner) and UI.bounds(owner, "hero_bolin"))
hero.pending_removal = nil
GUI_MODE_CINEMATIC_LOCK, gui.mode = 90, 90
assert(not UI.bounds(owner) and not UI.bounds(owner, "hero_bolin"))
gui.mode, owner.cinematic = nil, true
assert(not UI.bounds(owner))
owner.cinematic = nil
group.children = { bolin, dinas }
assert(not UI.bounds(owner) and UI.bounds(owner, "hero_bolin"))
group.children = { illiana, bolin }
owner.bolin_rapid_only, owner.bolin_enabled = true, false
local before_markers = markers
UI.draw(owner)
assert(draws[#draws] == "bolin-off.png" and markers == before_markers + 1,
	"disabled automation lost its stored skill-mode indication")
owner.compatible, owner.enabled = false, false
UI.draw(owner)
assert(draws[#draws - 1] == "skills-off.png" and draws[#draws] == "bolin-off.png")
assert(markers == before_markers + 1, "incompatible mode advertised active controls")
owner.ui_images.skills = nil
local load_artwork = Artwork.load
Artwork.load = function(name)
	if name == "skills" then loads = loads + 1; error("missing artwork fixture") end
	return load_artwork(name)
end
local previous_draws = #draws
UI.draw(owner)
UI.draw(owner)
assert(loads == 7 and owner.ui_asset_error and #draws == previous_draws + 4, "one broken icon affected the other or repeatedly retried")
gui.window = nil
assert(not UI.bounds(owner) and not UI.bounds(owner, "hero_bolin"))
UI.draw(owner)
local mark, breath = hero.dragon.ranged.attacks[2], hero.timed_attacks.list[3]
owner.store.tick_ts, mark.ts, breath.ts = 18, 12, 0
assert(UI.progress(owner, hero, "mark") == 0.5)
assert(math.abs(UI.progress(owner, hero, "skills") - 18 / 35) < 0.00001)
owner.states = { [hero] = { reservations = { [mark] = 12 } } }
mark.cooldown = math.huge
assert(UI.progress(owner, hero, "mark") == 0.5, "scheduler reservation hid the real cooldown")
owner.store.tick_ts = 24
assert(UI.progress(owner, hero, "mark") == 1)
mark.disabled = true
local progress, learned = UI.progress(owner, hero, "mark")
assert(progress == 0 and not learned)
owner.enabled, owner.compatible = true, true
owner.states = { [hero] = state }
state.manual_ground, state.pending_ground = true, { x = 10, y = 20 }
assert(UI.ground_active(owner, hero), "accepted ground destination did not light the icons")
state.pending_ground, state.mark_kite = nil, { target = {} }
assert(UI.ground_active(owner, hero), "ground dodge lost its indicator")
state.manual_ground, state.mark_kite, state.escape = nil, nil, { mode = "ground" }
assert(UI.ground_active(owner, hero), "ground breath escape lost its indicator")
state.escape.mode = "flight"
assert(not UI.ground_active(owner, hero), "flight breath escape retained ground indication")
state.escape, state.manual_ground = nil, true
hero.health = { dead = true }
assert(not UI.ground_active(owner, hero), "dead hero retained active ground indication")
print("PASS: per-hero V status, real cooldowns, read-only mark/breath icons, F6 marker, no text/tooltips, 24 four-hero orders x 4 scales plus story hero")

-- Three independent controllers in a four-hero roster plus a story portrait.
owner.ui_images, owner.ui_asset_error = nil, nil
Artwork.load = load_artwork
width, height, scale, offset = 1280, 720, 1, 0
local osnir = portrait({ template_name = "hero_osnir", hero = { skills = { skill_a = { level = 3 } } }, health = { dead = false } }, 3)
assert(data.data_upgrades.hero_osnir.skill_a.img == "hero_osnir_skill_icon_02")
owner.osnir_enabled = true
function owner:toggle_osnir() self.osnir_enabled = not self.osnir_enabled end
gui.window = { ci = function() return group end }
local members = { illiana, bolin, osnir, portrait({ template_name = "hero_gerald" }, 4) }
local checked = 0
local function permute_osnir(index)
	if index <= #members then
		for j = index, #members do
			members[index], members[j] = members[j], members[index]
			permute_osnir(index + 1)
			members[index], members[j] = members[j], members[index]
		end
		return
	end
	for _, zoom in ipairs({ 0.5, 1, 1.5, 2 }) do
		scale, width, height = zoom, 1280 * zoom, 720 * zoom
		group.children = {}
		for slot, view in ipairs(members) do view.slot = slot; group.children[slot] = view end
		group.children[5] = dinas
		local o, a, b = check(osnir), check(illiana), check(bolin)
		assert(o.x + o.width < a.x or a.x + a.width < o.x)
		assert(o.x + o.width < b.x or b.x + b.width < o.x)
		owner.osnir_enabled = true
		UI.draw(owner)
		assert(draws[#draws] == "osnir-on.png")
		assert(cooldowns["osnir-on.png"].progress==1)
		owner.osnir_states={[osnir.hero_entity]={hold=true}}
		UI.draw(owner)
		assert(draws[#draws]=="osnir-on.png" and cooldowns["osnir-on.png"].progress==0,"B hold darkened artwork or kept its frame lit")
		owner.osnir_states={}
		local old = owner.bolin_enabled
		assert(UI.mousepressed(owner, o.x + 2, o.y + 2, 1))
		assert(UI.mousereleased(owner, 1) and not owner.osnir_enabled and owner.bolin_enabled == old)
		UI.draw(owner)
		assert(draws[#draws] == "osnir-off.png")
		assert(UI.mousepressed(owner, o.x + 2, o.y + 2, 2) and not owner.osnir_enabled)
		assert(UI.mousereleased(owner, 2))
		checked = checked + 1
	end
end
permute_osnir(1)
print("PASS: Osnir native skill icon, independent click toggle, no labels/tooltips, " .. checked .. " four-hero layouts with story portrait")

-- Four independent controllers, including unlearned rage, plus a story portrait.
if data.data_upgrades.hero_faustus then
	assert(data.data_upgrades.hero_faustus.skill_c.img == "hero_faustus_skill_icon_03")
	local faustus = portrait({ template_name = "hero_faustus", hero = { skills = { skill_c = { level = 0 } } } }, 4)
	owner.enabled, owner.compatible, owner.faustus_enabled = true, true, true
	owner.bolin_enabled, owner.osnir_enabled = true, true
	owner.ui_images = nil
	function owner:toggle_faustus() self.faustus_enabled = not self.faustus_enabled end
	local members = { illiana, bolin, osnir, faustus }
	local checked = 0
	local function permute_faustus(index)
		if index <= #members then
			for j = index, #members do
				members[index], members[j] = members[j], members[index]
				permute_faustus(index + 1)
				members[index], members[j] = members[j], members[index]
			end
			return
		end
		for _, zoom in ipairs({ 0.5, 1, 1.5, 2 }) do
			scale, width, height = zoom, 1280 * zoom, 720 * zoom
			group.children = {}
			for slot, view in ipairs(members) do view.slot = slot; group.children[slot] = view end
			group.children[5] = dinas
			local f = check(faustus)
			for _, view in ipairs({ illiana, bolin, osnir }) do
				local b = check(view)
				assert(f.x + f.width < b.x or b.x + b.width < f.x, "Faustus hit area overlaps another controller")
			end
			owner.faustus_enabled = true
			UI.draw(owner)
			assert(draws[#draws] == "faustus-on.png", "unlearned rage dimmed enabled automation")
			assert(UI.mousepressed(owner, f.x + 2, f.y + 2, 1))
			assert(UI.mousereleased(owner, 1) and not owner.faustus_enabled)
			assert(owner.bolin_enabled and owner.osnir_enabled, "Faustus changed another controller")
			UI.draw(owner)
			assert(draws[#draws] == "faustus-off.png")
			assert(UI.mousepressed(owner, f.x + 2, f.y + 2, 2) and not owner.faustus_enabled)
			assert(UI.mousereleased(owner, 2))
			checked = checked + 1
		end
	end
	permute_faustus(1)
	print("PASS: Faustus rage native icon, independent toggle before learning rage, " .. checked .. " four-controller layouts with story portrait")
else print("SKIP: this installed build has no Faustus upgrade data") end
