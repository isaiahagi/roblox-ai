--!strict
-- Reward feedback: toasts, celebratory banners, floating numbers that fly to the coin
-- counter, and the three-step first-time tutorial.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Objects = require(Shared.Config.Objects)
local Fibres = require(Shared.Config.Fibres)
local Rarities = require(Shared.Config.Rarities)
local Progression = require(Shared.Config.Progression)

local Controllers = script.Parent.Parent:WaitForChild("Controllers")
local State = require(Controllers.State)
local InputController = require(Controllers.InputController)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)
local Hud = require(script.Parent.Hud)

local Feedback = {}

local root: Frame
local toastStack: Frame
local hud: Hud.Handles
local bannerQueue: { () -> () } = {}
local bannerBusy = false

---------------------------------------------------------------- toasts

local STYLE_COLORS = {
	info = Theme.colors.blue,
	reward = Theme.colors.yellow,
	error = Theme.colors.pink,
	rare = Theme.colors.purple,
	good = Theme.colors.green,
}

function Feedback.toast(message: string, style: string?)
	local color = STYLE_COLORS[style or "info"] or Theme.colors.blue
	local toast = Kit.card({
		Size = UDim2.fromOffset(420, 44),
		BackgroundColor3 = Theme.colors.cream,
		LayoutOrder = -math.floor(os.clock() * 100),
		Parent = toastStack,
	})
	local accent = Kit.new("Frame", { Size = UDim2.new(0, 10, 1, 0), BackgroundColor3 = color, Parent = toast })
	Kit.corner().Parent = accent
	Kit.label({ Text = message, Size = UDim2.new(1, -30, 0.7, 0), Position = UDim2.new(0, 20, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.colors.ink, Stroke = false, Parent = toast })
	Kit.pop(toast, 0.2)
	-- Keep at most four on screen.
	local toasts = {}
	for _, child in toastStack:GetChildren() do
		if child:IsA("Frame") then
			table.insert(toasts, child)
		end
	end
	if #toasts > 4 then
		table.sort(toasts, function(a, b)
			return a.LayoutOrder > b.LayoutOrder
		end)
		toasts[1]:Destroy()
	end
	task.delay(3.2, function()
		if toast.Parent then
			Kit.tween(toast, 0.25, { BackgroundTransparency = 1 })
			for _, d in toast:GetDescendants() do
				if d:IsA("TextLabel") then
					Kit.tween(d, 0.25, { TextTransparency = 1 })
				elseif d:IsA("UIStroke") then
					Kit.tween(d, 0.25, { Transparency = 1 })
				elseif d:IsA("Frame") then
					Kit.tween(d, 0.25, { BackgroundTransparency = 1 })
				end
			end
			task.wait(0.3)
			toast:Destroy()
		end
	end)
end

---------------------------------------------------------------- floating numbers

-- The root is drawn through a UIScale, so screen pixels are divided back into layout units.
local function uiScale(): number
	local scale = root:FindFirstChildOfClass("UIScale")
	return if scale and scale.Scale > 0 then scale.Scale else 1
end

local function absCentre(gui: GuiObject): Vector2
	return (gui.AbsolutePosition + gui.AbsoluteSize / 2 - root.AbsolutePosition) / uiScale()
end

local function absSize(gui: GuiObject): Vector2
	return gui.AbsoluteSize / uiScale()
end

-- A "+123" label that rises from `from`; with `to` it then flies there (e.g. the coin pill).
function Feedback.float(message: string, from: GuiObject, color: Color3?, to: GuiObject?, size: number?)
	local start = absCentre(from)
	local label = Kit.label({
		Text = message,
		Size = UDim2.fromOffset(240, size or 34),
		Position = UDim2.fromOffset(start.X + math.random(-30, 30), start.Y),
		AnchorPoint = Vector2.new(0.5, 0.5),
		TextColor3 = color or Theme.colors.yellow,
		ZIndex = 30,
		Stroke = 2.5,
		Parent = root,
	})
	Kit.pop(label, 0.4)
	local rise = Kit.tween(label, 0.45, { Position = label.Position - UDim2.fromOffset(0, 60) }, Enum.EasingStyle.Quad)
	rise.Completed:Once(function()
		if to then
			local target = absCentre(to)
			Kit.tween(label, 0.4, { Position = UDim2.fromOffset(target.X, target.Y), TextTransparency = 0.3 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
			task.delay(0.4, function()
				label:Destroy()
				Kit.pop(to, 0.12)
			end)
		else
			Kit.tween(label, 0.4, { TextTransparency = 1 })
			local stroke = label:FindFirstChildOfClass("UIStroke")
			if stroke then
				Kit.tween(stroke, 0.4, { Transparency = 1 })
			end
			task.delay(0.45, function()
				label:Destroy()
			end)
		end
	end)
end

---------------------------------------------------------------- banners

local function runBanners()
	if bannerBusy then
		return
	end
	local nextBanner = table.remove(bannerQueue, 1)
	if not nextBanner then
		return
	end
	bannerBusy = true
	nextBanner()
end

-- A big celebratory banner in the upper middle of the screen. Queued so they never overlap.
function Feedback.banner(title: string, subtitle: string, color: Color3, duration: number?)
	table.insert(bannerQueue, function()
		local banner = Kit.card({
			Size = UDim2.fromOffset(560, 110),
			Position = UDim2.fromScale(0.5, 0.24),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = color,
			ZIndex = 25,
			Parent = root,
		})
		Kit.new("UIGradient", {
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(215, 215, 215)),
			Rotation = 90,
			Parent = banner,
		})
		Kit.label({ Text = title, Size = UDim2.new(1, -30, 0, 50), Position = UDim2.new(0.5, 0, 0, 10), AnchorPoint = Vector2.new(0.5, 0), ZIndex = 26, Stroke = 3, Parent = banner })
		Kit.label({ Text = subtitle, Size = UDim2.new(1, -30, 0, 32), Position = UDim2.new(0.5, 0, 0, 64), AnchorPoint = Vector2.new(0.5, 0), ZIndex = 26, Stroke = 2, Parent = banner })
		local scale = Kit.new("UIScale", { Scale = 0.2, Parent = banner })
		Kit.tween(scale, 0.45, { Scale = 1 }, Enum.EasingStyle.Back)
		local rot = 0
		local connection = RunService.RenderStepped:Connect(function(dt)
			rot += dt
			banner.Rotation = math.sin(rot * 3) * 1.2
		end)
		task.delay(duration or 2.4, function()
			Kit.tween(scale, 0.25, { Scale = 0 }, Enum.EasingStyle.Back, Enum.EasingDirection.In)
			task.wait(0.27)
			connection:Disconnect()
			banner:Destroy()
			bannerBusy = false
			runBanners()
		end)
	end)
	runBanners()
end

---------------------------------------------------------------- tutorial

local hint: Frame
local hintText: TextLabel
local hintTarget: GuiObject? = nil
local tutorialStep = 0

local function setHint(target: GuiObject?, message: string?)
	hintTarget = target
	hint.Visible = target ~= nil
	if message then
		hintText.Text = message
	end
end

local function updateTutorial(data: any)
	if data.tutorialDone then
		if tutorialStep ~= 99 then
			tutorialStep = 99
			setHint(nil)
		end
		return
	end
	if tutorialStep == 99 then
		return -- finished locally; waiting for the server to record it
	end
	local hasUpgrade = next(data.upgrades) ~= nil
	if hasUpgrade then
		tutorialStep = 99
		setHint(nil)
		State.action("Tutorial")
		Feedback.banner("You're a natural!", "Keep unweaving to unlock bigger objects", Theme.colors.green)
		return
	end
	local cheapest = Economy.upgradeCost("fingers", 0)
	if data.coins >= cheapest then
		tutorialStep = 3
		setHint(hud.menu.Upgrades, "Buy your first upgrade!")
	elseif data.spoolThreads >= data.capacity - 1e-6 or (data.totalObjects >= 2 and data.spoolValue > 0) then
		tutorialStep = 2
		setHint(hud.sellButton, "Sell your yarn for coins!")
	else
		tutorialStep = 1
		setHint(hud.pullButton, if InputController.isHolding() then "Keep holding..." else "Hold to pull the loose thread!")
	end
end

---------------------------------------------------------------- wiring

function Feedback.build(rootFrame: Frame, handles: Hud.Handles)
	root = rootFrame
	hud = handles
	toastStack = Kit.new("Frame", {
		Name = "Toasts",
		Size = UDim2.fromOffset(420, 220),
		Position = UDim2.new(0.5, 0, 0, 84),
		AnchorPoint = Vector2.new(0.5, 0),
		BackgroundTransparency = 1,
		ZIndex = 15,
		Parent = root,
	})
	Kit.new("UIListLayout", { Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, HorizontalAlignment = Enum.HorizontalAlignment.Center, Parent = toastStack })

	hint = Kit.new("Frame", { Name = "Hint", Size = UDim2.fromOffset(300, 90), BackgroundTransparency = 1, Visible = false, ZIndex = 18, Parent = root })
	local bubble = Kit.card({ Size = UDim2.fromOffset(300, 50), BackgroundColor3 = Theme.colors.yellow, ZIndex = 18, Parent = hint })
	hintText = Kit.label({ Text = "", Size = UDim2.new(1, -16, 0.7, 0), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 19, Stroke = 2, Parent = bubble })
	local arrow = Kit.label({ Text = "▼", Size = UDim2.fromOffset(40, 36), Position = UDim2.new(0.5, 0, 0, 50), AnchorPoint = Vector2.new(0.5, 0), TextColor3 = Theme.colors.yellow, ZIndex = 19, Stroke = 3, Parent = hint })

	RunService.RenderStepped:Connect(function()
		local target = hintTarget
		if target and hint.Visible then
			local centre = absCentre(target)
			local bob = math.sin(os.clock() * 5) * 6
			-- Above the target unless it is near the top of the screen; menu targets get it to the right.
			if target:IsDescendantOf(hud.root:FindFirstChild("Menu") :: Instance) then
				hint.Position = UDim2.fromOffset(centre.X + absSize(target).X / 2 + 20 + bob, centre.Y - 25)
				arrow.Text = "◀"
				arrow.Position = UDim2.new(0, -34, 0, 6)
			else
				hint.Position = UDim2.fromOffset(centre.X - 150, centre.Y - absSize(target).Y / 2 - 96 + bob)
				arrow.Text = "▼"
				arrow.Position = UDim2.new(0.5, 0, 0, 50)
			end
		end
	end)

	-- Pull ticks: little "+value" numbers rising from the PULL button as yarn is wound.
	local lastSpool = 0
	local lastTick = 0
	State.observe(function(data)
		updateTutorial(data)
		local gained = data.spoolValue - lastSpool
		lastSpool = data.spoolValue
		if gained > 0 and os.clock() - lastTick > 0.3 then
			lastTick = os.clock()
			Feedback.float("+" .. Format.number(gained), hud.pullButton, Theme.colors.yellow, nil, 26)
		end
	end)

	State.on("Toast", function(payload)
		Feedback.toast(payload.text, payload.style)
	end)

	State.on("ActionResult", function(payload)
		if payload.ok then
			if payload.action == "Upgrade" or payload.action == "Automation" or payload.action == "Equipment" then
				State.emit("Upgraded")
			end
		elseif payload.message then
			Feedback.toast(payload.message, "error")
			State.emit("Error")
		end
	end)

	State.on("Sold", function(payload)
		Feedback.float("+" .. Format.number(payload.amount) .. " 🪙", hud.spoolCard, Theme.colors.yellow, hud.coinPill, 40)
		lastSpool = 0
	end)

	State.on("SpoolFull", function()
		local data = State.data
		if data and not (data.hasAutoSeller and data.autoSellEnabled) then
			Feedback.toast("🧵 Spool full! Sell to keep pulling.", "error")
			Kit.pop(hud.sellButton, 0.25)
		end
	end)

	State.on("Completed", function(payload)
		local def = Objects.byId[payload.objectId]
		if not def then
			return
		end
		Feedback.float("+" .. Format.number(payload.bonus) .. " 🪙", hud.objectCard, Theme.colors.gold, hud.coinPill, 48)
		if payload.isNew then
			local rarity = Rarities[def.rarity]
			Feedback.banner("NEW! " .. def.name, def.flavour, Color3.fromHex(rarity.color), 3)
		end
		if payload.collection then
			local collection = Objects.collectionById[payload.collection]
			Feedback.banner(collection.name .. " complete!", "+" .. Format.percent(Progression.COLLECTION_BONUS) .. " yarn value forever", Theme.colors.green, 3)
		end
	end)

	State.on("Fibres", function(payload)
		for _, id in payload.firsts do
			local fibre = Fibres.byId[id]
			Feedback.banner("✨ " .. fibre.name .. " discovered!", "+" .. Format.percent(fibre.indexBonus) .. " yarn value forever", Color3.fromHex(fibre.color):Lerp(Theme.colors.purple, 0.35), 3)
			State.emit("RareFound")
		end
		-- Toast notable finds (everything rarer than Silk), aggregated per batch.
		local parts = {}
		for id, count in payload.found do
			local fibre = Fibres.byId[id]
			if fibre.order >= 2 and not table.find(payload.firsts, id) then
				table.insert(parts, string.format("%s x%d", fibre.name, count))
			end
		end
		if #parts > 0 then
			Feedback.toast("🧶 Found " .. table.concat(parts, ", ") .. "  (+" .. Format.number(payload.value) .. ")", "rare")
			State.emit("RareFound")
		end
	end)

	State.on("TierUp", function(payload)
		local eq = Progression.equipment[payload.tier]
		local collection = Objects.collections[payload.tier]
		Feedback.banner("🛠️ " .. eq.name .. "!", "New objects: " .. collection.name, Color3.fromHex(eq.color), 3)
		State.emit("Unlocked")
	end)

	State.on("Daily", function(claim)
		Feedback.banner("🎁 Day " .. claim.day .. " gift!", "+" .. Format.number(claim.coins) .. " coins" .. (if claim.boostMinutes > 0 then " and " .. claim.boostMinutes .. " min of 2x yarn" else ""), Theme.colors.pink)
	end)

	State.on("Respun", function(payload)
		Feedback.banner("🌟 Re-Spun!", "+" .. Format.number(payload.reward) .. " Golden Threads (" .. Format.number(payload.total) .. " total)", Theme.colors.gold, 3.2)
		State.emit("Unlocked")
	end)

	State.on("Offline", function(payload)
		Feedback.banner("🌙 Welcome back!", "Your Night Winder earned " .. Format.number(payload.coins) .. " coins in " .. Format.duration(payload.seconds), Theme.colors.blue, 3.5)
	end)

	local welcomed = false
	State.observe(function(data)
		if welcomed then
			return
		end
		welcomed = true
		local name = Players.LocalPlayer.DisplayName
		Feedback.toast(if data.totalObjects > 0 then "Welcome back, " .. name .. "! 🧶" else "Welcome to Unweave Everything! 🧶", "good")
		if not data.persistent then
			Feedback.toast("Saving is unavailable on this server right now.", "error")
		end
	end)
end

return Feedback
