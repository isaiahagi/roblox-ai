--!strict
-- Always-on HUD: coins and Golden Threads at the top, the spool card with SELL on the right,
-- the menu on the left, and the current object card with the big hold-to-PULL button at the
-- bottom. Numbers count up smoothly instead of jumping.

local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Format = require(Shared.Format)
local KnitObject = require(Shared.KnitObject)
local Objects = require(Shared.Config.Objects)
local Rarities = require(Shared.Config.Rarities)

local Controllers = script.Parent.Parent:WaitForChild("Controllers")
local State = require(Controllers.State)
local InputController = require(Controllers.InputController)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)

local Hud = {}

export type Handles = {
	root: Frame,
	coinPill: Frame,
	spoolCard: Frame,
	sellButton: TextButton,
	pullButton: TextButton,
	objectCard: Frame,
	menu: { [string]: TextButton },
	badges: { [string]: Frame },
}

local MENU = {
	{ id = "Upgrades", icon = "✋", color = "pink" },
	{ id = "Equipment", icon = "🛠️", color = "yellow" },
	{ id = "Machines", icon = "🤖", color = "blue" },
	{ id = "Collection", icon = "📖", color = "green" },
	{ id = "Shop", icon = "🛍️", color = "purple" },
	{ id = "Daily", icon = "🎁", color = "pink" },
	{ id = "Respin", icon = "✨", color = "yellow" },
	{ id = "Settings", icon = "⚙️", color = "grey" },
}

local function pill(parent: Instance, icon: string, color: Color3, order: number): (Frame, TextLabel)
	local frame = Kit.card({
		Name = "Pill",
		Size = UDim2.fromOffset(210, 50),
		BackgroundColor3 = Theme.colors.ink,
		BackgroundTransparency = 0.15,
		LayoutOrder = order,
		Parent = parent,
	})
	local corner = frame:FindFirstChildOfClass("UICorner") :: UICorner
	corner.CornerRadius = UDim.new(1, 0)
	local badge = Kit.new("Frame", {
		Size = UDim2.fromOffset(58, 58),
		Position = UDim2.new(0, -10, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = color,
		Parent = frame,
	})
	Kit.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = badge })
	Kit.stroke(3).Parent = badge
	Kit.label({ Text = icon, Size = UDim2.fromScale(0.7, 0.7), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Stroke = false, Parent = badge })
	local value = Kit.label({
		Name = "Value",
		Text = "0",
		Size = UDim2.new(1, -62, 0.72, 0),
		Position = UDim2.new(0, 54, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		TextXAlignment = Enum.TextXAlignment.Left,
		Parent = frame,
	})
	return frame, value
end

function Hud.build(root: Frame, openPanel: (string) -> ()): Handles
	---------------------------------------------------------------- top bar
	local top = Kit.new("Frame", {
		Name = "Top",
		Size = UDim2.new(1, 0, 0, 60),
		Position = UDim2.fromOffset(0, 14),
		BackgroundTransparency = 1,
		Parent = root,
	})
	Kit.list(Enum.FillDirection.Horizontal, 26).Parent = top
	local coinPill, coinValue = pill(top, "🪙", Theme.colors.yellow, 1)
	local goldPill, goldValue = pill(top, "🌟", Theme.colors.gold, 2)
	goldPill.Size = UDim2.fromOffset(130, 50)
	goldPill.Visible = false
	local boostPill, boostValue = pill(top, "🔥", Theme.colors.pink, 3)
	boostPill.Size = UDim2.fromOffset(150, 50)
	boostPill.Visible = false

	---------------------------------------------------------------- left menu
	local menuFrame = Kit.new("Frame", {
		Name = "Menu",
		Size = UDim2.new(0, 84, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		Position = UDim2.new(0, 14, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundTransparency = 1,
		Parent = root,
	})
	Kit.list(Enum.FillDirection.Vertical, 8).Parent = menuFrame
	local menu: { [string]: TextButton } = {}
	local badges: { [string]: Frame } = {}
	for i, item in MENU do
		local button = Kit.button({
			name = item.id,
			text = "",
			color = item.color,
			size = UDim2.fromOffset(76, 62),
			layoutOrder = i,
			parent = menuFrame,
			onClick = function()
				openPanel(item.id)
			end,
		})
		local face = button:FindFirstChild("Face") :: Frame
		local label = face:FindFirstChild("Label") :: TextLabel
		label.Text = item.icon
		label.Size = UDim2.new(1, 0, 0.58, 0)
		label.Position = UDim2.fromScale(0.5, 0.36)
		Kit.label({
			Text = if item.id == "Respin" then "Re-Spin" else item.id,
			Size = UDim2.new(1, -4, 0.3, 0),
			Position = UDim2.fromScale(0.5, 0.82),
			AnchorPoint = Vector2.new(0.5, 0.5),
			Font = Theme.font,
			Stroke = 1.5,
			Parent = face,
		})
		local badge = Kit.new("Frame", {
			Name = "Badge",
			Size = UDim2.fromOffset(20, 20),
			Position = UDim2.new(1, -4, 0, 4),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = Theme.colors.pink,
			Visible = false,
			ZIndex = 5,
			Parent = button,
		})
		Kit.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = badge })
		Kit.stroke(2, Theme.colors.white).Parent = badge
		Kit.label({ Text = "!", Size = UDim2.fromScale(0.8, 0.8), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 6, Stroke = false, Parent = badge })
		menu[item.id] = button
		badges[item.id] = badge
	end

	---------------------------------------------------------------- spool card (right)
	local spoolCard = Kit.card({
		Name = "Spool",
		Size = UDim2.fromOffset(240, 170),
		Position = UDim2.new(1, -16, 0.5, 0),
		AnchorPoint = Vector2.new(1, 0.5),
		Parent = root,
	})
	Kit.label({ Text = "🧵 SPOOL", Size = UDim2.new(1, -20, 0, 28), Position = UDim2.fromOffset(10, 8), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.colors.ink, Stroke = false, Parent = spoolCard })
	local spoolBar, setSpool = Kit.bar({
		Size = UDim2.new(1, -20, 0, 26),
		Position = UDim2.fromOffset(10, 42),
		Parent = spoolCard,
	}, Theme.colors.pink)
	local spoolText = Kit.label({ Text = "0 / 60", Size = UDim2.new(1, -10, 0.8, 0), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 3, Parent = spoolBar })
	local spoolValue = Kit.label({ Text = "Worth 🪙 0", Size = UDim2.new(1, -20, 0, 22), Position = UDim2.fromOffset(10, 74), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.colors.inkSoft, Font = Theme.font, Stroke = false, Parent = spoolCard })
	local sellButton = Kit.button({
		name = "Sell",
		text = "SELL",
		color = "green",
		size = UDim2.new(1, -20, 0, 54),
		position = UDim2.fromOffset(10, 104),
		parent = spoolCard,
		onClick = function()
			State.action("Sell")
		end,
	})
	local autoTag = Kit.label({ Name = "Auto", Text = "AUTO", Size = UDim2.fromOffset(60, 20), Position = UDim2.new(1, -10, 0, 12), AnchorPoint = Vector2.new(1, 0), TextColor3 = Theme.colors.green, Visible = false, Stroke = 1.5, Parent = spoolCard })

	---------------------------------------------------------------- object card + pull button
	local bottom = Kit.new("Frame", {
		Name = "Bottom",
		Size = UDim2.fromOffset(420, 200),
		Position = UDim2.new(0.5, 0, 1, -16),
		AnchorPoint = Vector2.new(0.5, 1),
		BackgroundTransparency = 1,
		Parent = root,
	})
	local objectCard = Kit.card({
		Name = "Object",
		Size = UDim2.new(1, 0, 0, 84),
		Position = UDim2.fromOffset(0, 0),
		Parent = bottom,
	})
	local objectName = Kit.label({ Text = "Tiny Sock", Size = UDim2.new(0.62, -12, 0, 30), Position = UDim2.fromOffset(12, 8), TextXAlignment = Enum.TextXAlignment.Left, TextColor3 = Theme.colors.ink, Stroke = false, Parent = objectCard })
	local rarityChip = Kit.new("Frame", { Size = UDim2.fromOffset(110, 26), Position = UDim2.new(1, -12, 0, 10), AnchorPoint = Vector2.new(1, 0), BackgroundColor3 = Theme.colors.grey, Parent = objectCard })
	Kit.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = rarityChip })
	Kit.stroke(2).Parent = rarityChip
	local rarityText = Kit.label({ Text = "Common", Size = UDim2.new(1, -10, 0.8, 0), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Stroke = 1.5, Parent = rarityChip })
	local progressBar, setProgress = Kit.bar({ Size = UDim2.new(1, -24, 0, 24), Position = UDim2.fromOffset(12, 48), Parent = objectCard }, Theme.colors.yellow)
	local progressText = Kit.label({ Text = "Row 1 / 10", Size = UDim2.new(1, -10, 0.8, 0), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), ZIndex = 3, Parent = progressBar })

	local isTouch = UserInputService.TouchEnabled and not UserInputService.KeyboardEnabled
	local pullButton = Kit.button({
		name = "Pull",
		text = "HOLD TO PULL",
		color = "pink",
		size = UDim2.new(1, 0, 0, if isTouch then 92 else 78),
		position = UDim2.new(0, 0, 1, 0),
		anchor = Vector2.new(0, 1),
		parent = bottom,
	})
	local pullHint = Kit.label({
		Text = if isTouch then "Hold the button or your object" else "Hold E, or click & hold your object",
		Size = UDim2.new(1, 0, 0, 18),
		Position = UDim2.new(0.5, 0, 1, 4),
		AnchorPoint = Vector2.new(0.5, 0),
		TextColor3 = Theme.colors.white,
		Stroke = 1.5,
		Parent = pullButton,
	})
	pullButton.MouseButton1Down:Connect(function()
		InputController.setSource("button", true)
	end)
	pullButton.MouseButton1Up:Connect(function()
		InputController.setSource("button", false)
	end)
	pullButton.MouseLeave:Connect(function()
		InputController.setSource("button", false)
	end)
	pullButton.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			InputController.setSource("buttonTouch", true)
			local connection
			connection = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					connection:Disconnect()
					InputController.setSource("buttonTouch", false)
				end
			end)
		end
	end)

	-- Pulse the PULL button while held; idle bob to invite a hold.
	local pullFace = pullButton:FindFirstChild("Face") :: Frame
	local pullLabel = pullFace:FindFirstChild("Label") :: TextLabel
	-- A diagonal shine that sweeps across the button while it is held.
	local shine = Instance.new("UIGradient")
	shine.Rotation = 20
	shine.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.42, 0),
		NumberSequenceKeypoint.new(0.5, 0.35),
		NumberSequenceKeypoint.new(0.58, 0),
		NumberSequenceKeypoint.new(1, 0),
	})
	shine.Color = ColorSequence.new({
		ColorSequenceKeypoint.new(0, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.42, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(0.5, Color3.fromHex("#FFF6C8")),
		ColorSequenceKeypoint.new(0.58, Color3.new(1, 1, 1)),
		ColorSequenceKeypoint.new(1, Color3.new(1, 1, 1)),
	})
	shine.Enabled = false
	shine.Parent = pullFace
	local holdingNow = false
	InputController.holdChanged:Connect(function(holding)
		holdingNow = holding
		shine.Enabled = holding
		pullLabel.Text = if holding then "PULLING!" else "HOLD TO PULL"
		Kit.setButtonColor(pullButton, if holding then "yellow" else "pink")
	end)

	---------------------------------------------------------------- live updates
	local shownCoins = 0
	local targetCoins = 0
	local lastObject = ""
	local cachedObject: KnitObject.KnitObject? = nil
	local shownProgress = 0

	local lastCoinPop = 0
	local spoolFull = false
	State.observe(function(data)
		if data.coins > targetCoins and targetCoins > 0 and os.clock() - lastCoinPop > 0.25 then
			lastCoinPop = os.clock()
			Kit.pop(coinPill, 0.1)
		end
		targetCoins = data.coins
		goldPill.Visible = data.goldenThreads > 0
		goldValue.Text = Format.number(data.goldenThreads)
		local fill = data.spoolThreads / math.max(1, data.capacity)
		setSpool(fill, true)
		spoolText.Text = Format.number(data.spoolThreads) .. " / " .. Format.number(data.capacity)
		spoolValue.Text = "Worth 🪙 " .. Format.number(data.spoolValue + data.fibreValue)
		local fillBar = spoolBar:FindFirstChild("Fill") :: Frame
		spoolFull = fill >= 0.999
		if not spoolFull then
			fillBar.BackgroundColor3 = Theme.colors.pink
		end
		autoTag.Visible = data.hasAutoSeller and data.autoSellEnabled
		if data.currentObject ~= lastObject then
			lastObject = data.currentObject
			local def = Objects.byId[data.currentObject]
			cachedObject = KnitObject.get(data.currentObject)
			if def then
				objectName.Text = def.name
				local rarity = Rarities[def.rarity]
				rarityText.Text = def.rarity
				rarityChip.BackgroundColor3 = Color3.fromHex(rarity.color)
				Kit.pop(objectCard, 0.08)
			end
		end
		badges.Daily.Visible = data.dailyReady
		badges.Respin.Visible = data.respinReward >= 1
	end)

	RunService.RenderStepped:Connect(function(dt)
		local data = State.data
		if not data then
			return
		end
		local now = os.clock()
		if holdingNow then
			shine.Offset = Vector2.new(((now * 1.6) % 2) - 1, 0)
		end
		if spoolFull then
			-- Full spool: the bar breathes between green and white to say "sell me".
			local fillBar = spoolBar:FindFirstChild("Fill") :: Frame
			fillBar.BackgroundColor3 = Theme.colors.green:Lerp(Color3.new(1, 1, 1), (math.sin(now * 6) + 1) * 0.2)
		end
		-- Coins count up smoothly.
		if shownCoins ~= targetCoins then
			local diff = targetCoins - shownCoins
			shownCoins = if math.abs(diff) < 0.5 then targetCoins else shownCoins + diff * (1 - math.exp(-10 * dt))
			coinValue.Text = Format.number(shownCoins)
		end
		local boostLeft = data.boostUntil - State.now()
		boostPill.Visible = boostLeft > 0
		if boostLeft > 0 then
			boostValue.Text = "2x " .. Format.duration(boostLeft)
		end
		-- Object progress follows the replicated attribute (smooth bar + row counter).
		local plotName = game:GetService("Players").LocalPlayer:GetAttribute("Plot")
		local plots = workspace:FindFirstChild("Plots")
		local plot = plots and type(plotName) == "string" and plots:FindFirstChild(plotName)
		if plot and cachedObject then
			local progress = (plot:GetAttribute("Progress") or 0) :: number
			if progress < shownProgress - 0.05 then
				shownProgress = progress -- new object: reset instantly
			else
				shownProgress += (progress - shownProgress) * (1 - math.exp(-12 * dt))
			end
			setProgress(shownProgress)
			local stage = KnitObject.stageAt(cachedObject, progress)
			progressText.Text = string.format("Row %d / %d  ·  %s", stage, #cachedObject.stages, Format.percent(progress))
		end
		pullHint.Visible = not data.tutorialDone or data.totalObjects < 5
	end)

	return {
		root = root,
		coinPill = coinPill,
		spoolCard = spoolCard,
		sellButton = sellButton,
		pullButton = pullButton,
		objectCard = objectCard,
		menu = menu,
		badges = badges,
	}
end

return Hud
