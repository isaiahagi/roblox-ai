--!strict
-- Display rarity for knitted objects. Colours are hex strings so the table stays pure Luau.

export type Rarity = {
	id: string,
	name: string,
	order: number,
	color: string,
	glow: boolean,
}

local Rarities: { [string]: Rarity } = {
	Common = { id = "Common", name = "Common", order = 1, color = "#C9C2B8", glow = false },
	Uncommon = { id = "Uncommon", name = "Uncommon", order = 2, color = "#7BD389", glow = false },
	Rare = { id = "Rare", name = "Rare", order = 3, color = "#5AB0F5", glow = false },
	Epic = { id = "Epic", name = "Epic", order = 4, color = "#B57BFF", glow = true },
	Legendary = { id = "Legendary", name = "Legendary", order = 5, color = "#FFB547", glow = true },
	Mythic = { id = "Mythic", name = "Mythic", order = 6, color = "#FF5F8F", glow = true },
	Cosmic = { id = "Cosmic", name = "Cosmic", order = 7, color = "#7CF7FF", glow = true },
}

return Rarities
