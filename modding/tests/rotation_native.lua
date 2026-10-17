TEST_SIMULATION_FPS = 60
-- Preserve coverage of the ordinary, cooldown-settled rotation as an opt-out.
require("mods.illiana_patrol.config").mark_repeat_enabled = false
function TEST_SKILL_SCENARIO(M, hero, dragon, store, tick, enemies)
	local U, E = package.loaded.utils, package.loaded.entity_db
	local Planner = require("mods.illiana_patrol.planner")
	local clips = {}
	for _, stem in ipairs({"hero_illiana_dragonDef","hero_illianaDef","hero_illiana_walk2Def"}) do
		local exo = assert(loadfile("modding/scratch/runtime/illiana/"..stem..".exo3"))()
		clips[stem] = {}
		for _, a in ipairs(exo.animations) do clips[stem][a.name] = #a.frames / exo.fps end
	end
	U.animation_finished = function(e)
		local s=e.render.sprites[1]
		local durations=clips[e==dragon and "hero_illiana_dragonDef" or s.prefix or "hero_illianaDef"]
		return store.tick_ts-(s.ts or 0) >= (durations and durations[s.name] or 0.4)
	end
	local templates = {
		bullet_illiana_skill_a={bullet={damage_min=75,damage_max=105,damage_type=DAMAGE_TRUE,fixed_speed=360},max_bounces=2,bounce_range=75},
		bullet_illiana_basic={bullet={damage_min=16,damage_max=31,damage_type=DAMAGE_PHYSICAL,use_unit_damage_factor=true}},
		stream={aura={damage_min=55,damage_max=85,damage_type=DAMAGE_TRUE,cycle_time=0.25,radius=60}},
		bullet_illiana_skill_b={bullet={flight_time=20/30,hit_payload="stun_aura"}},
		stun_aura={aura={mod="stun_mod",radius=100}},stun_mod={modifier={duration=6}}
	}
	function E:get_template(name) return templates[name] or {} end
	hero.ranged.attacks[1].bullet, hero.ranged.attacks[1].max_range = "bullet_illiana_basic",165
	hero.ranged.attacks[1].min_range=70
	dragon.ranged.attacks[2].shoot_time=17/30
	dragon.timed_attacks.list[2].stream_aura="stream"
	for _, e in ipairs(enemies) do e.health.hp,e.health.hp_max,e.health.armor=10000,10000,0.5 end
	local events={}
	local queue=simulation.queue_insert_entity
	simulation.queue_insert_entity=function(self,e)
		if e.template_name and e.template_name:find("bullet_illiana") then
			events[#events+1]={name=e.template_name,ts=store.tick_ts,breathing=dragon.ult_path~=nil}
		end
		return queue(self,e)
	end
	local function move(mode)
		local state=M.states[hero]
		local p={x=300,y=30}
		hero.nav_rally.pos,hero.nav_rally.center,hero.nav_rally.new=p,{x=300,y=30},true
		state.input_command={target=p,mode=mode}
	end
	local function ready()
		for _,a in ipairs({dragon.ranged.attacks[2],hero.timed_attacks.list[2],hero.timed_attacks.list[3]}) do a.ts=-100 end
	end
	local function first(name)
		for _,e in ipairs(events) do if e.name==name then return e end end
	end
	M.mode="patrol"
	tick(180)
	ready()
	move("ground")
	tick(60*12)
	local mark,feed,stun=first("bullet_illiana_skill_a"),first("bullet_illiana_ulti_treat"),first("bullet_illiana_skill_b")
	assert(mark and feed and stun and mark.ts<feed.ts and feed.ts<stun.ts and stun.breathing,
		"manual ground did not mark first and stun concurrently with breath")
	local state=M.states[hero]
	assert(state.manual_ground and hero.pos~=dragon.pos and (state.completed.skill_c or 0)==0)
	print(string.format("PASS: original dragon/human coroutines and real clips: mark %.3f, feed %.3f, concurrent stun %.3f; no bite",mark.ts,feed.ts,stun.ts))

	move("flight")
	tick(60*10)
	assert(hero.pos==dragon.pos and not state.manual_ground)
	events={}
	ready()
	dragon.ranged.attacks[2].ts=store.tick_ts
	move("ground")
	tick(60*7)
	assert(first("bullet_illiana_ulti_treat") and not first("bullet_illiana_skill_a"), "mark cooldown blocked a ready breath")
	print("PASS: manual ground casts breath immediately while mark is cooling down")

	move("flight")
	tick(60*12)
	assert(hero.pos==dragon.pos)
	ready()
	events={}
	for _, e in ipairs(enemies) do e.ranged={attacks={{max_range=1000}}} end
	local safe=Planner.safe
	Planner.safe=function() error("damage scheduler called threat safety") end
	M.mode="skills"
	local deadline=store.tick_ts+35
	while store.tick_ts<deadline do
		tick(1)
		if first("bullet_illiana_skill_a") and state.phase=="patrol" and hero.pos==dragon.pos then break end
	end
	assert(first("bullet_illiana_skill_a") and hero.pos==dragon.pos and state.phase=="patrol", "automatic mark did not finish and take off")
	assert((state.completed.skill_c or 0)==0 and not hero.dragon_skill_c_in_progress)
	Planner.safe=safe
	print("PASS: automatic mark wins ready-skill priority despite ranged threats and returns to flight without bite")
end
dofile("modding/tests/skill_cycle.lua")
