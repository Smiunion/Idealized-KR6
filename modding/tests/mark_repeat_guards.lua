local Repeat = require("mods.illiana_patrol.mark_repeat")
local config = require("mods.illiana_patrol.config")
local store = { entities = {}, tick_ts = 20 }
local owner = { states = {}, enabled = true, compatible = true, mode = "patrol", store = store }
package.loaded.utils = { animation_finished = function() return false end }
local function actor(id)
	local hero = { id = id, health = {}, pos = {}, nav_rally = {} }
	local dragon = { id = id + 1, id_illiana = id, template_name = "decal_illiana_dragon", pos = {},
		ranged = { attacks = { {}, { animation = "skill_a", bullet = "mark", ts = -12 } } },
		render = { sprites = { { name = "skill_a", ts = 19 } } } }
	hero.dragon = dragon
	local state = {}
	store.entities[id], store.entities[id + 1], owner.states[hero] = hero, dragon, state
	return hero, dragon, state, { template_name = "mark", bullet = { source_id = dragon.id } }
end
local h1, d1, s1, b1 = actor(1)
local h2, d2, s2, b2 = actor(3)
Repeat.before_tick(owner, store)
assert(not d1.chase and not d2.chase, "windup canceled without a real queued projectile")
Repeat.record(owner, b1, store)
Repeat.record(owner, b1, store)
Repeat.record(owner, b2, store)
assert(d1.chase and d2.chase, "independent dragons did not receive their owned pulses")
d1.render.sprites[1].name, d2.render.sprites[1].name = "idle", "idle"
Repeat.after_tick(store)
assert(not d1.chase and not d2.chase and s1.completed.skill_a == 1 and s2.completed.skill_a == 1,
	"duplicate callback or shared state corrupted cast accounting")
assert(d1.ranged.attacks[2].ts == -12 and d2.ranged.attacks[2].ts == -12)
assert(not s1.rotation and not s1.manual_ground and owner.mode == "patrol",
	"tail cancellation required or created a managed skill rotation")

local function reset()
	s1.mark_shot, s1.mark_seen_ts = nil, nil
	d1.render.sprites[1].name = "skill_a"
end
for _, flag in ipairs({ "paused", "game_outcome" }) do
	reset(); store[flag] = true
	Repeat.before_tick(owner, store); Repeat.record(owner, b1, store); Repeat.after_tick(store)
	assert(not d1.chase and not s1.mark_shot, flag .. " admitted a pulse")
	store[flag] = nil
end
for _, flag in ipairs({ "pending_ground", "pending_anchor", "request_job", "rest_job", "recovering", "escape" }) do
	reset(); s1[flag] = true
	Repeat.before_tick(owner, store); Repeat.record(owner, b1, store); Repeat.after_tick(store)
	assert(s1.mark_shot and not d1.chase, flag .. " discarded a confirmed shot instead of canceling its tail")
	s1[flag] = nil
end
for _, flag in ipairs({ "ult_path", "treat", "ride_to" }) do
	reset(); d1[flag] = {}
	Repeat.before_tick(owner, store); Repeat.record(owner, b1, store); Repeat.after_tick(store)
	assert(not d1.chase and not s1.mark_shot, flag .. " was interrupted")
	d1[flag] = nil
end
for _, entity in ipairs({ h1, d1 }) do
	reset(); entity.cast_ult = true
	Repeat.before_tick(owner, store); Repeat.record(owner, b1, store)
	assert(d1.chase and s1.mark_shot, "pending native breath suppressed a confirmed mark cancellation")
	Repeat.after_tick(store)
	assert(not d1.chase and entity.cast_ult, "mark cancellation erased a native breath request")
	entity.cast_ult = nil
end
for _, flag in ipairs({ "cinematic", "disabled", "dead", "version" }) do
	reset()
	owner.cinematic, owner.enabled, owner.compatible = flag == "cinematic", flag ~= "disabled", flag ~= "version"
	h1.health.dead, h1.nav_rally.new = flag == "dead", flag == "manual"
	Repeat.before_tick(owner, store); Repeat.record(owner, b1, store); Repeat.after_tick(store)
	assert(not d1.chase and not s1.mark_shot, flag .. " admitted a pulse")
end
owner.cinematic, owner.enabled, owner.compatible, h1.health.dead, h1.nav_rally.new = nil, true, true, false, false

reset()
h1.nav_rally.new = true
Repeat.install(owner)
Repeat.before_tick(owner, store); Repeat.record(owner, b1, store)
assert(d1.chase, "manual rally suppressed the confirmed tail cancellation")
d1.chase = false
package.loaded.utils.animation_finished(d1)
assert(d1.chase, "human walk cleared the pulse before the dragon's tail check")
d1.render.sprites[1].name = "idle"
Repeat.after_tick(store)
h1.nav_rally.new = false
assert(not d1.chase, "owned pulse leaked after a manual rally")

-- Native movement issued later in the same update owns the pickup request.
reset()
Repeat.before_tick(owner, store); Repeat.record(owner, b1, store)
d1.ride_to = { x = 400, y = 30 }
d1.render.sprites[1].name = "idle"
Repeat.after_tick(store)
assert(d1.chase and d1.ride_to.x == 400, "cleanup erased a genuine pickup request")
d1.chase, d1.ride_to = nil, nil

-- A callback arriving too late must not undo an already-settled cooldown.
reset()
Repeat.record(owner, b1, store)
d1.ranged.attacks[2].ts = store.tick_ts
Repeat.before_tick(owner, store); Repeat.after_tick(store)
assert(not d1.chase and not s1.mark_shot and d1.ranged.attacks[2].ts == store.tick_ts)
config.mark_repeat_enabled = false
reset()
Repeat.before_tick(owner, store); Repeat.record(owner, b1, store); Repeat.after_tick(store)
assert(not d1.chase and not s1.mark_shot)
print("PASS: shot evidence, duplicate queues, independent heroes, lifecycle/input/breath guards, pickup ownership and settled CD")
