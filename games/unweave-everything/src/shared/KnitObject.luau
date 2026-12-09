--!strict
-- KnitObject: the reusable component that describes one knitted object and how it unravels.
--
-- It turns an authored ObjectDef (Config/Objects) into an ordered list of unravel stages.
-- Each stage is one knitted row. Rows are ordered top to bottom so the object always
-- unravels from a loose thread at the top, and each stage owns a slice of the 0..1
-- progress range weighted by how much yarn the row holds (its circumference x height).
--
-- Pure Luau with no Roblox types: the server uses it to award threads, the client uses it to
-- decide what to draw, and tests/ can run it outside Studio.

local Objects = require(script.Parent.Config.Objects)
local Rarities = require(script.Parent.Config.Rarities)

type ObjectDef = Objects.ObjectDef
type Vec = Objects.Vec

export type Deco = {
	shape: string,
	position: Vec, -- local, already scaled
	size: Vec, -- already scaled
	color: string,
	neon: boolean,
}

export type Stage = {
	index: number, -- order of unravelling, 1 = first
	pieceIndex: number,
	rowIndex: number,
	shape: "Cylinder" | "Block",
	position: Vec, -- local centre of the row, scaled
	rotation: Vec, -- degrees XYZ of the owning piece
	size: Vec, -- Roblox part size. Cylinders: {height, diameter, diameter} with the axis vertical
	radius: number, -- outer radius used for thread exit points
	height: number,
	color: string,
	weight: number,
	startFraction: number,
	endFraction: number,
	threads: number,
	decos: { Deco },
}

export type KnitObject = {
	id: string,
	name: string,
	category: string,
	categoryName: string,
	tier: number,
	rarity: string,
	rarityColor: string,
	totalThread: number,
	baseValue: number,
	difficulty: number,
	completionBonus: number,
	requiredTier: number,
	scale: number,
	height: number,
	flavour: string,
	palette: { string },
	stages: { Stage },
	-- Material distribution: share of total thread per palette colour (for the spool tint).
	materials: { [string]: number },
}

local KnitObject = {}

local DEFAULT_ROW_HEIGHT = 0.4

local function rotate(v: Vec, rot: Vec?): Vec
	if not rot then
		return v
	end
	-- Matches Roblox CFrame.Angles(rx, ry, rz) = Rx * Ry * Rz.
	local rx, ry, rz = math.rad(rot[1]), math.rad(rot[2]), math.rad(rot[3])
	local x, y, z = v[1], v[2], v[3]
	-- Rz
	local cz, sz = math.cos(rz), math.sin(rz)
	x, y = x * cz - y * sz, x * sz + y * cz
	-- Ry
	local cy, sy = math.cos(ry), math.sin(ry)
	x, z = x * cy + z * sy, -x * sy + z * cy
	-- Rx
	local cx, sx = math.cos(rx), math.sin(rx)
	y, z = y * cx - z * sx, y * sx + z * cx
	return { x, y, z }
end

local function add(a: Vec, b: Vec): Vec
	return { a[1] + b[1], a[2] + b[2], a[3] + b[3] }
end

local function mul(a: Vec, s: number): Vec
	return { a[1] * s, a[2] * s, a[3] * s }
end

local function pickColor(def: ObjectDef, colors: { number }, row: number): string
	local index = colors[((row - 1) % #colors) + 1]
	return def.palette[index] or def.palette[1]
end

-- Builds the KnitObject for an authored definition. Results are cached per id.
local cache: { [string]: KnitObject } = {}

function KnitObject.fromDef(def: ObjectDef): KnitObject
	local cached = cache[def.id]
	if cached then
		return cached
	end

	local s = def.scale
	local stages: { Stage } = {}
	local rowsByPiece: { [number]: { Stage } } = {}
	local maxY = 0

	for pieceIndex, piece in def.pieces do
		if piece.kind == "deco" then
			continue
		end
		local rows: { Stage } = {}
		rowsByPiece[pieceIndex] = rows
		local at = piece.at
		if piece.kind == "lathe" then
			local radii = assert(piece.radii, def.id .. ": lathe needs radii")
			local h = piece.h or DEFAULT_ROW_HEIGHT
			for r, radius in radii do
				local localCentre = rotate({ 0, (r - 0.5) * h, 0 }, piece.rot)
				local centre = add(at, localCentre)
				table.insert(rows, {
					index = 0,
					pieceIndex = pieceIndex,
					rowIndex = r,
					shape = "Cylinder",
					position = mul(centre, s),
					rotation = piece.rot or { 0, 0, 0 },
					size = { h * s, radius * 2 * s, radius * 2 * s },
					radius = radius * s,
					height = h * s,
					color = pickColor(def, piece.colors, r),
					weight = 2 * math.pi * radius * h,
					startFraction = 0,
					endFraction = 0,
					threads = 0,
					decos = {},
				})
			end
		else
			local size = assert(piece.size, def.id .. ": box needs size")
			local count = math.max(1, piece.rows or 1)
			local h = size[2] / count
			for r = 1, count do
				local localCentre = rotate({ 0, (r - 0.5) * h, 0 }, piece.rot)
				local centre = add(at, localCentre)
				table.insert(rows, {
					index = 0,
					pieceIndex = pieceIndex,
					rowIndex = r,
					shape = "Block",
					position = mul(centre, s),
					rotation = piece.rot or { 0, 0, 0 },
					size = { size[1] * s, h * s, size[3] * s },
					radius = math.max(size[1], size[3]) * 0.5 * s,
					height = h * s,
					color = pickColor(def, piece.colors, r),
					weight = 2 * (size[1] + size[3]) * h,
					startFraction = 0,
					endFraction = 0,
					threads = 0,
					decos = {},
				})
			end
		end
		for _, row in rows do
			table.insert(stages, row)
			maxY = math.max(maxY, row.position[2] + row.height * 0.5)
		end
	end

	-- Decorations belong to the row of their piece closest in height.
	for _, piece in def.pieces do
		if piece.kind ~= "deco" then
			continue
		end
		local rows = rowsByPiece[piece.on or 1]
		assert(rows and #rows > 0, def.id .. ": deco attached to a missing piece")
		local position = mul(piece.at, s)
		local best = rows[1]
		local bestDistance = math.huge
		for _, row in rows do
			local d = math.abs(row.position[2] - position[2])
			if d < bestDistance then
				best, bestDistance = row, d
			end
		end
		table.insert(best.decos, {
			shape = (piece.shape or "Ball") :: string,
			position = position,
			size = mul(assert(piece.size, def.id .. ": deco needs size"), s),
			color = def.palette[piece.colors[1]] or def.palette[1],
			neon = piece.neon == true,
		})
		maxY = math.max(maxY, position[2] + piece.size[2] * s * 0.5)
	end

	-- Unravel order: highest row first; ties by later piece first, then upper row first.
	table.sort(stages, function(a: Stage, b: Stage): boolean
		local ay, by = a.position[2], b.position[2]
		if math.abs(ay - by) > 1e-4 then
			return ay > by
		end
		if a.pieceIndex ~= b.pieceIndex then
			return a.pieceIndex > b.pieceIndex
		end
		return a.rowIndex > b.rowIndex
	end)

	local totalWeight = 0
	for _, stage in stages do
		totalWeight += stage.weight
	end
	local cursor = 0
	local materials: { [string]: number } = {}
	for i, stage in stages do
		stage.index = i
		stage.startFraction = cursor / totalWeight
		cursor += stage.weight
		stage.endFraction = if i == #stages then 1 else cursor / totalWeight
		stage.threads = def.thread * (stage.weight / totalWeight)
		materials[stage.color] = (materials[stage.color] or 0) + stage.weight / totalWeight
	end

	local collection = Objects.collectionById[def.collection]
	local rarity = Rarities[def.rarity]
	local object: KnitObject = {
		id = def.id,
		name = def.name,
		category = def.collection,
		categoryName = if collection then collection.name else def.collection,
		tier = def.tier,
		rarity = def.rarity,
		rarityColor = if rarity then rarity.color else "#FFFFFF",
		totalThread = def.thread,
		baseValue = def.value,
		difficulty = def.difficulty,
		completionBonus = def.bonus,
		requiredTier = def.tier,
		scale = s,
		height = maxY,
		flavour = def.flavour,
		palette = def.palette,
		stages = stages,
		materials = materials,
	}
	cache[def.id] = object
	return object
end

function KnitObject.get(id: string): KnitObject?
	local def = Objects.byId[id]
	if not def then
		return nil
	end
	return KnitObject.fromDef(def)
end

-- Returns the stage being unravelled at `progress` (0..1) and the progress within it (0..1).
function KnitObject.stageAt(object: KnitObject, progress: number): (number, number)
	local stages = object.stages
	if progress <= 0 then
		return 1, 0
	end
	if progress >= 1 then
		return #stages, 1
	end
	-- Binary search: stages are contiguous and ordered.
	local lo, hi = 1, #stages
	while lo < hi do
		local mid = (lo + hi) // 2
		if stages[mid].endFraction <= progress then
			lo = mid + 1
		else
			hi = mid
		end
	end
	local stage = stages[lo]
	local span = stage.endFraction - stage.startFraction
	local inner = if span > 0 then (progress - stage.startFraction) / span else 1
	return lo, math.clamp(inner, 0, 1)
end

-- Where the loose thread leaves the object, in object-local space (before the object pivot).
-- The thread walks around the row twice as it unwinds, at the shrinking top edge of the row.
function KnitObject.threadExit(stage: Stage, inner: number): Vec
	local turns = if stage.shape == "Cylinder" then 2.5 else 2
	local angle = inner * turns * math.pi * 2
	local remaining = 1 - inner
	local r = stage.radius * 1.02
	local local_ = { math.cos(angle) * r, (remaining - 0.5) * stage.height, math.sin(angle) * r }
	return add(stage.position, rotate(local_, stage.rotation))
end

return KnitObject
