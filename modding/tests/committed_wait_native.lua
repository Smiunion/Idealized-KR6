TEST_SIMULATION_FPS = 60
-- Keep the legacy wait-through-contact behavior covered through its opt-out.
-- Automatic melee retreat is exercised separately with the safety option on.
require("mods.illiana_patrol.config").mark_kiting = false
if not TEST_COMMITTED_STUN then require("mods.illiana_patrol.config").landing_melee_safety = false end
TEST_EXPECT_STUN = TEST_COMMITTED_STUN or false
local started, restored, released, resumed = nil, false, false, false
local retries = 0
local saved, before, skill = {}, nil, TEST_COMMITTED_STUN and "skill_b" or "ultimate"
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	-- Isolate the committed breath/stun retry; a ready native mark would now
	-- legitimately take over after a completed defensive grenade.
	dragon.ranged.attacks[2].ts = store.tick_ts
	local state = M.states[hero]
	if TEST_COMMITTED_STUN and state then state.defense_anchor = { x = 160, y = 30 } end
	local kind = TEST_COMMITTED_STUN and "stun" or "breath"
	if not started and state and state.phase == "landing" and state.cast_kind == kind and not state.followup then
		started, before = store.tick_ts, state.completed and state.completed[skill] or 0
		local SU = package.loaded.script_utils
		-- Keep the native hero retry and interception branches; omit melee damage.
		SU.soldier_move_to_slot_step = function() return false end
		SU.soldier_pick_melee_attack = function() return nil end
		local delay = SU.delay_attack
		SU.delay_attack = function(s, attack, duration)
			if attack == hero.timed_attacks.list[TEST_COMMITTED_STUN and 2 or 3] then retries = retries + 1 end
			return delay(s, attack, duration)
		end
		for _, enemy in pairs(store.entities) do
			if enemy.enemy then
				saved[#saved + 1] = { enemy = enemy, pos = { x = enemy.pos.x, y = enemy.pos.y } }
				enemy.health.dead = true
			end
		end
	end
	if started and not restored and store.tick_ts - started >= 6 then
		for _, value in ipairs(saved) do value.enemy.health.dead = false end
		if not TEST_COMMITTED_STUN and store.tick_ts - started < 10 then
			saved[1].enemy.pos = { x = hero.pos.x + 25, y = hero.pos.y }
			hero.soldier.target_id = saved[1].enemy.id
		else
			for _, value in ipairs(saved) do value.enemy.pos = value.pos end
			hero.soldier.target_id, restored = nil, true
		end
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	if started and not resumed then
		local state = M.states[hero]
		released = (state.completed and state.completed[skill] or 0) > before
		if not released then
			assert(state.phase ~= "patrol" and not state.recovering,
				"committed cast was revoked while native targets or melee prevented casting")
			assert(not hero.nav_rally.new, "pending cast sent an automatic takeoff rally")
		elseif state.phase == "patrol" then resumed = true end
	end
end
dofile("modding/tests/skill_cycle.lua")
assert(started and restored and released and resumed and retries >= 2)
print("PASS: committed " .. skill .. " waits through missing targets and native retries, completes and resumes flight")
