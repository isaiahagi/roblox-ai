--!strict
-- Game passes and developer products.
--
-- Replace each `assetId = 0` with the real id after creating the pass or product on the
-- Creator Dashboard. While an id is 0 the shop shows the item as "Coming soon" and the
-- server refuses to prompt it, so the game runs cleanly before monetisation is set up.
--
-- Design rules (fair monetisation):
-- * Passes speed things up; nothing is locked behind Robux. Every object, tier and
--   collection is reachable for free.
-- * Coin packs scale with the buyer's own income so they stay useful but never skip
--   more than a few minutes of play.
-- * No loot boxes. No paid random rewards.

export type GamePass = {
	key: string,
	assetId: number,
	name: string,
	description: string,
	icon: string,
	priceHint: number,
}

export type Product = {
	key: string,
	assetId: number,
	name: string,
	description: string,
	icon: string,
	priceHint: number,
	kind: "coins" | "boost" | "finish",
	-- coins: seconds of the buyer's current income; boost: minutes of 2x yarn value.
	amount: number,
}

local Monetisation = {}

Monetisation.passOrder = { "doubleYarn", "vipSpool", "luckyFibres", "quickHands" }

Monetisation.passes = {
	doubleYarn = {
		key = "doubleYarn",
		assetId = 0,
		name = "Double Yarn",
		description = "Every thread and fibre sells for 2x. Forever.",
		icon = "💛",
		priceHint = 199,
	},
	vipSpool = {
		key = "vipSpool",
		assetId = 0,
		name = "VIP Spool",
		description = "2x spool capacity, free Auto-Seller and a golden spool.",
		icon = "👑",
		priceHint = 149,
	},
	luckyFibres = {
		key = "luckyFibres",
		assetId = 0,
		name = "Lucky Fibres",
		description = "Find rare fibres 2x as often.",
		icon = "🍀",
		priceHint = 129,
	},
	quickHands = {
		key = "quickHands",
		assetId = 0,
		name = "Quick Hands",
		description = "Pull thread 1.5x faster, and Bobbin Bot too.",
		icon = "⚡",
		priceHint = 99,
	},
} :: { [string]: GamePass }

Monetisation.productOrder = { "coinsSmall", "coinsLarge", "boost15", "finishNow" }

Monetisation.products = {
	coinsSmall = {
		key = "coinsSmall",
		assetId = 0,
		name = "Pocket of Coins",
		description = "Coins equal to 5 minutes of your current income.",
		icon = "🪙",
		priceHint = 25,
		kind = "coins",
		amount = 300,
	},
	coinsLarge = {
		key = "coinsLarge",
		assetId = 0,
		name = "Basket of Coins",
		description = "Coins equal to 30 minutes of your current income.",
		icon = "🧺",
		priceHint = 99,
		kind = "coins",
		amount = 1800,
	},
	boost15 = {
		key = "boost15",
		assetId = 0,
		name = "Yarn Rush",
		description = "2x yarn value for 15 minutes. Stacks in time.",
		icon = "🔥",
		priceHint = 39,
		kind = "boost",
		amount = 15,
	},
	finishNow = {
		key = "finishNow",
		assetId = 0,
		name = "Snip & Finish",
		description = "Instantly unweave the current object and collect everything.",
		icon = "✂️",
		priceHint = 15,
		kind = "finish",
		amount = 1,
	},
} :: { [string]: Product }

return Monetisation
