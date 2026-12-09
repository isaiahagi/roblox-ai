-- Balance simulation: a greedy, always-holding player plays the real Economy functions.
-- It checks the pacing targets from the design brief and prints a progression timeline.
-- Run with: python tests/run.py

local Economy = require("./shared/Economy")
local Objects = require("./shared/Config/Objects")
local Fibres = require("./shared/Config/Fibres")
local Progression = require("./shared/Config/Progression")
local ProfileTemplate = require("./shared/ProfileTemplate")

local seed = 7
local function random(): number
	seed = (seed * 1103515245 + 12345) % 2147483648
	return seed / 2147483648
end

local p = ProfileTemplate.new()
local ctx = { passes = {}, now = 0 }
local DT = 0.1
local SELL_DELAY = 1.0 -- seconds a real player takes to tap Sell
local LIMIT = 3 * 3600

local t = 0
local sellCooldown = 0
local events: { string } = {}
local firstPurchaseAt: number? = nil
local bobbinAt: number? = nil
local tierAt: { [number]: number } = { [1] = 0 }

local function log(text: string)
	table.insert(events, string.format("%7.1fs  %s", t, text))
end

local function sell()
	local amount = p.spoolValue + p.fibreValue
	p.coins += amount
	p.lifetimeCoins += amount
	p.spoolThreads, p.spoolValue, p.fibreValue = 0, 0, 0
end

-- Returns the cheapest thing worth buying: (cost, apply)
local function cheapestOption(): (number, (() -> ())?)
	local bestCost, best = math.huge, nil
	local nextEq = Economy.nextEquipment(p)
	if nextEq then
		local cost = nextEq.cost
		-- Equipment is the main goal; treat it as cheaper so the greedy player saves for it.
		if cost * 0.6 < bestCost then
			bestCost = cost
			best = function()
				p.tier += 1
				tierAt[p.tier] = t
				log("equipment tier " .. p.tier .. " (" .. nextEq.name .. ")")
			end
		end
	end
	for _, id in Progression.upgradeOrder do
		local level = Economy.level(p, id)
		local cost = Economy.upgradeCost(id, level)
		if cost < bestCost * 0.6 then
			bestCost = cost
			best = function()
				p.upgrades[id] = level + 1
			end
		end
	end
	for _, id in Progression.automationOrder do
		local def = Progression.automation[id]
		local level = Economy.automationLevel(p, id)
		if level < def.maxLevel and p.tier >= def.unlockTier then
			local cost = Economy.automationCost(id, level)
			if cost < bestCost * 0.6 then
				bestCost = cost
				best = function()
					p.automation[id] = level + 1
					if id == "bobbin" and not bobbinAt then
						bobbinAt = t
						log("Bobbin Bot unlocked")
					end
				end
			end
		end
	end
	return bestCost, best
end

while t < LIMIT and p.tier < #Progression.equipment do
	ctx.now = t
	local def = Objects.byId[p.currentObject]
	local rate = Economy.pullRate(p, ctx, def.difficulty) + Economy.bobbinRate(p, ctx, def.difficulty)
	local capacity = Economy.capacity(p, ctx)
	local space = capacity - p.spoolThreads
	local remaining = def.thread * (1 - p.currentProgress)
	local threads = math.min(rate * DT, space, remaining)
	if threads > 0 then
		p.spoolThreads += threads
		p.spoolValue += threads * Economy.threadValue(p, ctx, def.value)
		p.currentProgress += threads / def.thread
		for id, count in Economy.rollFibres(p, ctx, threads, random) do
			local fibre = Fibres.byId[id]
			p.fibreValue += count * fibre.valueMult * Economy.threadValue(p, ctx, def.value)
			if not p.discovered[id] then
				p.discovered[id] = true
				log("discovered " .. fibre.name)
			end
		end
		if p.currentProgress >= 1 - 1e-9 then
			local bonus = Economy.completionBonus(p, ctx, def.bonus)
			p.coins += bonus
			p.lifetimeCoins += bonus
			p.totalObjects += 1
			p.collection[def.id] = p.collection[def.id] or { count = 0, first = t }
			p.collection[def.id].count += 1
			if not p.completedCollections[def.collection] and Economy.isCollectionComplete(p, def.collection) then
				p.completedCollections[def.collection] = true
				log("completed collection " .. def.collection)
			end
			p.currentObject = Economy.chooseNextObject(p, random)
			p.currentProgress = 0
		end
	end

	local cost, apply = cheapestOption()
	local wealth = p.coins + p.spoolValue + p.fibreValue
	local full = p.spoolThreads >= capacity - 1e-6
	sellCooldown -= DT
	if Economy.hasAutoSeller(p, ctx) and full then
		sell()
	elseif sellCooldown <= 0 and (full or wealth >= cost) and p.spoolValue + p.fibreValue > 0 then
		sell()
		sellCooldown = SELL_DELAY
	end
	while apply and p.coins >= cost do
		p.coins -= cost
		apply()
		if not firstPurchaseAt then
			firstPurchaseAt = t
			log("first purchase")
		end
		cost, apply = cheapestOption()
	end
	t += DT
end

for _, line in events do
	print(line)
end
print(string.format("Reached tier %d in %s", p.tier, tostring(math.floor(t))))
for _, id in Progression.upgradeOrder do
	print(string.format("  %-9s level %d", id, Economy.level(p, id)))
end

local function check(condition: boolean, message: string)
	if not condition then
		error("balance: " .. message)
	end
end

check(firstPurchaseAt ~= nil and firstPurchaseAt >= 10 and firstPurchaseAt <= 35, "first upgrade should land in 10-35s, got " .. tostring(firstPurchaseAt))
check(bobbinAt ~= nil and bobbinAt >= 150 and bobbinAt <= 420, "Bobbin Bot should unlock in 2.5-7 min, got " .. tostring(bobbinAt))
check((tierAt[2] or math.huge) <= 600, "tier 2 should arrive within 10 minutes")
check((tierAt[4] or math.huge) <= 3 * 3600, "tier 4 (Re-Spin) should arrive within 3 hours of active play")
check((tierAt[5] or math.huge) >= 3600, "tier 5 should take more than an hour without Re-Spins")
print("Balance: pacing targets met")
