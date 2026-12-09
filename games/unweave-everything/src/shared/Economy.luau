--!strict
-- All gameplay maths in one place. Pure functions of (profile, context): the server uses them
-- to decide outcomes, the client uses the same functions to show prices and stats, and the
-- balance simulation in tests/ runs them outside Studio.

local Progression = require(script.Parent.Config.Progression)
local Fibres = require(script.Parent.Config.Fibres)
local Objects = require(script.Parent.Config.Objects)
local ProfileTemplate = require(script.Parent.ProfileTemplate)

type Profile = ProfileTemplate.Profile

export type Context = {
	passes: { [string]: boolean },
	now: number,
}

local Economy = {}

function Economy.level(p: Profile, id: string): number
	return p.upgrades[id] or 0
end

function Economy.automationLevel(p: Profile, id: string): number
	return p.automation[id] or 0
end

function Economy.upgradeCost(id: string, level: number): number
	local def = Progression.upgrades[id]
	if not def then
		return math.huge
	end
	return math.floor(def.baseCost * def.growth ^ level)
end

function Economy.automationCost(id: string, level: number): number
	local def = Progression.automation[id]
	if not def then
		return math.huge
	end
	return math.floor(def.baseCost * def.growth ^ level)
end

function Economy.equipment(p: Profile): Progression.Equipment
	return Progression.equipment[math.clamp(p.tier, 1, #Progression.equipment)]
end

function Economy.nextEquipment(p: Profile): Progression.Equipment?
	return Progression.equipment[p.tier + 1]
end

function Economy.boostActive(p: Profile, ctx: Context): boolean
	return p.boostUntil > ctx.now
end

function Economy.fibreIndexBonus(p: Profile): number
	local bonus = 0
	for id in p.discovered do
		local fibre = Fibres.byId[id]
		if fibre then
			bonus += fibre.indexBonus
		end
	end
	return bonus
end

function Economy.collectionBonus(p: Profile): number
	local count = 0
	for _ in p.completedCollections do
		count += 1
	end
	return count * Progression.COLLECTION_BONUS
end

-- Multiplier applied to everything that turns into coins (threads, fibres).
function Economy.valueMultiplier(p: Profile, ctx: Context): number
	local plush = (1 + Progression.upgrades.plush.perLevel) ^ Economy.level(p, "plush")
	local golden = 1 + p.goldenThreads * Progression.GOLDEN_VALUE_BONUS
	local index = 1 + Economy.fibreIndexBonus(p) + Economy.collectionBonus(p)
	local pass = if ctx.passes.doubleYarn then 2 else 1
	local boost = if Economy.boostActive(p, ctx) then 2 else 1
	return plush * golden * index * pass * boost
end

function Economy.speedMultiplier(p: Profile, ctx: Context): number
	local fingers = 1 + Progression.upgrades.fingers.perLevel * Economy.level(p, "fingers")
	local equipment = Economy.equipment(p).pullMult
	local golden = 1 + p.goldenThreads * Progression.GOLDEN_PULL_BONUS
	local pass = if ctx.passes.quickHands then 1.5 else 1
	return fingers * equipment * golden * pass
end

-- Threads per second while the player holds the pull button.
function Economy.pullRate(p: Profile, ctx: Context, difficulty: number): number
	return Progression.BASE_PULL_RATE * Economy.speedMultiplier(p, ctx) / math.max(0.1, difficulty)
end

-- Threads per second pulled by the Bobbin Bot (0 when not owned or switched off).
function Economy.bobbinRate(p: Profile, ctx: Context, difficulty: number): number
	if not p.bobbinEnabled then
		return 0
	end
	local fraction = Progression.bobbinFraction(Economy.automationLevel(p, "bobbin"))
	return Economy.pullRate(p, ctx, difficulty) * fraction
end

function Economy.capacity(p: Profile, ctx: Context): number
	local spool = (1 + Progression.upgrades.spool.perLevel) ^ Economy.level(p, "spool")
	local pass = if ctx.passes.vipSpool then 2 else 1
	return math.floor(Progression.BASE_CAPACITY * spool * Economy.equipment(p).capacityMult * pass)
end

function Economy.hasAutoSeller(p: Profile, ctx: Context): boolean
	return ctx.passes.vipSpool == true or Economy.automationLevel(p, "seller") > 0
end

function Economy.threadValue(p: Profile, ctx: Context, baseValue: number): number
	return baseValue * Economy.valueMultiplier(p, ctx)
end

function Economy.completionBonus(p: Profile, ctx: Context, baseBonus: number): number
	local flourish = 1 + Progression.upgrades.flourish.perLevel * Economy.level(p, "flourish")
	return baseBonus * flourish * Economy.valueMultiplier(p, ctx)
end

function Economy.luck(p: Profile, ctx: Context): number
	local sense = 1 + Progression.upgrades.sense.perLevel * Economy.level(p, "sense")
	local pass = if ctx.passes.luckyFibres then 2 else 1
	return sense * pass
end

function Economy.fibreChance(p: Profile, ctx: Context, fibre: Fibres.Fibre): number
	if p.tier < fibre.minTier then
		return 0
	end
	return math.min(0.5, fibre.chance * Economy.luck(p, ctx))
end

-- Rolls rare fibre discoveries for `threads` pulled threads. `random` returns 0..1.
-- Small batches roll each thread; larger batches roll a capped number of times with the
-- chance scaled up, which keeps the expected count identical at a fixed server cost.
function Economy.rollFibres(p: Profile, ctx: Context, threads: number, random: () -> number): { [string]: number }
	local found: { [string]: number } = {}
	if threads <= 0 then
		return found
	end
	local rolls = math.min(threads, 24)
	local scale = threads / rolls
	for _, fibre in Fibres.list do
		local chance = Economy.fibreChance(p, ctx, fibre) * scale
		if chance <= 0 then
			continue
		end
		local whole = math.floor(chance)
		local count = whole * math.floor(rolls)
		local remainder = chance - whole
		local wholeRolls = math.floor(rolls)
		for _ = 1, wholeRolls do
			if random() < remainder then
				count += 1
			end
		end
		-- Fractional final roll for non-integer thread batches.
		local leftover = rolls - wholeRolls
		if leftover > 0 and random() < chance * leftover then
			count += 1
		end
		if count > 0 then
			found[fibre.id] = count
		end
	end
	return found
end

-- Golden Threads a Re-Spin would award right now.
function Economy.respinReward(p: Profile): number
	if p.tier < Progression.RESPIN_MIN_TIER then
		return 0
	end
	return math.floor(math.sqrt(p.lifetimeCoins / Progression.RESPIN_DIVISOR))
end

-- Rough coins per second at the player's current setup. Used to scale coin products,
-- daily rewards and offline earnings so they stay meaningful at every stage.
function Economy.incomePerSecond(p: Profile, ctx: Context): number
	local object = Objects.byId[p.currentObject] or Objects.list[1]
	local rate = Economy.pullRate(p, ctx, object.difficulty)
	local perThread = Economy.threadValue(p, ctx, object.value)
	local bonusShare = Economy.completionBonus(p, ctx, object.bonus) / math.max(1, object.thread / rate)
	return math.max(5, rate * perThread + bonusShare)
end

function Economy.offlineEarnings(p: Profile, ctx: Context, secondsAway: number): number
	local level = Economy.automationLevel(p, "winder")
	if level <= 0 or secondsAway < 60 then
		return 0
	end
	local seconds = math.min(secondsAway, Progression.OFFLINE_CAP_SECONDS)
	local object = Objects.byId[p.currentObject] or Objects.list[1]
	local bobbin = Progression.bobbinFraction(math.max(1, Economy.automationLevel(p, "bobbin")))
	local rate = Economy.pullRate(p, ctx, object.difficulty) * bobbin
	local perThread = Economy.threadValue(p, ctx, object.value)
	return math.floor(seconds * rate * perThread * Progression.offlineFraction(level))
end

function Economy.isUnlocked(p: Profile, objectId: string): boolean
	local def = Objects.byId[objectId]
	return def ~= nil and def.tier <= p.tier
end

-- Picks the next object to appear. The newest unlocked tier is favoured so players keep
-- seeing bigger things, with an occasional object from the tier below for variety.
function Economy.chooseNextObject(p: Profile, random: () -> number): string
	if p.pinnedObject ~= "" and Economy.isUnlocked(p, p.pinnedObject) then
		return p.pinnedObject
	end
	-- The very first objects are always socks, so the opening is predictable and quick.
	if p.totalObjects < 2 then
		return "sock"
	end
	local candidates: { { id: string, weight: number } } = {}
	local total = 0
	for _, def in Objects.list do
		local weight = 0
		if def.tier == p.tier then
			weight = def.spawnWeight * 4
		elseif def.tier == p.tier - 1 then
			weight = def.spawnWeight
		end
		if weight > 0 then
			table.insert(candidates, { id = def.id, weight = weight })
			total += weight
		end
	end
	local roll = random() * total
	for _, c in candidates do
		roll -= c.weight
		if roll <= 0 then
			return c.id
		end
	end
	return candidates[#candidates].id
end

function Economy.isCollectionComplete(p: Profile, collectionId: string): boolean
	for _, def in Objects.list do
		if def.collection == collectionId and not p.collection[def.id] then
			return false
		end
	end
	return true
end

export type DailyClaim = {
	streak: number,
	day: number, -- 1..7 position in the reward cycle
	coins: number,
	boostMinutes: number,
}

-- Daily reward for a claim at ctx.now, or nil when it is not ready yet.
function Economy.dailyReward(p: Profile, ctx: Context): DailyClaim?
	local since = ctx.now - p.lastDaily
	if p.lastDaily > 0 and since < Progression.DAILY_COOLDOWN then
		return nil
	end
	local streak = if p.lastDaily > 0 and since < Progression.DAILY_RESET then p.dailyStreak + 1 else 1
	local day = ((streak - 1) % #Progression.dailyRewards) + 1
	local reward = Progression.dailyRewards[day]
	return {
		streak = streak,
		day = day,
		coins = math.floor(Economy.incomePerSecond(p, ctx) * reward.coinsSeconds),
		boostMinutes = reward.boostMinutes,
	}
end

return Economy
