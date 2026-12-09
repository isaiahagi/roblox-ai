--!strict
-- Art and audio hooks.
--
-- Sounds: upload the CC0 clips from this repository's sfx/cc0-audio folder (or your own) to
-- Roblox and paste the rbxassetid:// ids here. An empty id is skipped silently, so the game is
-- playable before audio is uploaded. Suggested source clip is noted next to each entry.
--
-- Knit material (optional): in Studio open View > Material Manager, create a Fabric variant
-- named "Knit" and import the maps from assets/ (knit-color.png as Color, knit-normal.png as
-- Normal, knit-roughness.png as Roughness), with Studs Per Tile 2. Every knitted part then
-- uses it automatically. Without it, parts use the built-in Fabric material with puffy rows
-- and per-row shading, which already reads as knitted.

local Visuals = {}

Visuals.knitVariantName = "Knit"

Visuals.sounds = {
	click = "", -- sfx/cc0-audio/ui-click
	pull = "", -- sfx/cc0-audio/swoosh (looped softly while pulling)
	pop = "", -- sfx/cc0-audio/pickup-item (a row finishes)
	complete = "", -- sfx/cc0-audio/reward
	sell = "", -- sfx/cc0-audio/coin-pickup
	upgrade = "", -- sfx/cc0-audio/power-up
	unlock = "", -- sfx/cc0-audio/unlock
	rare = "", -- sfx/cc0-audio/level-up
	error = "", -- sfx/cc0-audio/error-buzz
	notify = "", -- sfx/cc0-audio/notification
	music = "", -- any calm looping track you own the rights to
}

-- Rough brightness change between alternating knitted rows (0.08 = 8% darker).
Visuals.rowShade = 0.09
-- Random hand-dyed variation per row (0.04 = up to 4% brighter or darker).
Visuals.rowJitter = 0.04
-- Each round row gets a soft, slightly wider "puff" so rows bulge like real knitting.
Visuals.puffHeight = 1.45 -- puff height relative to its row
Visuals.coreRadius = 0.92 -- the solid core is this fraction of the row radius

return Visuals
