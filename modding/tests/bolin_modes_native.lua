local H = dofile("modding/tests/bolin_harness.lua")
local function count(name)
	local n = 0
	for _, p in ipairs(H.projectiles) do if p.entity.template_name == name then n = n + 1 end end
	return n
end
local function voices()
	local n = 0
	for _, sound in ipairs(H.sounds) do if sound.event == "HeroBolinTaunt" then n = n + 1 end end
	return n
end
for _, fps in ipairs({30,60}) do
	H.new(true, fps, true)
	H.native_animation()
	H.hero.timed_attacks.list[3].ts = -100
	H.tick(80)
	local rapid = count("bullet_bolin_ultimate_skill_c")
	assert(rapid == (H.skill_counts.U or 0) * 8 and rapid >= 16, "rapid recovery cancellation lost shots or XP")
	assert(count("bullet_bolin_skill_b") == 0 and voices() == 0)
	local eighth, next_basic
	for _, p in ipairs(H.projectiles) do
		if p.entity.template_name:find("ultimate") then eighth = p.ts
		elseif eighth and not next_basic then next_basic = p.ts - eighth end
	end
	assert(next_basic and next_basic < 0.75, "rapid recovery did not end after final bullet")
	H.move(400,100)
	H.tick(3)
	assert(voices() == 1, "manual voice was muted or automatic voice leaked")
	H.M:keypressed("f6",false)
	assert(H.M.bolin_rapid_only and H.M.bolin_enabled)
	H.M:keypressed("f6",true)
	assert(H.M.bolin_rapid_only)
	H.enemy.pos.x = 650
	for i=1,2 do local e=table.deepclone(H.enemy); e.id=900+i; e.pos.x=650+i*5; H.store.entities[e.id]=e end
	H.hero.timed_attacks.list[1].ts = -100
	H.tick(20)
	assert(count("bullet_bolin_skill_a") == 0, "F6 ON allowed mortar startup")
	H.M:keypressed("f6",false)
	H.tick(4)
	assert(count("bullet_bolin_skill_a") == 3, "F6 OFF did not restore smoke mortar")
	H.M:toggle_bolin()
	assert(H.hero.timed_attacks.list[1].cooldown == 16 and H.hero.timed_attacks.list[2].cooldown == 6)
	print(string.format("PASS: %d Hz native F6 modes, %d rapid bullets, exact XP, recovery %.3fs, auto-only voice mute and cooldown restoration",fps,rapid,next_basic))
end

H.new(true,60,true)
H.native_animation()
H.hero.timed_attacks.list[3].ts=-100
local rapid=0
H.before_queue=function(e)
	if e.template_name:find("ultimate") then
		rapid=rapid+1
		if rapid==8 then H.move(480,100) end
	end
end
H.tick(8)
assert(H.hero.pos.x==480 and rapid==8 and voices()==1, "automatic recovery stole manual order at final shot")
assert((H.skill_counts.U or 0)==0, "manual cancellation received synthetic skill XP")
print("PASS: manual last-shot movement keeps native cancellation and voice")

H.new(true,60,true)
H.native_animation()
H.enemy.pos.x = 550
for i = 1,2 do
	local e = table.deepclone(H.enemy)
	e.id,e.pos.x = 900+i,550+i*5
	H.store.entities[e.id] = e
end
H.hero.timed_attacks.list[1].ts = -100
H.tick(0.2)
assert(H.hero.render.sprites[1].name == "mortarskill")
H.M:keypressed("f6",false)
H.tick(40)
assert(count("bullet_bolin_skill_a") == 3 and (H.skill_counts.A or 0) == 1,
	"F6 should finish only the already-started mortar group, then prevent the next startup")
print("PASS: F6 during native mortar startup finishes one three-shot group and blocks all later groups")
