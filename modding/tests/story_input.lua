local H = dofile("modding/tests/gui_harness.lua")
local gui, V = H.gui, H.vector
local E, paths, grid = package.loaded.entity_db, package.loaded.path_db, package.loaded.grid_db
local widgets, feedback = {}, {}
local store = { entities = {}, paused = false }
gui.game = { store = store, simulation = { store = store, insert_entity = function() end } }
game = gui.game
gui.window = { ci = function(self, name) return widgets[name] end }
gui.mouse_pointer = { refresh_hero_pointers = function() end, update_pointer = function() end }
gui.touch_view = { disable_drag_line = function() end }
gui.mode, gui.ism_heroes_order = GUI_MODE_IDLE, {}
widgets.infobar_view = { show = function() end, hide = function() end }
widgets.hero_portraits_view = { children = {} }
widgets.stage_hero_portraits_view = { children = {} }
function E:create_entity() return {} end
local manual_voices = 0
function package.loaded.sound_db:queue(id, options)
	if id == "HeroOsnirTaunt" and options and options._osnir_player_move then manual_voices = manual_voices + 1 end
end
gui.get_pos_from_ctx = function(ctx) return ctx.x, ctx.y, ctx.x, ctx.y end
gui.show_feedback = function(self, kind) feedback[#feedback + 1] = kind end
gui.refresh_bar_positions = function() end

local function portrait(index, stage)
	local p = { hero_idx = index, hidden = false }
	function p:isInstanceOf(cls) return cls == (stage and StageHeroPortrait or HeroPortrait) end
	function p:is_disabled() return self.disabled == true end
	function p:set_hero_entity(hero) self.hero_entity, self.hero_id = hero, hero.id end
	function p:select() self.selected = true end
	function p:deselect() self.selected = false end
	widgets["hero_portrait_" .. index] = p
	local list = widgets[stage and "stage_hero_portraits_view" or "hero_portraits_view"].children
	list[#list + 1] = p
	return p
end
local function hero(id, name, stage)
	local e = { id = id, template_name = name, hero = { stage_hero = stage, stage_hero_w_portrait = stage },
		pos = V.v(250, 25), health = { dead = false }, ui = { can_select = true, can_click = true },
		nav_grid = { valid_terrains = 1, valid_terrains_dest = 1 },
		nav_rally = { pos = V.v(400, 100), center = V.v(400, 100), requires_node_nearby = true },
		teleport = { min_distance = 160, disabled = false } }
	store.entities[id] = e
	return e
end
for i = 1, 4 do portrait(i, false) end
portrait(101, true)
local illiana = hero(11, "hero_illiana")
local companions = { illiana, hero(12, "hero_bolin"), hero(13, "hero_gerald"), hero(14, "hero_faustus") }
for _, e in ipairs(companions) do gui:add_hero(e) end
local denas = hero(99, "hero_stage_18_denas", true)
gui:add_hero(denas)
assert(#gui.ism_heroes_order == 5 and gui.ism_heroes_order[5] == 101)
gui.c_cycle_selected_hero({}, "first")
assert(gui.selected_entity == illiana)
for _, e in ipairs({ companions[2], companions[3], companions[4], denas, illiana }) do
	gui.c_cycle_selected_hero({}, "next")
	assert(gui.selected_entity == e, "native hero cycling lost a party or story hero")
end
HeroPortrait.on_click(widgets.hero_portrait_101)
assert(gui.selected_entity == denas)
HeroPortrait.on_click(widgets.hero_portrait_1)
assert(gui.selected_entity == illiana)
print("PASS: original GUI bytecode registers four heroes plus stage-18 Denas; portrait and Space cycling retain every hero")

local walks = 0
function paths:valid_node_nearby(x, y) return x >= 0 and x <= 600 and y >= 80 and y <= 120 end
function grid:cell_is_only(x, y) return x >= 0 and x <= 600 and y >= 80 and y <= 120 end
function grid:find_waypoints(from, fallback, to)
	walks = walks + 1
	if self:cell_is_only(from.x, from.y) then return { to } end
	return nil
end
illiana.dragon = { pos = illiana.pos }
local ctx = { x = 280, y = 100 }
assert(not gui.q_can_set_hero_rally(ctx), "native short move unexpectedly bypassed ground pathfinding")
assert(walks == 1 and feedback[#feedback] == "error")
local Input = require("mods.illiana_patrol.input")
local owner = { enabled = true, states = { [illiana] = { route = {} } } }
local original = gui.q_can_set_rally
Input.install(owner)
local hooked = gui.q_can_set_rally
Input.install(owner)
assert(gui.q_can_set_rally == hooked and hooked ~= original)
ctx.cached_waypoints = { V.v(-100, -100) }
assert(gui.q_can_set_hero_rally(ctx) and not ctx.cached_waypoints and walks == 1)
gui.c_set_rally(ctx)
assert(illiana.nav_rally.new and illiana.nav_rally.center.x == 280 and not gui.selected_entity)
print("PASS: reproduced native off-road short-move rejection; managed flight accepts a legal destination without ground pathfinding")

gui.c_select_hero({}, 1)
illiana.teleport.disabled = true
assert(gui.q_can_set_hero_rally({ x = 500, y = 100 }), "busy skill must accept a queued move")
local managed_state, dragon_pos = owner.states[illiana], illiana.dragon.pos
managed_state.route, managed_state.escape = nil, { anchor = { x = 500, y = 100 }, mode = "flight" }
illiana.dragon.pos = V.v(200, 100)
local escape_walks = walks
assert(gui.q_can_set_hero_rally({ x = 300, y = 100 }) and walks == escape_walks,
	"second click during escape fell back to native off-road rejection")
managed_state.route, managed_state.escape, illiana.dragon.pos = {}, nil, dragon_pos
assert(not gui.q_can_set_hero_rally({ x = 500, y = 150 }), "destination terrain filter bypassed")
assert(not gui.q_can_set_hero_rally({ x = 800, y = 100 }), "destination road filter bypassed")
gui.mode = GUI_MODE_CINEMATIC_LOCK
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }), "cinematic controls unlocked")
gui.mode = GUI_MODE_RALLY_HERO
store.paused = true
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }))
store.paused, illiana.health.dead = false, true
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }))
illiana.health.dead, illiana.ui.can_select = false, false
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }))
illiana.ui.can_select = true
gui.c_select_hero({}, 101)
local before = walks
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }) and walks == before + 1,
	"story hero no longer uses native ground pathfinding")
gui.c_select_hero({}, 1)
owner.enabled = false
assert(not gui.q_can_set_hero_rally({ x = 280, y = 100 }) and walks == before + 2)
print("PASS: skill-time move input, invalid destinations, cinematic/pause/death locks, other heroes and disabled-mod delegation")

owner.enabled = true
illiana.health.hp, illiana.health.hp_max = 50, 100
local state = owner.states[illiana]
local function drag(x, y)
	gui.pressed_entity, gui.mode = illiana, GUI_MODE_DRAG_ENTITY
	gui.c_move_dragable({ x = x, y = y })
end
drag(300, 100)
assert(state.input_command.target == illiana.nav_rally.pos,
	"native injured drag did not retain manual intent after deselection")
local previous = state.input_command
drag(300, 160)
assert(state.input_command == previous, "invalid drag replaced the last valid command")
gui.c_select_hero({}, 1)
gui.c_set_rally({ x = 320, y = 100 })
assert(state.input_command.target == illiana.nav_rally.pos,
	"injured ordinary click lost the manual recovery override")
illiana.health.hp = 100
drag(340, 100)
assert(state.input_command.target == illiana.nav_rally.pos, "full-health drag lost its manual intent")
print("PASS: native click/drag retain manual intent after deselection; invalid points keep the last valid command")

local config = require("mods.illiana_patrol.config")
assert(config.ground_command_key == "v", "dedicated ground selection must use V")
assert(not Input.keypressed(owner, "f6", false) and not owner.ground_selection, "retired F6 still arms landing")
local function ground_select()
	assert(Input.keypressed(owner, config.ground_command_key, false))
	assert(gui.selected_entity == illiana and owner.ground_selection.hero == illiana)
end
local function order(mode)
	local point = { x = 300, y = 100 }
	assert(gui.q_can_set_hero_rally(point))
	gui.c_set_rally(point)
	assert(state.input_command.mode == mode and state.input_command.target == illiana.nav_rally.pos)
	assert(not owner.ground_selection and not gui.selected_entity)
end
local permutations = 0
local function permute(list, index)
	if index <= #list then
		for i = index, #list do
			list[index], list[i] = list[i], list[index]
			permute(list, index + 1)
			list[index], list[i] = list[i], list[index]
		end
		return
	end
	for i, e in ipairs(list) do widgets["hero_portrait_" .. i]:set_hero_entity(e) end
	gui.c_select_hero({}, 101)
	ground_select()
	order("ground")
	permutations = permutations + 1
end
local story_heroes = {
	"hero_stage_05_alleria", "hero_stage_15_lord_blackburn", "hero_stage_18_denas",
	"hero_stage_22_alleria", "hero_stage_24_alleria",
}
for _, name in ipairs(story_heroes) do
	denas.template_name = name
	permute(companions, 1)
end
for i, e in ipairs(companions) do widgets["hero_portrait_" .. i]:set_hero_entity(e) end
assert(permutations == 24 * #story_heroes)
ground_select()
local pending = state.input_command
assert(not gui.q_can_set_hero_rally({ x = 300, y = 160 }))
assert(state.input_command == pending and owner.ground_selection, "bad point consumed ground selection")
order("ground")
Input.keypressed(owner, config.ground_command_key, true)
assert(not owner.ground_selection and not gui.selected_entity, "key repeat rearmed a consumed command")
for _, select in ipairs({
	function() gui.c_select_hero_idx({}, 1) end,
	function()
		HeroPortrait.on_click(widgets.hero_portrait_1)
		assert(not owner.ground_selection and not gui.selected_entity)
		HeroPortrait.on_click(widgets.hero_portrait_1)
	end,
	function() gui.c_cycle_selected_hero({}, "next"); gui.c_select_hero_idx({}, 1) end
}) do
	ground_select()
	select()
	assert(not owner.ground_selection, "normal selection retained V intent")
	order("flight")
end
ground_select()
Input.keypressed(owner, "escape", false)
assert(not owner.ground_selection)
gui.c_deselect({})
ground_select()
gui.c_down_dragable({ x = 250, y = 25 }, illiana)
gui.c_drag_entity({})
gui.c_move_dragable({ x = 320, y = 100 })
assert(state.input_command.mode == "ground" and not owner.ground_selection)
drag(340, 100)
assert(state.input_command.mode == "flight", "later drag inherited the consumed ground command")
print("PASS: V selects Illiana in 24 four-hero orders for each stage hero (Alleria, Blackburn, Denas); valid click/drag consumes once, normal selection/Escape/repeat are isolated")

for _, lock in ipairs({ "paused", "outcome", "dead", "hidden", "disabled", "cinematic", "tutorial", "gui_disabled", "mod_off" }) do
	gui.c_deselect({})
	if lock == "paused" then store.paused = true
	elseif lock == "outcome" then store.game_outcome = "win"
	elseif lock == "dead" then illiana.health.dead = true
	elseif lock == "hidden" then widgets.hero_portrait_1.hidden = true
	elseif lock == "disabled" then widgets.hero_portrait_1.disabled = true
	elseif lock == "cinematic" then gui.mode = GUI_MODE_CINEMATIC_LOCK
	elseif lock == "tutorial" then gui.mode = GUI_MODE_TUTORIAL_LOCK
	elseif lock == "gui_disabled" then gui.mode = GUI_MODE_DISABLED
	elseif lock == "mod_off" then owner.enabled = false end
	Input.keypressed(owner, config.ground_command_key, false)
	assert(not owner.ground_selection and not gui.selected_entity, "V bypassed " .. lock)
	store.paused, store.game_outcome, illiana.health.dead = false, nil, false
	widgets.hero_portrait_1.hidden, widgets.hero_portrait_1.disabled = false, false
	gui.mode, owner.enabled = GUI_MODE_IDLE, true
end
print("PASS: V respects pause, outcome, death, hidden/disabled portrait, cinematic, tutorial, GUI lock and disabled plugin")

local osnir=companions[3]
osnir.template_name,osnir.pos="hero_osnir",V.v(300,100)
owner.osnir_enabled,owner.osnir_states=true,{}
local checks=0
local function osnir_permute(list,index)
	if index<=#list then
		for i=index,#list do
			list[index],list[i]=list[i],list[index]
			osnir_permute(list,index+1)
			list[index],list[i]=list[i],list[index]
		end
		return
	end
	for i,e in ipairs(list) do widgets["hero_portrait_"..i]:set_hero_entity(e) end
	gui.c_select_hero({},101)
	assert(Input.keypressed(owner,config.osnir_hold_command_key,false) and gui.selected_entity==osnir)
	local ctx={x=360+checks%3,y=100}
	assert(gui.q_can_set_hero_rally(ctx));gui.c_set_rally(ctx)
	assert(owner.osnir_states[osnir].hold and not owner.ground_selection)
	assert(rawequal(owner.osnir_states[osnir].input_target,osnir.nav_rally.pos),"B click lost its manual destination")
	checks=checks+1
	assert(manual_voices == checks, "one accepted B click should authorize one voice")
end
for _,name in ipairs(story_heroes) do
	denas.template_name=name;osnir_permute(companions,1)
end
for i,e in ipairs(companions) do widgets["hero_portrait_"..i]:set_hero_entity(e) end
assert(checks == 24 * #story_heroes)
Input.keypressed(owner,config.osnir_hold_command_key,false)
assert(not gui.q_can_set_hero_rally({x=300,y=160}) and owner.ground_selection,"invalid B destination consumed intent")
assert(manual_voices == checks, "selection or invalid move played a voice")
gui.c_select_hero({},3)
ctx={x=380,y=100};assert(gui.q_can_set_hero_rally(ctx));gui.c_set_rally(ctx)
assert(not owner.osnir_states[osnir].hold,"normal selection inherited B hold")
assert(rawequal(owner.osnir_states[osnir].input_target,osnir.nav_rally.pos),"ordinary click lost its manual destination")
assert(manual_voices == checks + 1, "ordinary click did not authorize exactly one voice")
Input.keypressed(owner,config.osnir_hold_command_key,true)
assert(not owner.ground_selection,"B repeat armed another move")
Input.keypressed(owner,config.osnir_hold_command_key,false)
gui.c_down_dragable({x=300,y=100},osnir);gui.c_drag_entity({});gui.c_move_dragable({x=390,y=100})
assert(owner.osnir_states[osnir].hold and not owner.ground_selection,"B drag lost one-shot hold")
assert(rawequal(owner.osnir_states[osnir].input_target,osnir.nav_rally.pos),"B drag lost its manual destination")
assert(manual_voices == checks + 2, "B drag did not authorize exactly one voice")
Input.keypressed(owner,config.ground_command_key,false)
assert(gui.selected_entity==illiana and owner.ground_selection.hero==illiana,"B displaced V selection")
Input.keypressed(owner,"escape",false)
assert(not owner.ground_selection)
print("PASS: B selects Osnir in " .. checks .. " four-hero/story layouts; invalid click, repeat, ordinary selection, drag and V remain isolated")
