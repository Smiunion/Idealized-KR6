require("mods.illiana_patrol.config").flight_style = "curve"
package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
local config = require("mods.illiana_patrol.config")
local Road = require("mods.illiana_patrol.road")
local Airspace = require("mods.illiana_patrol.airspace")
local Flight = require("mods.illiana_patrol.flight")
local Planner = require("mods.illiana_patrol.planner")
local Level = require("modding.tests.real_level")
local report = assert(io.open("modding/scratch/curve-map-scan.html", "w"))
report:write('<!doctype html><meta charset="utf-8"><title>14 / 15 曲线巡航地图检查</title><style>body{background:#101923;color:#e4effa;font:16px system-ui;margin:24px}svg{width:100%;max-width:1100px;background:#182735;border-radius:12px}p{max-width:1050px;line-height:1.6}</style><h1>曲线巡航 · 地图静态检查</h1><p>灰线：原始道路。绿色点：合法落点候选。蓝线：空中闭合航线。黄色十字：巡航中心。背景网格：允许落地的地形。航线可跨越禁行地形，落地仍受道路和地形限制。这是候选路线示例，不是固定路线或全局最优解。</p>')
for _, level in ipairs({14, 15}) do
	local paths, grid, bounds, terrain = Level.load(level)
	local hero = { pos = {x=520,y=380}, nav_grid = {valid_terrains=TERRAIN_LAND},
		ranged = {attacks={{min_range=70,max_range=165}}}, melee={range=72}, timed_attacks={list={}},
		dragon = {flight_height=60,force_motion={max_v=540}} }
	local store = { tick_ts=0, entities={}, visible_coords=bounds }
	local owner = { geometry="curve", paths=paths, store=store, entities={filter_iter=function(self, entities) return pairs(entities) end} }
	local counts, nonroad, multi, worst, chosen = 0, 0, 0, 0
	for pi, sub in ipairs(paths.paths) do
		for ni=1,#sub[1],35 do
			if paths:is_node_valid(pi,ni,NF_RALLY) then
				local anchor=Road.point(paths,pi,ni,0,config,function(p) return Road.walkable(hero,p) end)
				if anchor then
					hero.pos=anchor
					local options=Flight.options(owner,hero,anchor,store)
					local start=os.clock()
					local route=Airspace.build(paths,anchor,config,NF_RALLY,options)
					worst=math.max(worst,os.clock()-start)
					if route then
						assert(route.closed and route:valid(paths))
						counts=counts+1
						local ids, outside={},false
						for _,p in ipairs(route.landings) do assert(Road.walkable(hero,p)); assert(paths:is_node_valid(p.pi,p.ni,NF_RALLY)); ids[p.pi]=true end
						local n=0; for _ in pairs(ids) do n=n+1 end
						if n>1 then multi=multi+1 end
						for _,p in ipairs(route.points) do
							assert(options.air_accept(p),"curve left map/flight-height boundary")
							assert((p.x-anchor.x)^2+(p.y-anchor.y)^2<=130^2+0.01,"curve exceeds compact patrol radius")
							if not Road.walkable(hero,p) then outside=true end
						end
						if outside then nonroad=nonroad+1 end
						local pos=route:sample(0)
						route.offset,route.joining=0,false
						local traveled=0
						for frame=1,600 do
							local next_pos=route:advance(pos,9)
							local d=math.sqrt((pos.x-next_pos.x)^2+(pos.y-next_pos.y)^2)
							assert(d<=9.0001 and d>8.7,"curve jumped or braked at seam")
							traveled=traveled+9
							assert(math.abs(route.offset - traveled%route.length)<0.001,"closed route reversed or lost arc length")
							local target, separation=route:flight_target(next_pos)
							assert(separation>=config.minimum_path_length/2 and Road.walkable(hero,target),"native carrier destination must remain a distant legal landing")
							pos=next_pos
						end
						if n>2 and outside and (not chosen or n>chosen.n) then chosen={route=route,anchor=anchor,n=n} end
					end
				end
			end
		end
	end
	assert(counts>5 and nonroad>0 and multi>0 and chosen,"map did not generate free multi-road curves")
	print(string.format("PASS: level %02d, %d curves, %d cross non-walkable terrain, %d scan multiple roads, worst build %.2fms",level,counts,nonroad,multi,worst*1000))
	local r,anchor=chosen.route,chosen.anchor
	print(string.format("DEMO: level %02d anchor %.1f,%.1f, %d roads / %d landing candidates",level,anchor.x,anchor.y,chosen.n,#r.landings))
	-- Skill selection must work without the old single-path first/last fields.
	hero.pos=anchor
	hero.timed_attacks.list[2]={cooldown=15,ts=-100,max_range=165,min_targets=3}
	hero.timed_attacks.list[3]={cooldown=35,ts=-100,detection_range=200,min_targets=3,distance=50}
	hero.dragon.timed_attacks={list={{cooldown=1,ts=-100,detection_range=165,damage_min=50,damage_max=50},{distance=50}}}
	local found_plan
	for _,point in ipairs(r.landings) do
		store.tick_ts=store.tick_ts+1
		store.entities={}
		for i=1,3 do
			local ni=math.max(1,point.ni-20+i)
			store.entities[i]={enemy={},health={dead=false},vis={flags=0,bans=0},pos=paths:node_pos(point.pi,1,ni),nav_path={pi=point.pi,spi=1,ni=ni},motion={speed={x=0,y=0}}}
		end
		local plan=Planner.select(owner,hero,{anchor=anchor,route=r},store)
		if plan then assert(Road.walkable(hero,plan.pos));found_plan=true;break end
	end
	assert(found_plan,"multi-road curve lost skill landing")
	store.entities={};store.tick_ts=store.tick_ts+1
	local inactive=r.targets[1].pi
	paths.active_paths[inactive]=false
	assert(not r:valid(paths),"closed route ignored invalidated fallback landing")
	local rescan=Airspace.scan(paths,anchor,config,NF_RALLY,Flight.options(owner,hero,anchor,store).accept)
	if rescan then for _,p in ipairs(rescan.landings) do assert(p.pi~=inactive,"scan selected inactive road") end end
	paths.active_paths[inactive]=true
	report:write(string.format('<h2>%d · %s</h2><p>道路记录 %d 条；本次测试生成 %d 条闭合航线，其中 %d 条跨越不可落地地形、%d 条搜索多条道路。示例中心 (%.0f, %.0f)，覆盖 %d 条道路的落点候选。</p><svg viewBox="-171 0 1366 768"><g transform="translate(0,768) scale(1,-1)">',level,level==14 and '光芯镇' or '布莱克本城堡',#paths.paths,counts,nonroad,multi,anchor.x,anchor.y,chosen.n))
	for i,column in ipairs(terrain.grid) do for j,cell in ipairs(column) do
		local x,y=terrain.ox+(i-1)*16,terrain.oy+(j-1)*16
		if grid:cell_type(x+8,y+8)==TERRAIN_LAND then report:write(string.format('<rect x="%g" y="%g" width="16" height="16" fill="#294333"/>',x,y)) end
	end end
	for _,sub in ipairs(paths.paths) do
		report:write('<polyline fill="none" stroke="#8994a3" stroke-width="3" points="')
		for _,p in ipairs(sub[1]) do report:write(string.format('%.1f,%.1f ',p.x,p.y)) end
		report:write('"/>')
	end
	for _,p in ipairs(r.landings) do report:write(string.format('<circle cx="%.1f" cy="%.1f" r="1.7" fill="#7ecc96"/>',p.x,p.y)) end
	report:write('<polyline fill="none" stroke="#46cfff" stroke-width="4" points="')
	for _,p in ipairs(r.points) do report:write(string.format('%.1f,%.1f ',p.x,p.y)) end
	report:write(string.format('"/><path stroke="#ffc65c" stroke-width="4" d="M%g %gh20 M%g %gv20"/></g></svg>',anchor.x-10,anchor.y,anchor.x,anchor.y-10))
end
report:close()
print("PASS: real native path database, cross-road safe landing selection, closed seam continuity, active-road validation")
local function released_level()
	local hero = { pos = { x = 0, y = 0 }, nav_grid = { valid_terrains = TERRAIN_LAND } }
	local weak = setmetatable({ hero }, { __mode = "v" })
	return weak, Flight.options({}, hero, { x = 0, y = 0 }, {}).accept
end
local weak, retained_predicate = released_level()
collectgarbage("collect")
collectgarbage("collect")
assert(not weak[1] and not retained_predicate({ x = 0, y = 0 }), "route predicate retained a finished level's hero")
print("PASS: cached curve landing predicate releases finished level heroes")
