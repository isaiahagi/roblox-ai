--!strict
-- Client-side presentation of every workstation. Purely cosmetic: the server owns progress.
--
-- For each plot this animates:
--   * the knitted object: completed rows vanish, the current row shrinks from the top while a
--     loose thread walks around it, decorations pop off with their row, the whole object
--     wobbles gently while being pulled and springs in when it first appears;
--   * the thread: a curved Beam from the exit point to the spool, with yarn "beads" sliding
--     along it and fluff particles at the exit point;
--   * the spool: spins with the pull rate and its wound yarn grows with SpoolFill;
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

local BEADS = 6
local SPAWN_TIME = 0.7
local VIEW_DISTANCE = 260 -- plots further than this from the camera skip per-frame work

type RowPart = {
	part: BasePart,
	baseOffset: CFrame,
	baseSize: Vector3,
	axis: string,
	isDeco: boolean,
}

type View = {
	plot: Model,
	serial: number,
	model: Model?,
	object: KnitObject.KnitObject?,
	stages: { { RowPart } },
	allParts: { RowPart },
	hiddenUpTo: number, -- stages < this are hidden
	display: number,
	lastAttr: number,
	lastAttrTime: number,
	spawnStart: number,
	completing: boolean,
	wobble: number,
	pullBlend: number,
	threadColor: Color3,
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
	yarn: BasePart?,
	yarnColor: Color3,
	-- equipment / bot
	spinners: { { model: Model, base: CFrame, speed: number, axis: string, angle: number } },
	bot: Model?,
	botBase: CFrame,
	glow: BasePart?,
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

local function backOut(t: number): number
	local c1, c3 = 1.70158, 2.70158
	local x = t - 1
	return 1 + c3 * x * x * x + c1 * x * x
end

---------------------------------------------------------------- effects

local function burst(position: Vector3, color: Color3, count: number, size: number)
	local holder = Instance.new("Part")
	holder.Anchored = true
	holder.CanCollide = false
	holder.CanQuery = false
	holder.CanTouch = false
	holder.Transparency = 1
	holder.Size = Vector3.new(0.2, 0.2, 0.2)
	holder.Position = position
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

---------------------------------------------------------------- object

local function collectObject(view: View)
	table.clear(view.stages)
	table.clear(view.allParts)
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
	if view.highlight then
		view.highlight.Adornee = model
	end
end

-- Places a row given a shrink factor (1 = whole, 0 = gone) relative to `pivot`.
local function rowCFrameAndSize(row: RowPart, pivot: CFrame, shrink: number, scale: number): (CFrame, Vector3)
	local offset = row.baseOffset
	local size = row.baseSize
	if scale ~= 1 then
		offset = CFrame.new(offset.Position * scale) * offset.Rotation
		size *= scale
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

local function setHidden(view: View, upTo: number)
	-- Hide every stage below `upTo`, show the rest. Pops a puff for each newly finished row.
	if upTo == view.hiddenUpTo then
		return
	end
	local mine = isMine(view.plot)
	for stage, rows in view.stages do
		local hidden = stage < upTo
		for _, row in rows do
			row.part.Transparency = if hidden then 1 else 0
		end
		if hidden and stage >= view.hiddenUpTo and upTo - view.hiddenUpTo <= 3 then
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
	beam.Segments = 28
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

local function newView(plot: Model): View
	local view: View = {
		plot = plot,
		serial = -1,
		model = nil,
		object = nil,
		stages = {},
		allParts = {},
		hiddenUpTo = 1,
		display = 0,
		lastAttr = 0,
		lastAttrTime = 0,
		spawnStart = 0,
		completing = false,
		wobble = 0,
		pullBlend = 0,
		threadColor = Color3.new(1, 1, 1),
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
		yarn = nil,
		yarnColor = Color3.fromHex("#E85D75"),
		spinners = {},
		bot = nil,
		botBase = CFrame.identity,
		glow = nil,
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
		view.completing = true
		local pivot = pivotOf(plot)
		local height = if view.object then view.object.height else 3
		burst(pivot.Position + Vector3.new(0, height * 0.5, 0), view.threadColor, if isMine(plot) then 60 else 20, 0.9)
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
		view.beam.Transparency = NumberSequence.new(1)
		view.fluff.Rate = 0
		for _, bead in view.beads do
			bead.Transparency = 1
		end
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

	local object = view.object
	local pivot = pivotOf(plot)
	local stageIndex, inner = 1, 0
	if object and view.model and #view.allParts > 0 then
		stageIndex, inner = KnitObject.stageAt(object, view.display)
		if view.completing or view.display >= 0.9999 then
			setHidden(view, #object.stages + 1)
		else
			setHidden(view, stageIndex)
		end

		-- Spawn spring + pulling wobble applied around the pedestal.
		local spawnT = math.clamp((now - view.spawnStart) / SPAWN_TIME, 0, 1)
		local scale = if spawnT < 1 then math.max(0.01, backOut(spawnT)) else 1
		local wob = view.pullBlend * 0.035
		local wobble = CFrame.Angles(math.sin(view.wobble * 1.7) * wob, math.sin(view.wobble * 0.6) * wob * 0.5, math.cos(view.wobble * 1.3) * wob)
		local spin = if spawnT < 1 then CFrame.Angles(0, (1 - spawnT) * 1.5, 0) else CFrame.identity
		local objectPivot = pivot * wobble * spin
		-- Move every row while animating, plus one settle frame afterwards to land exactly.
		local animating = spawnT < 1 or view.pullBlend > 0.01
		local moveAll = animating or view.settle
		view.settle = animating
		local parts: { BasePart } = {}
		local cframes: { CFrame } = {}
		for stage = math.max(stageIndex, 1), #object.stages do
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
					row.part.Transparency = 1
					continue
				end
				local cf, size = rowCFrameAndSize(row, objectPivot, shrink, scale)
				if row.part.Size ~= size then
					row.part.Size = size
				end
				table.insert(parts, row.part)
				table.insert(cframes, cf)
			end
		end
		if #parts > 0 then
			Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end

		-- Thread exit point on the current row.
		local stage = object.stages[stageIndex]
		local exitLocal = KnitObject.threadExit(stage, inner)
		local exitWorld = objectPivot * Vector3.new(exitLocal[1] * scale, exitLocal[2] * scale, exitLocal[3] * scale)
		view.threadColor = Color3.fromHex(stage.color)

		local yarn = view.yarn
		if yarn then
			local radius = yarn.Size.Y * 0.5
			local intake = view.reelAxis.Position + Vector3.new(0, radius, 0)
			local p0, p3 = exitWorld, intake
			local delta = p3 - p0
			local flat = Vector3.new(delta.X, 0, delta.Z)
			local dir = if flat.Magnitude > 0.01 then flat.Unit else Vector3.xAxis
			local up = Vector3.yAxis
			local dist = delta.Magnitude
			local sway = math.sin(now * 5) * 0.15 * view.pullBlend
			local axis0 = (dir + up * (1.0 + sway)).Unit
			local axis1 = (dir - up * 0.5).Unit
			view.att0.WorldCFrame = CFrame.fromMatrix(p0, axis0, axis0:Cross(dir).Magnitude > 0.01 and axis0:Cross(dir).Unit or Vector3.zAxis)
			view.att1.WorldCFrame = CFrame.fromMatrix(p3, axis1, axis1:Cross(dir).Magnitude > 0.01 and axis1:Cross(dir).Unit or Vector3.zAxis)
			local c0 = dist * 0.32
			local c1 = dist * 0.28
			view.beam.CurveSize0 = c0
			view.beam.CurveSize1 = c1
			local width = math.clamp(0.14 + object.scale * 0.05, 0.16, 0.6)
			view.beam.Width0 = width
			view.beam.Width1 = width * 0.8
			local yarnColor = yarn.Color
			view.beam.Color = ColorSequence.new(view.threadColor, yarnColor)
			local alpha = 1 - math.clamp(view.pullBlend * 1.4, 0, 1) * (if view.completing then 0 else 1)
			-- Keep a faint loose thread visible even when idle so players see where to pull.
			alpha = math.min(alpha, if view.completing then 1 else 0.55)
			view.beam.Transparency = NumberSequence.new(alpha)

			-- Yarn beads sliding along the curve.
			local p1 = p0 + axis0 * c0
			local p2 = p3 - axis1 * c1
			view.beadPhase = (view.beadPhase + dt * (0.6 + math.min(rate / threads, 2) * 1.5) * view.pullBlend) % 1
			local beadSize = math.clamp(width * 2.2, 0.35, 1.2)
			for i, bead in view.beads do
				if view.pullBlend < 0.05 or view.completing then
					bead.Transparency = 1
				else
					local t = (view.beadPhase + (i - 1) / BEADS) % 1
					bead.CFrame = CFrame.new(bezier(p0, p1, p2, p3, t))
					bead.Size = Vector3.new(beadSize, beadSize, beadSize)
					bead.Color = view.threadColor:Lerp(yarnColor, t)
					bead.Transparency = 1 - view.pullBlend
				end
			end
			view.fluff.Color = ColorSequence.new(view.threadColor)
			view.fluff.Rate = if pulling and not view.completing then (if mine then 18 else 6) else 0
		end
	else
		view.beam.Transparency = NumberSequence.new(1)
		view.fluff.Rate = 0
		for _, bead in view.beads do
			bead.Transparency = 1
		end
	end

	-- Spool: spin with the pull, grow the wound yarn, tint it towards the incoming colour.
	if view.reel and #view.reelParts > 0 then
		view.reelAngle += dt * (0.4 + view.pullBlend * math.min(2 + rate / threads * 6, 14))
		local axis = view.reelAxis
		local rotation = axis * CFrame.Angles(view.reelAngle, 0, 0) * axis:Inverse()
		local fill = (plot:GetAttribute("SpoolFill") or 0) :: number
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
			yarn.Size = Vector3.new(yarn.Size.X, smooth, smooth)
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
		local bob = if active then math.sin(now * 9) * 0.18 else math.sin(now * 2) * 0.05
		local turn = if active then math.sin(now * 4) * 0.15 else 0
		view.bot:PivotTo(view.botBase * CFrame.new(0, bob, 0) * CFrame.Angles(0, turn, 0))
	end

	if view.glow then
		view.glow.Transparency = 0.75 - view.pullBlend * 0.45 + math.sin(now * 3) * 0.05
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

	-- Local hold feedback: start the wobble the instant the button goes down.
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
