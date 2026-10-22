local Rider = require("mods.illiana_patrol.rider")
local Repeat = require("mods.illiana_patrol.mark_repeat")
local config = require("mods.illiana_patrol.config")
local store = { entities = {}, tick_ts = 20 }
local owner = { states = {}, enabled = true, compatible = true, store = store }
package.loaded.utils = { animation_finished = function() return false end }
local function actor(id)
	local hero = { id = id, template_name = "hero_illiana", health = {}, unit = {}, pos = {},
		nav_rally = { pos = {}, center = {} }, ranged = { attacks = {
			{ bullet = "bullet_illiana_basic", shoot_time = 11 / 30, ts = -100 }
		} }, render = { sprites = { { name = "walk_2_attack", ts = 19 } } } }
	local dragon = { id = id + 1, template_name = "decal_illiana_dragon", id_illiana = id,
		pos = hero.pos, ranged = { attacks = { {}, { bullet = "mark", animation = "skill_a", ts = -100 } } },
		render = { sprites = { { name = "skill_a", ts = 19 } } } }
	hero.dragon = dragon
	local state = { phase = "patrol", route = { hover_pos = hero.pos } }
	store.entities[id], store.entities[id + 1], owner.states[hero] = hero, dragon, state
	return hero, state, { template_name = "bullet_illiana_basic", bullet = { source_id = id } }
end
local h1, s1, b1 = actor(1)
local h2, s2, b2 = actor(3)
local function reset()
	Rider.after_tick()
	Rider.clear(h1, s1)
	h1.nav_rally.new = false
end
local function rejected()
	Rider.before_tick(owner, store)
	Rider.record(owner, b1, store)
	assert(not h1.nav_rally.new and not s1.rider_pulse and not s1.rider_shot, "guard admitted an interrupt")
	Rider.after_tick()
end
for _, item in ipairs({
	{ store, "paused" }, { store, "game_outcome" }, { owner, "cinematic" },
	{ h1.health, "dead" }, { h1, "pending_removal" }, { h1.unit, "is_stunned" },
	{ h1, "mount_ts" }, { h1, "transfer_arrived" }, { s1, "auto_mark" },
	{ s1, "manual_ground" }, { s1, "recovering" }, { s1, "escape" },
	{ s1, "input_command" }, { s1, "pending_anchor" }, { s1, "pending_ground" },
	{ s1, "request_job" }, { s1, "rest_job" }, { s1, "after_mark_command" },
	{ h1.render.sprites[1], "hidden" }
}) do
	reset(); item[1][item[2]] = true
	rejected()
	item[1][item[2]] = nil
end
for _, item in ipairs({ { owner, "enabled" }, { owner, "compatible" }, { config, "hover_attack_cancel" } }) do
	reset(); item[1][item[2]] = false
	rejected()
	item[1][item[2]] = true
end
reset(); h1.dragon.pos = {}; rejected(); h1.dragon.pos = h1.pos
reset(); s1.route.hover_pos = nil; rejected(); s1.route.hover_pos = h1.pos
reset(); s1.phase = "approach"; rejected(); s1.phase = "patrol"
reset(); h1.render.sprites[1].ts = 19.9; rejected(); h1.render.sprites[1].ts = 19
reset(); b1.template_name = "mark"; rejected(); b1.template_name = "bullet_illiana_basic"
reset(); h1.nav_rally.new = true
Rider.before_tick(owner, store); Rider.record(owner, b1, store); Rider.after_tick()
assert(h1.nav_rally.new and not s1.rider_shot, "pending manual movement was consumed")
reset()
Rider.before_tick(owner, store)
assert(not h1.nav_rally.new, "elapsed animation alone cancelled a shot")
Rider.record(owner, b1, store); Rider.record(owner, b1, store); Rider.record(owner, b2, store)
assert(h1.nav_rally.new and h2.nav_rally.new, "independent riders did not cancel")
local destination = {}
h1.nav_rally.pos, s1.input_command = destination, { mode = "ground", target = destination }
Rider.after_tick()
assert(h1.nav_rally.new and not h2.nav_rally.new, "cleanup erased a real command or leaked another hero's pulse")
s1.input_command = nil
reset(); Rider.record(owner, b1, store)
h1.render.sprites[1].ts = 20
Rider.before_tick(owner, store); Rider.after_tick()
assert(not h1.nav_rally.new and not s1.rider_shot, "old shot interrupted a later windup")
h1.render.sprites[1].ts = 19
reset(); Rider.before_tick(owner, store); Rider.record(owner, b1, store)
Rider.clear(h1, s1)
h1.nav_rally.new = true
Rider.after_tick()
assert(h1.nav_rally.new, "cleanup after stop erased a new command")
-- A separate grounded dragon can cancel its mark in the same update.
reset(); h2.dragon.pos = {}
Repeat.before_tick(owner, store); Rider.before_tick(owner, store)
Rider.record(owner, b1, store)
Repeat.record(owner, { template_name = "mark", bullet = { source_id = h2.dragon.id } }, store)
assert(h1.nav_rally.new and h2.dragon.chase, "rider and mark interrupts interfered")
Rider.after_tick()
assert(h2.dragon.chase, "rider cleanup cleared the mark pulse")
Repeat.after_tick(store)
assert(not h1.nav_rally.new and not h2.dragon.chase, "independent cleanup leaked")
assert(h1.ranged.attacks[1].ts == -100 and h2.dragon.ranged.attacks[2].ts == -100)
print("PASS: evidence, windup, lifecycle, manual-command ownership, independent heroes and simultaneous mark cancellation")
