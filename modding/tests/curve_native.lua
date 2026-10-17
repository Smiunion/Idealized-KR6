require("mods.illiana_patrol.config").flight_style = TEST_VERIFY_HOVER and "hover" or "curve"
TEST_SIMULATION_FPS = 60
TEST_ASSERT_CURVE = true
local level = tonumber(os.getenv("PATROL_TEST_LEVEL")) or 14
function TEST_HARNESS_SETUP(hero, dragon, store, paths)
	local loaded, grid, bounds = require("modding.tests.real_level").load(level)
	for key, value in pairs(loaded) do paths[key] = value end
	local point = level == 14 and {x=461,y=356} or {x=508,y=465}
	hero.pos, dragon.pos = {x=point.x+10,y=point.y}, {x=point.x,y=point.y}
	hero.nav_grid.valid_terrains = TERRAIN_LAND
	hero.nav_rally.pos, hero.nav_rally.center = {x=point.x,y=point.y}, {x=point.x,y=point.y}
	store.visible_coords = bounds
	local nearest = paths:nearest_nodes(point.x+100,point.y+10,nil,{1},true,NF_RALLY)[1]
	TEST_RETARGET = paths:node_pos(nearest[1],nearest[2],nearest[3])
end
function TEST_BEFORE_DISABLE(M, hero, dragon, store, tick)
	local state = M.states[hero]
	assert(state.route.closed)
	if TEST_VERIFY_HOVER then
		local point = assert(state.route.hover_pos)
		for _ = 1, 120 do
			tick(1, true)
			assert(math.abs(hero.pos.x - point.x) < 0.001 and math.abs(hero.pos.y - point.y) < 0.001,
				"real-map hover moved away from its selected position")
		end
		local nearest = M.paths:nearest_nodes(point.x - 90, point.y, nil, { 1 }, true, NF_RALLY)[1]
		local next_pos = M.paths:node_pos(nearest[1], nearest[2], nearest[3])
		local function remaining() return (hero.pos.x - next_pos.x)^2 + (hero.pos.y - next_pos.y)^2 end
		local before = remaining()
		assert(before > 100, "hover relocation fixture was too close")
		hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = next_pos, next_pos, true
		tick(1, true)
		assert(not state.request_job and state.route.hover_pos and remaining() < before,
			"manual hover relocation did not start within the next simulation tick")
	end
	M:keypressed("space",false)
	assert(M.enabled and state.route.closed)
	dragon.cast_ult=true
	local route, target = state.route, hero.nav_rally.pos
	M:keypressed("f7",false)
	assert(M.enabled and M.mode=="skills" and state.route==route and hero.nav_rally.pos==target,
		"switching to skills rebuilt the route or interrupted a skill")
	M:keypressed("f7",false)
	assert(M.enabled and M.mode=="patrol" and dragon.cast_ult and state.route==route,
		"switching to flight stopped active control or interrupted a skill")
	for _, key in ipairs({"f6","f8","f9"}) do M:keypressed(key,false) end
	assert(M.geometry=="curve" and not state.pending_anchor, "removed F8 control still changed flight")
	dragon.cast_ult=nil
	tick(3*TEST_SIMULATION_FPS,true)
	assert(state.route.closed and M.geometry=="curve")
	local Road=require("mods.illiana_patrol.road")
	assert(Road.walkable(hero,state.target),"cleanup destination was not a legal ground position")
	local pos={x=hero.pos.x,y=hero.pos.y}
	store.paused=true
	M:before_tick(store)
	assert(hero.pos.x==pos.x and hero.pos.y==pos.y)
	store.paused=false
	print(string.format("PASS: level %02d native %s, F7 preserves casts/routes, pause and legal cleanup destination",
		level, TEST_VERIFY_HOVER and "stationary hover" or "curved flight"))
end
dofile("modding/tests/original_scripts.lua")
