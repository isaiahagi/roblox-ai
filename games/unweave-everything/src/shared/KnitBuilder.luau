--!strict
-- Builds the Roblox model for a KnitObject. Used by the server (the workstation display) and
-- the client (catalogue previews in ViewportFrames).
--
-- Look: every round row is a solid core cylinder wrapped in a soft "puff" (a squashed sphere a
-- little taller than the row). Neighbouring puffs overlap, so the outline bulges row by row
-- like real amigurumi knitting instead of reading as stacked discs. Block rows alternate a
-- slight inset to make ribbing. Colours alternate per row and carry a tiny hand-dyed variation.
--
-- Each part is tagged with attributes the client animator reads:
--   Stage       unravel order (1 = first)
--   BaseOffset  CFrame of the part relative to the model pivot
--   BaseSize    original Size
--   Axis        "X" for upright cylinders (Roblox cylinders run along X), "Y" otherwise
-- Decorations carry the Stage of the row they belong to and IsDeco = true.

local MaterialService = game:GetService("MaterialService")

local KnitObject = require(script.Parent.KnitObject)
local Visuals = require(script.Parent.Config.Visuals)

local KnitBuilder = {}

local CYLINDER_UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
local MIN_PUFF_HEIGHT = 0.12 -- rows thinner than this (rings, discs) skip the puff

-- A MaterialVariant named Visuals.knitVariantName in MaterialService (made once in Studio's
-- Material Manager from the maps in assets/) switches every knitted part to that texture.
-- Texture maps cannot be set from scripts, so the game only looks for it.
local function variantReady(): boolean
	local variant = MaterialService:FindFirstChild(Visuals.knitVariantName)
	return variant ~= nil and variant:IsA("MaterialVariant")
end

local function knitMaterial(part: BasePart, useVariant: boolean)
	part.Material = Enum.Material.Fabric
	if useVariant then
		part.MaterialVariant = Visuals.knitVariantName
	end
end

local function shade(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, math.clamp(s * (1 + amount * 0.5), 0, 1), math.clamp(v * (1 - amount), 0, 1))
end

-- Deterministic per-row "hand-dyed" brightness variation in [-1, 1].
local function jitter(seed: number): number
	local x = math.sin(seed * 12.9898 + 78.233) * 43758.5453
	return (x - math.floor(x)) * 2 - 1
end

local function vec(v: { number }): Vector3
	return Vector3.new(v[1], v[2], v[3])
end

local function rotation(v: { number }): CFrame
	return CFrame.Angles(math.rad(v[1]), math.rad(v[2]), math.rad(v[3]))
end

local function basePart(name: string): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true
	part.CastShadow = true
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

local function tag(part: BasePart, stage: number, offset: CFrame, size: Vector3, axis: string, pivot: CFrame)
	part.Size = size
	part.CFrame = pivot * offset
	part:SetAttribute("Stage", stage)
	part:SetAttribute("BaseOffset", offset)
	part:SetAttribute("BaseSize", size)
	part:SetAttribute("Axis", axis)
end

-- Builds the model with its pivot at `pivot` (the top centre of the display pedestal).
function KnitBuilder.build(objectId: string, pivot: CFrame): Model?
	local object = KnitObject.get(objectId)
	if not object then
		return nil
	end
	local model = Instance.new("Model")
	model.Name = object.name
	model:SetAttribute("ObjectId", object.id)
	model:SetAttribute("StageCount", #object.stages)
	local useVariant = variantReady()

	local root = basePart("Root")
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.CanQuery = false
	root.CastShadow = false
	root.CFrame = pivot
	root.Parent = model
	model.PrimaryPart = root

	for _, stage in object.stages do
		local base = Color3.fromHex(stage.color)
		local color = if stage.rowIndex % 2 == 0 then shade(base, Visuals.rowShade) else base
		color = shade(color, jitter(stage.index + #object.id) * Visuals.rowJitter)
		local rowOffset = CFrame.new(vec(stage.position)) * rotation(stage.rotation)

		if stage.shape == "Cylinder" then
			local height, diameter = stage.size[1], stage.size[2]
			local hasPuff = height >= MIN_PUFF_HEIGHT
			local core = basePart("Row" .. stage.index)
			knitMaterial(core, useVariant)
			core.Shape = Enum.PartType.Cylinder
			core.Color = color
			local coreDiameter = if hasPuff then diameter * Visuals.coreRadius else diameter
			tag(core, stage.index, rowOffset * CYLINDER_UPRIGHT, Vector3.new(height, coreDiameter, coreDiameter), "X", pivot)
			core.Parent = model

			if hasPuff then
				local puff = basePart("Puff" .. stage.index)
				knitMaterial(puff, useVariant)
				puff.Color = shade(color, -0.03)
				puff.CastShadow = false
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = puff
				tag(puff, stage.index, rowOffset, Vector3.new(diameter, height * Visuals.puffHeight, diameter), "Y", pivot)
				puff.Parent = model
			end
		else
			-- Ribbing: every other block row is pulled in slightly.
			local inset = if stage.rowIndex % 2 == 0 then 0.94 else 1
			local size = vec(stage.size)
			size = Vector3.new(size.X * inset, size.Y, size.Z * inset)
			local block = basePart("Row" .. stage.index)
			knitMaterial(block, useVariant)
			block.Color = color
			tag(block, stage.index, rowOffset, size, "Y", pivot)
			block.Parent = model
		end

		for d, deco in stage.decos do
			local decoPart = basePart("Deco" .. stage.index .. "_" .. d)
			local decoColor = Color3.fromHex(deco.color)
			local _, _, value = decoColor:ToHSV()
			if deco.neon then
				decoPart.Material = Enum.Material.Neon
			elseif value < 0.3 then
				-- Dark details (eyes, buttons) look like glossy sewn-on buttons.
				decoPart.Material = Enum.Material.SmoothPlastic
				decoPart.Reflectance = 0.18
			else
				knitMaterial(decoPart, useVariant)
			end
			decoPart.Color = decoColor
			local decoSize = vec(deco.size)
			local decoOffset = CFrame.new(vec(deco.position))
			if deco.shape == "Ball" then
				-- Ball parts are forced to be round; a sphere mesh keeps squashed pompoms squashed.
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = decoPart
			elseif deco.shape == "Cylinder" then
				decoPart.Shape = Enum.PartType.Cylinder
				decoOffset *= CYLINDER_UPRIGHT -- cylinder decos stand upright: Size.X is their height
			end
			tag(decoPart, stage.index, decoOffset, decoSize, "Y", pivot)
			decoPart:SetAttribute("IsDeco", true)
			decoPart.Parent = model
		end
	end
	return model
end

return KnitBuilder
