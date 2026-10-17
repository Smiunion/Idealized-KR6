local H = dofile("modding/tests/bolin_harness.lua")
H.new(true, 60)
local hero = {
	id = 404, template_name = "hero_illiana", pos = { x = 290, y = 100 },
	health = { hp = 100, hp_max = 100, dead = false, immune_to = 0 }, health_bar = {}, ui = { can_click = true },
	hero = { skills = { talent_2 = { damage_factor = 2 } } }, unit = { damage_factor = 1 },
	transfer = { min_distance = 160 }, teleport = {}, nav_grid = { waypoints = {}, valid_terrains = 1 },
	nav_rally = { pos = { x = 300, y = 100 }, center = { x = 300, y = 100 }, new = true, immune_to = 0 },
	motion = { speed = { x = 0, y = 0 }, max_speed = 70, dest = { x = 300, y = 100 } },
	vis = { bans = 0 }, render = { sprites = { { prefix = "hero_illianaDef", z = 10 } } },
	ranged = { attacks = { { animation = "range_attack", cooldown = 1 } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true }, { disabled = true } } }
}
local dragon = {
	id = 405, template_name = "decal_illiana_dragon", id_illiana = 404, pos = { x = 300, y = 100 },
	render = { sprites = { {} } }, ranged = { attacks = { { cooldown = 1 }, { disabled = true } } },
	timed_attacks = { list = { { disabled = true }, { disabled = true } } }, flight_height = 60,
	force_motion = { max_v = 360, a_step = 20, max_a = 600, fr = 0.05, a = { x = 0, y = 0 }, v = { x = 0, y = 0 } },
	pickup_contact_time = 8 / 30, pickup_anim_time = 10 / 30, follow_distance = 25, offset = { x = 10, y = 0 }
}
hero.dragon = dragon
hero.main_script = { co = coroutine.create(H.scripts.hero_illiana.update) }
dragon.main_script = { co = coroutine.create(H.scripts.decal_illiana_dragon.update) }
H.store.entities[404], H.store.entities[405] = hero, dragon
local untouched = {}
for _, id in ipairs({ 11, 22 }) do
	local other = { id = id, template_name = "hero_other", hero = {}, nav_rally = { pos = { x = 40, y = 100 }, new = true } }
	H.store.entities[id] = other
	untouched[id] = other.nav_rally.pos
end
H.store.heroes = { H.store.entities[11], H.store.entities[22], H.hero, hero }
local shots = 0
function package.loaded.grid_db:find_waypoints() return {} end
function H.SU.y_soldier_melee_block_and_attacks() return false end
function H.SU.y_soldier_ranged_attacks() return false end
function H.SU.soldier_pick_ranged_target_and_attack(store, e)
	if e.pos ~= dragon.pos then return nil end
	return H.enemy, e.ranged.attacks[1]
end
function H.SU.y_soldier_do_ranged_attack(store, e, target, attack)
	H.U.animation_start(e, attack.animation, false, store.tick_ts, false)
	local ts = store.tick_ts
	while store.tick_ts - ts < 11 / 30 do
		assert(not e.nav_rally.new, "Bolin control interrupted Illiana fire")
		coroutine.yield()
	end
	shots = shots + 1
	H.U.y_animation_wait(e)
	return true
end
H.M.enabled = true
H.tick(4)
assert(hero.pos == dragon.pos)
H.tick(60, function()
	assert(hero.pos == dragon.pos and hero.unit.damage_factor == 2, "Illiana stopped flying")
	assert(math.abs(H.hero.pos.x - 300) <= 3.001)
	for id, target in pairs(untouched) do
		assert(H.store.entities[id].nav_rally.pos == target and H.store.entities[id].nav_rally.new)
	end
end)
assert(#H.projectiles >= 50 and shots > 50)
local bolin_on = H.M.bolin_enabled
H.M:keypressed("space", false)
assert(H.M.enabled and H.M.bolin_enabled == bolin_on)
H.M:keypressed("f7", false)
assert(H.M.mode == "skills" and H.M.enabled and H.M.bolin_enabled)
H.tick(2)
H.M:keypressed("f7", false)
assert(H.M.mode == "patrol" and H.M.enabled and H.M.bolin_enabled)
for _, key in ipairs({ "f6", "f8", "f9" }) do H.M:keypressed(key, false) end
local count = #H.projectiles
H.tick(10)
assert(H.M.bolin_enabled and H.M.enabled and hero.pos == dragon.pos and #H.projectiles > count)
assert(H.M.bolin_states[H.hero], "skill switch disabled Bolin")
print(string.format("PASS: four hero roster, Bolin in slot 3 and Illiana in slot 4; %d Illiana shots; only F7 toggles skills, both automations keep running", shots))

local mode, flight_route = H.M.mode, H.M.states[hero].route
H.M:toggle_bolin()
assert(not H.M.bolin_enabled and not next(H.M.bolin_states))
local before_off = #H.projectiles
H.tick(10, function()
    assert(hero.pos == dragon.pos and H.M.mode == mode and H.M.states[hero].route == flight_route)
    assert(not H.M.bolin_states[H.hero])
end)
local off_shots = #H.projectiles - before_off
H.M:toggle_bolin()
assert(H.M.bolin_enabled)
local before_on = #H.projectiles
H.tick(10, function()
    assert(hero.pos == dragon.pos and H.M.mode == mode and H.M.states[hero].route == flight_route)
    for id, target in pairs(untouched) do
        assert(H.store.entities[id].nav_rally.pos == target and H.store.entities[id].nav_rally.new)
    end
end)
local on_shots = #H.projectiles - before_on
assert(H.M.bolin_states[H.hero] and on_shots > off_shots)
print(string.format("PASS: native Bolin toggle OFF/ON in four-hero roster, %d/%d shots per 10 seconds, Illiana and other heroes unchanged", off_shots, on_shots))
