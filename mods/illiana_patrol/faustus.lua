local Faustus = {}
local pending = setmetatable({}, { __mode = "k" })

-- The native attack lasts 34 frames. New attacks can start on the 20-frame idle loop's sync tick.
local function basic_recovery(attack)
	local cooldown = math.ceil(attack.cooldown * 30 - 1e-7)
	local shot = math.ceil(attack.shoot_time * 30 - 1e-7)
	local loops = math.floor((cooldown - shot) / 20)
	local frame = cooldown - loops * 20
	if loops < 1 or frame >= 34 then return attack.shoot_time end
	return frame / 30
end

local function eligible(owner, hero, store)
	return owner.faustus_enabled and owner.store == store and not owner.cinematic and
		not store.paused and not store.game_outcome and not hero.pending_removal and
		not hero.health.dead and not hero.unit.is_stunned and not hero.nav_rally.new
end

function Faustus.clear()
	for hero in pairs(pending) do pending[hero] = nil end
end

function Faustus.record(owner, entity, store)
	if not owner.faustus_enabled then return end
	local source, animation
	if entity.template_name == "bullet_hero_faustus" then
		source, animation = entity.bullet.source_id, "attack"
	elseif entity.template_name == "mod_hero_faustus_skill_c_stun" then
		-- Rage enqueues damage for this target immediately before the corresponding stun.
		local damage = store.damage_queue[#store.damage_queue]
		local mod = entity.modifier
		if not damage or damage.source_id ~= mod.source_id or damage.target_id ~= mod.target_id then return end
		source, animation = mod.source_id, "deadly_rage"
	else return end

	local hero = store.entities[source]
	if not hero or hero.template_name ~= "hero_faustus" or not eligible(owner, hero, store) then return end
	local sprite = hero.render.sprites[1]
	if sprite.name ~= animation then return end
	local last = pending[hero]
	if not last or last.ts ~= sprite.ts or last.name ~= animation then
		pending[hero] = { name = animation, ts = sprite.ts, queued = store.tick_ts }
	end
end

function Faustus.install(owner)
	local utils = package.loaded.utils
	if not utils or not utils.animation_finished or utils._faustus_recovery_hook then return end
	local original = utils.animation_finished
	utils.animation_finished = function(hero, idx, times)
		local event = pending[hero]
		if event and (not idx or idx == 1) and (not times or times == 1) and
			hero.main_script and hero.main_script.co and hero.main_script.co == coroutine.running() then
			local store, sprite = owner.store, hero.render.sprites[1]
			if not eligible(owner, hero, store) or sprite.name ~= event.name or sprite.ts ~= event.ts then
				pending[hero] = nil
			elseif store.tick_ts > event.queued and (event.name == "deadly_rage" or
				store.tick_ts - event.ts + 1e-7 >= basic_recovery(hero.ranged.attacks[1])) then
				pending[hero] = nil
				return true
			end
		end
		return original(hero, idx, times)
	end
	utils._faustus_recovery_hook = true
end

return Faustus
