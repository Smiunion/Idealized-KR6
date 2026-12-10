local H = dofile("modding/tests/osnir_harness.lua")
local new, voices = H.osnir_new, H.voices
for _, fps in ipairs({ 30, 60 }) do
	local h = new(fps)
	local first, previous, intervals, last_count = nil, nil, {}, 0
	H.tick(12, function()
		assert(math.abs(h.pos.x - 300) <= 0.10001 and math.abs(h.pos.y - 100) <= 0.10001, "automatic movement drifted")
		local count = #H.store.damage_queue
		if count > last_count then
			first = first or H.store.tick_ts
			if previous then intervals[#intervals + 1] = H.store.tick_ts - previous end
			previous, last_count = H.store.tick_ts, count
		end
	end)
	assert(last_count >= (fps == 30 and 35 or 40) and first >= 8/30, "short turns starved or skipped the native attack windup")
	for _, interval in ipairs(intervals) do assert(interval >= h.walk_attack.hit_time + 1/fps - 0.00001 and interval <= h.walk_attack.hit_time + 2/fps + 0.00001, "cancel skipped windup or left recovery running") end
	assert(voices() == 0, "automatic rally voice leaked")
	assert(H.sound_count(h.walk_attack_sound) == 0, "opening strike or recovery restart played run audio")
	assert((H.skill_counts.HIT_AND_RUN or 0) == 1, "repeated fake rallies granted extra skill XP")
	H.move(450, 100)
	local pending = h.nav_rally.pos
	H.tick(0.2)
	assert(h.nav_rally.pos == pending and h.pos.x > 305, "automation stole manual movement")
	H.tick(2)
	assert(h.pos.x == 450 and voices() == 1, "manual movement or its voice was changed: x=" .. h.pos.x .. " voices=" .. voices())
	H.enemy.pos.x = 465
	H.tick(2)
	assert(H.M.osnir_states[h].target, "did not resume at the new point")
	H.M:toggle_osnir()
	H.tick(0.1)
	assert(not H.M.osnir_enabled and not H.M.osnir_states[h] and h.vis.bans == 0, "disable did not release native rally")
	assert(voices() == 1, "automatic stop voice leaked")
	H.enemy.pos.x = 475
	local run_sounds = H.sound_count(h.walk_attack_sound)
	H.move(500,100)
	H.tick(0.6)
	assert(voices() == 2 and H.sound_count(h.walk_attack_sound) > run_sounds, "native audio did not return with patrol disabled")
	print(string.format("PASS: %d Hz native Osnir walking/attack/animation: %d hits, first %.3fs; bounded turns, exact XP, silent from first hit, immediate manual priority and disable cleanup", fps, last_count, first))
end

local h = new(60)
H.tick(1)
local count = #H.store.damage_queue
h.unit.is_stunned = true
H.tick(0.5)
assert(#H.store.damage_queue == count and not H.M.osnir_states[h].target and h.vis.bans == 0)
h.unit.is_stunned = false
H.tick(1)
assert(#H.store.damage_queue > count)
H.enemy.health.dead = true
H.tick(0.4)
assert(not H.M.osnir_states[h].target and h.render.sprites[1].name == "idle" and h.vis.bans == 0, "target loss did not restore idle: target=" .. tostring(H.M.osnir_states[h].target) .. " arrived=" .. tostring(h.motion.arrived) .. " bans=" .. h.vis.bans)
assert(H.M.osnir_states[h].anchor.x == 300, "automatic stop changed the player anchor")
H.enemy.health.dead = false
H.tick(1)
local pos, count = { x = h.pos.x, y = h.pos.y }, #H.store.damage_queue
H.store.paused = true
H.tick(1)
assert(h.pos.x == pos.x and h.pos.y == pos.y and #H.store.damage_queue == count)
H.store.paused = false
h.health.dead = true
H.tick(0.5)
assert(#H.store.damage_queue == count and not H.M.osnir_states[h].target)
h.health.dead = false
H.tick(1)
GUI_MODE_CINEMATIC_LOCK = 99
package.loaded.game_gui = { mode = 99 }
local story = { x = 410, y = 100 }
h.nav_rally.pos, h.nav_rally.center, h.nav_rally.new = story, { x = 410, y = 100 }, true
H.tick(0.2)
assert(h.nav_rally.pos == story and not H.M.osnir_states[h], "cinematic cleanup overwrote the story rally")
package.loaded.game_gui.mode = 0
H.tick(2)
assert(h.pos.x == 410 and not H.M.osnir_states[h].target)
h.hero.skills.skill_a.level = 0
H.enemy.pos.x = 425
H.tick(1)
assert(not H.M.osnir_states[h].target, "unlearned skill started automation")
print("PASS: target loss, stable anchor, stun, pause, death/respawn, cinematic relocation, unlearned skill")

h = new(60)
H.blocked = true
H.tick(0.5)
assert(not H.M.osnir_states[h].target and h.pos.x == 300, "issued an illegal ground move")
H.blocked = false
H.tick(1)
assert(H.M.osnir_states[h].target)
H.store.game_outcome = true
H.tick(0.2)
assert(not H.M.osnir_states[h] and h.vis.bans == 0, "outcome left automatic movement running")
print("PASS: illegal terrain blocks automation; outcome releases native movement")

local h = new(30)
H.tick(1)
h.motion.max_speed = 220
local count = #H.store.damage_queue
H.tick(2, function() assert(math.abs(h.pos.x - 300) <= 0.10001) end)
assert(#H.store.damage_queue >= count + 3, "speed change restarted the attack loop")
print("PASS: subpixel patrol radius at 30/60 Hz; haste keeps continuous attacks without drifting")

local Osnir = require("mods.illiana_patrol.osnir")
for _, fps in ipairs({30, 60}) do
	h = new(fps)
	H.tick(0.1)
	H.move(450, 100)
	local final = h.nav_rally.pos
	h.nav_grid.waypoints = {{x=300,y=220},{x=450,y=220},final}
	Osnir.set_hold(H.M, h, true)
	local count, reached_top = #H.store.damage_queue, false
	H.tick(5, function()
		H.enemy.pos.x, H.enemy.pos.y = h.pos.x + 20, h.pos.y
		if h.pos.y > 219 then reached_top = true end
		if h.pos.x > 301 and h.pos.x < 449 then assert(h.pos.y > 219, "manual cancellation cut a waypoint corner") end
	end)
	assert(reached_top and h.pos.x==450 and h.pos.y==100 and h.nav_rally.pos==final, "B route did not finish at its exact destination")
	assert(#H.store.damage_queue-count >= 10, "B movement did not cancel running recovery")
	assert(H.voices()==1 and (H.skill_counts.HIT_AND_RUN or 0)==1, "manual cancellation repeated rally voice or XP")
	assert(H.sound_count(h.walk_attack_sound)==0, "B movement played an impact alongside its manual acknowledgement")
	H.tick(2)
	assert(H.M.osnir_states[h].hold and not H.M.osnir_states[h].target and h.pos.x==450, "B arrival resumed automatic patrol")
	H.move(400, 100)
	H.tick(1, function() H.enemy.pos.x, H.enemy.pos.y = h.pos.x + 20, h.pos.y end)
	assert(not H.M.osnir_states[h].hold and H.M.osnir_states[h].target, "ordinary move did not restore patrol")
	assert(H.voices()==2, "ordinary manual voice was lost")
	-- Reusing the rally without a fresh input must not repeat the player's voice.
	h.nav_rally.new=true
	H.tick(0.1)
	assert(H.voices()==2, "a rally without a fresh player order reused its voice")
	H.move(550,100);Osnir.set_hold(H.M,h,true)
	local shots=#H.store.damage_queue
	repeat H.tick(1/fps,function() H.enemy.pos.x=h.pos.x+20 end) until #H.store.damage_queue>shots
	H.move(350,100);Osnir.set_hold(H.M,h,true)
	local latest=h.nav_rally.pos
	H.tick(3,function() H.enemy.pos.x=h.pos.x+20 end)
	assert(h.nav_rally.pos==latest and h.pos.x==350 and H.M.osnir_states[h].hold,"cancelled route stole a newer manual destination")
	print(string.format("PASS: %d Hz B movement cancels recovery, preserves two corners/arrival, grants one XP and voice, holds until an ordinary move",fps))
end

h = new(60)
H.tick(0.5)
local state=H.M.osnir_states[h]
state.target,state.plan=nil,{kind="stampede",started=true}
h.melee.attacks[1].animation="attack_melee"
h.nav_rally.new=false
h.render.sprites[1].name="attack_melee"
Osnir.update(H.M,H.store)
assert(h.nav_rally.new and state.target and not state.plan,"stale skill plan trapped ordinary melee")
print("PASS: an ordinary melee startup immediately releases a stale skill plan and resumes legal walking")
