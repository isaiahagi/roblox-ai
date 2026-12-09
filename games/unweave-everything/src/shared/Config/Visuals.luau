--!strict
-- Art and audio hooks.
--
-- Sounds: upload the CC0 clips from this repository's sfx/cc0-audio folder (or your own) to
-- Roblox and paste the rbxassetid:// ids here. An empty id is skipped silently, so the game is
-- playable before audio is uploaded. Suggested source clip is noted next to each entry.
--
-- Knit texture: an optional tiling knit-stitch texture applied to every knitted row. Leave it
-- empty to use the built-in Fabric material and per-row shading, which already reads as knit.

local Visuals = {}

Visuals.knitTextureId = "" -- e.g. "rbxassetid://123" (a seamless knit stitch, 256x256)
Visuals.knitTextureStuds = 1.2 -- texture tile size in studs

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

return Visuals
