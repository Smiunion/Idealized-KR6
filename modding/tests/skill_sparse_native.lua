-- Exercise actual hero/dragon bytecode with the native three-enemy threshold,
-- level-10 shot damage and an ordinary small group, rather than free flight.
TEST_SIMULATION_FPS = 60
if not TEST_EXPECT_HOVER_ONLY then require("mods.illiana_patrol.config").flight_style = "curve" end
local configured, breath_windows = false, 0
function TEST_BEFORE_SKILL_TICK(M, hero, dragon, store)
	if configured then return end
	configured = true
	local templates = {
		bullet_illiana_ranged = { bullet = { damage_min = 16, damage_max = 31,
			use_unit_damage_factor = true, damage_type = DAMAGE_PHYSICAL } },
		bullet_illiana_skill_b = { bullet = { flight_time = 20 / 30, hit_payload = "aura_illiana_skill_b_stun" } },
		aura_illiana_skill_b_stun = { aura = { radius = 100, mod = "mod_illiana_skill_b_stun",
			vis_flags = F_AREA, vis_bans = F_FLYING } },
		mod_illiana_skill_b_stun = { modifier = { duration = 2,
			vis_flags = require("bit").bor(F_MOD, F_STUN), vis_bans = F_BOSS } },
		aura_illiana_ult_fire_stream = { aura = { damage_min = 55, damage_max = 85,
			damage_type = DAMAGE_TRUE, radius = 60, cycle_time = 0.25 } }
	}
	hero.ranged.attacks[1].bullet = "bullet_illiana_ranged"
	hero.ranged.attacks[1].min_range, hero.ranged.attacks[1].max_range = 70, 165
	dragon.timed_attacks.list[2].stream_aura = "aura_illiana_ult_fire_stream"
	function M.entities:get_template(name) return templates[name] or { bullet = { flight_time = 20 / 30 } } end
	for _, entity in pairs(store.entities) do
		if entity.enemy then entity.health.hp, entity.health.armor = 160, 0 end
	end
end
function TEST_AFTER_SKILL_TICK(M, hero, dragon, store)
	local state = M.states[hero]
	if state.economy and state.goals and state.goals.ultimate ~= nil and state.phase ~= "patrol" then breath_windows = breath_windows + 1 end
	assert(hero.timed_attacks.list[2].min_targets == 3 and hero.timed_attacks.list[3].min_targets == 3)
	assert(hero.timed_attacks.list[2].cooldown == (state.breath_window and not state.stun_open and math.huge or 15) and
		hero.timed_attacks.list[3].cooldown == (state.breath_window and not state.breath_open and math.huge or 35))
end
dofile("modding/tests/skill_cycle.lua")
assert(configured and (TEST_EXPECT_HOVER_ONLY and breath_windows == 0 or not TEST_EXPECT_HOVER_ONLY and breath_windows > 0))
print(TEST_EXPECT_HOVER_ONLY and "PASS: stationary flight outperforms the sparse breath estimate; no wasted landing" or
	"PASS: native three-target 160HP group casts breath repeatedly in curve mode; original minimums and cooldowns retained")
