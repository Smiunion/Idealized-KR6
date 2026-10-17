local config = require("mods.illiana_patrol.config")
local Repeat = {}
local pulses = {}
local running = false

local function eligible(owner, hero, state, store)
	return config.mark_repeat_enabled and owner.enabled and owner.compatible and owner.store == store and
		not store.paused and not store.game_outcome and not owner.cinematic and not hero.health.dead and
		not hero.pending_removal and hero.dragon and hero.pos ~= hero.dragon.pos and
		not state.pending_ground and
		not state.pending_anchor and not state.request_job and not state.rest_job and not state.recovering and
		not state.escape and (not hero.nav_rally.new or
			state.mark_kite and hero.nav_rally.pos == state.mark_kite.target) and
		not hero.mount_ts and hero.can_transfer ~= false
end

local function pulse(owner, hero, state, store)
	local shot, dragon = state.mark_shot, hero.dragon
	if not shot or shot.pulsed then return end
	local attack = dragon and dragon.ranged.attacks[2]
	local sprite = dragon and dragon.render.sprites[1]
	local utils = package.loaded.utils
	if not eligible(owner, hero, state, store) or dragon.chase or dragon.ride_to or dragon.cast_ult or
		dragon.ult_path or dragon.treat or hero.cast_ult or hero.dragon_skill_c_in_progress or
		sprite.name ~= attack.animation or sprite.ts ~= shot.cast_ts or attack.ts ~= shot.cooldown_ts or
		not utils or not utils.animation_finished or utils.animation_finished(dragon, 1) then
		state.mark_shot = nil
		return
	end
	shot.pulsed = true
	pulses[#pulses + 1] = { state = state, dragon = dragon, shot = shot, chase = dragon.chase }
	-- The original post-shot loop returns on chase before settling CD. Clear
	-- the owned pulse after this script tick, before pickup can run.
	dragon.chase = true
end

-- Queue evidence is required: elapsed animation time alone cannot prove that a
-- projectile survived the native windup. No projectile or cooldown is created here.
-- F7 only controls automatic landing; native ground casts also cancel their tail.
function Repeat.record(owner, entity, store)
	local source = entity.bullet and store.entities[entity.bullet.source_id]
	if not source or source.template_name ~= "decal_illiana_dragon" then return end
	local hero = store.entities[source.id_illiana]
	local state = hero and owner.states[hero]
	if not state or hero.dragon ~= source or not eligible(owner, hero, state, store) then return end
	local attack, sprite = source.ranged.attacks[2], source.render.sprites[1]
	if entity.template_name ~= attack.bullet or sprite.name ~= attack.animation or
		state.mark_seen_ts == sprite.ts then return end
	state.mark_seen_ts = sprite.ts
	state.mark_shot = { cast_ts = sprite.ts, cooldown_ts = attack.ts }
	if running then pulse(owner, hero, state, store) end
end

function Repeat.before_tick(owner, store)
	running = true
	for hero, state in pairs(owner.states) do
		pulse(owner, hero, state, store)
	end
end

function Repeat.after_tick(store)
	for _, pulse in ipairs(pulses) do
		local dragon, state, shot = pulse.dragon, pulse.state, pulse.shot
		local attack, sprite = dragon.ranged.attacks[2], dragon.render.sprites[1]
		shot.pulsed = nil
		if dragon.chase == true and not dragon.ride_to then dragon.chase = pulse.chase end
		if sprite.name ~= attack.animation or sprite.ts ~= shot.cast_ts then
			if attack.ts == shot.cooldown_ts then
				-- Cast accounting is separate from XP. The interrupted native tail
				-- does not award skill XP, and the plugin does not synthesize it.
				state.completed = state.completed or {}
				state.completed.skill_a = (state.completed.skill_a or 0) + 1
				state.last_cast = store.tick_ts
			end
			state.mark_shot = nil
		end
	end

	pulses = {}
	running = false
end

return Repeat
