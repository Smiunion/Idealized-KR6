local H = assert(loadfile("modding/tests/bolin_harness.lua"))(...)
package.loaded["klove.sso"].is_all_entities = function() return false end
local Osnir = require("mods.illiana_patrol.osnir")
local function new(fps)
	H.new(false, fps, false)
	local h = H.hero
	h.template_name = "hero_osnir"
	h.vis.flags = F_FRIEND
	h.sound_events.change_rally_point = "HeroOsnirTaunt"
	h.walk_attack_sound = "HeroesOsnirHitAndRunCast"
	local b = assert(loadfile("modding/originals/kr6/data/balance/balance.lua"))().heroes.hero_osnir
	h.motion.max_speed = b.speed
	h.walk_attack = table.deepclone(b.walk_attack)
	h.hero.skills = { skill_a = { level = 3, key = "HIT_AND_RUN", damage_min = b.skill_a.damage_min, damage_max = b.skill_a.damage_max },
		skill_b = { level = 0 }, skill_c = { level = 0 }, ultimate = { active = false }, talent_1 = { disabled = true } }
	h.ranged.order, h.ranged.attacks[1].disabled = { 1 }, true
	h.melee.attacks[2] = { disabled = true, ts = 0 }
	h.antler_last_ts = 0
	h.walk_attack_active, h.walk_attack_xp_pending = false, false
	h.main_script.co = coroutine.create(H.scripts.hero_osnir.update)
	H.enemy.pos.x, H.enemy.vis = 325, { flags = F_ENEMY, bans = 0 }
	H.M.osnir_enabled = true
	H.native_animation()
	local exo = assert(loadfile("modding/scratch/runtime/osnir/hero_osnir_unitDef.exo3"))()
	for _, a in ipairs(exo.animations) do H.animations.db[a.name] = { from = 1, to = #a.frames, prefix = a.name } end
	h.render.sprites[1].angles = { walk = { "walk" }, walk_attack = { "walk_attack" } }
	return h
end
local function sound_count(event)
	local count = 0
	for _, sound in ipairs(H.sounds) do if sound.event == event then count = count + 1 end end
	return count
end
local move = H.move
function H.move(x, y)
	move(x, y)
	if H.M.osnir_enabled then Osnir.set_hold(H.M, H.hero, false) end
end
H.osnir_new, H.sound_count = new, sound_count
H.voices = function() return sound_count("HeroOsnirTaunt") end
return H
