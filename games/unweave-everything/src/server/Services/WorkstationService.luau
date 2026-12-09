--!strict
-- Builds the world (hub, lighting, plots) and gives every player a personal workstation:
-- a display pedestal for the knitted object, a spool machine, their equipment and helpers.
--
-- The workstation model carries replicated attributes that client visuals read:
--   Owner, OwnerName, ObjectId, Serial (increments per new object), Progress (0..1),
--   Rate (threads/s being pulled now), Pulling, BotActive, SpoolFill (0..1), Tier, Vip

local Players = game:GetService("Players")
local Lighting = game:GetService("Lighting")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local KnitBuilder = require(Shared.KnitBuilder)
local Progression = require(Shared.Config.Progression)
local PlayerService = require(script.Parent.PlayerService)

type Runtime = PlayerService.Runtime

local PLOT_COUNT = 8
local PLOT_RADIUS = 120
local PEDESTAL_Z = 8 -- pedestal sits on the far side of the plot, away from the hub
local STAND_Z = -10

local WorkstationService = {}

local plotsFolder: Folder
local plots: { Model } = {}
local owners: { [Model]: Player } = {}
local byPlayer: { [Player]: Model } = {}

local function part(props: { [string]: any }): Part
	local p = Instance.new("Part")
	p.Anchored = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	for k, v in props do
		(p :: any)[k] = v
	end
	return p
end

local function hex(h: string): Color3
	return Color3.fromHex(h)
end

local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2) -- turns a Roblox cylinder so its axis points up

-- A round "pompom": a ball with a sphere mesh so it can be squashed into an oval.
local function pompom(name: string, cf: CFrame, size: Vector3, color: Color3): Part
	local p = part({ Name = name, Size = size, CFrame = cf, Color = color, Material = Enum.Material.Fabric, CanCollide = false })
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = p
	return p
end

-- A ball of yarn with a couple of wrapped bands so it reads as wound thread.
local function yarnBall(parent: Instance, cf: CFrame, size: number, color: Color3)
	local ball = part({ Name = "YarnBall", Shape = Enum.PartType.Ball, Size = Vector3.one * size, CFrame = cf, Color = color, Material = Enum.Material.Fabric, CanCollide = false })
	ball.Parent = parent
	local darker = color:Lerp(Color3.new(0, 0, 0), 0.18)
	for i = 0, 1 do
		local band = part({
			Name = "Wrap",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(size * 0.16, size * 1.03, size * 1.03),
			CFrame = cf * CFrame.Angles(0, i * math.pi / 2.6, math.rad(35 + i * 60)),
			Color = darker,
			Material = Enum.Material.Fabric,
			CanCollide = false,
			CastShadow = false,
		})
		band.Parent = parent
	end
end

---------------------------------------------------------------- World

local function buildLighting()
	Lighting.ClockTime = 15.2
	Lighting.Brightness = 2.2
	Lighting.Ambient = hex("#5E4B6B")
	Lighting.OutdoorAmbient = hex("#9C8AA8")
	Lighting.EnvironmentDiffuseScale = 0.6
	Lighting.EnvironmentSpecularScale = 0.4
	Lighting.GlobalShadows = true
	-- Lighting.Technology cannot be set by scripts; default.project.json sets it to Future.

	local atmosphere = Instance.new("Atmosphere")
	atmosphere.Density = 0.32
	atmosphere.Offset = 0.15
	atmosphere.Color = hex("#FFD9E8")
	atmosphere.Decay = hex("#B37AC7")
	atmosphere.Glare = 0.2
	atmosphere.Haze = 1.4
	atmosphere.Parent = Lighting

	local bloom = Instance.new("BloomEffect")
	bloom.Intensity = 0.45
	bloom.Size = 28
	bloom.Threshold = 1.6
	bloom.Parent = Lighting

	local grade = Instance.new("ColorCorrectionEffect")
	grade.Saturation = 0.12
	grade.Contrast = 0.06
	grade.TintColor = hex("#FFF6EE")
	grade.Parent = Lighting
end

local function buildHub(world: Folder)
	local ground = part({
		Name = "Meadow",
		Size = Vector3.new(700, 2, 700),
		Position = Vector3.new(0, -1, 0),
		Color = hex("#9ED27E"),
		Material = Enum.Material.Grass,
	})
	ground.Parent = world

	local plaza = part({
		Name = "Plaza",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(0.6, 70, 70),
		CFrame = CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color = hex("#F3E1C7"),
		Material = Enum.Material.Fabric,
	})
	plaza.Parent = world

	-- Concentric knitted rings on the plaza.
	for i, color in { "#F28F8F", "#F7C873", "#8FD694", "#8FB8F2" } do
		local ring = part({
			Name = "PlazaRing",
			Shape = Enum.PartType.Cylinder,
			Size = Vector3.new(0.62 + i * 0.01, 70 - i * 12, 70 - i * 12),
			CFrame = CFrame.new(0, 0.1, 0) * CFrame.Angles(0, 0, math.pi / 2),
			Color = hex(color),
			Material = Enum.Material.Fabric,
		})
		ring.Parent = world
	end

	-- Giant spool monument in the middle of the hub.
	local spoolBase = part({
		Name = "MonumentBase",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(2, 14, 14),
		CFrame = CFrame.new(0, 1.4, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color = hex("#8B5A2B"),
		Material = Enum.Material.Wood,
	})
	spoolBase.Parent = world
	local spoolCore = part({
		Name = "MonumentYarn",
		Shape = Enum.PartType.Cylinder,
		Size = Vector3.new(14, 11, 11),
		CFrame = CFrame.new(0, 9.4, 0) * CFrame.Angles(0, 0, math.pi / 2),
		Color = hex("#E85D75"),
		Material = Enum.Material.Fabric,
	})
	spoolCore.Parent = world
	local spoolTop = spoolBase:Clone()
	spoolTop.Name = "MonumentTop"
	spoolTop.CFrame = CFrame.new(0, 17.4, 0) * CFrame.Angles(0, 0, math.pi / 2)
	spoolTop.Parent = world

	local sign = part({
		Name = "TitleSign",
		Size = Vector3.new(40, 10, 1),
		CFrame = CFrame.new(0, 26, 0),
		Transparency = 1,
		CanCollide = false,
	})
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local gui = Instance.new("SurfaceGui")
		gui.Face = face
		gui.PixelsPerStud = 25
		gui.LightInfluence = 0
		gui.Parent = sign
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.Text = "UNWEAVE EVERYTHING!"
		label.Font = Enum.Font.FredokaOne
		label.TextScaled = true
		label.TextColor3 = hex("#FFF6EE")
		label.Parent = gui
		local stroke = Instance.new("UIStroke")
		stroke.Thickness = 6
		stroke.Color = hex("#7A3E65")
		stroke.Parent = label
	end
	sign.Parent = world

	-- Scattered yarn balls for decoration around the meadow.
	local rng = Random.new(42)
	local colors = { "#E85D75", "#F2C14E", "#4F8FE8", "#8FD694", "#B57BFF", "#FF8C42" }
	for i = 1, 26 do
		local angle = (i / 26) * math.pi * 2 + rng:NextNumber(-0.1, 0.1)
		local radius = rng:NextNumber(200, 300)
		local size = rng:NextNumber(5, 14)
		yarnBall(world, CFrame.new(math.cos(angle) * radius, size * 0.42, math.sin(angle) * radius) * CFrame.Angles(0, angle, 0), size, hex(colors[(i % #colors) + 1]))
	end

	-- Pompom trees: knitted trunks with stacked fluffy crowns.
	local crowns = { "#8FD694", "#B5E48C", "#F7A8C4", "#FFD6A5", "#A0C4FF" }
	for i = 1, 16 do
		local angle = (i + 0.5) / 16 * math.pi * 2
		local radius = if i % 2 == 0 then 82 else 165
		local base = CFrame.new(math.sin(angle) * radius, 0, math.cos(angle) * radius)
		local h = rng:NextNumber(9, 14)
		part({ Name = "Trunk", Shape = Enum.PartType.Cylinder, Size = Vector3.new(h, 2, 2), CFrame = base * CFrame.new(0, h / 2, 0) * UPRIGHT, Color = hex("#A9744F"), Material = Enum.Material.Fabric }).Parent = world
		local crown = hex(crowns[(i % #crowns) + 1])
		for k = 0, 2 do
			local s = 9 - k * 2.2
			pompom("Crown", base * CFrame.new(rng:NextNumber(-0.6, 0.6), h + k * 3.1, rng:NextNumber(-0.6, 0.6)), Vector3.new(s, s * 0.8, s), crown:Lerp(hex("#FFFFFF"), k * 0.12)).Parent = world
		end
	end

	-- Bunting ring around the plaza: posts with a garland of flags between them.
	local POSTS = 16
	local flagColors = { "#E85D75", "#F2C14E", "#4F8FE8", "#8FD694", "#B57BFF" }
	local postTops: { Vector3 } = {}
	for i = 1, POSTS do
		local angle = (i - 0.5) / POSTS * math.pi * 2 -- offset so no post lands on a path
		local pos = Vector3.new(math.sin(angle) * 40, 0, math.cos(angle) * 40)
		part({ Name = "BuntingPost", Shape = Enum.PartType.Cylinder, Size = Vector3.new(12, 0.8, 0.8), CFrame = CFrame.new(pos + Vector3.new(0, 6, 0)) * UPRIGHT, Color = hex("#FFF6EE"), Material = Enum.Material.Wood }).Parent = world
		pompom("PostTop", CFrame.new(pos + Vector3.new(0, 12.3, 0)), Vector3.one * 1.4, hex(flagColors[(i % #flagColors) + 1])).Parent = world
		table.insert(postTops, pos + Vector3.new(0, 11.6, 0))
	end
	for i = 1, POSTS do
		local a, b = postTops[i], postTops[(i % POSTS) + 1]
		local FLAGS = 7
		for f = 1, FLAGS do
			local t = f / (FLAGS + 1)
			local sag = math.sin(t * math.pi) * 2.2
			local pos = a:Lerp(b, t) - Vector3.new(0, sag, 0)
			local flag = Instance.new("WedgePart")
			flag.Name = "Flag"
			flag.Anchored = true
			flag.CanCollide = false
			flag.CastShadow = false
			flag.Size = Vector3.new(0.1, 1.6, 1.4)
			flag.CFrame = CFrame.lookAt(pos, pos + (b - a).Unit) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(0, -0.8, 0) * CFrame.Angles(math.pi, 0, 0)
			flag.Color = hex(flagColors[((i + f) % #flagColors) + 1])
			flag.Material = Enum.Material.Fabric
			flag.Parent = world
		end
	end

	-- Knitted paths from the plaza out to each workstation.
	for i = 1, PLOT_COUNT do
		local angle = (i - 1) / PLOT_COUNT * math.pi * 2
		local dir = Vector3.new(math.sin(angle), 0, math.cos(angle))
		local from, to = dir * 35, dir * (PLOT_RADIUS - 24)
		local mid = (from + to) / 2
		part({ Name = "Path", Size = Vector3.new(7, 0.3, (to - from).Magnitude), CFrame = CFrame.lookAt(mid + Vector3.new(0, 0.05, 0), to + Vector3.new(0, 0.05, 0)), Color = hex("#F3E1C7"), Material = Enum.Material.Fabric, CanCollide = false }).Parent = world
		for side = -1, 1, 2 do
			part({ Name = "PathEdge", Size = Vector3.new(0.7, 0.36, (to - from).Magnitude), CFrame = CFrame.lookAt(mid, to) * CFrame.new(side * 3.6, 0.08, 0), Color = hex("#E8A0B4"), Material = Enum.Material.Fabric, CanCollide = false }).Parent = world
		end
	end

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 0.4, 8)
	spawn.Position = Vector3.new(0, 0.5, 20)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Neutral = true
	spawn.Duration = 0
	spawn.Parent = world
end

---------------------------------------------------------------- Plots

local function equipmentProp(tier: number, cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "Equipment"
	local eq = Progression.equipment[tier]
	local color = hex(eq.color)
	local function add(p: Part)
		p.CanCollide = false
		p.Parent = model
	end
	local function spinner(name: string, speed: number, axis: string): Model
		local m = Instance.new("Model")
		m.Name = name
		m:SetAttribute("SpinSpeed", speed)
		m:SetAttribute("SpinAxis", axis)
		m.Parent = model
		return m
	end

	add(part({ Name = "Plinth", Size = Vector3.new(5, 1, 5), CFrame = cf * CFrame.new(0, 0.5, 0), Color = hex("#6B4E3D"), Material = Enum.Material.Wood }))

	if tier == 1 then
		add(part({ Name = "Shaft", Shape = Enum.PartType.Cylinder, Size = Vector3.new(7, 0.6, 0.6), CFrame = cf * CFrame.new(0, 4.5, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = color, Material = Enum.Material.SmoothPlastic }))
		add(part({ Name = "Hook", Size = Vector3.new(1.4, 0.5, 0.5), CFrame = cf * CFrame.new(0.5, 8, 0), Color = color, Material = Enum.Material.SmoothPlastic }))
	elseif tier == 2 then
		for side = -1, 1, 2 do
			add(part({ Name = "Needle", Shape = Enum.PartType.Cylinder, Size = Vector3.new(9, 0.45, 0.45), CFrame = cf * CFrame.new(0, 5, 0) * CFrame.Angles(0, 0, math.pi / 2 + side * 0.35), Color = color, Material = Enum.Material.SmoothPlastic }))
			add(part({ Name = "Knob", Shape = Enum.PartType.Ball, Size = Vector3.new(1.2, 1.2, 1.2), CFrame = cf * CFrame.new(side * -1.5, 9.2, 0), Color = hex("#F15BB5"), Material = Enum.Material.SmoothPlastic }))
		end
	elseif tier == 3 then
		add(part({ Name = "Leg", Size = Vector3.new(0.6, 6, 0.6), CFrame = cf * CFrame.new(0, 3.5, 0), Color = hex("#8B5A2B"), Material = Enum.Material.Wood }))
		local wheel = spinner("Wheel", 2.5, "X")
		local centre = cf * CFrame.new(0, 7, 0)
		local rim = part({ Name = "Rim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 8, 8), CFrame = centre, Color = color, Material = Enum.Material.Wood })
		rim.CanCollide = false
		rim.Parent = wheel
		for i = 0, 3 do
			local spoke = part({ Name = "Spoke", Size = Vector3.new(0.6, 7.6, 0.3), CFrame = centre * CFrame.Angles(i * math.pi / 4, 0, 0), Color = hex("#5E3A1A"), Material = Enum.Material.Wood })
			spoke.CanCollide = false
			spoke.Parent = wheel
		end
	elseif tier == 4 then
		for side = -1, 1, 2 do
			add(part({ Name = "Post", Size = Vector3.new(0.6, 9, 0.6), CFrame = cf * CFrame.new(side * 2.2, 5, 0), Color = color, Material = Enum.Material.Wood }))
		end
		add(part({ Name = "Beam", Size = Vector3.new(5, 0.6, 0.6), CFrame = cf * CFrame.new(0, 9.5, 0), Color = color, Material = Enum.Material.Wood }))
		for i = -4, 4 do
			add(part({ Name = "Warp", Size = Vector3.new(0.08, 8, 0.08), CFrame = cf * CFrame.new(i * 0.45, 5.4, 0), Color = hex(({ "#F28F8F", "#F7C873", "#8FD694", "#8FB8F2" })[(i % 4) + 1]), Material = Enum.Material.Fabric }))
		end
	elseif tier == 5 then
		add(part({ Name = "Body", Size = Vector3.new(4.5, 5, 4), CFrame = cf * CFrame.new(0, 3.5, 0), Color = hex("#5C677D"), Material = Enum.Material.DiamondPlate }))
		for i, y in { 5, 3 } do
			local gear = spinner("Gear" .. i, if i == 1 then 3 else -4, "Z")
			local g = part({ Name = "Gear", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 3, 3), CFrame = cf * CFrame.new(if i == 1 then -1 else 1, y, 2.2) * CFrame.Angles(0, math.pi / 2, 0), Color = color, Material = Enum.Material.Metal })
			g.CanCollide = false
			g.Parent = gear
			local tooth = part({ Name = "Tooth", Size = Vector3.new(0.6, 3.6, 0.5), CFrame = g.CFrame, Color = color, Material = Enum.Material.Metal })
			tooth.CanCollide = false
			tooth.Parent = gear
		end
		add(part({ Name = "Lamp", Shape = Enum.PartType.Ball, Size = Vector3.new(1, 1, 1), CFrame = cf * CFrame.new(0, 6.5, 0), Color = hex("#FFB703"), Material = Enum.Material.Neon }))
	else
		local core = part({ Name = "Core", Shape = Enum.PartType.Ball, Size = Vector3.new(3, 3, 3), CFrame = cf * CFrame.new(0, 7, 0), Color = color, Material = Enum.Material.Neon })
		add(core)
		local light = Instance.new("PointLight")
		light.Color = color
		light.Range = 18
		light.Brightness = 1.5
		light.Parent = core
		for i = 1, if tier == 6 then 2 else 3 do
			local ring = spinner("Ring" .. i, 1.2 + i * 0.6, if i % 2 == 0 then "Z" else "X")
			local r = part({ Name = "Ring", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.3, 5 + i * 1.6, 5 + i * 1.6), CFrame = cf * CFrame.new(0, 7, 0) * CFrame.Angles(i * 0.6, 0, math.pi / 2), Color = if tier == 7 then hex("#FFFFFF") else color, Material = Enum.Material.Glass, Transparency = 0.4 })
			r.CanCollide = false
			r.Parent = ring
		end
		if tier == 7 then
			local orbit = spinner("Orbit", 1.5, "Y")
			for i = 0, 2 do
				local planet = part({ Name = "Moonlet", Shape = Enum.PartType.Ball, Size = Vector3.new(1, 1, 1), CFrame = cf * CFrame.new(0, 7, 0) * CFrame.Angles(0, i * math.pi * 2 / 3, 0) * CFrame.new(5, 0, 0), Color = hex(({ "#FFB703", "#C77DFF", "#48CAE4" })[i + 1]), Material = Enum.Material.Neon })
				planet.CanCollide = false
				planet.Parent = orbit
			end
		end
	end
	-- Rest poses for client animation, so re-reading them never picks up an animated pose.
	for _, child in model:GetChildren() do
		if child:IsA("Model") then
			child:SetAttribute("BasePivot", child:GetPivot())
		end
	end
	return model
end

local function bobbinBot(cf: CFrame): Model
	local model = Instance.new("Model")
	model.Name = "BobbinBot"
	local body = part({ Name = "Body", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2.2, 2.4, 2.4), CFrame = cf * CFrame.new(0, 1.7, 0) * UPRIGHT, Color = hex("#9AA5B1"), Material = Enum.Material.SmoothPlastic, CanCollide = false })
	body.Parent = model
	part({ Name = "Belly", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.5, 2.5, 2.5), CFrame = cf * CFrame.new(0, 1.6, 0) * UPRIGHT, Color = hex("#F2C14E"), Material = Enum.Material.Fabric, CanCollide = false }).Parent = model
	local head = pompom("Head", cf * CFrame.new(0, 3.35, 0), Vector3.new(2, 1.6, 1.8), hex("#C9D1D9"))
	head.Material = Enum.Material.SmoothPlastic
	head.Parent = model
	part({ Name = "Visor", Size = Vector3.new(1.4, 0.6, 0.2), CFrame = cf * CFrame.new(0, 3.4, 0.82), Color = hex("#22262E"), Material = Enum.Material.Glass, CanCollide = false }).Parent = model
	local eye = part({ Name = "Eye", Shape = Enum.PartType.Ball, Size = Vector3.new(0.36, 0.36, 0.36), CFrame = cf * CFrame.new(-0.3, 3.4, 0.9), Color = hex("#5CF2C4"), Material = Enum.Material.Neon, CanCollide = false })
	eye.Parent = model
	local eye2 = eye:Clone()
	eye2.CFrame = cf * CFrame.new(0.3, 3.4, 0.9)
	eye2.Parent = model
	part({ Name = "Antenna", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 0.12, 0.12), CFrame = cf * CFrame.new(0, 4.4, 0) * UPRIGHT, Color = hex("#3C4048"), Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	pompom("AntennaBall", cf * CFrame.new(0, 4.9, 0), Vector3.one * 0.5, hex("#E85D75")).Parent = model
	local wheel = part({ Name = "Wheel", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 1, 1), CFrame = cf * CFrame.new(0, 0.5, 0), Color = hex("#3C4048"), Material = Enum.Material.SmoothPlastic, CanCollide = false })
	wheel.Parent = model
	for side = -1, 1, 2 do
		local arm = part({ Name = "Arm", Size = Vector3.new(0.4, 1.6, 0.4), CFrame = cf * CFrame.new(side * 1.35, 2.0, 0.4) * CFrame.Angles(math.rad(-50), 0, 0), Color = hex("#F2C14E"), Material = Enum.Material.SmoothPlastic, CanCollide = false })
		arm.Parent = model
	end
	model.PrimaryPart = body
	model:SetAttribute("BasePivot", model:GetPivot())
	return model
end

local function buildSpool(plot: Model, cf: CFrame, vip: boolean)
	local existing = plot:FindFirstChild("Spool")
	if existing then
		existing:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "Spool"
	local frameColor = if vip then hex("#F2C14E") else hex("#8B5A2B")
	local material = if vip then Enum.Material.Metal else Enum.Material.Wood
	local trim = if vip then hex("#FFF1C1") else hex("#5E3A1C")
	part({ Name = "Base", Size = Vector3.new(8.4, 1, 5.4), CFrame = cf * CFrame.new(0, 0.6, 0), Color = frameColor, Material = material }).Parent = model
	part({ Name = "BaseTrim", Size = Vector3.new(8.8, 0.3, 5.8), CFrame = cf * CFrame.new(0, 0.15, 0), Color = trim, Material = material }).Parent = model
	for sx = -1, 1, 2 do
		for sz = -1, 1, 2 do
			pompom("Foot", cf * CFrame.new(sx * 3.7, 0.2, sz * 2.2), Vector3.new(1, 0.5, 1), trim).Parent = model
		end
	end
	for side = -1, 1, 2 do
		-- A-frame legs either side of the reel.
		for lean = -1, 1, 2 do
			part({ Name = "Post", Size = Vector3.new(0.6, 6.2, 0.6), CFrame = cf * CFrame.new(side * 3.6, 3.9, lean * 0.9) * CFrame.Angles(math.rad(lean * 9), 0, 0), Color = frameColor, Material = material, CanCollide = false }).Parent = model
		end
		part({ Name = "Hub", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.9, 1.1, 1.1), CFrame = cf * CFrame.new(side * 3.6, 6, 0), Color = trim, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	end
	-- Yarn guide: a little arm and eyelet the incoming thread passes through.
	part({ Name = "GuideArm", Size = Vector3.new(0.3, 3.4, 0.3), CFrame = cf * CFrame.new(-3.1, 2.4, 2.6) * CFrame.Angles(math.rad(-20), 0, 0), Color = trim, Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	part({ Name = "GuideEye", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.2, 0.7, 0.7), CFrame = cf * CFrame.new(-3.1, 4, 3.2) * CFrame.Angles(0, math.pi / 2, 0), Color = hex("#F2C14E"), Material = Enum.Material.Metal, CanCollide = false }).Parent = model
	local axleCF = cf * CFrame.new(0, 6, 0)
	local spinner = Instance.new("Model")
	spinner.Name = "Reel"
	spinner.Parent = model
	for side = -1, 1, 2 do
		part({ Name = "Flange", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 5.6, 5.6), CFrame = axleCF * CFrame.new(side * 2.6, 0, 0), Color = frameColor, Material = material, CanCollide = false }).Parent = spinner
	end
	part({ Name = "Core", Shape = Enum.PartType.Cylinder, Size = Vector3.new(5, 1.4, 1.4), CFrame = axleCF, Color = hex("#D9C2A3"), Material = Enum.Material.Wood, CanCollide = false }).Parent = spinner
	-- Crank wheel on the outside of the right flange: spokes and a handle so the spin is easy to read.
	local wheelCF = axleCF * CFrame.new(3.05, 0, 0)
	part({ Name = "CrankRim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.25, 3.2, 3.2), CFrame = wheelCF, Color = trim, Material = Enum.Material.Metal, CanCollide = false }).Parent = spinner
	for k = 0, 2 do
		part({ Name = "Spoke", Size = Vector3.new(0.3, 2.9, 0.3), CFrame = wheelCF * CFrame.Angles(k * math.pi / 3, 0, 0) * CFrame.new(0.12, 0, 0), Color = frameColor, Material = material, CanCollide = false }).Parent = spinner
	end
	part({ Name = "Handle", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1, 0.4, 0.4), CFrame = wheelCF * CFrame.new(0.6, 1.25, 0), Color = hex("#E85D75"), Material = Enum.Material.SmoothPlastic, CanCollide = false }).Parent = spinner
	-- The wound yarn: the client grows its diameter with SpoolFill and tints it.
	local yarn = part({ Name = "Yarn", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4.6, 1.6, 1.6), CFrame = axleCF, Color = hex("#E85D75"), Material = Enum.Material.Fabric, CanCollide = false })
	yarn:SetAttribute("MinDiameter", 1.6)
	yarn:SetAttribute("MaxDiameter", 5.2)
	yarn.Parent = spinner
	for _, p in spinner:GetChildren() do
		if p:IsA("BasePart") then
			p:SetAttribute("Base", p.CFrame)
		end
	end
	model.Parent = plot
end

function WorkstationService.getPlot(player: Player): Model?
	return byPlayer[player]
end

function WorkstationService.pedestalPivot(plot: Model): CFrame
	-- Top of the pedestal, rotated so authored fronts (+Z) face the player standing hub-side.
	return WorkstationService.plotCFrame(plot) * CFrame.new(0, 2.9, PEDESTAL_Z) * CFrame.Angles(0, math.pi, 0)
end

function WorkstationService.plotCFrame(plot: Model): CFrame
	return plot:GetAttribute("Origin") :: CFrame
end

function WorkstationService.standCFrame(plot: Model): CFrame
	local origin = WorkstationService.plotCFrame(plot)
	return origin * CFrame.new(0, 3, STAND_Z) * CFrame.Angles(0, math.pi, 0)
end

-- Replaces the displayed knitted object.
function WorkstationService.setObject(plot: Model, objectId: string, progress: number)
	local display = plot:FindFirstChild("Display") :: Folder
	display:ClearAllChildren()
	local model = KnitBuilder.build(objectId, WorkstationService.pedestalPivot(plot))
	if model then
		model.Parent = display
	end
	plot:SetAttribute("ObjectId", objectId)
	plot:SetAttribute("Progress", progress)
	plot:SetAttribute("Serial", ((plot:GetAttribute("Serial") or 0) :: number) + 1)
end

function WorkstationService.refreshEquipment(plot: Model, tier: number)
	local existing = plot:FindFirstChild("Equipment")
	if existing then
		existing:Destroy()
	end
	local origin = WorkstationService.plotCFrame(plot)
	local model = equipmentProp(tier, origin * CFrame.new(-12, 0.4, 4))
	model.Parent = plot
	plot:SetAttribute("Tier", tier)
end

function WorkstationService.refreshBot(plot: Model, owned: boolean)
	local existing = plot:FindFirstChild("BobbinBot")
	if owned and not existing then
		local origin = WorkstationService.plotCFrame(plot)
		bobbinBot(origin * CFrame.new(7, 0.4, 1) * CFrame.Angles(0, math.rad(-45), 0)).Parent = plot
	elseif not owned and existing then
		existing:Destroy()
	end
end

function WorkstationService.refreshSpool(plot: Model, vip: boolean)
	if plot:GetAttribute("Vip") == vip and plot:FindFirstChild("Spool") then
		return
	end
	plot:SetAttribute("Vip", vip)
	local origin = WorkstationService.plotCFrame(plot)
	buildSpool(plot, origin * CFrame.new(13, 0.4, 0), vip)
end

local function setSign(plot: Model, text: string)
	local sign = plot:FindFirstChild("Sign")
	local label = sign and sign:FindFirstChild("Label", true)
	if label then
		(label :: TextLabel).Text = text
	end
end

local function buildPlot(index: number): Model
	local angle = (index - 1) / PLOT_COUNT * math.pi * 2
	local position = Vector3.new(math.sin(angle) * PLOT_RADIUS, 0, math.cos(angle) * PLOT_RADIUS)
	-- Local -Z faces the hub, local +Z points away (where the pedestal is).
	local origin = CFrame.lookAt(position, Vector3.zero) * CFrame.Angles(0, math.pi, 0)

	local plot = Instance.new("Model")
	plot.Name = "Plot" .. index
	plot:SetAttribute("Origin", origin)
	plot:SetAttribute("Owner", 0)
	plot:SetAttribute("Progress", 0)
	plot:SetAttribute("Rate", 0)
	plot:SetAttribute("SpoolFill", 0)
	plot:SetAttribute("Serial", 0)

	local palette = { "#F7D6E0", "#FCE7C8", "#D8F3DC", "#D7E3FC", "#E9D8FD", "#FDE2E4", "#E2F0CB", "#FFF1C1" }
	part({ Name = "Rug", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 46, 46), CFrame = origin * CFrame.new(0, 0.2, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = hex(palette[index]), Material = Enum.Material.Fabric }).Parent = plot
	part({ Name = "RugTrim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.38, 48, 48), CFrame = origin * CFrame.new(0, 0.19, 0) * CFrame.Angles(0, 0, math.pi / 2), Color = hex("#FFFFFF"), Material = Enum.Material.Fabric }).Parent = plot

	-- Layered pedestal: wooden plinth, knitted band, plush cushion with a piped rim.
	local pc = origin * CFrame.new(0, 0, PEDESTAL_Z)
	part({ Name = "Plinth", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.8, 14.6, 14.6), CFrame = pc * CFrame.new(0, 0.6, 0) * UPRIGHT, Color = hex("#8B5A2B"), Material = Enum.Material.Wood }).Parent = plot
	local pedestal = part({ Name = "Pedestal", Shape = Enum.PartType.Cylinder, Size = Vector3.new(1.6, 13, 13), CFrame = pc * CFrame.new(0, 1.6, 0) * UPRIGHT, Color = hex("#FFF6EE"), Material = Enum.Material.Fabric })
	pedestal.Parent = plot
	part({ Name = "PedestalBand", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.6, 13.4, 13.4), CFrame = pc * CFrame.new(0, 2.2, 0) * UPRIGHT, Color = hex("#E85D75"), Material = Enum.Material.Fabric }).Parent = plot
	pompom("Cushion", pc * CFrame.new(0, 2.55, 0), Vector3.new(12.4, 0.9, 12.4), hex(palette[index]):Lerp(hex("#FFFFFF"), 0.35)).Parent = plot
	-- Piped rim: small knitted bobbles around the edge of the cushion.
	for k = 1, 20 do
		local a = k / 20 * math.pi * 2
		pompom("Bobble", pc * CFrame.new(math.cos(a) * 6.4, 2.45, math.sin(a) * 6.4), Vector3.one * 0.7, if k % 2 == 0 then hex("#E85D75") else hex("#FFF6EE")).Parent = plot
	end

	-- Cosy decor: a yarn basket with knitting needles and a warm floor lamp.
	local basketCF = origin * CFrame.new(-14, 0, 15)
	part({ Name = "Basket", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2.2, 4, 4), CFrame = basketCF * CFrame.new(0, 1.1, 0) * UPRIGHT, Color = hex("#C68B59"), Material = Enum.Material.Wood }).Parent = plot
	part({ Name = "BasketRim", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.35, 4.3, 4.3), CFrame = basketCF * CFrame.new(0, 2.2, 0) * UPRIGHT, Color = hex("#8B5A2B"), Material = Enum.Material.Wood }).Parent = plot
	yarnBall(plot, basketCF * CFrame.new(-0.7, 2.6, 0.3), 1.7, hex("#4F8FE8"))
	yarnBall(plot, basketCF * CFrame.new(0.8, 2.5, -0.4), 1.5, hex("#F2C14E"))
	yarnBall(plot, basketCF * CFrame.new(0.1, 2.9, 0.9), 1.3, hex("#8FD694"))
	for k = -1, 1, 2 do
		part({ Name = "Needle", Shape = Enum.PartType.Cylinder, Size = Vector3.new(4, 0.16, 0.16), CFrame = basketCF * CFrame.new(k * 0.4, 3.6, -0.5) * CFrame.Angles(0, 0, math.pi / 2 + k * 0.35), Color = hex("#D9D9D9"), Material = Enum.Material.Metal, CanCollide = false }).Parent = plot
		pompom("NeedleCap", basketCF * CFrame.new(k * 0.4 - k * 0.68, 5.45, -0.5), Vector3.one * 0.4, hex("#E85D75")).Parent = plot
	end
	local lampCF = origin * CFrame.new(11, 0, 15)
	part({ Name = "LampFoot", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.4, 2.4, 2.4), CFrame = lampCF * CFrame.new(0, 0.2, 0) * UPRIGHT, Color = hex("#5E3A1C"), Material = Enum.Material.Wood }).Parent = plot
	part({ Name = "LampPole", Shape = Enum.PartType.Cylinder, Size = Vector3.new(9, 0.35, 0.35), CFrame = lampCF * CFrame.new(0, 4.7, 0) * UPRIGHT, Color = hex("#5E3A1C"), Material = Enum.Material.Wood }).Parent = plot
	local shade = part({ Name = "LampShade", Shape = Enum.PartType.Cylinder, Size = Vector3.new(2, 3, 3), CFrame = lampCF * CFrame.new(0, 9.4, 0) * UPRIGHT, Color = hex("#FFE3B3"), Material = Enum.Material.Fabric, CanCollide = false, Transparency = 0.15 })
	shade.Parent = plot
	local bulb = Instance.new("PointLight")
	bulb.Color = hex("#FFCF99")
	bulb.Brightness = 1.4
	bulb.Range = 18
	bulb.Shadows = false
	bulb.Parent = shade
	-- Turntable glow under the object.
	local glow = part({ Name = "Glow", Shape = Enum.PartType.Cylinder, Size = Vector3.new(0.08, 10, 10), CFrame = origin * CFrame.new(0, 3.02, PEDESTAL_Z) * CFrame.Angles(0, 0, math.pi / 2), Color = hex("#FFE3F1"), Material = Enum.Material.Neon, CanCollide = false, Transparency = 0.5 })
	glow.Parent = plot

	local sign = part({ Name = "Sign", Size = Vector3.new(14, 3.2, 0.6), CFrame = origin * CFrame.new(0, 2.2, -21) * CFrame.Angles(math.rad(12), 0, 0), Color = hex("#8B5A2B"), Material = Enum.Material.Wood })
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 30
	gui.Parent = sign
	local label = Instance.new("TextLabel")
	label.Name = "Label"
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Font = Enum.Font.FredokaOne
	label.TextScaled = true
	label.TextColor3 = hex("#FFF6EE")
	label.Text = "Free Workstation"
	label.Parent = gui
	sign.Parent = plot

	local display = Instance.new("Folder")
	display.Name = "Display"
	display.Parent = plot

	plot.Parent = plotsFolder
	WorkstationService.refreshEquipment(plot, 1)
	WorkstationService.refreshSpool(plot, false)
	return plot
end

local function claim(rt: Runtime): Model?
	for _, plot in plots do
		if not owners[plot] then
			owners[plot] = rt.player
			byPlayer[rt.player] = plot
			plot:SetAttribute("Owner", rt.player.UserId)
			plot:SetAttribute("OwnerName", rt.player.DisplayName)
			rt.player:SetAttribute("Plot", plot.Name)
			setSign(plot, rt.player.DisplayName .. "'s Workstation")
			local p = rt.profile
			WorkstationService.refreshEquipment(plot, p.tier)
			WorkstationService.refreshSpool(plot, rt.passes.vipSpool == true)
			WorkstationService.refreshBot(plot, (p.automation.bobbin or 0) > 0)
			WorkstationService.setObject(plot, p.currentObject, p.currentProgress)
			return plot
		end
	end
	warn("[Workstation] no free plot for " .. rt.player.Name)
	return nil
end

local function release(player: Player)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	byPlayer[player] = nil
	owners[plot] = nil
	plot:SetAttribute("Owner", 0)
	plot:SetAttribute("OwnerName", "")
	plot:SetAttribute("Rate", 0)
	plot:SetAttribute("Pulling", false)
	plot:SetAttribute("BotActive", false)
	setSign(plot, "Free Workstation")
	local display = plot:FindFirstChild("Display")
	if display then
		display:ClearAllChildren()
	end
	WorkstationService.refreshBot(plot, false)
	WorkstationService.refreshEquipment(plot, 1)
	WorkstationService.refreshSpool(plot, false)
end

local function placeCharacter(player: Player, character: Model)
	local plot = byPlayer[player]
	if not plot then
		return
	end
	local root = character:WaitForChild("HumanoidRootPart", 10)
	if root then
		task.wait() -- let the default spawn finish first
		character:PivotTo(WorkstationService.standCFrame(plot))
	end
end

function WorkstationService.init()
	buildLighting()
	local world = Instance.new("Folder")
	world.Name = "World"
	world.Parent = Workspace
	buildHub(world)
	plotsFolder = Instance.new("Folder")
	plotsFolder.Name = "Plots"
	plotsFolder.Parent = Workspace
	for i = 1, PLOT_COUNT do
		table.insert(plots, buildPlot(i))
	end
	-- Max players should match PLOT_COUNT in the place settings.
end

function WorkstationService.start()
	PlayerService.onReady(function(rt: Runtime)
		local plot = claim(rt)
		if not plot then
			return
		end
		rt.player.CharacterAdded:Connect(function(character)
			placeCharacter(rt.player, character)
		end)
		if rt.player.Character then
			placeCharacter(rt.player, rt.player.Character)
		end
	end)
	Players.PlayerRemoving:Connect(release)
end

return WorkstationService
