local H = dofile("modding/tests/bolin_harness.lua")
local Bolin = require("mods.illiana_patrol.bolin")
local config = require("mods.illiana_patrol.config")
local V = require("klua.vector")
config.bolin_step_distance = 1

local function start(enabled, fps, skills)
	H.new(enabled, fps, skills)
	return H.native_animation()
end

local exo = start(true, 60)
local counts = {}
for _, a in ipairs(exo.animations) do
	counts[a.name] = #a.frames
	assert(not a.name:find("turn"), "new turn clip requires a timing review")
end
assert(exo.fps == 30 and counts.shoot == 75 and counts.shootup == 75 and counts.shootdown == 75 and counts.walk == 24)
print("PASS: original skeleton has 75-frame directional shots, 24-frame walk, no turn clip, 30 animation FPS")

local native_delay = H.SU.delay_attack
local cancels = {}
function H.SU.delay_attack(store, attack, time)
	if attack == H.hero.ranged.attacks[1] then cancels[#cancels + 1] = store.tick_ts end
	return native_delay(store, attack, time)
end

for _, fps in ipairs({30, 60}) do
	start(false, fps)
	H.tick(60)
	local baseline = #H.projectiles
	start(true, fps)
	cancels = {}
	H.tick(60, function()
		assert(V.dist2(H.hero.pos.x, H.hero.pos.y, 300, 100) <= 1.001, "offset exceeded one unit")
	end)
	local min, max = math.huge, 0
	for i, shot in ipairs(H.projectiles) do
		assert(shot.step_queued and cancels[i] == shot.ts, "recovery was not cancelled in the projectile tick")
		assert(shot.ts - shot.animation_ts >= 19 / 30 - 1e-8, "cancelled windup before projectile creation")
		if i > 1 then
			local delta = shot.ts - H.projectiles[i - 1].ts
			min, max = math.min(min, delta), math.max(max, delta)
			assert(delta >= 29 / 30 - 1e-8 and delta <= 29 / 30 + 1 / fps + 1e-8, "extra tick or shortened native interval")
		end
	end
	assert(#H.projectiles >= (fps == 60 and 61 or 60))
	print(string.format("PASS: native animation / %d Hz / 60 s: %d -> %d shots; interval %.6f..%.6f; same-tick cancellation", fps, baseline, #H.projectiles, min, max))
end

-- The native direction and mirror helpers are active in every case. Reversing
-- the target does not add a turn animation or lose a completed shot.
local animations, mirrors = {}, {}
for i = 0, 7 do
	start(true, 60)
	local angle = i * math.pi / 4
	H.enemy.pos = { x = 300 + 100 * math.cos(angle), y = 100 + 70 * math.sin(angle) }
	H.tick(12)
	assert(#H.projectiles == 12, "direction changed native cadence")
	for _, p in ipairs(H.projectiles) do animations[p.animation], mirrors[tostring(p.flip)] = true, true end
end
assert(animations.shoot and animations.shootup and animations.shootdown and mirrors["true"] and mirrors["false"])
print("PASS: eight directions, all three original shooting clips and both mirror states retain cadence")

for _, offset in ipairs({ {199.99, 0}, {-199.99, 0}, {0, 139.99}, {0, -139.99} }) do
	start(true, 60)
	H.enemy.pos = { x = 300 + offset[1], y = 100 + offset[2] }
	H.tick(12, function()
		assert(H.U.is_inside_ellipse(H.enemy.pos, H.hero.pos, 200), "short step lost edge-of-range target")
	end)
	assert(#H.projectiles == 12, "edge target suffered avoidable downtime")
end
-- A target can move while the completed bullet is travelling. Do not return
-- to the anchor if it has left the native ellipse there.
start(true, 60)
H.hero.pos.x = 301
H.M:before_tick(H.store)
local state = H.M.bolin_states[H.hero]
state.anchor, state.shot = { x = 300, y = 100 }, { target_id = H.enemy.id }
H.enemy.pos = { x = 300, y = 240.2 }
local dest = Bolin.destination(H.hero, state, H.store)
assert(dest and H.U.is_inside_ellipse(H.enemy.pos, dest, 200) and (dest.x ~= 300 or dest.y ~= 100))
print("PASS: horizontal/vertical ellipse boundaries; unsafe anchor return rejected")

start(true, 60)
H.before_queue = function(e)
	if e.template_name == H.hero.ranged.attacks[1].bullet then
		H.before_queue = nil
		H.move(450, 100)
	end
end
H.tick(0.7)
assert(H.M.bolin_states[H.hero].anchor.x == 450 and H.hero.nav_rally.pos.x == 450, "same-tick manual command overwritten")
H.tick(4)
assert(math.abs(H.hero.pos.x - 450) <= 1.001)
print("PASS: manual command in the projectile tick wins and auto stepping resumes after arrival")

start(true, 60, true)
H.enemy.pos.x = 470
H.tick(85, function()
	local name = H.hero.render.sprites[1].name
	if name:find("mine") == 1 or name == "mortarskill" or name:find("power") == 1 and not name:match("3$") then
		assert(not H.hero.nav_rally.new, "skill interrupted by same-tick step")
	end
end)
for i = 901, 903 do
	local e = table.deepclone(H.enemy)
	e.id, e.pos.x = i, 550
	H.store.entities[i] = e
end
H.enemy.health.dead = true
H.tick(20)
local ult = 0
for _, p in ipairs(H.projectiles) do if p.entity.template_name == "bullet_bolin_ultimate_skill_c" then ult = ult + 1 end end
assert((H.skill_counts.A or 0) > 0 and (H.skill_counts.B or 0) == 0 and (H.skill_counts.U or 0) >= 2)
assert(ult == 8 * H.skill_counts.U, "ultimate lost a shot with original clip timing")
print(string.format("PASS: original animation timing preserves skills A=%d B=%d U=%d, %d ultimate bullets", H.skill_counts.A, H.skill_counts.B or 0, H.skill_counts.U, ult))
