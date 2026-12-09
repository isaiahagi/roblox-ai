--!strict
-- Builds the Roblox model for a KnitObject. Used by the server (the workstation display) and
-- the client (catalogue previews in ViewportFrames).
--
-- Each knitted row is one anchored part tagged with attributes the client animator reads:
--   Stage       unravel order (1 = first)
--   BaseOffset  CFrame of the part relative to the model pivot
--   BaseSize    original Size
--   Axis        "X" for cylinders (Roblox cylinders run along X), "Y" for blocks
-- Decorations carry the Stage of the row they belong to and IsDeco = true.

local KnitObject = require(script.Parent.KnitObject)
local Visuals = require(script.Parent.Config.Visuals)

local KnitBuilder = {}

local CYLINDER_UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)

local function shade(color: Color3, amount: number): Color3
	local h, s, v = color:ToHSV()
	return Color3.fromHSV(h, math.min(1, s * (1 + amount * 0.5)), math.max(0, v * (1 - amount)))
end

local function addTexture(part: BasePart)
	if Visuals.knitTextureId == "" then
		return
	end
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back, Enum.NormalId.Left, Enum.NormalId.Right, Enum.NormalId.Top } do
		local texture = Instance.new("Texture")
		texture.Texture = Visuals.knitTextureId
		texture.Face = face
		texture.StudsPerTileU = Visuals.knitTextureStuds
		texture.StudsPerTileV = Visuals.knitTextureStuds
		texture.Transparency = 0.35
		texture.Parent = part
	end
end

local function vec(v: { number }): Vector3
	return Vector3.new(v[1], v[2], v[3])
end

local function rotation(v: { number }): CFrame
	return CFrame.Angles(math.rad(v[1]), math.rad(v[2]), math.rad(v[3]))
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

	local root = Instance.new("Part")
	root.Name = "Root"
	root.Size = Vector3.new(0.2, 0.2, 0.2)
	root.Transparency = 1
	root.Anchored = true
	root.CanCollide = false
	root.CanQuery = false
	root.CanTouch = false
	root.CFrame = pivot
	root.Parent = model
	model.PrimaryPart = root

	for _, stage in object.stages do
		local part = Instance.new("Part")
		part.Name = "Row" .. stage.index
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CanQuery = true
		part.CastShadow = true
		part.Material = Enum.Material.Fabric
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		local base = Color3.fromHex(stage.color)
		part.Color = if stage.rowIndex % 2 == 0 then shade(base, Visuals.rowShade) else base

		local offset = CFrame.new(vec(stage.position)) * rotation(stage.rotation)
		if stage.shape == "Cylinder" then
			part.Shape = Enum.PartType.Cylinder
			offset *= CYLINDER_UPRIGHT
			part:SetAttribute("Axis", "X")
		else
			part:SetAttribute("Axis", "Y")
		end
		local size = vec(stage.size)
		part.Size = size
		part.CFrame = pivot * offset
		part:SetAttribute("Stage", stage.index)
		part:SetAttribute("BaseOffset", offset)
		part:SetAttribute("BaseSize", size)
		addTexture(part)
		part.Parent = model

		for d, deco in stage.decos do
			local decoPart = Instance.new("Part")
			decoPart.Name = "Deco" .. stage.index .. "_" .. d
			decoPart.Anchored = true
			decoPart.CanCollide = false
			decoPart.CanTouch = false
			decoPart.CanQuery = true
			decoPart.Material = if deco.neon then Enum.Material.Neon else Enum.Material.Fabric
			decoPart.Color = Color3.fromHex(deco.color)
			local decoSize = vec(deco.size)
			if deco.shape == "Ball" then
				-- Ball parts are forced to be round; a sphere mesh keeps squashed pompoms squashed.
				decoPart.Shape = Enum.PartType.Block
				local mesh = Instance.new("SpecialMesh")
				mesh.MeshType = Enum.MeshType.Sphere
				mesh.Parent = decoPart
			elseif deco.shape == "Cylinder" then
				decoPart.Shape = Enum.PartType.Cylinder
			end
			decoPart.Size = decoSize
			local decoOffset = CFrame.new(vec(deco.position))
			if deco.shape == "Cylinder" then
				decoOffset *= CYLINDER_UPRIGHT -- cylinder decos stand upright: Size.X is their height
			end
			decoPart.CFrame = pivot * decoOffset
			decoPart:SetAttribute("Stage", stage.index)
			decoPart:SetAttribute("IsDeco", true)
			decoPart:SetAttribute("BaseOffset", decoOffset)
			decoPart:SetAttribute("BaseSize", decoSize)
			decoPart.Parent = model
		end
	end
	return model
end

return KnitBuilder
