-- Use the same shipped mixer object in the hero, the plugin and the audio update.
local H = assert(loadfile("modding/tests/osnir_harness.lua"))("native_audio")
local hero = H.osnir_new(30)
package.loaded.game_gui = {game={store=H.store}}
local base = "modding/scratch/runtime/osnir/"
local sound = package.loaded.sound_db
local starts = {}
local source = {}
function source:isStopped() return true end
function source:isPaused() return false end
function source:setVolume() end
function source:setLooping() end
function source:play()
	starts[#starts+1] = self.file
	return true
end
sound.sounds = assert(loadfile(base .. "sounds.lua"))()
local ids = {}
local function prepare(id)
	local options = assert(sound.sounds[id])
	local group = options.source_group
	sound.active_sources[group] = {}
	sound.source_groups[group] = { max_sources = 20, gain_factor = 1 }
	sound.group_gains[group] = 1
	sound.sound_extras[id] = {}
	for _, file in ipairs(options.files) do
		sound.sources[file] = { setmetatable({file=file},{__index=source}) }
	end
end
for id in pairs(sound.sounds) do
	if id:find("Osnir",1,true) then
		ids[#ids+1] = id
		prepare(id)
	end
end
prepare("ArrowSound")
prepare("HeroBolinTaunt")
sound.ts = 10

local function files_started(id)
	local total = 0
	for _, file in ipairs(starts) do
		for _, candidate in ipairs(sound.sounds[id].files) do
			if file == candidate then total = total + 1; break end
		end
	end
	return total
end

local function tick(seconds)
	H.tick(seconds, function()
		sound:update(H.store.tick_length)
	end)
end

tick(3)
assert(#H.store.damage_queue > 7)
assert(files_started("HeroOsnirTaunt") == 0 and files_started(hero.walk_attack_sound) == 0,
	"automatic patrol played an opening impact or a rally voice")
H.move(405, 100)
tick(2)
assert(files_started("HeroOsnirTaunt") == 1, "manual move did not start one voice file")
H.enemy.pos.x = hero.pos.x + 15
local hits = #H.store.damage_queue
tick(2)
assert(#H.store.damage_queue > hits and files_started(hero.walk_attack_sound) == 0
	and files_started("HeroOsnirTaunt") == 1, "reengaging should damage enemies silently")

-- Run the original unwrapped native rally helper in a separate coroutine.
local other = table.deepclone(hero)
other.nav_rally.pos, other.nav_rally.new = table.deepclone(other.pos), true
local native = assert(loadfile("modding/originals/all/script_utils.lua"))()
coroutine.wrap(native.y_hero_new_rally)(H.store, other)
tick(2)
assert(files_started("HeroOsnirTaunt")==1, "the original rally helper bypassed manual-only audio")

-- Another coroutine, alternate event names, and requests queued before the hook
-- all pass through the real mixer. None has a corresponding player command.
for _, id in ipairs({"HeroOsnirTaunt", "HeroOsnirTauntSelect", "HeroOsnirTauntIntro", hero.walk_attack_sound}) do
	local before = #starts
	coroutine.wrap(function() sound:queue(id) end)()
	tick(2)
	assert(#starts == before, "uncommanded audio from a different coroutine: " .. id)
	table.insert(sound.request_queue, { id=id, qts=sound.ts, options=sound.sounds[id] })
	tick(2)
	assert(#starts == before, "untagged request reached playback: " .. id)
end

for _, id in ipairs(ids) do
	if id ~= "HeroOsnirTaunt" and id ~= "HeroOsnirTauntSelect" and id ~= "HeroOsnirTauntIntro" and id ~= hero.walk_attack_sound then
		local before = files_started(id)
		sound:queue(id)
		tick(2)
		assert(files_started(id) == before+1, "ordinary sound did not reach playback: " .. id)
	end
end
for _, id in ipairs({"HeroBolinTaunt", "ArrowSound"}) do
	package.loaded.sound_db:queue(id)
	tick(2)
	assert(files_started(id) == 1, "other combat audio was changed: " .. id)
end
local before = #starts
package.loaded.game_gui.game = nil
sound:queue("HeroOsnirTauntSelect")
tick(2)
assert(#starts == before + 1, "hero room lost its native voice")
H.M:toggle_osnir()
before = #starts
sound:queue("HeroOsnirTaunt")
tick(2)
assert(#starts == before + 1, "disabled patrol still filtered the native voice")
print("PASS: shipped mixer accepts one manual voice, drops uncommanded and delayed movement sounds across coroutines, preserves skill, hero room and disabled audio")
