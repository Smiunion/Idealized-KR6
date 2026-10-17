require("mods.illiana_patrol.config").flight_style = "curve"
TEST_SIMULATION_FPS = 60
local setup, curve_frames, queued = false, 0, false
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	if not setup then
		M.paths.paths = { { M.paths.points, M.paths.points, M.paths.points } }
		store.visible_coords = {left=-180,right=800,bottom=-300,top=500}
		setup=true
	end
	local state=M.states[hero]
	if state and dragon.ult_path and not queued then
		local a={x=320,y=30}
		hero.nav_rally.pos,hero.nav_rally.center,hero.nav_rally.new=a,a,true
		queued=true
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	local state=M.states[hero]
	if state.escape then
		assert(state.escape.anchor.x == 320 and not state.manual_ground, "curve escape lost its manual flight point")
		return
	end
	if not state.route then
		local preparing = state.request_job or (state.pending_route and state.pending_anchor)
		assert(preparing and store.tick_ts < 15, string.format("initial curve search did not complete: t=%.3f job=%s phase=%s",
			store.tick_ts, tostring(state.request_job), tostring(state.phase)))
		return
	end
	assert(state.route and state.route.closed,"skill cycle stopped free-curve patrol")
	if state.phase=="patrol" and hero.pos==dragon.pos then curve_frames=curve_frames+1 end
end
dofile("modding/tests/skill_cycle.lua")
assert(curve_frames>1000 and queued,"curve/skill overlap not exercised")
print(string.format("PASS: curve skill cycle with queued relocation; %.1fs curve patrol",curve_frames/60))
