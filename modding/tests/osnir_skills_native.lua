local H = dofile("modding/tests/osnir_harness.lua")
local Skills = require("mods.illiana_patrol.osnir_skills")
local heroes = assert(loadfile("modding/originals/kr6/data/balance/balance.lua"))().heroes
local b = heroes.hero_osnir
local P = package.loaded.path_db
package.loaded.serpent = {}
P.next_entity_node = assert(loadfile("modding/originals/all/path_db.lua"))().next_entity_node
P.paths = {{{}, {}, {}}}
for lane = 1, 3 do
	for ni = 1, 121 do P.paths[1][lane][ni] = P:node_pos(1, lane, ni) end
end
function P:nodes_to_goal(pi, spi, ni) return 121 - ni end
local create = H.E.create_entity
local units = {}
function H.E:create_entity(name)
	local e = create(self, name)
	if name == "hero_osnir_stampede_unit" then e.nav_path, e.attack = {}, {} end
	if name == "hero_osnir_ulti_unit" then e.nav_rally = {} end
	if name:find("fx_hero_osnir_ulti_ray") == 1 then e.image_h, e.tween = 700, {} end
	if name:find("mod_") == 1 then e.modifier = {} end
	return e
end
local insert = simulation.queue_insert_entity
function simulation:queue_insert_entity(e)
	units[#units + 1] = { name = e.template_name, ts = H.store.tick_ts, entity = e }
	return insert(self, e)
end
package.loaded.upgrades.get_upgrade = function() return nil end
H.pick_melee_target = function(store, hero)
	if not H.enemy.health.dead and math.abs(H.enemy.pos.x - hero.pos.x) < 45 then return H.enemy end
end
local function setup(fps)
	local h = H.osnir_new(fps)
	h.stampede, h.ulti = table.deepclone(b.stampede), table.deepclone(b.ulti)
	h.stampede_ts, h.ulti_ts = -1000, -1000
	h.stampede_sound, h.ulti_sound_taunt, h.ulti_sound = "HeroOsnirStagpedeCast", "HeroOsnirTauntUltimate", "HeroOsnirStagGuardianCast"
	h.hero.skills.skill_c = { level = 3, key = "STAMPEDE", damage = b.skill_c.damage }
	h.hero.skills.ultimate = { active = true, key = "ULTI" }
	h.hero.skills.talent_2 = { disabled = false, heal_ptg = 0.05 }
	h.health.hp, h.health.hp_max = 300, 400
	h.hero.skills.skill_b = { level = 3, key = "SLAM", stun_duration = b.skill_b.stun_duration }
	h.soldier.melee_slot_offset = { x = 30, y = 0 }
	h.melee.order = { 2, 1 }
	h.melee.range = heroes.common.melee_attack_range
	h.melee.attacks[1].disabled = true
	h.melee.attacks[2] = { type = "area", animation = "antler_slam", hit_time = 20/30, ts = -100,
		cooldown = 4, cooldown_min = 4, cooldown_max = 8, damage_min = 45, damage_max = 55,
		damage_radius = 60, damage_type = DAMAGE_PHYSICAL, damage_bans = F_FLYING,
		damage_flags = F_AREA, hit_offset = {x=40,y=0}, vis_flags=F_BLOCK, vis_bans=F_CLIFF,
		chance=1, xp_from_skill="skill_b", sound_hit="HeroOsnirAntlerSlamCast" }
	h.antler_last_ts = h.melee.attacks[2].ts
	H.enemy.pos.x, H.enemy.nav_path.ni = 250, 51
	H.enemy.health.armor, H.enemy.health.immune_to = 0, 0
	H.enemy.health.hp = 240
	H.enemy.heading = { angle = math.pi }
	H.enemy.enemy.blockers, H.enemy.enemy.melee_slot = {}, { x = 0, y = 0 }
	units = {}
	return h
end
local function count(name)
	local n=0
	for _, u in ipairs(units) do if u.name == name then n=n+1 end end
	return n
end
for _, fps in ipairs({30,60}) do
	local h = setup(fps)
	H.tick(0.7)
	assert(count("hero_osnir_ulti_unit") == 1 and count("hero_osnir_stampede_unit") == 0, "ultimate was delayed by stampede")
	assert(h.render.sprites[1].name == "ulti", "automatic movement interrupted recovery")
	H.tick(1.5)
	assert(H.M.osnir_states[h].target and h.ulti_ts > 1.4 and h.stampede_ts > -30)
	local ult_cd = h.ulti_ts
	H.tick(9)
	if fps == 60 then
		assert(count("hero_osnir_stampede_unit") == 0 and H.M.osnir_states[h].target,
			"stampede displaced higher-DPS cancelled walking")
		H.enemy.pos.x, H.enemy.nav_path.ni = 205, 42
		H.tick(2)
	end
	assert(count("hero_osnir_stampede_unit") == 3 and h.stampede_ts > 8, "profitable stampede never completed")
	assert(h.ulti_ts == ult_cd, "stampede delayed the next ultimate")
	assert(H.voices() == 0 and H.sound_count(h.walk_attack_sound)==0, "restarting after a cast played movement audio")
	assert(H.sound_count(h.ulti_sound_taunt)==1 and H.sound_count(h.ulti_sound)==1 and H.sound_count(h.stampede_sound)>=1,
		"ultimate voice, summon and stampede must remain audible")
	print(string.format("PASS: %d Hz native ultimate first, full recovery/CD, three stampede units, resume and silent stop",fps))
end
local h=setup(60)
h.hero.skills.ultimate.active=false
h.hero.skills.skill_c.level=0
H.enemy.pos.x,H.enemy.nav_path.ni=325,66
H.tick(1)
assert(not H.M.osnir_states[h].plan and H.M.osnir_states[h].target,"single-target slam lost to walking but still cast")
for i=1,2 do
	local e=table.deepclone(H.enemy);e.id=900+i;e.pos.x=382+i;e.nav_path.ni=77
	H.store.entities[e.id]=e
end
H.tick(2.5)
assert((H.skill_counts.SLAM or 0)==1 and h.melee.attacks[2].ts>0,"profitable frontal AoE never cast")
assert(h.antler_last_ts==h.melee.attacks[2].ts and h.health.hp==320,"native slam heal/CD housekeeping was skipped")
assert(H.sound_count(h.melee.attacks[2].sound_hit)==1, "antler slam lost its impact sound")
assert(H.M.osnir_states[h].target,"slam did not return to walking")
assert(H.voices()==0 and H.sound_count(h.walk_attack_sound)==0, "resuming after antler slam played movement audio")
print("PASS: skip inferior single-target slam; frontal AoE casts, completes native heal/CD and resumes")
h=setup(60)
h.ulti_ts=H.store.tick_ts-h.ulti.cooldown+5
H.tick(1)
assert(count("hero_osnir_stampede_unit")==0 and H.M.osnir_states[h].target,"stampede pushed a near-ready ultimate back")
H.tick(5)
assert(count("hero_osnir_ulti_unit")==1,"ready ultimate did not cast")
print("PASS: reserve near-ready ultimate without idle waiting")
h=setup(60)
H.tick(0.1)
H.move(460,100)
H.tick(2)
assert(count("hero_osnir_ulti_unit")==0 and h.ulti_ts==-1000 and H.voices()==1,"manual cast cancellation was swallowed")
print("PASS: manual command interrupts native ultimate windup without false CD or automatic voice")

h=setup(60)
H.enemy.pos.x,H.enemy.nav_path.ni=105,22
H.tick(2)
assert(count("hero_osnir_stampede_unit")==3 and count("hero_osnir_ulti_unit")==0,"unreachable ultimate prevented a useful distant stampede")
print("PASS: no idle lock for an ultimate without a legal target")
h=setup(60)
h.hero.skills.ultimate.active=false
H.enemy.health.immune_to=DAMAGE_PHYSICAL
local choice=Skills.choose(H.M,h,H.store,{H.enemy})
assert(not choice,"physical-immune target was valued as damage")
H.enemy.health.immune_to=0
H.enemy.health.hp=1
choice=Skills.choose(H.M,h,H.store,{H.enemy})
assert(not choice,"overkill inflated summon value")
print("PASS: physical immunity and remaining HP prevent false DPS wins")

for _,fps in ipairs({30,60}) do
	h=setup(fps)
	h.hero.skills.ultimate.active=false
	h.hero.skills.skill_b.level=0
	local valid = P.is_node_valid
	local last_wall = 24
	function P:is_node_valid(pi,ni,flag)
		return valid(self,pi,ni,flag) and (flag ~= NF_NO_BACKWARDS or ni ~= last_wall)
	end
	H.tick(2)
	assert(count("hero_osnir_stampede_unit")==0 and #H.store.damage_queue>3,
		"short lane spent the skill or interrupted running")
	-- Origin 61, spawns at 53 and 56. The lead deer's remaining run is
	-- under 180 with wall 18, while the other two still have over 180.
	last_wall=18
	H.enemy.pos.x,H.enemy.nav_path.ni=205,42
	H.tick(1)
	assert(count("hero_osnir_stampede_unit")==0, "the short lead lane was ignored")
	last_wall=12
	H.tick(2)
	assert(count("hero_osnir_stampede_unit")==3, "opening the upstream route did not enable the cast")
	P.is_node_valid=valid
end
print("PASS: at 30/60 Hz even one short lane blocks the cast; removing a live path obstruction unlocks it")

h=setup(60)
h.hero.skills.ultimate.active=false
h.hero.skills.skill_c.level=0
H.enemy.pos.x,H.enemy.nav_path.ni=325,66
local function slam()
	return Skills.choose(H.M,h,H.store,{H.enemy})
end
assert(not slam(),"single ordinary enemy spent the stun")
H.enemy.health.hp=1250
assert(slam().kind=="slam","single high-health elite did not qualify")
H.enemy.health.hp,H.enemy.health.armor=240,0.8
assert(slam().kind=="slam","single heavy armor did not qualify")
H.enemy.health.armor,H.enemy.motion=0,{max_speed=120,speed={x=0,y=0}}
assert(slam().kind=="slam","single fast unit did not qualify")
H.enemy.motion.speed.y=110
assert(not slam(),"fast enemy predicted outside the stationary hitbox was counted")
H.enemy.motion=nil
local elite=table.deepclone(H.enemy)
elite.id,elite.pos.x,elite.nav_path.ni,elite.health.hp=901,240,49,1250
H.store.entities[elite.id]=elite
local best=Skills.choose(H.M,h,H.store,{H.enemy,elite})
assert(best and best.kind=="slam" and best.target==elite,"a weak unit on the other side stole the cast")
for i=1,6 do
	local extra=table.deepclone(H.enemy)
	extra.id=910+i
	H.store.entities[extra.id]=extra
	-- These bosses still take run damage but yield no control credit.
	extra.vis.flags=bit.bor(F_ENEMY,F_BOSS)
end
local all=H.U.find_targets_in_range(H.store.entities,h.pos,0,h.walk_attack.radius,F_RANGED,bit.bor(F_FRIEND,F_FLYING))
assert(not Skills.choose(H.M,h,H.store,all),"a single elite overrode a much larger loss of run damage")
print("PASS: single HP/armor/speed threats, lost windup hits, facing and lost multi-target run damage")

h=setup(60)
h.hero.skills.ultimate.active=false
h.hero.skills.skill_c.level=0
H.enemy.pos.x,H.enemy.nav_path.ni=325,66
local crowd={H.enemy}
for i=1,2 do
	local e=table.deepclone(H.enemy);e.id=900+i;e.pos.x=327+i
	H.store.entities[e.id]=e;crowd[#crowd+1]=e
end
choice=Skills.choose(H.M,h,H.store,crowd)
assert(choice and choice.kind=="slam" and choice.stuns==3 and choice.net<0,"three-target control was rejected for negative raw DPS")
for _, immune in ipairs({F_STUN,F_MOD}) do
	crowd[3].vis.bans=immune
	assert(not Skills.choose(H.M,h,H.store,crowd),"immune enemy counted towards three stuns")
end
crowd[3].vis.bans=0;crowd[3].vis.flags=bit.bor(F_ENEMY,F_BOSS)
assert(not Skills.choose(H.M,h,H.store,crowd),"boss counted towards three stuns")
crowd[3].vis.flags=F_ENEMY;crowd[3].unit.is_stunned=true
assert(not Skills.choose(H.M,h,H.store,crowd),"already-stunned enemy counted as fresh control")
crowd[3].unit.is_stunned=false;h.hero.skills.skill_b.level=0
assert(not Skills.choose(H.M,h,H.store,crowd),"unlearned slam was scheduled")
h.hero.skills.skill_b.level=3;h.hero.skills.ultimate.active=true
assert(Skills.choose(H.M,h,H.store,crowd).kind=="ulti","crowd control delayed ready ultimate")
print("PASS: three fresh legal stuns override damage loss; boss/immunity/already-stunned/unlearned excluded; ultimate stays first")

h=setup(60)
h.hero.skills.ultimate.active=false
H.tick(1/60)
H.move(300,100)
require("mods.illiana_patrol.osnir").set_hold(H.M,h,true)
h.hero.skills.ultimate.active=true
H.tick(3)
assert(count("hero_osnir_ulti_unit")==1 and H.M.osnir_states[h].hold and not H.M.osnir_states[h].target,
	"B hold either blocked a ready ultimate or resumed automatic walking")
print("PASS: B hold keeps ready-ultimate priority and remains stationary after the cast")

local original_u=assert(loadfile("modding/originals/all/utils.lua"))()
H.U.unblock_target=original_u.unblock_target

local Level=dofile("modding/tests/real_level.lua")
local paths=Level.load(15)
for k,v in pairs(paths) do P[k]=v end
H.M.paths=P
local h=setup(60)
h.pos={x=111.40179074816,y=384.11163986305}
h.nav_rally.pos=table.deepclone(h.pos);h.nav_rally.center=table.deepclone(h.pos)
H.enemy.pos={x=h.pos.x+25,y=h.pos.y}
local near=P:nearest_nodes(H.enemy.pos.x,H.enemy.pos.y,nil,{1},true,NF_RALLY)[1]
H.enemy.nav_path={pi=near[1],spi=near[2],ni=near[3]}
H.enemy.heading={angle=math.pi};H.enemy.enemy.blockers={};H.enemy.enemy.melee_slot={x=0,y=0}
h.hero.skills.skill_c.level=0
h.melee.attacks[1]={animation="attack_melee",hit_time=32/30,ts=-100,cooldown=2,vis_flags=F_BLOCK,vis_bans=F_CLIFF,chance=1,damage_min=18,damage_max=27,damage_type=DAMAGE_PHYSICAL}
h.ranged.attacks[1]={animation="attack_range",shoot_time=14/30,ts=-100,cooldown=1.8,min_range=45,max_range=170,chance=1,bullet="hero_osnir_projectile",bullet_start_offset={{x=20,y=70}},vis_flags=F_RANGED,vis_bans=0}
H.tick(0.7)
assert(count("hero_osnir_ulti_unit")==1,"edge case did not exercise the native ultimate")
H.tick(3.3)
assert(H.M.osnir_states[h].target and h.walk_attack_active,"post-skill edge location fell into stationary basic attacks")
assert(h.melee.attacks[1].ts==-100 and h.melee.attacks[2].ts==-100,"basic or unplanned slam stole post-skill walking")
assert(#H.store.damage_queue>0 and H.voices()==0 and H.sound_count(h.walk_attack_sound)==0,
	"expected a silent, damaging run after the ultimate")
print("PASS: actual level 15 road edge resumes native walking after ultimate with ordinary melee/ranged attacks enabled")
H.move(h.pos.x,h.pos.y)
require("mods.illiana_patrol.osnir").set_hold(H.M,h,true)
H.tick(4)
assert(h.melee.attacks[1].ts>-100 and not H.M.osnir_states[h].target,"B hold interrupted native ordinary melee")
print("PASS: B hold allows native ordinary melee instead of forcing automatic walking")

-- Actual level 15 terrain: (272,200) is legal, just east of it is not.
local road=require("mods.illiana_patrol.road")
local function at_edge(fps,slam)
    local h=setup(fps)
    h.hero.skills.skill_c.level=0
    h.hero.skills.ultimate.active=false
    h.hero.skills.skill_b.level=slam and 3 or 0
    h.melee.attacks[1]={animation="attack_melee",hit_time=32/30,ts=-100,cooldown=2,vis_flags=F_BLOCK,vis_bans=F_CLIFF,chance=1,damage_min=18,damage_max=27,damage_type=DAMAGE_PHYSICAL}
    h.pos={x=slam and 272 or 252,y=200}
    h.nav_rally.pos=table.deepclone(h.pos);h.nav_rally.center=table.deepclone(h.pos)
    H.enemy.pos={x=262,y=200}
    H.enemy.heading={angle=0};H.enemy.enemy.blockers={};H.enemy.enemy.melee_slot={x=0,y=0}
    if slam then
        for i=1,2 do
            local other=table.deepclone(H.enemy)
            other.id,other.pos.x=900+i,262-i
            H.store.entities[other.id]=other
        end
    else
        H.move(272,200)
    end
    return h
end
for _,fps in ipairs({30,60}) do
    h=at_edge(fps,false)
    local max_x=-math.huge
    H.tick(3,function() max_x=math.max(max_x,h.pos.x) end)
    assert(max_x==272 and H.M.osnir_states[h].target and #H.store.damage_queue>=5 and h.melee.attacks[1].ts==-100,
        "one-sided legal arrival never entered running combat")
    h=at_edge(fps,true)
    local first_slam_ts,reentered=nil,false
    H.tick(4,function()
        assert(math.abs(h.pos.x-272)<=0.101 and math.abs(h.pos.y-200)<=0.101,"antler moved away from the patrol point")
        if h.melee.attacks[2].ts>=0 then first_slam_ts=h.melee.attacks[2].ts end
        if first_slam_ts and h.walk_attack_active and road.landable(h,h.pos,P) then reentered=true end
    end)
    assert(first_slam_ts and h.health.hp==320,"in-place slam did not settle native heal and cooldown")
    assert(reentered and h.melee.attacks[1].ts==-100 and #H.store.damage_queue>=9 and H.voices()==0,
        "outside-road melee slot kept Osnir in ordinary melee after slam")
    print(string.format("PASS: %d Hz real level 15 one-sided arrival, in-place antler hit and immediate return to running",fps))
end

h=at_edge(60,true)
local changed=false
for tick=1,180 do
    H.tick(1/60)
    local state=H.M.osnir_states[h]
    if state.target and h.melee.attacks[2].ts>=0 then
        H.move(245,200)
        require("mods.illiana_patrol.osnir").set_hold(H.M,h,true)
        changed=true
        break
    end
end
assert(changed,"fixture did not reach native return")
H.enemy.health.dead=true
H.store.entities[901].health.dead=true
H.store.entities[902].health.dead=true
H.tick(2)
assert(h.pos.x==245 and h.pos.y==200 and H.M.osnir_states[h].hold and not H.M.osnir_states[h].target and H.voices()==1,
    "edge reentry stole or muted a new B command")
print("PASS: a new B order after the stationary slam reaches the new destination and holds")

local overlapping=Level.load(21)
for key,value in pairs(overlapping) do P[key]=value end
h=setup(60)
h.hero.skills.ultimate.active=false
h.hero.skills.skill_b.level,h.hero.skills.skill_c.level=0,0
h.pos={x=439.6939129062593,y=320.7447830546574}
h.nav_rally.pos=table.deepclone(h.pos);h.nav_rally.center=table.deepclone(h.pos)
H.enemy.pos={x=h.pos.x+10,y=h.pos.y}
local first=P:nearest_nodes(h.pos.x,h.pos.y,nil,{1},true,NF_RALLY)[1]
assert(#P.paths[first[1]][1]==1,"fixture needs a one-node branch above the actual road")
H.tick(2)
assert(#H.store.damage_queue>=5 and H.M.osnir_states[h].target,"one-node branch hid the neighbouring road tangent")
print("PASS: level 21 overlapping one-node branch resumes sustained running hits")

-- Compare the half-range decision to distances actually travelled by three
-- original summoned deer on packaged map paths. Rendering has no bearing here.
local Stampede=require("mods.illiana_patrol.osnir_stampede")
local deer=H.scripts.hero_osnir_stampede_unit
local cfg=b.stampede
H.U.animation_start=function() end
H.U.animation_finished=function() return true end
H.U.animation_name_facing_point=function(_,name) return name,false end
local function native_distance(pi,lane,origin,tick)
	local idx=origin-cfg.spawn_back_nodes-(lane==1 and cfg.subpath1_lead_nodes or 0)
	local _,start=P:find_valid_node(pi,idx,1,NF_NO_BACKWARDS)
	if not start then return 0 end
	local e={nav_path={pi=pi,spi=lane,ni=start,dir=-1},motion={max_speed=cfg.unit_speed,speed={x=0,y=0}},
		duration=cfg.unit_duration,despawn_fx_offset_y=20,render={sprites={{}}},
		attack={cooldown=10,ts=0}}
	local store={tick_ts=0,tick_length=tick,entities={}}
	assert(deer.insert(e,store))
	local co=coroutine.create(deer.update)
	local dist=0
	for frame=0,math.ceil(cfg.unit_duration/tick)+1 do
		local x,y=e.pos.x,e.pos.y
		store.tick_ts=frame*tick
		assert(coroutine.resume(co,e,store))
		dist=dist+math.sqrt((e.pos.x-x)^2+(e.pos.y-y)^2)
		if coroutine.status(co)=="dead" then return dist end
	end
	error("native deer exceeded its duration")
end
for _,level in ipairs({14,15}) do
	local map=Level.load(level)
	for k,v in pairs(map) do P[k]=v end
	local accept,reject=0,0
	for _,fps in ipairs({30,60}) do
		local store={tick_ts=0,tick_length=1/fps,entities={}}
		for pi in ipairs(P.paths) do
			local first,last=P:get_visible_start_node(pi),P:get_visible_end_node(pi)
			for ni=first,last,13 do
				if P:is_node_valid(pi,ni,NF_NO_BACKWARDS) then
					local shortest=math.huge
					for lane=1,3 do shortest=math.min(shortest,native_distance(pi,lane,ni,1/fps)) end
					local cast=Stampede.hits(P,cfg,{pi,1,ni},store,{})~=nil
					assert(cast==(shortest+1e-6>=180),string.format("level %d path %d node %d: actual %.3f",level,pi,ni,shortest))
					if cast then accept=accept+1 else reject=reject+1 end
				end
			end
		end
	end
	assert(accept>0 and reject>0)
	print(string.format("PASS: level %d, 30/60 Hz, native three-deer half-range check: %d accepted, %d rejected",level,accept,reject))
end
