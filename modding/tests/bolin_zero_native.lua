local H = dofile("modding/tests/bolin_harness.lua")
local config = require("mods.illiana_patrol.config")
assert(config.bolin_step_distance == 0, "zero movement must be the default")
local function start(enabled, fps, skills)
	H.new(enabled, fps, skills)
	H.native_animation()
end
local function stationary(x, y)
	assert(H.hero.pos.x == x and H.hero.pos.y == y, "same-point command moved the hero")
	assert(H.hero.ranged.attacks[1].cooldown == 2.75, "base attack cooldown changed")
end
for _, fps in ipairs({ 30, 60 }) do
	start(false, fps)
	H.tick(60)
	local baseline = #H.projectiles
	config.bolin_step_distance = 1
	start(true, fps)
	H.tick(60)
	local stepped = #H.projectiles
	config.bolin_step_distance = 0
	start(true, fps)
	H.tick(60, function() stationary(300, 100) end)
	local zero, minimum, maximum, explosives = #H.projectiles, math.huge, 0, 0
	assert(zero == stepped and zero >= baseline * 2)
	for i, shot in ipairs(H.projectiles) do
		assert(shot.step_queued and shot.ts - shot.animation_ts >= 19 / 30 - 1e-8)
		assert(shot.entity.bullet.damage_factor == 1 and shot.entity.damage_cap == 75)
		if shot.entity.bullet.hit_payload then explosives = explosives + 1 end
		if i > 1 then
			local interval = shot.ts - H.projectiles[i - 1].ts
			minimum, maximum = math.min(minimum, interval), math.max(maximum, interval)
			assert(interval >= 29 / 30 - 1e-8 and interval <= 29 / 30 + 1 / fps + 1e-8)
		end
	end
	assert(explosives > 0)
	print(string.format("PASS: %d Hz / 60s: baseline=%d step1=%d step0=%d; exact zero displacement, intervals %.6f..%.6f, native windup/damage/talent unchanged",
		fps, baseline, stepped, zero, minimum, maximum))
end

local animations, mirrors = {}, {}
for i = 0, 7 do
	start(true, 60)
	local angle = i * math.pi / 4
	H.enemy.pos = { x = 300 + 199.99 * math.cos(angle), y = 100 + 139.99 * math.sin(angle) }
	H.tick(12, function() stationary(300, 100) end)
	assert(#H.projectiles == 12, "zero movement lost an edge-of-range target")
	for _, shot in ipairs(H.projectiles) do animations[shot.animation], mirrors[tostring(shot.flip)] = true, true end
end
assert(animations.shoot and animations.shootup and animations.shootdown and mirrors["true"] and mirrors["false"])
print("PASS: eight edge-of-range directions, three native shooting animations and both mirror states retain zero displacement and cadence")

start(true, 60)
H.before_queue = function(e)
	if e.template_name == H.hero.ranged.attacks[1].bullet then H.before_queue = nil; H.move(450, 100) end
end
H.tick(0.7)
assert(H.hero.nav_rally.pos.x == 450 and H.M.bolin_states[H.hero].anchor.x == 450)
H.tick(4)
H.tick(8, function() stationary(450, 100) end)
assert(#H.projectiles > 6)
local count = #H.projectiles
H.store.paused = true
H.tick(2)
assert(#H.projectiles == count)
H.store.paused, H.hero.unit.is_stunned = false, true
H.tick(2)
assert(#H.projectiles == count and not H.M.bolin_states[H.hero].shot)
H.hero.unit.is_stunned = false
H.tick(4)
assert(#H.projectiles > count)
H.hero.health.dead = true
H.tick(2)
assert(not H.M.bolin_states[H.hero].shot)
H.hero.health.dead = false
H.tick(4, function() stationary(450, 100) end)
H.M:toggle_bolin()
H.tick(1)
count = #H.projectiles
H.tick(10, function() stationary(450, 100) end)
assert(#H.projectiles - count <= 4)
H.M:toggle_bolin()
-- Enabling does not retroactively cancel an already running native recovery.
H.tick(4, function() stationary(450, 100) end)
count = #H.projectiles
H.tick(10, function() stationary(450, 100) end)
assert(#H.projectiles - count >= 9)
print("PASS: manual movement wins in projectile tick, original movement reaches target, zero-mode resumes; pause/stun/death and independent toggle work")

start(true, 60, true)
H.enemy.pos.x = 470
H.tick(85, function()
	stationary(300, 100)
	local name = H.hero.render.sprites[1].name
	if name:find("mine") == 1 or name == "mortarskill" or name:find("power") == 1 and not name:match("3$") then
		assert(not H.hero.nav_rally.new, "zero movement interrupted a native skill")
	end
end)
assert((H.skill_counts.U or 0) >= 2 and (H.skill_counts.B or 0) == 0)
for i = 901, 903 do
	local e = table.deepclone(H.enemy)
	e.id, e.pos.x = i, 550
	H.store.entities[i] = e
end
H.enemy.health.dead = true
H.tick(20, function() stationary(300, 100) end)
assert((H.skill_counts.A or 0) > 0)
local ultimate = 0
for _, shot in ipairs(H.projectiles) do
	if shot.entity.template_name == "bullet_bolin_ultimate_skill_c" then ultimate = ultimate + 1 end
end
assert(ultimate == H.skill_counts.U * 8)
H.store.game_outcome = true
H.tick(1)
assert(not next(H.M.bolin_states))
print(string.format("PASS: zero-mode native skills A=%d B=%d U=%d, all %d ultimate bullets intact; outcome cleanup", H.skill_counts.A, H.skill_counts.B or 0, H.skill_counts.U, ultimate))
