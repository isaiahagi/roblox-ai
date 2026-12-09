--!strict
-- Upgrades, equipment tiers, automation and Re-Spin (prestige) definitions.
-- Every number here is a balancing knob. tests/BalanceSim.luau replays a greedy player
-- against these values and checks the pacing targets (first upgrade, first automation).

export type Upgrade = {
	id: string,
	name: string,
	description: string,
	icon: string,
	baseCost: number,
	growth: number,
	maxLevel: number,
	-- Effect per level, interpreted by Economy.
	perLevel: number,
}

export type Equipment = {
	tier: number,
	id: string,
	name: string,
	description: string,
	cost: number,
	pullMult: number,
	capacityMult: number,
	color: string,
}

export type Automation = {
	id: string,
	name: string,
	description: string,
	icon: string,
	baseCost: number,
	growth: number,
	maxLevel: number,
	unlockTier: number,
}

local Progression = {}

Progression.BASE_PULL_RATE = 3 -- threads per second at tier 1 with no upgrades
Progression.BASE_CAPACITY = 60 -- threads the starting spool holds
Progression.INTERACT_RANGE = 60 -- studs from the workstation a player may pull from

Progression.upgradeOrder = { "fingers", "spool", "plush", "sense", "flourish" }

Progression.upgrades = {
	fingers = {
		id = "fingers",
		name = "Nimble Fingers",
		description = "Pull thread faster.",
		icon = "✋",
		baseCost = 100,
		growth = 1.55,
		maxLevel = 120,
		perLevel = 0.2, -- +20% pull speed per level (additive)
	},
	spool = {
		id = "spool",
		name = "Bigger Spool",
		description = "Hold more yarn before you need to sell.",
		icon = "🧵",
		baseCost = 110,
		growth = 1.55,
		maxLevel = 120,
		perLevel = 0.3, -- x1.3 capacity per level (multiplicative)
	},
	plush = {
		id = "plush",
		name = "Plush Yarn",
		description = "Every thread sells for more.",
		icon = "💰",
		baseCost = 150,
		growth = 1.75,
		maxLevel = 120,
		perLevel = 0.1, -- x1.1 value per level (multiplicative)
	},
	sense = {
		id = "sense",
		name = "Fibre Sense",
		description = "Discover rare fibres more often.",
		icon = "🔍",
		baseCost = 250,
		growth = 2.2,
		maxLevel = 60,
		perLevel = 0.1, -- +10% luck per level (additive)
	},
	flourish = {
		id = "flourish",
		name = "Finishing Flourish",
		description = "Bigger bonus when an object is fully unwoven.",
		icon = "🎀",
		baseCost = 150,
		growth = 1.7,
		maxLevel = 120,
		perLevel = 0.25, -- +25% completion bonus per level (additive)
	},
} :: { [string]: Upgrade }

Progression.equipment = {
	{
		tier = 1,
		id = "hook",
		name = "Crochet Hook",
		description = "Where every unweaver starts. Tiny things only.",
		cost = 0,
		pullMult = 1,
		capacityMult = 1,
		color = "#F2A65A",
	},
	{
		tier = 2,
		id = "needles",
		name = "Knitting Needles",
		description = "Unlocks teacups, cupcakes and other cosy kitchenware.",
		cost = 1500,
		pullMult = 1.5,
		capacityMult = 2.5,
		color = "#7FC8F8",
	},
	{
		tier = 3,
		id = "wheel",
		name = "Spinning Wheel",
		description = "Unlocks garden-sized objects. Snowmen fear it.",
		cost = 60000,
		pullMult = 2.2,
		capacityMult = 6,
		color = "#C38D5A",
	},
	{
		tier = 4,
		id = "loom",
		name = "Grand Loom",
		description = "Unlocks rockets, robots and treasure. Enables Re-Spin.",
		cost = 8000000,
		pullMult = 3.2,
		capacityMult = 16,
		color = "#B57BFF",
	},
	{
		tier = 5,
		id = "winder",
		name = "Industrial Winder",
		description = "Unlocks legendary beasts. Yes, dragons.",
		cost = 2000000000,
		pullMult = 4.6,
		capacityMult = 45,
		color = "#FF7F5C",
	},
	{
		tier = 6,
		id = "quantum",
		name = "Quantum Spindle",
		description = "Unlocks castles and whole islands.",
		cost = 500000000000,
		pullMult = 6.5,
		capacityMult = 130,
		color = "#5CF2C4",
	},
	{
		tier = 7,
		id = "cosmic",
		name = "Cosmic Distaff",
		description = "Unlocks planets, suns and entire galaxies.",
		cost = 100000000000000,
		pullMult = 9,
		capacityMult = 400,
		color = "#7CF7FF",
	},
} :: { Equipment }

Progression.automationOrder = { "bobbin", "seller", "winder" }

Progression.automation = {
	bobbin = {
		id = "bobbin",
		name = "Bobbin Bot",
		description = "A little robot that pulls thread for you, even when you let go.",
		icon = "🤖",
		baseCost = 400,
		growth = 2.6,
		maxLevel = 12,
		unlockTier = 1,
	},
	seller = {
		id = "seller",
		name = "Auto-Seller",
		description = "Sells your spool automatically whenever it fills up.",
		icon = "🛒",
		baseCost = 3500,
		growth = 1,
		maxLevel = 1,
		unlockTier = 1,
	},
	winder = {
		id = "winder",
		name = "Night Winder",
		description = "Keeps unweaving while you are offline (up to 8 hours).",
		icon = "🌙",
		baseCost = 40000,
		growth = 4,
		maxLevel = 5,
		unlockTier = 2,
	},
} :: { [string]: Automation }

-- Bobbin Bot pulls this fraction of your manual pull speed.
function Progression.bobbinFraction(level: number): number
	if level <= 0 then
		return 0
	end
	return math.min(1.5, 0.2 + 0.12 * (level - 1))
end

-- Night Winder earns this fraction of Bobbin Bot income while offline, capped in hours.
function Progression.offlineFraction(level: number): number
	if level <= 0 then
		return 0
	end
	return 0.25 + 0.15 * (level - 1)
end
Progression.OFFLINE_CAP_SECONDS = 8 * 3600

-- Re-Spin: reset coins, upgrades, equipment and automation levels for Golden Threads.
Progression.RESPIN_MIN_TIER = 4
Progression.RESPIN_DIVISOR = 400000
Progression.GOLDEN_VALUE_BONUS = 0.1 -- +10% yarn value per Golden Thread
Progression.GOLDEN_PULL_BONUS = 0.03 -- +3% pull speed per Golden Thread

-- Completing every object in a collection grants a permanent value bonus.
Progression.COLLECTION_BONUS = 0.1

-- Daily reward streak (coins scale with the player's best equipment tier).
Progression.DAILY_COOLDOWN = 20 * 3600
Progression.DAILY_RESET = 48 * 3600
Progression.dailyRewards = {
	{ coinsSeconds = 60, boostMinutes = 0 },
	{ coinsSeconds = 90, boostMinutes = 0 },
	{ coinsSeconds = 120, boostMinutes = 5 },
	{ coinsSeconds = 150, boostMinutes = 0 },
	{ coinsSeconds = 200, boostMinutes = 10 },
	{ coinsSeconds = 260, boostMinutes = 0 },
	{ coinsSeconds = 400, boostMinutes = 20 },
}

return Progression
