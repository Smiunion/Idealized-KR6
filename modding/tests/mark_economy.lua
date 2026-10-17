package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local F = require("mods.illiana_patrol.forecast")
local Mark = require("mods.illiana_patrol.mark")
local paths = {}
function paths:is_node_valid() return true end
local bullet = {bullet={damage_min=75,damage_max=105,damage_type=DAMAGE_TRUE,fixed_speed=360},max_bounces=2,bounce_range=75}
local owner={paths=paths,entities={filter_iter=function(self,e) return pairs(e) end,get_template=function() return bullet end}}
local hero={dragon={offset={x=10,y=0},ranged={attacks={{},{bullet="mark",max_range=165,min_targets=3}}}}}
local store={entities={},tick_ts=100}
for i=1,3 do
	store.entities[i]={id=i,enemy={},nav_path={pi=1,spi=1,ni=100-i},vis={flags=0,bans=0},unit={},
		pos={x=90+i*10,y=0},health={hp=1000,armor=1,magic_armor=1}}
end
local function predict() return Mark.predict(owner,hero,F.snapshot(owner,store),{x=0,y=0},0) end
local mark=predict()
assert(mark.hits==3 and mark.damage==270, "mark lost true damage or one native bounce")
store.entities[1].pos.x=-100
store.entities[2].pos.x=50
store.entities[3].pos.x=120
mark=predict()
assert(mark.hits==1 and mark.damage==90, "planner selected a profitable later cluster instead of the native foremost target")
for i,e in ipairs(store.entities) do e.pos.x=90+i*10; e.health.hp=5 end
assert(predict().damage==15, "mark scored overkill as damage")
for _,e in ipairs(store.entities) do e.health.immune_to=DAMAGE_TRUE end
assert(predict().damage==0, "true-damage immunity ignored")
store.entities[3].health.dead=true
assert(not predict(), "mark violated native three-target startup")
print("PASS: full-rank true-damage mark, native foremost target, reachable bounce chain, HP cap, immunity and minimum target count")
