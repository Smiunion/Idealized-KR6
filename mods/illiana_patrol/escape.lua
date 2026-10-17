local Cycle = require("mods.illiana_patrol.cycle")
local Escape = {}

local function copy(pos)
	return { x = pos.x, y = pos.y }
end

function Escape.active(hero)
	local dragon = hero.dragon
	return dragon and hero.pos ~= dragon.pos and
		(hero.cast_ult or dragon.cast_ult or dragon.ult_path or dragon.treat)
end

function Escape.request(owner, hero, state, anchor, mode)
	owner:stop(hero, state)
	state.escape = { anchor = copy(anchor), mode = mode }
	state.phase, state.anchor, state.target = "escape", copy(anchor), copy(anchor)
	state.breath_window = true
	Cycle.reserve(hero, state)
	if mode == "flight" then
		state.original_min_distance = hero.transfer.min_distance
		hero.transfer.min_distance = 0
	end
	-- Leave the human's native interrupt and walk enabled while the dragon
	-- finishes independently. Never clear its breath path or transfer flags.
	hero.nav_rally.pos, hero.nav_rally.center, hero.nav_rally.new = state.target, copy(anchor), true
	hero.nav_grid.waypoints = {}
	owner.status = "Moving out of danger - Sparky will return after breath"
	return true
end

function Escape.update(owner, hero, state)
	Cycle.reserve(hero, state)
	if Cycle.busy(hero) then
		owner.status = "Moving out of danger - Sparky is finishing breath"
		return
	end
	local command = state.escape
	state.escape = nil
	return command
end

return Escape
