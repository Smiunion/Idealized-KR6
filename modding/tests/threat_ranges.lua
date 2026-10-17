package.path = "./?.lua;modding/scratch/runtime/lib/?.lua;" .. package.path
assert(loadfile("modding/originals/all/constants.lua"))()
FPS = 30
local balance = assert(loadfile("modding/originals/kr6/data/balance/balance.lua"))()
local Planner = require("mods.illiana_patrol.planner")
local b = balance.enemies.dark_army.dark_disciple
assert(b.ranged_attack.max_range == 120 and type(b.block_tower_attack.max_range) == "table")
assert(b.block_tower_attack.max_range[4] == 300)
local hero = { id = 1, pos = { x = 0, y = 0 }, melee = { range = 72 } }
local book = { bullet = "bullet_dark_disciple_tower_stun", max_range = b.block_tower_attack.max_range,
	vis_flags = F_CUSTOM, vis_bans = F_NONE }
local enemy = { template_name = "enemy_dark_disciple", pos = { x = 200, y = 0 },
	vis = { flags = 0, bans = 0 }, health = { hp = 500 },
	ranged = { attacks = { { bullet = "bullet_dark_disciple_basic", max_range = b.ranged_attack.max_range } } },
	timed_attacks = { list = { book } } }
local snapshot = { enemies = { enemy }, at = function(self, entity) return { pos = entity.pos } end }
local function safe() return Planner.safe(hero, hero.pos, snapshot, 0.5, 6, 0.5) end
assert(safe(), "tower-only book became a hero threat or crashed on the native difficulty table")
enemy.pos.x = 100
assert(not safe(), "excluding the tower book also excluded ordinary hero damage")
enemy.pos.x = 200
book.bullet = "test_hero_damage"
assert(not safe(), "difficulty-table attack was silently ignored")
enemy.pos.x = 307
assert(safe(), "difficulty-table bound rejected an out-of-range point")
enemy.pos.x, book.disabled = 200, true
assert(safe(), "disabled table-range attack still threatened the hero")
book.disabled, book.vis_bans = nil, F_HERO
assert(safe(), "hero-banned table-range attack still threatened the hero")
assert(book.max_range == b.block_tower_attack.max_range and book.max_range[4] == 300)
print("PASS: shipped Dark Disciple ranges reproduce the crash shape; tower book excluded, basic attacks and table threats retained")

-- Exercise every enemy balance range through the same safety entry point.
-- This uses shipped values, including tables, rather than numeric-only mocks.
local fields = { max_range = true, detection_range = true, radius = true, damage_radius = true }
local visited, checked, tables = {}, 0, 0
hero.melee.fn_can_pick = function() return false end
enemy.ranged = nil
local function visit(node)
	if type(node) ~= "table" or visited[node] then return end
	visited[node] = true
	for key, value in pairs(node) do
		if fields[key] then
			local maximum = type(value) == "number" and value or nil
			if type(value) == "table" then
				for _, item in pairs(value) do
					assert(type(item) == "number", "new native enemy range shape requires review")
					maximum = math.max(maximum or 0, item)
				end
				tables = tables + 1
			end
			assert(maximum and maximum >= 0, "invalid enemy balance range")
			enemy.timed_attacks.list[1] = { damage_min = 1, max_range = value }
			enemy.pos.x = maximum + 7
			assert(safe(), "out-of-range native attack rejected a safe point")
			if maximum > 0 then
				enemy.pos.x = maximum + 5
				assert(not safe(), "native attack range or safety margin was lost")
			end
			checked = checked + 1
		end
		visit(value)
	end
end
visit(balance.enemies)
assert(checked > 10 and tables > 0)
print(string.format("PASS: %d shipped enemy range values, including %d tables, retain inside/outside safety decisions", checked, tables))

for _, field in ipairs({ "max_range", "detection_range", "radius" }) do
	enemy.timed_attacks.list[1] = { damage_min = 1, [field] = { 100, 200 } }
	enemy.pos.x = 150
	assert(not safe(), "table form failed for " .. field)
	enemy.timed_attacks.list[1][field] = { unexpected = true }
	assert(not safe(), "unknown range shape was treated as harmless")
end
for _, field in ipairs({ "damage_radius", "radius" }) do
	local bullet = { to = { x = 150, y = 0 }, [field] = { 100, 200 } }
	assert(not Planner.safe(hero, hero.pos, { enemies = {}, projectiles = { { bullet = bullet } } }, 0.5, 6, 0))
	bullet.to.x = 207
	assert(Planner.safe(hero, hero.pos, { enemies = {}, projectiles = { { bullet = bullet } } }, 0.5, 6, 0))
end
print("PASS: all threat range fields and incoming area bullets accept numeric tables; unknown shapes reject automatic landing")
