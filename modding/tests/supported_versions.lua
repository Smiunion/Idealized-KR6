package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
local function check(game_version, supported)
	package.loaded["mods.idealized_kr6.main"] = nil
	package.loaded["mods.illiana_patrol.main"] = nil
	custom_script = nil
	version = { string_short = game_version }
	love = { draw = function() end }
	local M = require("mods.idealized_kr6.main")
	assert(M == custom_script and M == require("mods.illiana_patrol.main"), "launch names must resolve to the same plugin")
	local installed = false
	M.install_hooks = function() installed = true end
	M:init()
	assert(installed and custom_script == M, "custom script initialization did not finish")
	assert(M.compatible == supported, "wrong compatibility for " .. game_version)
	assert(M.enabled == supported and M.bolin_enabled == supported and M.osnir_enabled == supported and M.faustus_enabled == supported,
		"automatic control gate failed for " .. game_version)
end
for _, game_version in ipairs({ "1.01.008", "1.02.004", "2.00.022", "3.00.014" }) do check(game_version, true) end
check("9.99.999", false)
assert(loadfile("modding/scratch/runtime/version.lua"))()
local installed = version.string_short
check(installed, true)
print("PASS: supported versions enable controls, unknown versions stay disabled; installed build " .. installed .. " enables default controllers")
