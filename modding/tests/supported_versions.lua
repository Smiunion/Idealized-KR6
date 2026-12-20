package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
local config = require("mods.illiana_patrol.config")
local function check(game)
	package.loaded["mods.idealized_kr6.main"] = nil
	package.loaded["mods.illiana_patrol.main"] = nil
	custom_script = nil
	version = game
	local label = tostring(game and game.string_short)
	local header
	love = { draw = function() end, filesystem = {
		write = function(_, text) header = text; return true end,
		append = function() end,
	} }
	local M = require("mods.idealized_kr6.main")
	assert(M == custom_script and M == require("mods.illiana_patrol.main"), "launch names must resolve to the same plugin")
	local installed = false
	M.install_hooks = function() installed = true end
	M:init()
	assert(installed and custom_script == M, "custom script initialization did not finish")
	assert(M.enabled == config.enabled and M.bolin_enabled == config.bolin_enabled
		and M.osnir_enabled == config.osnir_enabled and M.faustus_enabled == config.faustus_enabled,
		"startup changed hero settings for " .. label)
	assert(header:find("game " .. label, 1, true), "game version missing from startup log")
	local rapid = M.bolin_rapid_only
	M:keypressed("f6", false)
	assert(M.bolin_rapid_only ~= rapid, "F6 unavailable for " .. label)
	for _, hero in ipairs({ "bolin", "osnir", "faustus" }) do
		local key, toggle = hero .. "_enabled", M["toggle_" .. hero]
		toggle(M)
		assert(M[key] ~= config[key], hero .. " toggle unavailable for " .. label)
		toggle(M)
		assert(M[key] == config[key])
	end
end

assert(loadfile("modding/scratch/runtime/version.lua"))()
local installed = version
check(installed)
check({string_short = "3.00.999"})
check({string_short = "9.99.999"})
check({string_short = "preview"})
check({})
check(nil)
config.enabled, config.osnir_enabled = false, false
check({string_short = "next"})
print("PASS: installed " .. installed.string_short .. ", future and missing versions respect hero settings and controls")
