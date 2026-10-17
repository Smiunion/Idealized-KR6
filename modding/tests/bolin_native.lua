local H = dofile("modding/tests/bolin_harness.lua")
require("mods.illiana_patrol.config").bolin_step_distance = 1
local function basic_shots()
	local count = 0
	for _, p in ipairs(H.projectiles) do
		if p.entity.template_name == H.hero.ranged.attacks[1].bullet then
			count = count + 1
			assert(p.ts - p.animation_ts >= 19 / 30 - 1e-6, "basic windup shortened")
			assert(p.entity.bullet.damage_factor == 1 and p.entity.damage_cap == 75, "bullet stats changed")
		end
	end
	return count
end

for _, fps in ipairs({ 30, 60 }) do
	H.new(false, fps)
	H.tick(60)
	local baseline = basic_shots()
	H.new(true, fps)
	local moves, last_pos = 0, { x = 300, y = 100 }
	H.tick(60, function()
		local pos = H.hero.pos
		assert((pos.x - 300)^2 + (pos.y - 100)^2 <= 9.001, "auto step drifted from anchor")
		local distance = math.sqrt((pos.x - last_pos.x)^2 + (pos.y - last_pos.y)^2)
		assert(distance <= 60 / fps + 0.001, "movement speed changed")
		if distance > 0 then moves = moves + 1 end
		last_pos = { x = pos.x, y = pos.y }
		assert(H.hero.ranged.attacks[1].cooldown == 2.75, "base cooldown changed")
	end)
	local automated = basic_shots()
	assert(automated >= baseline * 2 and moves > 20, "native movement did not reset recovery")
	local explosives = 0
	for _, p in ipairs(H.projectiles) do if p.entity.bullet.hit_payload then explosives = explosives + 1 end end
	assert(explosives > 0, "native explosive-round counter stopped")
	print(string.format("PASS: %d Hz / 60 s: native baseline %d, auto %d completed shots; unchanged windup, speed, cooldown, talent", fps, baseline, automated))
end

-- A command during a windup must remain under manual control until arrival.
H.new(true, 60)
H.tick(0.2)
H.move(480, 100)
H.tick(2.5)
assert(H.hero.pos.x > 440 and H.M.bolin_states[H.hero].anchor.x == 480, "manual relocation stolen")
H.tick(4)
assert(math.abs(H.hero.pos.x - 480) <= 3.001 and basic_shots() > 0, "auto step did not resume at new anchor")
local ts, x, shots = H.store.tick_ts, H.hero.pos.x, basic_shots()
H.store.paused = true
H.tick(2)
assert(H.store.tick_ts == ts and H.hero.pos.x == x and basic_shots() == shots)
H.store.paused = false
H.M.bolin_enabled = false
require("mods.illiana_patrol.bolin").clear(H.M)
assert(not H.M.bolin_enabled)
H.tick(1)
x = H.hero.pos.x
H.tick(8)
assert(H.hero.pos.x == x and basic_shots() > shots, "disabled automation did not restore stationary fire")
H.M:keypressed("f9", false)
assert(not H.M.bolin_enabled, "retired key toggled Bolin")
H.M.bolin_enabled = true
H.hero.health.dead = true
H.tick(2)
assert(not H.M.bolin_states[H.hero].shot)
H.hero.health.dead = false
H.tick(6)
assert(H.M.bolin_states[H.hero] and basic_shots() > shots)
print("PASS: manual windup cancellation, relocation, pause, disabled automation, death and respawn")

H.new(true, 60)
H.blocked = true
H.tick(8)
assert(H.hero.pos.x == 300 and H.hero.pos.y == 100 and basic_shots() > 0, "blocked terrain caused movement or firing stall")
H.blocked = false
H.tick(4)
H.store.game_outcome = true
H.tick(1)
assert(next(H.M.bolin_states) == nil)
print("PASS: forbidden terrain falls back to native fire; outcome releases states")

H.new(true, 60)
H.hero.motion.arrived = false -- a rally issued at the exact spawn position need not call U.walk
H.hero.hero.skills.skill_c.disabled = true
H.tick(10)
assert(basic_shots() >= 9, "stale arrival flag or unupgraded bullet blocked auto steps")
H.hero.unit.is_stunned = true
local before_stun = basic_shots()
H.tick(2)
assert(basic_shots() == before_stun and not H.M.bolin_states[H.hero].shot)
H.hero.unit.is_stunned = false
H.tick(4)
assert(basic_shots() > before_stun)
print("PASS: unupgraded basic bullet, stale arrival flag and stun recovery")

-- Exercise all three active skills with original Bolin bytecode. Rendering and
-- target discovery are simulated; projectiles use the native queue hook.
H.new(true, 60, true)
H.enemy.pos.x = 470 -- mines can be used while the basic shot is recovering
H.tick(85, function()
	local s = H.hero.render.sprites[1].name
	if s:find("mine") == 1 or s == "mortarskill" or s:find("power") == 1 and not s:match("3$") then
		assert(not H.hero.nav_rally.new, "auto step interrupted a skill")
	end
end)
assert((H.skill_counts.U or 0) >= 2 and (H.skill_counts.B or 0) == 0, "rapid fire starved or mine allowed")
for i = 901, 903 do
	local e = table.deepclone(H.enemy)
	e.id, e.pos.x = i, 550
	H.store.entities[i] = e
end
H.enemy.health.dead = true
H.tick(20)
assert((H.skill_counts.A or 0) > 0, "mortar skill starved")
local ultimate_shots = 0
for _, p in ipairs(H.projectiles) do
	if p.entity.template_name == "bullet_bolin_ultimate_skill_c" then ultimate_shots = ultimate_shots + 1 end
end
assert(ultimate_shots == H.skill_counts.U * 8, "ultimate lost shots")
print(string.format("PASS: native smoke=%d rapid=%d; mines blocked and every ultimate fired all 8 shots", H.skill_counts.A, H.skill_counts.U))
