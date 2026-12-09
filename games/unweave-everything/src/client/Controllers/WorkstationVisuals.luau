--!strict
-- Client-side presentation of every workstation. Purely cosmetic: the server owns progress.
--
-- For each plot this animates:
--   * the knitted object: it drops onto the pedestal with a squash-and-stretch landing; the
--     current row shrinks from the top while a loose thread walks around it; finished rows
--     "unzip" (hop, twist and shrink away) instead of vanishing; while pulled the object leans
--     towards the spool and gives a little tug every beat; on completion the remaining rows
--     cascade away top to bottom with a shockwave and confetti;
--   * the thread: a curved Beam from the exit point to the spool. It hangs slack and droops
--     while idle and goes taut and vibrates while pulled. Yarn "beads" slide along it and fluff
--     particles drift off the exit point;
--   * the spool: spins with the pull rate, its wound yarn grows with SpoolFill and wobbles as
--     thread arrives, and it "gulps" (burst + reverse kick) when the spool is sold;
--   * equipment spinners and the Bobbin Bot.
-- The local player's object is predicted ahead of the 10 Hz server updates so it feels instant.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local KnitObject = require(Shared.KnitObject)
local State = require(script.Parent.State)
local InputController = require(script.Parent.InputController)

local player = Players.LocalPlayer

local WorkstationVisuals = {}

local BEADS = 7
local SPAWN_TIME = 0.85
local SPAWN_FALL = 0.38 -- fraction of SPAWN_TIME spent falling; the rest is the landing squash
local SPAWN_HEIGHT = 7
local UNZIP_TIME = 0.26
local CASCADE_STEP = 0.035 -- delay between rows when an object completes
local VIEW_DISTANCE = 260 -- plots further than this from the camera skip per-frame work
local CONFETTI = { "#E85D75", "#F2C14E", "#4F8FE8", "#8FD694", "#B57BFF", "#FF8C42" }

type RowPart = {
	part: BasePart,
	baseOffset: CFrame,
	baseSize: Vector3,
	axis: string,
	isDeco: boolean,
}

type Dying = {
	part: BasePart,
	start: number,
	cf: CFrame,
	size: Vector3,
	spin: number,
	drift: Vector3,
}

type View = {
	plot: Model,
	serial: number,
	model: Model?,
	object: KnitObject.KnitObject?,
	stages: { { RowPart } },
	allParts: { RowPart },
	hiddenUpTo: number, -- stages < this are hidden (or unzipping)
	dying: { Dying },
	display: number,
	lastAttr: number,
	lastAttrTime: number,
	spawnStart: number,
	landed: boolean,
	completing: boolean,
	wobble: number,
	pullBlend: number,
	tug: number,
	threadColor: Color3,
	spoolDir: Vector3,
	-- thread
	att0: Attachment,
	att1: Attachment,
	beam: Beam,
	fluff: ParticleEmitter,
	beads: { BasePart },
	beadPhase: number,
	-- spool
	reel: Model?,
	reelParts: { { part: BasePart, base: CFrame } },
	reelAxis: CFrame,
	reelAngle: number,
	reelKick: number,
	lastFill: number,
	yarn: BasePart?,
	yarnColor: Color3,
	-- equipment / bot
	spinners: { { model: Model, base: CFrame, speed: number, axis: string, angle: number } },
	bot: Model?,
	botBase: CFrame,
	glow: BasePart?,
	glowFlash: number,
	highlight: Highlight?,
	settle: boolean,
	warned: boolean,
}

local views: { [Model]: View } = {}
local effectsFolder: Folder

local function isMine(plot: Model): boolean
	return plot:GetAttribute("Owner") == player.UserId
end

local function pivotOf(plot: Model): CFrame
	local origin = plot:GetAttribute("Origin") :: CFrame
	return origin * CFrame.new(0, 2.9, 8) * CFrame.Angles(0, math.pi, 0)
end

local function easeOutCubic(t: number): number
	local u = 1 - t
	return 1 - u * u * u
end

---------------------------------------------------------------- effects

local function holderAt(position: Vector3): Part
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Position = position
	return holder
end

local function burst(position: Vector3, color: Color3, count: number, size: number)
	local holder = holderAt(position)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	emitter.Color = ColorSequence.new(color, Color3.new(1, 1, 1))
	emitter.LightEmission = 0.4
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, size),
		NumberSequenceKeypoint.new(1, 0),
	})
	emitter.Lifetime = NumberRange.new(0.5, 0.9)
	emitter.Speed = NumberRange.new(6 * size, 14 * size)
	emitter.SpreadAngle = Vector2.new(180, 180)
	emitter.Drag = 4
	emitter.Acceleration = Vector3.new(0, -12, 0)
	emitter.Rate = 0
	emitter.Parent = holder
	holder.Parent = effectsFolder
	emitter:Emit(count)
	task.delay(1.2, function()
		holder:Destroy()
	end)
end

-- Soft puffs of lint that roll outwards along the pedestal when an object lands.
local function dust(position: Vector3, radius: number, count: number)
	local holder = holderAt(position)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = "rbxasset://textures/particles/smoke_main.dds"
	emitter.Color = ColorSequence.new(Color3.fromHex("#FFF6EE"))
	emitter.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0.35),
		NumberSequenceKeypoint.new(1, 1),
	})
	emitter.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, radius * 0.25),
		NumberSequenceKeypoint.new(1, radius * 0.6),
	})
	emitter.Lifetime = NumberRange.new(0.5, 0.8)
	emitter.Speed = NumberRange.new(radius * 2, radius * 3.5)
	emitter.SpreadAngle = Vector2.new(180, 4)
	emitter.EmissionDirection = Enum.NormalId.Top
	emitter.Drag = 5
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-60, 60)
	emitter.Rate = 0
	emitter.Parent = holder
	-- Spread angle around Y: tip the holder so "Top" is horizontal and spin it each emit.
	holder.Parent = effectsFolder
	for i = 1, 6 do
		holder.CFrame = CFrame.new(position) * CFrame.Angles(0, i / 6 * math.pi * 2, 0) * CFrame.Angles(math.pi / 2, 0, 0)
		emitter:Emit(math.max(1, math.floor(count / 6)))
	end
	task.delay(1, function()
		holder:Destroy()
	end)
end

-- Multicolour confetti fountain for completions.
local function confetti(position: Vector3, count: number, power: number)
	local holder = holderAt(position)
	for _, hex in CONFETTI do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Texture = "rbxasset://textures/particles/sparkles_main.dds"
		emitter.Color = ColorSequence.new(Color3.fromHex(hex))
		emitter.LightEmission = 0.25
		emitter.Size = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 0.45 * power),
			NumberSequenceKeypoint.new(0.8, 0.35 * power),
			NumberSequenceKeypoint.new(1, 0),
		})
		emitter.Lifetime = NumberRange.new(1.1, 1.8)
		emitter.Speed = NumberRange.new(14 * power, 26 * power)
		emitter.SpreadAngle = Vector2.new(40, 40)
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Drag = 2.2
		emitter.Acceleration = Vector3.new(0, -22, 0)
		emitter.Rotation = NumberRange.new(0, 360)
		emitter.RotSpeed = NumberRange.new(-300, 300)
		emitter.Rate = 0
		emitter.Parent = holder
		emitter:Emit(math.max(2, math.floor(count / #CONFETTI)))
	end
	holder.Parent = effectsFolder
	task.delay(2.2, function()
		holder:Destroy()
	end)
end

-- A flat neon ring that races outwards across the pedestal and fades.
local function shockwave(cf: CFrame, color: Color3, from: number, to: number)
	local ring = Instance.new("Part")
	ring.Name = "Shockwave"
	ring.Shape = Enum.PartType.Cylinder
	ring.Anchored = true
	ring.CanCollide = false
	ring.CanQuery = false
	ring.CanTouch = false
	ring.CastShadow = false
	ring.Material = Enum.Material.Neon
	ring.Color = color
	ring.Transparency = 0.15
	ring.Size = Vector3.new(0.15, from, from)
	ring.CFrame = cf * CFrame.Angles(0, 0, math.pi / 2)
	ring.Parent = effectsFolder
	local tween = TweenService:Create(ring, TweenInfo.new(0.55, Enum.EasingStyle.Quint, Enum.EasingDirection.Out), {
		Size = Vector3.new(0.05, to, to),
		Transparency = 1,
	})
	tween:Play()
	tween.Completed:Once(function()
		ring:Destroy()
	end)
end

---------------------------------------------------------------- object

local function collectObject(view: View)
	table.clear(view.stages)
	table.clear(view.allParts)
	table.clear(view.dying)
	local display = view.plot:FindFirstChild("Display")
	local model = display and display:FindFirstChildOfClass("Model")
	view.model = model
	view.object = nil
	if not model then
		return
	end
	local objectId = model:GetAttribute("ObjectId")
	view.object = if type(objectId) == "string" then KnitObject.get(objectId) else nil
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			local stage = d:GetAttribute("Stage")
			if type(stage) == "number" then
				local row: RowPart = {
					part = d,
					baseOffset = d:GetAttribute("BaseOffset") :: CFrame,
					baseSize = d:GetAttribute("BaseSize") :: Vector3,
					axis = (d:GetAttribute("Axis") or "Y") :: string,
					isDeco = d:GetAttribute("IsDeco") == true,
				}
				view.stages[stage] = view.stages[stage] or {}
				table.insert(view.stages[stage], row)
				table.insert(view.allParts, row)
			end
		end
	end
	-- Hide the fresh model until the first animated frame places it high above the pedestal.
	if os.clock() - view.spawnStart < SPAWN_TIME then
		for _, row in view.allParts do
			row.part.LocalTransparencyModifier = 1
		end
	end
	if view.highlight then
		view.highlight.Adornee = model
	end
end

-- Places a row relative to `pivot`. `shrink` (1 = whole, 0 = gone) eats the row from the top;
-- `sxz`/`sy` scale the whole object horizontally/vertically about its base (squash and stretch).
local function rowCFrameAndSize(row: RowPart, pivot: CFrame, shrink: number, sxz: number, sy: number): (CFrame, Vector3)
	local offset = row.baseOffset
	local size = row.baseSize
	if sxz ~= 1 or sy ~= 1 then
		local p = offset.Position
		offset = CFrame.new(p.X * sxz, p.Y * sy, p.Z * sxz) * offset.Rotation
		if row.axis == "X" then
			size = Vector3.new(size.X * sy, size.Y * sxz, size.Z * sxz)
		elseif row.isDeco then
			size *= (sxz + sy) * 0.5
		else
			size = Vector3.new(size.X * sxz, size.Y * sy, size.Z * sxz)
		end
	end
	if shrink >= 1 or row.isDeco then
		return pivot * offset, size
	end
	local radial = 1 - (1 - shrink) * 0.12
	if row.axis == "X" then
		local height = size.X * shrink
		local drop = (size.X - height) * 0.5
		return pivot * offset * CFrame.new(-drop, 0, 0), Vector3.new(height, size.Y * radial, size.Z * radial)
	else
		local height = size.Y * shrink
		local drop = (size.Y - height) * 0.5
		return pivot * offset * CFrame.new(0, -drop, 0), Vector3.new(size.X * radial, height, size.Z * radial)
	end
end

-- Starts the "unzip" of one finished row: it hops up, twists towards the spool and shrinks away.
local function unzipRow(view: View, rows: { RowPart }, delay: number)
	local now = os.clock()
	for i, row in rows do
		local part = row.part
		if part.Transparency >= 1 then
			continue
		end
		table.insert(view.dying, {
			part = part,
			start = now + delay,
			cf = part.CFrame,
			size = part.Size,
			spin = (if i % 2 == 0 then 1 else -1) * (1.6 + (i % 3) * 0.4),
			drift = view.spoolDir * (1.2 + (i % 4) * 0.25),
		})
	end
end

local function setHidden(view: View, upTo: number, cascade: boolean)
	-- Rows below `upTo` unzip away; rows from `upTo` up are shown. Pops a puff per finished row.
	if upTo == view.hiddenUpTo then
		return
	end
	local mine = isMine(view.plot)
	if upTo < view.hiddenUpTo then
		-- Server corrected us backwards (Re-Spin, reset): restore instantly.
		table.clear(view.dying)
		for stage, rows in view.stages do
			if stage >= upTo then
				for _, row in rows do
					row.part.Transparency = 0
				end
			end
		end
		view.hiddenUpTo = upTo
		view.settle = true
		return
	end
	if not view.landed then
		-- Joining an object part-way through (or before it lands): hide finished rows instantly.
		for stage = view.hiddenUpTo, upTo - 1 do
			local rows = view.stages[stage]
			if rows then
				for _, row in rows do
					row.part.Transparency = 1
				end
			end
		end
		view.hiddenUpTo = upTo
		return
	end
	local burstBudget = 3
	for stage = view.hiddenUpTo, upTo - 1 do
		local rows = view.stages[stage]
		if not rows then
			continue
		end
		local delay = if cascade then (stage - view.hiddenUpTo) * CASCADE_STEP else 0
		unzipRow(view, rows, delay)
		if not cascade and burstBudget > 0 then
			burstBudget -= 1
			local first = rows[1]
			if first then
				burst(first.part.Position, first.part.Color, if mine then 10 else 4, 0.35)
			end
			if mine then
				State.emit("RowPopped", stage)
			end
		end
	end
	view.hiddenUpTo = upTo
end

local function updateDying(view: View, now: number, parts: { BasePart }, cframes: { CFrame })
	local i = 1
	while i <= #view.dying do
		local d = view.dying[i]
		local t = (now - d.start) / UNZIP_TIME
		if t < 0 then
			i += 1
			continue
		end
		if t >= 1 or not d.part.Parent then
			d.part.Transparency = 1
			d.part.LocalTransparencyModifier = 0
			view.dying[i] = view.dying[#view.dying]
			view.dying[#view.dying] = nil
			continue
		end
		local e = easeOutCubic(t)
		local hop = math.sin(t * math.pi) * 0.9 + e * 0.6
		local shrink = 1 - t * t
		local pos = d.cf.Position + Vector3.new(0, hop, 0) + d.drift * e
		d.part.Size = d.size * math.max(0.02, shrink)
		d.part.LocalTransparencyModifier = math.max(0, (t - 0.55) / 0.45)
		table.insert(parts, d.part)
		table.insert(cframes, CFrame.new(pos) * CFrame.Angles(0, d.spin * e, 0) * d.cf.Rotation)
		i += 1
	end
end

---------------------------------------------------------------- thread

local function makeThread(view: View)
	local terrain = Workspace.Terrain
	view.att0 = Instance.new("Attachment")
	view.att0.Name = "ThreadExit"
	view.att0.Parent = terrain
	view.att1 = Instance.new("Attachment")
	view.att1.Name = "ThreadSpool"
	view.att1.Parent = terrain

	local beam = Instance.new("Beam")
	beam.Attachment0 = view.att0
	beam.Attachment1 = view.att1
	beam.Segments = 32
	beam.Width0 = 0.22
	beam.Width1 = 0.22
	beam.FaceCamera = true
	beam.LightInfluence = 0.6
	beam.LightEmission = 0.15
	beam.Transparency = NumberSequence.new(1)
	beam.Parent = terrain
	view.beam = beam

	local fluff = Instance.new("ParticleEmitter")
	fluff.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	fluff.Rate = 0
	fluff.Lifetime = NumberRange.new(0.4, 0.8)
	fluff.Speed = NumberRange.new(1.5, 4)
	fluff.SpreadAngle = Vector2.new(80, 80)
	fluff.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.25), NumberSequenceKeypoint.new(1, 0) })
	fluff.Drag = 3
	fluff.Acceleration = Vector3.new(0, -4, 0)
	fluff.LightEmission = 0.3
	fluff.Rotation = NumberRange.new(0, 360)
	fluff.RotSpeed = NumberRange.new(-120, 120)
	fluff.Parent = view.att0
	view.fluff = fluff

	for i = 1, BEADS do
		local bead = Instance.new("Part")
		bead.Name = "Bead"
		bead.Shape = Enum.PartType.Ball
		bead.Size = Vector3.new(0.45, 0.45, 0.45)
		bead.Material = Enum.Material.Fabric
		bead.Anchored = true
		bead.CanCollide = false
		bead.CanQuery = false
		bead.CanTouch = false
		bead.CastShadow = false
		bead.Transparency = 1
		bead.Parent = effectsFolder
		view.beads[i] = bead
	end
end

local function bezier(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local u = 1 - t
	return p0 * (u * u * u) + p1 * (3 * u * u * t) + p2 * (3 * u * t * t) + p3 * (t * t * t)
end

local function axisFrame(position: Vector3, axis: Vector3, side: Vector3): CFrame
	local c = axis:Cross(side)
	return CFrame.fromMatrix(position, axis, if c.Magnitude > 0.01 then c.Unit else Vector3.zAxis)
end

---------------------------------------------------------------- spool, equipment, bot

local function collectFixtures(view: View)
	local plot = view.plot
	local spool = plot:FindFirstChild("Spool")
	local reel = spool and spool:FindFirstChild("Reel") :: Model?
	view.reel = reel
	table.clear(view.reelParts)
	view.yarn = nil
	if reel then
		local core = reel:FindFirstChild("Core") :: BasePart?
		view.reelAxis = if core then (core:GetAttribute("Base") or core.CFrame) :: CFrame else CFrame.identity
		for _, p in reel:GetChildren() do
			if p:IsA("BasePart") then
				table.insert(view.reelParts, { part = p, base = (p:GetAttribute("Base") or p.CFrame) :: CFrame })
			end
		end
		view.yarn = reel:FindFirstChild("Yarn") :: BasePart?
		local flat = (view.reelAxis.Position - pivotOf(plot).Position) * Vector3.new(1, 0, 1)
		view.spoolDir = if flat.Magnitude > 0.01 then flat.Unit else Vector3.xAxis
	end

	table.clear(view.spinners)
	local equipment = plot:FindFirstChild("Equipment")
	if equipment then
		for _, child in equipment:GetChildren() do
			if child:IsA("Model") and child:GetAttribute("SpinSpeed") then
				table.insert(view.spinners, {
					model = child,
					base = (child:GetAttribute("BasePivot") or child:GetPivot()) :: CFrame,
					speed = child:GetAttribute("SpinSpeed") :: number,
					axis = (child:GetAttribute("SpinAxis") or "Y") :: string,
					angle = 0,
				})
			end
		end
	end

	local bot = plot:FindFirstChild("BobbinBot") :: Model?
	view.bot = bot
	if bot then
		view.botBase = (bot:GetAttribute("BasePivot") or bot:GetPivot()) :: CFrame
	end
	view.glow = plot:FindFirstChild("Glow") :: BasePart?
end

---------------------------------------------------------------- per-view lifecycle

local function onCompleted(view: View)
	local plot = view.plot
	local object = view.object
	view.completing = true
	local mine = isMine(plot)
	local pivot = pivotOf(plot)
	local height = if object then object.height else 3
	local stageCount = if object then #object.stages else 0
	-- Remaining rows cascade off top to bottom.
	setHidden(view, stageCount + 1, true)
	view.glowFlash = 1
	burst(pivot.Position + Vector3.new(0, height * 0.5, 0), view.threadColor, if mine then 50 else 16, 0.9)
	local radius = if object then math.max(4, object.scale * 2.5) else 6
	task.delay(math.min(0.5, stageCount * CASCADE_STEP), function()
		shockwave(pivot * CFrame.new(0, 0.15, 0), view.threadColor:Lerp(Color3.new(1, 1, 1), 0.4), 2, 26 + radius)
		if mine then
			confetti(pivot.Position + Vector3.new(0, 1, 0), 90, 1)
		else
			confetti(pivot.Position + Vector3.new(0, 1, 0), 30, 0.8)
		end
	end)
end

local function newView(plot: Model): View
	local view: View = {
		plot = plot,
		serial = -1,
		model = nil,
		object = nil,
		stages = {},
		allParts = {},
		hiddenUpTo = 1,
		dying = {},
		display = 0,
		lastAttr = 0,
		lastAttrTime = 0,
		spawnStart = 0,
		landed = true,
		completing = false,
		wobble = 0,
		pullBlend = 0,
		tug = 0,
		threadColor = Color3.new(1, 1, 1),
		spoolDir = Vector3.xAxis,
		att0 = nil :: any,
		att1 = nil :: any,
		beam = nil :: any,
		fluff = nil :: any,
		beads = {},
		beadPhase = 0,
		reel = nil,
		reelParts = {},
		reelAxis = CFrame.identity,
		reelAngle = 0,
		reelKick = 0,
		lastFill = 0,
		yarn = nil,
		yarnColor = Color3.fromHex("#E85D75"),
		spinners = {},
		bot = nil,
		botBase = CFrame.identity,
		glow = nil,
		glowFlash = 0,
		highlight = nil,
		settle = false,
		warned = false,
	}
	makeThread(view)

	local function onSerial()
		local serial = (plot:GetAttribute("Serial") or 0) :: number
		if serial == view.serial then
			return
		end
		view.serial = serial
		view.display = (plot:GetAttribute("Progress") or 0) :: number
		view.lastAttr = view.display
		view.hiddenUpTo = 1
		view.completing = false
		view.spawnStart = os.clock()
		view.landed = false
		-- The model arrives with or slightly after the attribute; collect on the next frames.
		task.defer(collectObject, view)
	end
	plot:GetAttributeChangedSignal("Serial"):Connect(onSerial)
	plot:GetAttributeChangedSignal("Progress"):Connect(function()
		view.lastAttr = (plot:GetAttribute("Progress") or 0) :: number
		view.lastAttrTime = os.clock()
	end)
	plot:GetAttributeChangedSignal("CompletedSerial"):Connect(function()
		if plot:GetAttribute("CompletedSerial") ~= view.serial or view.completing then
			return
		end
		onCompleted(view)
	end)
	local display = plot:WaitForChild("Display")
	display.ChildAdded:Connect(function()
		task.defer(collectObject, view)
	end)
	plot.ChildAdded:Connect(function()
		task.defer(collectFixtures, view)
	end)
	plot.ChildRemoved:Connect(function()
		task.defer(collectFixtures, view)
	end)
	local function refreshHighlight()
		if view.highlight then
			view.highlight:Destroy()
			view.highlight = nil
		end
		if isMine(plot) then
			local highlight = Instance.new("Highlight")
			highlight.FillTransparency = 1
			highlight.OutlineColor = Color3.new(1, 1, 1)
			highlight.OutlineTransparency = 1
			highlight.DepthMode = Enum.HighlightDepthMode.Occluded
			highlight.Adornee = view.model
			highlight.Parent = effectsFolder
			view.highlight = highlight
		end
	end
	plot:GetAttributeChangedSignal("Owner"):Connect(refreshHighlight)
	onSerial()
	collectFixtures(view)
	refreshHighlight()
	return view
end

local function hideThread(view: View)
	view.beam.Transparency = NumberSequence.new(1)
	view.fluff.Rate = 0
	for _, bead in view.beads do
		bead.Transparency = 1
	end
end

-- Returns horizontal/vertical scale and the extra drop height for the spawn animation.
local function spawnPose(t: number): (number, number, number)
	if t >= 1 then
		return 1, 1, 0
	end
	if t < SPAWN_FALL then
		-- Falling: accelerate down, stretched tall and thin, growing in from 60% size.
		local f = t / SPAWN_FALL
		local grow = 0.6 + 0.4 * f
		return grow * 0.88, grow * 1.18, SPAWN_HEIGHT * (1 - f * f)
	end
	-- Landing: a damped squash-and-stretch wobble.
	local l = (t - SPAWN_FALL) / (1 - SPAWN_FALL)
	local amount = -0.26 * math.exp(-4.5 * l) * math.cos(l * math.pi * 3.2)
	return 1 - amount * 0.55, 1 + amount, 0
end

local function updateView(view: View, dt: number, now: number, camPos: Vector3)
	local plot = view.plot
	local origin = plot:GetAttribute("Origin") :: CFrame
	local owned = (plot:GetAttribute("Owner") or 0) ~= 0
	local far = (origin.Position - camPos).Magnitude > VIEW_DISTANCE
	local mine = isMine(plot)
	local rate = (plot:GetAttribute("Rate") or 0) :: number
	local pulling = rate > 0
	local threads = math.max(1, (plot:GetAttribute("ThreadsTotal") or 1) :: number)

	if not owned or far then
		hideThread(view)
		return
	end

	-- Progress: smooth towards the server value, predicting ahead for the local player.
	local target = view.lastAttr
	if pulling and not view.completing then
		local ahead = (now - view.lastAttrTime) * rate / threads
		target = math.min(1, view.lastAttr + math.min(ahead, rate / threads * 0.3))
	end
	if view.completing then
		target = 1
	end
	if target < view.display - 0.05 then
		view.display = target -- server corrected us (e.g. Re-Spin); snap
	else
		view.display += (math.max(target, view.display) - view.display) * (1 - math.exp(-14 * dt))
	end

	view.pullBlend += ((if pulling then 1 else 0) - view.pullBlend) * (1 - math.exp(-8 * dt))
	view.wobble += dt * (6 + rate * 0.02)
	-- A "tug" every beat while pulling: sharp in, soft release.
	local beat = (view.wobble * 0.5) % 1
	view.tug = if beat < 0.15 then beat / 0.15 else math.max(0, 1 - (beat - 0.15) / 0.5)

	local object = view.object
	local pivot = pivotOf(plot)
	local stageIndex, inner = 1, 0
	local movedParts: { BasePart } = {}
	local movedCFrames: { CFrame } = {}
	if object and view.model and #view.allParts > 0 then
		stageIndex, inner = KnitObject.stageAt(object, view.display)
		if not view.completing then
			setHidden(view, if view.display >= 0.9999 then #object.stages + 1 else stageIndex, false)
		end

		-- Spawn drop + landing squash, then pull squash/lean, all about the pedestal.
		local spawnT = math.clamp((now - view.spawnStart) / SPAWN_TIME, 0, 1)
		local sxz, sy, lift = spawnPose(spawnT)
		if not view.landed and spawnT >= SPAWN_FALL then
			view.landed = true
			local footprint = math.max(2, object.scale * 2)
			dust(pivot.Position + Vector3.new(0, 0.2, 0), footprint, if mine then 24 else 10)
			view.glowFlash = math.max(view.glowFlash, 0.5)
			if mine then
				State.emit("ObjectLanded")
			end
		end
		local squash = view.tug * view.pullBlend * 0.045
		sy *= 1 - squash
		sxz *= 1 + squash * 0.5
		local leanAxis = pivot:VectorToObjectSpace(Vector3.yAxis:Cross(view.spoolDir))
		local leanAngle = view.pullBlend * (0.035 + view.tug * 0.04)
		local lean = if leanAxis.Magnitude > 0.01 then CFrame.fromAxisAngle(leanAxis.Unit, leanAngle) else CFrame.identity
		local wob = view.pullBlend * 0.02
		local wobble = CFrame.Angles(math.sin(view.wobble * 1.7) * wob, 0, math.cos(view.wobble * 1.3) * wob)
		local spin = if spawnT < 1 then CFrame.Angles(0, (1 - easeOutCubic(spawnT)) * 2.2, 0) else CFrame.identity
		local objectPivot = pivot * CFrame.new(0, lift, 0) * lean * wobble * spin
		-- Move every row while animating, plus one settle frame afterwards to land exactly.
		local animating = spawnT < 1 or view.pullBlend > 0.01
		local moveAll = animating or view.settle
		view.settle = animating
		local firstVisible = if view.completing then #object.stages + 1 else math.max(stageIndex, 1)
		for stage = firstVisible, #object.stages do
			local rows = view.stages[stage]
			if not rows then
				continue
			end
			if stage ~= stageIndex and not moveAll then
				continue
			end
			local shrink = if stage == stageIndex then 1 - inner * 0.94 else 1
			for _, row in rows do
				if row.isDeco and stage == stageIndex and inner > 0.35 then
					if row.part.Transparency < 1 then
						-- Decorations pop off with a little burst instead of blinking out.
						burst(row.part.Position, row.part.Color, if mine then 6 else 2, 0.25)
						row.part.Transparency = 1
					end
					continue
				end
				local cf, size = rowCFrameAndSize(row, objectPivot, shrink, sxz, sy)
				if row.part.Size ~= size then
					row.part.Size = size
				end
				if row.part.LocalTransparencyModifier ~= 0 then
					row.part.LocalTransparencyModifier = 0
				end
				table.insert(movedParts, row.part)
				table.insert(movedCFrames, cf)
			end
		end

		-- Thread exit point on the current row.
		local stage = object.stages[math.min(stageIndex, #object.stages)]
		local exitLocal = KnitObject.threadExit(stage, inner)
		local exitWorld = objectPivot * Vector3.new(exitLocal[1] * sxz, exitLocal[2] * sy, exitLocal[3] * sxz)
		view.threadColor = Color3.fromHex(stage.color)

		local yarn = view.yarn
		if yarn and spawnT >= SPAWN_FALL then
			local radius = yarn.Size.Y * 0.5
			local intake = view.reelAxis.Position + Vector3.new(0, radius, 0)
			local p0, p3 = exitWorld, intake
			local delta = p3 - p0
			local flat = Vector3.new(delta.X, 0, delta.Z)
			local dir = if flat.Magnitude > 0.01 then flat.Unit else Vector3.xAxis
			local up = Vector3.yAxis
			local dist = delta.Magnitude
			local blend = view.pullBlend
			-- Slack: the thread leaves the object sideways and sags into a deep droop.
			-- Taut: it leaves upwards in a tight arc and vibrates with the pull.
			local buzz = math.sin(now * 47) * 0.06 * blend + math.sin(now * 5) * 0.1 * blend
			local slack0 = (dir * 0.6 - up * 0.8).Unit
			local taut0 = (dir + up * (1 + buzz)).Unit
			local axis0 = slack0:Lerp(taut0, blend).Unit
			local axis1 = (dir - up * (0.9 - 0.45 * blend)).Unit
			view.att0.WorldCFrame = axisFrame(p0, axis0, dir)
			view.att1.WorldCFrame = axisFrame(p3, axis1, dir)
			local c0 = dist * (0.42 - 0.12 * blend) * (1 + view.tug * blend * 0.05)
			local c1 = dist * (0.36 - 0.1 * blend)
			view.beam.CurveSize0 = c0
			view.beam.CurveSize1 = c1
			local width = math.clamp(0.14 + object.scale * 0.05, 0.16, 0.6)
			view.beam.Width0 = width
			view.beam.Width1 = width * 0.8
			local yarnColor = yarn.Color
			view.beam.Color = ColorSequence.new(view.threadColor, yarnColor)
			-- Keep a faint loose thread visible even when idle so players see where to pull.
			local alpha = if view.completing then 1 else 0.5 - blend * 0.5
			view.beam.Transparency = NumberSequence.new(alpha)

			-- Yarn beads sliding along the curve, bunching up slightly near the spool.
			local p1 = p0 + axis0 * c0
			local p2 = p3 - axis1 * c1
			view.beadPhase = (view.beadPhase + dt * (0.6 + math.min(rate / threads, 2) * 1.5) * blend) % 1
			local beadSize = math.clamp(width * 2.2, 0.35, 1.2)
			for i, bead in view.beads do
				if blend < 0.05 or view.completing then
					bead.Transparency = 1
				else
					local t = (view.beadPhase + (i - 1) / BEADS) % 1
					local eased = t * t * (3 - 2 * t) * 0.35 + t * 0.65
					local s = beadSize * (0.75 + 0.25 * math.sin(t * math.pi))
					bead.CFrame = CFrame.new(bezier(p0, p1, p2, p3, eased))
					bead.Size = Vector3.new(s, s, s)
					bead.Color = view.threadColor:Lerp(yarnColor, t)
					bead.Transparency = 1 - blend
				end
			end
			view.fluff.Color = ColorSequence.new(view.threadColor)
			view.fluff.Rate = if pulling and not view.completing then (if mine then 18 else 6) else 0
		else
			hideThread(view)
		end
	else
		hideThread(view)
	end
	updateDying(view, now, movedParts, movedCFrames)
	if #movedParts > 0 then
		Workspace:BulkMoveTo(movedParts, movedCFrames, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- Spool: spin with the pull, grow the wound yarn, tint it towards the incoming colour.
	if view.reel and #view.reelParts > 0 then
		local fill = (plot:GetAttribute("SpoolFill") or 0) :: number
		if fill < view.lastFill - 0.15 then
			-- Sold: the spool "gulps" its yarn with a golden burst and a reverse kick.
			view.reelKick = -9
			burst(view.reelAxis.Position, Color3.fromHex("#F2C14E"), if mine then 40 else 12, 0.7)
		end
		view.lastFill = fill
		view.reelKick *= math.exp(-3.5 * dt)
		view.reelAngle += dt * (0.4 + view.pullBlend * math.min(2 + rate / threads * 6, 14) + view.reelKick)
		local axis = view.reelAxis
		local rotation = axis * CFrame.Angles(view.reelAngle, 0, 0) * axis:Inverse()
		local yarn = view.yarn
		local parts: { BasePart } = {}
		local cframes: { CFrame } = {}
		for _, entry in view.reelParts do
			table.insert(parts, entry.part)
			table.insert(cframes, rotation * entry.base)
		end
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		if yarn then
			local minD = (yarn:GetAttribute("MinDiameter") or 1.6) :: number
			local maxD = (yarn:GetAttribute("MaxDiameter") or 5.2) :: number
			local diameter = minD + (maxD - minD) * math.sqrt(math.clamp(fill, 0, 1))
			local current = yarn.Size.Y
			local smooth = current + (diameter - current) * (1 - math.exp(-6 * dt))
			-- Thread arriving makes the wound yarn breathe a little.
			local breathe = 1 + math.sin(now * 11) * 0.025 * view.pullBlend
			yarn.Size = Vector3.new(yarn.Size.X, smooth * breathe, smooth * breathe)
			if pulling then
				view.yarnColor = view.yarnColor:Lerp(view.threadColor, 1 - math.exp(-1.5 * dt))
			end
			yarn.Color = view.yarnColor
		end
	end

	-- Equipment spinners turn while anyone (player or bot) is pulling.
	for _, spinner in view.spinners do
		spinner.angle += dt * spinner.speed * (0.25 + view.pullBlend * 1.5)
		local a = spinner.angle
		local rot = if spinner.axis == "X"
			then CFrame.Angles(a, 0, 0)
			elseif spinner.axis == "Z" then CFrame.Angles(0, 0, a)
			else CFrame.Angles(0, a, 0)
		if spinner.model.Parent then
			spinner.model:PivotTo(spinner.base * rot)
		end
	end

	if view.bot and view.bot.Parent then
		local active = plot:GetAttribute("BotActive") == true
		-- Active: bouncy hops in time with its pulls, swivelling towards the object. Idle: breathing.
		local hop = if active then math.abs(math.sin(now * 6)) * 0.35 else math.sin(now * 2) * 0.05
		local squish = if active then 1 - math.abs(math.cos(now * 6)) * 0.06 else 1
		local turn = if active then math.sin(now * 3) * 0.2 else math.sin(now * 0.7) * 0.05
		local tilt = if active then math.sin(now * 6) * 0.06 else 0
		view.bot:PivotTo(view.botBase * CFrame.new(0, hop - (1 - squish), 0) * CFrame.Angles(tilt, turn, 0))
	end

	view.glowFlash = math.max(0, view.glowFlash - dt * 1.6)
	if view.glow then
		view.glow.Transparency = math.clamp(0.75 - view.pullBlend * 0.4 - view.glowFlash * 0.7 + math.sin(now * 3) * 0.05, 0, 1)
	end
	if view.highlight then
		view.highlight.OutlineTransparency = 1 - view.pullBlend * 0.6
	end
end

function WorkstationVisuals.init()
	effectsFolder = Instance.new("Folder")
	effectsFolder.Name = "UnweaveEffects"
	effectsFolder.Parent = Workspace
end

function WorkstationVisuals.start()
	local plots = Workspace:WaitForChild("Plots")
	local function track(plot: Instance)
		if plot:IsA("Model") and not views[plot] then
			task.spawn(function()
				views[plot] = newView(plot)
			end)
		end
	end
	plots.ChildAdded:Connect(track)
	for _, plot in plots:GetChildren() do
		track(plot)
	end

	-- Local hold feedback: start the pull animation the instant the button goes down.
	InputController.holdChanged:Connect(function(holding)
		local name = player:GetAttribute("Plot")
		local plot = if type(name) == "string" then plots:FindFirstChild(name) else nil
		local view = plot and views[plot :: Model]
		if view and holding then
			view.pullBlend = math.max(view.pullBlend, 0.35)
		end
	end)

	-- Camera punch when the local player finishes an object.
	State.on("Completed", function()
		local camera = Workspace.CurrentCamera
		if not camera then
			return
		end
		local base = 70
		camera.FieldOfView = base
		local out = TweenService:Create(camera, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { FieldOfView = base + 6 })
		out:Play()
		out.Completed:Once(function()
			TweenService:Create(camera, TweenInfo.new(0.5, Enum.EasingStyle.Elastic, Enum.EasingDirection.Out), { FieldOfView = base }):Play()
		end)
	end)

	RunService.RenderStepped:Connect(function(dt)
		local camera = Workspace.CurrentCamera
		local camPos = if camera then camera.CFrame.Position else Vector3.zero
		local now = os.clock()
		for _, view in views do
			local ok, err = pcall(updateView :: any, view, dt, now, camPos)
			if not ok and not view.warned then
				view.warned = true -- report once per plot instead of every frame
				warn("[Visuals] " .. tostring(err))
			end
		end
	end)
end

return WorkstationVisuals
