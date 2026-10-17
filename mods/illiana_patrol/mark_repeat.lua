local config = require("mods.illiana_patrol.config")
local Repeat = {}
local pulses = {}
local running = false

function Repeat.busy(hero)
	local dragon = hero.dragon
	local attack = dragon and dragon.ranged and dragon.ranged.attacks[2]
	local sprite = dragon and dragon.render and dragon.render.sprites[1]
	return attack and attack.animation and sprite and sprite.name == attack.animation or false
end

local function eligible(owner, hero, state, store)
	return config.mark_repeat_enabled and owner.enabled and owner.compatible and owner.store == store and
		not store.paused and not store.game_outcome and not owner.cinematic and not hero.health.dead and
		not hero.pending_removal and hero.dragon and hero.pos ~= hero.dragon.pos and
		not hero.mount_ts and hero.can_transfer ~= false
end

function Repeat.install(owner)
	local utils = package.loaded.utils
	if not utils or not utils.animation_finished or utils._illiana_repeat_hook then return end
	local finished = utils.animation_finished
	utils.animation_finished = function(entity, ...)
		local result = finished(entity, ...)
		-- A human ground walk can clear chase earlier in this same script tick.
		-- Reassert only an already-confirmed shot's pulse at the native tail check.
		if running and not result and entity.template_name == "decal_illiana_dragon" then
			local hero = owner.store and owner.store.entities[entity.id_illiana]
			local state = hero and owner.states[hero]
			local shot = state and state.mark_shot
			local attack, sprite = entity.ranged.attacks[2], entity.render.sprites[1]
			if shot and shot.pulsed and eligible(owner, hero, state, owner.store) and
				sprite.name == attack.animation and sprite.ts == shot.cast_ts and attack.ts == shot.cooldown_ts then
				entity.chase = true
			end
		end
		return result
	end
	utils._illiana_repeat_hook = true
end

local function pulse(owner, hero, state, store)
	local shot, dragon = state.mark_shot, hero.dragon
	if not shot or shot.pulsed then return end
	local attack = dragon and dragon.ranged.attacks[2]
	local sprite = dragon and dragon.render.sprites[1]
	local utils = package.loaded.utils
	if not eligible(owner, hero, state, store) or dragon.chase or dragon.ride_to or
		dragon.ult_path or dragon.treat or hero.dragon_skill_c_in_progress or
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
-- Tail cancellation is independent of the V ground command and skill rotation.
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
