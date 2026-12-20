local Audio = {}
local rally = "HeroOsnirTaunt"
local run_hit = "HeroesOsnirHitAndRunCast"
local shared_line = { HeroOsnirTauntIntro = true, HeroOsnirTauntSelect = true }
local log_file = "osnir-audio.log"
local samples

function Audio.start_log(version, game_version)
	local fs = love.filesystem
	local header = string.format("Idealized KR6 %s / game %s\n", version, tostring(game_version))
	if fs and fs.write and fs.append and fs.write(log_file, header) then
		samples = {}
	end
end

local function sample(action, id, owner)
	if not samples then return end
	local key = action .. " " .. id
	local count = samples[key] or 0
	if count >= 2 then return end
	samples[key] = count + 1
	local caller = debug and debug.getinfo and debug.getinfo(3, "Sl")
	local location = caller and (caller.short_src .. ":" .. caller.currentline) or "?"
	love.filesystem.append(log_file, string.format("%.2f %s %s\n", owner.store and owner.store.tick_ts or 0, key, location))
end

local function blocked(owner, id, options)
	if id ~= rally and id ~= run_hit and not shared_line[id] then return false end
	if not owner.osnir_enabled or (id == rally and options and options._osnir_player_move) then return false end
	for hero, state in pairs(owner.osnir_states) do
		if id == rally or id == run_hit then return true end
		-- Intro and room selection reuse the first movement recording. Preserve their
		-- normal use outside a run, including in the hero room and on respawn.
		local gui = package.loaded.game_gui
		if gui and gui.game and gui.game.store == owner.store and not hero.health.dead
			and (state.target or hero.walk_attack_active) then return true end
	end
	return false
end

function Audio.manual_move()
	package.loaded.sound_db:queue(rally, { _osnir_player_move = true })
end

function Audio.install(owner)
	local sound = package.loaded.sound_db
	if not sound or not sound.queue or sound._osnir_voice_gate then return end
	local queue, play = sound.queue, sound.play
	sound.queue = function(self, id, options, ...)
		if blocked(owner, id, options) then
			sample("drop-queue", id, owner)
			return
		end
		return queue(self, id, options, ...)
	end
	if play then
		sound.play = function(self, request, ...)
			local id = request.id
			if blocked(owner, id, request.options) then
				sample("drop-play", id, owner)
				return
			end
			if id == rally or shared_line[id] or id == "HeroOsnirTauntUltimate" or id == "HeroOsnirTauntLevelUp"
				or id == "HeroOsnirTauntDeath" or id == "HeroBolinTaunt" or id == "HeroIllianaTaunt" then
				sample(request.options and request.options._osnir_player_move and "manual" or "native", id, owner)
			end
			return play(self, request, ...)
		end
	end
	sound._osnir_voice_gate = true
end

return Audio
