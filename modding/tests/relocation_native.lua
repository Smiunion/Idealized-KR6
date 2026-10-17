TEST_SIMULATION_FPS = 60
local moves, released, next_click, latest, seen = 0, 0, 0, nil, {}
local started = false
function TEST_BEFORE_SKILL_TICK(owner, hero, dragon, store)
	if store.tick_ts > 130 or store.tick_ts < next_click then return end
	local kind = dragon.ult_path and "breath" or hero.dragon_skill_c_in_progress and "bite"
	if not kind then return end
	next_click = store.tick_ts + 0.05
	moves = moves + 1
	seen[kind] = true
	latest = { x = 300 + (moves % 3 - 1) * 20, y = 30 }
	owner:keypressed("space", false)
	hero.nav_rally.pos = { x = latest.x, y = latest.y }
	hero.nav_rally.center = { x = latest.x, y = latest.y }
	hero.nav_rally.new = true
end
function TEST_AFTER_SKILL_TICK(owner, hero, dragon, store)
	local state = owner.states[hero]
	if state.route then started = true end
	assert(owner.enabled and (state.route or state.escape or state.request_job or not started and state.pending_route),
		"rapid rally changes stopped automatic patrol")
	if latest then
		local anchor = state.request_job and state.request_job.anchor or state.pending_anchor or state.anchor
		assert(anchor.x == latest.x and anchor.y == latest.y, "an earlier queued command overwrote the latest move")
		if state.pending_anchor then
			assert(not hero.nav_rally.new, "queued input interrupted a native skill")
		elseif hero.pos == dragon.pos then
			released = released + 1
		end
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(moves > 30 and released > 30 and seen.breath and not seen.bite, "stress scenario missed breath or allowed a bite")
print(string.format("PASS: %d repeated move commands during native breath; latest destination kept and flight resumed", moves))
