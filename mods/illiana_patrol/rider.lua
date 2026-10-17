local Rider = {}

function Rider.install(owner)
	local su, utils = package.loaded.script_utils, package.loaded.utils
	if not su or not su.soldier_pick_ranged_target_and_attack or not utils or su._illiana_rider_hook then return end
	local original = su.soldier_pick_ranged_target_and_attack
	su.soldier_pick_ranged_target_and_attack = function(store, hero)
		local state = owner.states[hero]
		if not owner.enabled or owner.cinematic or not state or not state.route or
			hero.template_name ~= "hero_illiana" or not hero.dragon or hero.pos ~= hero.dragon.pos then
			return original(store, hero)
		end
		local basic = hero.ranged and hero.ranged.attacks[1]
		if not basic then return original(store, hero) end
		-- Native range checks use the ground projection even when the rider is
		-- above the enemy. Remove the inner ring only during managed hover picks.
		local minimum = basic.min_range
		if state.route.hover_pos then basic.min_range = 0 end
		local ok, target, attack, predicted = pcall(original, store, hero)
		basic.min_range = minimum
		if not ok then error(target, 0) end
		local sprite = hero.render and hero.render.sprites[1]
		-- The native riding loop leaves a finished non-looping shot on screen
		-- when no target can be selected. Resume idle only after its full recovery.
		if not attack and sprite and not sprite.hidden and sprite.name == "walk_2_attack" and
			utils.animation_finished(hero, 1) then
			utils.animation_start(hero, "walk_2", nil, store.tick_ts, true, 1, true)
		end
		return target, attack, predicted
	end
	su._illiana_rider_hook = true
end

return Rider
