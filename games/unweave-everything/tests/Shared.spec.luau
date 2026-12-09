-- Unit tests for the pure shared modules. Run with: python tests/run.py

local Format = require("./shared/Format")
local KnitObject = require("./shared/KnitObject")
local Objects = require("./shared/Config/Objects")
local Fibres = require("./shared/Config/Fibres")
local Rarities = require("./shared/Config/Rarities")
local Progression = require("./shared/Config/Progression")
local Economy = require("./shared/Economy")
local ProfileTemplate = require("./shared/ProfileTemplate")

local passed, failed = 0, 0

local function test(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if ok then
		passed += 1
	else
		failed += 1
		print("  FAIL " .. name .. ": " .. tostring(err))
	end
end

local function eq(actual: any, expected: any, label: string?)
	if actual ~= expected then
		error(string.format("%s expected %s, got %s", label or "", tostring(expected), tostring(actual)), 2)
	end
end

local CTX = { passes = {}, now = 1000 }

test("Format.number", function()
	eq(Format.number(0), "0")
	eq(Format.number(15), "15")
	eq(Format.number(999), "999")
	eq(Format.number(1000), "1K")
	eq(Format.number(1234), "1.23K")
	eq(Format.number(15500), "15.5K")
	eq(Format.number(100000), "100K")
	eq(Format.number(999999), "999K")
	eq(Format.number(2.5e6), "2.5M")
	eq(Format.number(1e12), "1T")
	eq(Format.number(0.55), "0.5")
	eq(Format.number(-1500), "-1.5K")
end)

test("Format.duration and multiplier", function()
	eq(Format.duration(9), "9s")
	eq(Format.duration(65), "1m 5s")
	eq(Format.duration(3725), "1h 2m")
	eq(Format.multiplier(2), "x2")
	eq(Format.multiplier(1.25), "x1.25")
	eq(Format.percent(0.153), "15%")
end)

test("every object builds valid stages", function()
	for _, def in Objects.list do
		local object = KnitObject.fromDef(def)
		assert(#object.stages >= 8, def.id .. " has only " .. #object.stages .. " stages")
		assert(Rarities[def.rarity], def.id .. " has unknown rarity")
		assert(Objects.collectionById[def.collection], def.id .. " has unknown collection")
		local last = 0
		local threads = 0
		for i, stage in object.stages do
			eq(stage.index, i, def.id .. " index")
			assert(math.abs(stage.startFraction - last) < 1e-9, def.id .. " stages not contiguous")
			assert(stage.endFraction > stage.startFraction, def.id .. " empty stage")
			last = stage.endFraction
			threads += stage.threads
			assert(string.match(stage.color, "^#%x%x%x%x%x%x$"), def.id .. " bad colour " .. stage.color)
		end
		eq(last, 1, def.id .. " final fraction")
		assert(math.abs(threads - def.thread) < 1e-6, def.id .. " thread total")
	end
end)

test("objects unravel from the top", function()
	for _, def in Objects.list do
		local object = KnitObject.fromDef(def)
		local first = object.stages[1].position[2]
		for _, stage in object.stages do
			assert(stage.position[2] <= first + 1e-6, def.id .. " a later stage sits above the first")
		end
	end
end)

test("every tier has four objects and objects get bigger", function()
	local prevHeight = 0
	for tier = 1, #Progression.equipment do
		local list = Objects.byTier[tier]
		assert(list and #list == 4, "tier " .. tier .. " needs 4 objects")
		local tallest = 0
		for _, def in list do
			tallest = math.max(tallest, KnitObject.fromDef(def).height)
		end
		assert(tallest > prevHeight, "tier " .. tier .. " objects are not bigger than the tier below")
		prevHeight = tallest
	end
end)

test("stageAt walks every stage in order", function()
	local object = assert(KnitObject.get("castle"))
	local previous = 0
	for i = 0, 1000 do
		local index, inner = KnitObject.stageAt(object, i / 1000)
		assert(index >= previous, "stage went backwards")
		assert(inner >= 0 and inner <= 1, "inner out of range")
		previous = index
	end
	eq(previous, #object.stages)
end)

test("threadExit stays near its row", function()
	local object = assert(KnitObject.get("beanie"))
	local stage = object.stages[1]
	for i = 0, 10 do
		local p = KnitObject.threadExit(stage, i / 10)
		local dy = math.abs(p[2] - stage.position[2])
		assert(dy <= stage.height, "exit point left the row")
	end
end)

test("fibres are ordered rarest last", function()
	local prev = 1
	for _, fibre in Fibres.list do
		assert(fibre.chance < prev, fibre.id .. " is not rarer than the fibre before it")
		prev = fibre.chance
	end
end)

test("costs grow and economy multipliers start at 1", function()
	local p = ProfileTemplate.new()
	eq(Economy.valueMultiplier(p, CTX), 1)
	eq(Economy.pullRate(p, CTX, 1), Progression.BASE_PULL_RATE)
	eq(Economy.capacity(p, CTX), Progression.BASE_CAPACITY)
	for _, id in Progression.upgradeOrder do
		assert(Economy.upgradeCost(id, 1) > Economy.upgradeCost(id, 0), id .. " cost does not grow")
	end
	p.upgrades.plush = 2
	assert(Economy.valueMultiplier(p, CTX) > 1.2, "plush yarn does nothing")
	eq(Economy.valueMultiplier(p, { passes = { doubleYarn = true }, now = 0 }) / Economy.valueMultiplier(p, CTX), 2)
end)

test("rollFibres matches expected counts", function()
	local p = ProfileTemplate.new()
	p.tier = 7
	local seed = 12345
	local function random(): number
		seed = (seed * 1103515245 + 12345) % 2147483648
		return seed / 2147483648
	end
	local total = 0
	local threads = 400000
	for _ = 1, threads / 2000 do
		local found = Economy.rollFibres(p, CTX, 2000, random)
		total += found.silk or 0
	end
	local expected = threads * Fibres.byId.silk.chance
	assert(math.abs(total - expected) / expected < 0.1, string.format("silk %d vs expected %d", total, expected))
end)

test("chooseNextObject respects tier and pin", function()
	local p = ProfileTemplate.new()
	local function random(): number
		return 0.5
	end
	eq(Economy.chooseNextObject(p, random), "sock")
	p.totalObjects = 10
	p.tier = 3
	for i = 1, 20 do
		local id = Economy.chooseNextObject(p, function()
			return i / 21
		end)
		assert(Objects.byId[id].tier >= 2 and Objects.byId[id].tier <= 3, "picked " .. id)
	end
	p.pinnedObject = "teacup"
	eq(Economy.chooseNextObject(p, random), "teacup")
	p.pinnedObject = "dragon"
	assert(Economy.chooseNextObject(p, random) ~= "dragon", "locked pin was honoured")
end)

test("daily reward streak", function()
	local p = ProfileTemplate.new()
	local claim = assert(Economy.dailyReward(p, { passes = {}, now = 100000 }))
	eq(claim.streak, 1)
	p.lastDaily, p.dailyStreak = 100000, 1
	eq(Economy.dailyReward(p, { passes = {}, now = 100000 + 3600 }), nil)
	local second = assert(Economy.dailyReward(p, { passes = {}, now = 100000 + 21 * 3600 }))
	eq(second.streak, 2)
	local reset = assert(Economy.dailyReward(p, { passes = {}, now = 100000 + 60 * 3600 }))
	eq(reset.streak, 1)
end)

test("profile reconcile fills gaps and drops NaN", function()
	local data = { coins = 0 / 0, upgrades = { fingers = 3 }, settings = { music = false } }
	local p = ProfileTemplate.reconcile(data)
	eq(p.coins, 0)
	eq(p.upgrades.fingers, 3)
	eq(p.settings.music, false)
	eq(p.settings.sfx, true)
	eq(p.currentObject, "sock")
end)

print(string.format("Shared: %d passed, %d failed", passed, failed))
if failed > 0 then
	error("tests failed")
end
