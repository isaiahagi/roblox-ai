--!strict
-- Rare fibres are discovered while pulling thread. Each pulled thread rolls once per fibre
-- (rarest first). Fibres sell for `valueMult` x the object's thread value, and the first time
-- a fibre is found it adds a permanent Fibre Index bonus to all yarn value.

export type Fibre = {
	id: string,
	name: string,
	order: number,
	chance: number, -- base chance per thread pulled, before luck
	valueMult: number, -- sale value relative to one thread of the current object
	indexBonus: number, -- permanent value bonus on first discovery
	color: string,
	minTier: number, -- equipment tier needed before this fibre can appear
	description: string,
}

local list: { Fibre } = {
	{
		id = "silk",
		name = "Silk",
		order = 1,
		chance = 1 / 40,
		valueMult = 12,
		indexBonus = 0.03,
		color = "#FFF1D6",
		minTier = 1,
		description = "Smooth and shimmering. Found in almost anything.",
	},
	{
		id = "cashmere",
		name = "Cashmere",
		order = 2,
		chance = 1 / 220,
		valueMult = 60,
		indexBonus = 0.05,
		color = "#E7C3A1",
		minTier = 2,
		description = "Impossibly soft. Pulls apart in long, lazy curls.",
	},
	{
		id = "angora",
		name = "Angora",
		order = 3,
		chance = 1 / 1200,
		valueMult = 320,
		indexBonus = 0.08,
		color = "#FFD1EC",
		minTier = 3,
		description = "A fluffy cloud of fibre. It sneezes back.",
	},
	{
		id = "moonthread",
		name = "Moonthread",
		order = 4,
		chance = 1 / 6000,
		valueMult = 1800,
		indexBonus = 0.12,
		color = "#BFD8FF",
		minTier = 4,
		description = "Glows faintly. Only unwinds at night, apparently.",
	},
	{
		id = "emberwool",
		name = "Emberwool",
		order = 5,
		chance = 1 / 30000,
		valueMult = 10000,
		indexBonus = 0.18,
		color = "#FF8A4C",
		minTier = 5,
		description = "Warm to the touch. Dragons are knitted from it.",
	},
	{
		id = "starfibre",
		name = "Starfibre",
		order = 6,
		chance = 1 / 160000,
		valueMult = 60000,
		indexBonus = 0.25,
		color = "#FFF27A",
		minTier = 6,
		description = "Spun from the tail of a comet.",
	},
	{
		id = "voidspun",
		name = "Voidspun",
		order = 7,
		chance = 1 / 900000,
		valueMult = 400000,
		indexBonus = 0.4,
		color = "#9C6BFF",
		minTier = 7,
		description = "A thread of nothing at all. Somehow it still tangles.",
	},
}

local byId: { [string]: Fibre } = {}
for _, fibre in list do
	byId[fibre.id] = fibre
end

return {
	list = list,
	byId = byId,
}
