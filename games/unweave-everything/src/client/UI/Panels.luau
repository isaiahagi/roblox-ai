--!strict
-- Modal panels opened from the HUD menu. Each panel is built once and refreshed from the
-- latest State snapshot, so prices and buttons are always current while open.

local GuiService = game:GetService("GuiService")
local UserInputService = game:GetService("UserInputService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local KnitBuilder = require(Shared.KnitBuilder)
local KnitObject = require(Shared.KnitObject)
local Objects = require(Shared.Config.Objects)
local Fibres = require(Shared.Config.Fibres)
local Rarities = require(Shared.Config.Rarities)
local Progression = require(Shared.Config.Progression)
local Monetisation = require(Shared.Config.Monetisation)

local Controllers = script.Parent.Parent:WaitForChild("Controllers")
local State = require(Controllers.State)
local Kit = require(script.Parent.Kit)
local Theme = require(script.Parent.Theme)

local Panels = {}

type Panel = {
	frame: Frame,
	refresh: (data: any) -> (),
	firstButton: GuiObject?,
}

local panels: { [string]: Panel } = {}
local current: string? = nil
local overlay: Frame
local window: Frame
local titleLabel: TextLabel
local content: Frame

-- Economy functions expect a Profile-shaped table; the snapshot carries the same fields.
local function asProfile(data: any): any
	return {
		upgrades = data.upgrades,
		automation = data.automation,
		tier = data.tier,
		goldenThreads = data.goldenThreads,
		discovered = data.discovered,
		completedCollections = data.completedCollections,
		boostUntil = data.boostUntil,
		bobbinEnabled = data.bobbinEnabled,
		lifetimeCoins = data.lifetimeCoins,
		collection = {},
		currentObject = data.currentObject,
		pinnedObject = data.pinnedObject,
		totalObjects = data.totalObjects,
	}
end

local function ctx(data: any): Economy.Context
	return { passes = data.passes, now = State.now() }
end

local function scroller(parent: Instance): ScrollingFrame
	local frame = Kit.new("ScrollingFrame", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 8,
		ScrollBarImageColor3 = Theme.colors.ink,
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		Parent = parent,
	})
	Kit.padding(6).Parent = frame
	return frame
end

local function row(parent: Instance, order: number, height: number?): Frame
	local frame = Kit.card({
		Size = UDim2.new(1, -12, 0, height or 92),
		BackgroundColor3 = Theme.colors.paper,
		LayoutOrder = order,
		Parent = parent,
	})
	return frame
end

local function text(parent: Instance, props: { [string]: any }): TextLabel
	local base = {
		TextColor3 = Theme.colors.ink,
		TextXAlignment = Enum.TextXAlignment.Left,
		Stroke = false,
		Parent = parent,
	}
	for k, v in props do
		base[k] = v
	end
	return Kit.label(base)
end

local function iconBox(parent: Instance, icon: string, color: Color3): Frame
	local box = Kit.new("Frame", {
		Size = UDim2.fromOffset(64, 64),
		Position = UDim2.new(0, 12, 0.5, 0),
		AnchorPoint = Vector2.new(0, 0.5),
		BackgroundColor3 = color,
		Parent = parent,
	})
	Kit.corner(UDim.new(0, 12)).Parent = box
	Kit.stroke(2).Parent = box
	Kit.label({ Text = icon, Size = UDim2.fromScale(0.72, 0.72), Position = UDim2.fromScale(0.5, 0.5), AnchorPoint = Vector2.new(0.5, 0.5), Stroke = false, Parent = box })
	return box
end

local function listIn(frame: Instance, gap: number?)
	Kit.new("UIListLayout", {
		Padding = UDim.new(0, gap or 8),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = Enum.HorizontalAlignment.Center,
		Parent = frame,
	})
end

---------------------------------------------------------------- Upgrades

local function buildUpgrades(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local list = scroller(frame)
	listIn(list)
	local rows = {}
	local first: GuiObject? = nil
	for i, id in Progression.upgradeOrder do
		local def = Progression.upgrades[id]
		local r = row(list, i)
		iconBox(r, def.icon, Theme.colors.cream)
		local name = text(r, { Text = def.name, Size = UDim2.new(1, -270, 0, 28), Position = UDim2.fromOffset(88, 10) })
		local desc = text(r, { Text = def.description, Size = UDim2.new(1, -270, 0, 20), Position = UDim2.fromOffset(88, 40), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft })
		local effect = text(r, { Text = "", Size = UDim2.new(1, -270, 0, 20), Position = UDim2.fromOffset(88, 62), Font = Theme.boldFont, TextColor3 = Theme.colors.greenDark })
		local button, label = Kit.button({
			text = "",
			color = "green",
			size = UDim2.fromOffset(160, 60),
			position = UDim2.new(1, -12, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			repeatWhileHeld = true,
			parent = r,
			onClick = function()
				State.action("Upgrade", id)
			end,
		})
		first = first or button
		rows[id] = { name = name, desc = desc, effect = effect, button = button, label = label }
	end
	text(list, { Text = "Tip: hold a Buy button to buy repeatedly.", Size = UDim2.new(1, -12, 0, 22), LayoutOrder = 99, TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft })

	local function refresh(data: any)
		local p = asProfile(data)
		local c = ctx(data)
		for id, r in rows do
			local def = Progression.upgrades[id]
			local level = Economy.level(p, id)
			r.name.Text = string.format("%s  ·  Lv %d", def.name, level)
			local now, nextValue
			if id == "fingers" then
				now = Format.number(Economy.pullRate(p, c, 1)) .. "/s"
				p.upgrades = table.clone(p.upgrades)
				p.upgrades[id] = level + 1
				nextValue = Format.number(Economy.pullRate(p, c, 1)) .. "/s"
			elseif id == "spool" then
				now = Format.number(Economy.capacity(p, c))
				p.upgrades = table.clone(p.upgrades)
				p.upgrades[id] = level + 1
				nextValue = Format.number(Economy.capacity(p, c))
			elseif id == "plush" then
				now = Format.multiplier(Economy.valueMultiplier(p, c))
				p.upgrades = table.clone(p.upgrades)
				p.upgrades[id] = level + 1
				nextValue = Format.multiplier(Economy.valueMultiplier(p, c))
			elseif id == "sense" then
				now = Format.multiplier(Economy.luck(p, c)) .. " luck"
				p.upgrades = table.clone(p.upgrades)
				p.upgrades[id] = level + 1
				nextValue = Format.multiplier(Economy.luck(p, c)) .. " luck"
			else
				now = Format.multiplier(1 + def.perLevel * level)
				nextValue = Format.multiplier(1 + def.perLevel * (level + 1))
			end
			p.upgrades = data.upgrades
			r.effect.Text = now .. "  ➜  " .. nextValue
			if level >= def.maxLevel then
				r.label.Text = "MAX"
				Kit.setButtonColor(r.button, "grey")
			else
				local cost = Economy.upgradeCost(id, level)
				r.label.Text = "🪙 " .. Format.number(cost)
				Kit.setButtonColor(r.button, if data.coins >= cost then "green" else "grey")
			end
		end
	end
	return { frame = frame, refresh = refresh, firstButton = first }
end

---------------------------------------------------------------- Equipment

local function buildEquipment(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local list = scroller(frame)
	listIn(list)
	local rows = {}
	for i, eq in Progression.equipment do
		local r = row(list, i, 96)
		iconBox(r, if eq.tier <= 2 then "🪡" elseif eq.tier <= 4 then "🧶" else "⚙️", Color3.fromHex(eq.color))
		local collection = Objects.collections[eq.tier]
		local name = text(r, { Text = string.format("Tier %d · %s", eq.tier, eq.name), Size = UDim2.new(1, -270, 0, 28), Position = UDim2.fromOffset(88, 8) })
		text(r, { Text = eq.description, Size = UDim2.new(1, -270, 0, 20), Position = UDim2.fromOffset(88, 38), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft })
		text(r, {
			Text = string.format("Pull %s · Spool %s · Unlocks %s", Format.multiplier(eq.pullMult), Format.multiplier(eq.capacityMult), collection.name),
			Size = UDim2.new(1, -270, 0, 20),
			Position = UDim2.fromOffset(88, 62),
			Font = Theme.boldFont,
			TextColor3 = Theme.colors.purpleDark,
		})
		local status = text(r, { Text = "", Size = UDim2.fromOffset(150, 28), Position = UDim2.new(1, -16, 0.5, 0), AnchorPoint = Vector2.new(1, 0.5), TextXAlignment = Enum.TextXAlignment.Right })
		rows[eq.tier] = { frame = r, status = status, name = name }
		if eq.tier > 1 then
			local b, l = Kit.button({
				text = "",
				color = "yellow",
				size = UDim2.fromOffset(160, 60),
				position = UDim2.new(1, -12, 0.5, 0),
				anchor = Vector2.new(1, 0.5),
				parent = r,
				onClick = function()
					State.action("Equipment")
				end,
			})
			b.Visible = false
			rows[eq.tier].button = b
			rows[eq.tier].label = l
		end
	end
	local function refresh(data: any)
		for tier, r in rows do
			local eq = Progression.equipment[tier]
			if r.button then
				r.button.Visible = tier == data.tier + 1
			end
			if tier <= data.tier then
				r.status.Text = if tier == data.tier then "✅ EQUIPPED" else "Owned"
				r.frame.BackgroundColor3 = if tier == data.tier then Theme.colors.cream else Theme.colors.paper
			elseif tier == data.tier + 1 then
				r.status.Text = ""
				r.label.Text = "🪙 " .. Format.number(eq.cost)
				Kit.setButtonColor(r.button, if data.coins >= eq.cost then "yellow" else "grey")
			else
				r.status.Text = "🔒 Locked"
				r.frame.BackgroundColor3 = Theme.colors.paper
			end
		end
	end
	return { frame = frame, refresh = refresh, firstButton = nil }
end

---------------------------------------------------------------- Machines

local function buildMachines(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local list = scroller(frame)
	listIn(list)
	local rows = {}
	local first: GuiObject? = nil
	for i, id in Progression.automationOrder do
		local def = Progression.automation[id]
		local r = row(list, i, 104)
		iconBox(r, def.icon, Theme.colors.cream)
		local name = text(r, { Text = def.name, Size = UDim2.new(1, -270, 0, 28), Position = UDim2.fromOffset(88, 8) })
		text(r, { Text = def.description, Size = UDim2.new(1, -270, 0, 36), Position = UDim2.fromOffset(88, 38), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft, TextWrapped = true })
		local effect = text(r, { Text = "", Size = UDim2.new(1, -270, 0, 20), Position = UDim2.fromOffset(88, 76), Font = Theme.boldFont, TextColor3 = Theme.colors.blueDark })
		local button, label = Kit.button({
			text = "",
			color = "blue",
			size = UDim2.fromOffset(160, 56),
			position = UDim2.new(1, -12, 0, 10),
			anchor = Vector2.new(1, 0),
			parent = r,
			onClick = function()
				State.action("Automation", id)
			end,
		})
		first = first or button
		local toggle, toggleLabel
		if id ~= "winder" then
			toggle, toggleLabel = Kit.button({
				text = "ON",
				color = "green",
				size = UDim2.fromOffset(160, 26),
				position = UDim2.new(1, -12, 1, -8),
				anchor = Vector2.new(1, 1),
				textSize = 18,
				parent = r,
				onClick = function()
					State.action("Toggle", if id == "bobbin" then "bobbin" else "autoSell")
				end,
			})
		end
		rows[id] = { name = name, effect = effect, button = button, label = label, toggle = toggle, toggleLabel = toggleLabel }
	end
	local function refresh(data: any)
		for id, r in rows do
			local def = Progression.automation[id]
			local level = data.automation[id] or 0
			r.name.Text = if def.maxLevel > 1 then string.format("%s  ·  Lv %d", def.name, level) else def.name
			if id == "bobbin" then
				r.effect.Text = string.format("Pulls at %s of your speed ➜ %s", Format.percent(Progression.bobbinFraction(level)), Format.percent(Progression.bobbinFraction(level + 1)))
			elseif id == "seller" then
				r.effect.Text = if data.hasAutoSeller then "Owned ✅" else "Never miss a thread again"
			else
				r.effect.Text = string.format("Earns %s of bot income offline (8h max)", Format.percent(Progression.offlineFraction(math.max(1, level))))
			end
			local owned = level > 0 or (id == "seller" and data.hasAutoSeller)
			if data.tier < def.unlockTier then
				r.label.Text = "🔒 Tier " .. def.unlockTier
				Kit.setButtonColor(r.button, "grey")
			elseif level >= def.maxLevel or (id == "seller" and data.hasAutoSeller) then
				r.label.Text = if def.maxLevel > 1 then "MAX" else "OWNED"
				Kit.setButtonColor(r.button, "grey")
			else
				local cost = Economy.automationCost(id, level)
				r.label.Text = "🪙 " .. Format.number(cost)
				Kit.setButtonColor(r.button, if data.coins >= cost then "blue" else "grey")
			end
			if r.toggle then
				r.toggle.Visible = owned
				local on = if id == "bobbin" then data.bobbinEnabled else data.autoSellEnabled
				r.toggleLabel.Text = if on then "ON" else "OFF"
				Kit.setButtonColor(r.toggle, if on then "green" else "grey")
			end
		end
	end
	return { frame = frame, refresh = refresh, firstButton = first }
end

---------------------------------------------------------------- Collection

local function preview(parent: Instance, objectId: string): ViewportFrame
	local viewport = Kit.new("ViewportFrame", {
		Size = UDim2.new(1, -12, 0, 96),
		Position = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Theme.colors.cream,
		Ambient = Color3.fromRGB(200, 190, 200),
		LightColor = Color3.new(1, 1, 1),
		LightDirection = Vector3.new(-1, -2, -1),
		Parent = parent,
	})
	Kit.corner(UDim.new(0, 10)).Parent = viewport
	local model = KnitBuilder.build(objectId, CFrame.new())
	local object = KnitObject.get(objectId)
	if model and object then
		model.Parent = viewport
		local camera = Instance.new("Camera")
		camera.FieldOfView = 30
		local height = object.height
		local _, size = model:GetBoundingBox()
		local radius = math.max(size.X, size.Y, size.Z) * 0.5
		local distance = radius / math.tan(math.rad(15)) * 1.15
		local target = Vector3.new(0, height * 0.5, 0)
		camera.CFrame = CFrame.lookAt(target + Vector3.new(distance * 0.55, distance * 0.35, -distance * 0.75), target)
		camera.Parent = viewport
		viewport.CurrentCamera = camera
	end
	return viewport
end

local function buildCollection(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local tabs = Kit.new("Frame", { Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1, Parent = frame })
	Kit.new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 6), SortOrder = Enum.SortOrder.LayoutOrder, Parent = tabs })
	local body = Kit.new("Frame", { Size = UDim2.new(1, 0, 1, -52), Position = UDim2.fromOffset(0, 52), BackgroundTransparency = 1, Parent = frame })

	local pages: { [string]: GuiObject } = {}
	local cards = {}
	local headerTexts: { [string]: TextLabel } = {}
	local fibreRows = {}
	local selected = "cosy"
	local tabButtons: { [string]: TextButton } = {}

	local function show(id: string)
		selected = id
		for key, page in pages do
			page.Visible = key == id
		end
		for key, b in tabButtons do
			Kit.setButtonColor(b, if key == id then "yellow" else "cream")
		end
	end

	for i, collection in Objects.collections do
		local tab = Kit.button({
			text = tostring(i),
			color = "cream",
			size = UDim2.fromOffset(52, 42),
			layoutOrder = i,
			parent = tabs,
			onClick = function()
				show(collection.id)
			end,
		})
		local tabLabel = (tab:FindFirstChild("Face") :: Frame):FindFirstChild("Label") :: TextLabel
		tabLabel.TextColor3 = Color3.fromHex(collection.color)
		tabButtons[collection.id] = tab

		local page = scroller(body)
		page.Visible = false
		pages[collection.id] = page
		local header = text(page, { Text = collection.name, Size = UDim2.new(1, -12, 0, 30), LayoutOrder = 0, TextColor3 = Theme.colors.ink })
		headerTexts[collection.id] = header
		local grid = Kit.new("Frame", { Size = UDim2.new(1, -12, 0, 0), AutomaticSize = Enum.AutomaticSize.Y, BackgroundTransparency = 1, LayoutOrder = 1, Parent = page })
		Kit.new("UIGridLayout", { CellSize = UDim2.fromOffset(176, 190), CellPadding = UDim2.fromOffset(10, 10), SortOrder = Enum.SortOrder.LayoutOrder, Parent = grid })
		Kit.new("UIListLayout", { Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder, Parent = page })
		for j, def in Objects.byTier[collection.tier] do
			local card = Kit.card({ BackgroundColor3 = Theme.colors.paper, LayoutOrder = j, Parent = grid })
			local viewport = preview(card, def.id)
			local name = text(card, { Text = def.name, Size = UDim2.new(1, -12, 0, 22), Position = UDim2.fromOffset(6, 106), TextXAlignment = Enum.TextXAlignment.Center })
			local info = text(card, { Text = "", Size = UDim2.new(1, -12, 0, 16), Position = UDim2.fromOffset(6, 128), TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.boldFont, TextColor3 = Color3.fromHex(Rarities[def.rarity].color) })
			local pin, pinLabel = Kit.button({
				text = "Display",
				color = "blue",
				size = UDim2.new(1, -16, 0, 36),
				position = UDim2.new(0.5, 0, 1, -6),
				anchor = Vector2.new(0.5, 1),
				textSize = 20,
				parent = card,
				onClick = function()
					local data = State.data
					State.action("Pin", if data and data.pinnedObject == def.id then "" else def.id)
				end,
			})
			cards[def.id] = { card = card, viewport = viewport, name = name, info = info, pin = pin, pinLabel = pinLabel }
		end
		local bonus = text(page, { Text = "", Size = UDim2.new(1, -12, 0, 22), LayoutOrder = 2, TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.boldFont, TextColor3 = Theme.colors.greenDark })
		headerTexts[collection.id .. "_bonus"] = bonus
	end

	-- Fibre index tab.
	local fibreTab = Kit.button({
		text = "🧶",
		color = "cream",
		size = UDim2.fromOffset(52, 42),
		layoutOrder = 99,
		parent = tabs,
		onClick = function()
			show("fibres")
		end,
	})
	tabButtons.fibres = fibreTab
	local fibrePage = scroller(body)
	fibrePage.Visible = false
	pages.fibres = fibrePage
	listIn(fibrePage)
	text(fibrePage, { Text = "Fibre Index — each new fibre boosts all yarn value forever", Size = UDim2.new(1, -12, 0, 26), LayoutOrder = 0, TextXAlignment = Enum.TextXAlignment.Center })
	for i, fibre in Fibres.list do
		local r = row(fibrePage, i, 72)
		local swatch = Kit.new("Frame", { Size = UDim2.fromOffset(48, 48), Position = UDim2.new(0, 12, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5), BackgroundColor3 = Color3.fromHex(fibre.color), Parent = r })
		Kit.new("UICorner", { CornerRadius = UDim.new(1, 0), Parent = swatch })
		Kit.stroke(2).Parent = swatch
		local name = text(r, { Text = "", Size = UDim2.new(1, -90, 0, 24), Position = UDim2.fromOffset(72, 8) })
		local desc = text(r, { Text = "", Size = UDim2.new(1, -90, 0, 30), Position = UDim2.fromOffset(72, 34), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft, TextWrapped = true })
		fibreRows[fibre.id] = { name = name, desc = desc, swatch = swatch }
	end

	show(selected)

	local function refresh(data: any)
		for id, c in cards do
			local def = Objects.byId[id]
			local count = data.collection[id] or 0
			local unlocked = def.tier <= data.tier
			local seen = count > 0
			c.viewport.ImageColor3 = if seen then Color3.new(1, 1, 1) else Color3.new(0, 0, 0)
			c.viewport.ImageTransparency = if seen then 0 else 0.55
			c.name.Text = if seen then def.name else "???"
			c.info.Text = if seen then string.format("%s · x%d", def.rarity, count) else (if unlocked then "Not yet unwoven" else "🔒 Tier " .. def.tier)
			c.pin.Visible = unlocked
			local pinned = data.pinnedObject == id
			c.pinLabel.Text = if pinned then "Displaying ✓" else "Display"
			Kit.setButtonColor(c.pin, if pinned then "yellow" else "blue")
		end
		for _, collection in Objects.collections do
			local done = data.completedCollections[collection.id] == true
			local have = 0
			for _, def in Objects.byTier[collection.tier] do
				if (data.collection[def.id] or 0) > 0 then
					have += 1
				end
			end
			headerTexts[collection.id].Text = string.format("%s  (%d/4)", collection.name, have)
			headerTexts[collection.id .. "_bonus"].Text = if done
				then "✅ Complete! +" .. Format.percent(Progression.COLLECTION_BONUS) .. " yarn value"
				else "Unweave all four for +" .. Format.percent(Progression.COLLECTION_BONUS) .. " yarn value forever"
		end
		for id, r in fibreRows do
			local fibre = Fibres.byId[id]
			local found = data.discovered[id] == true
			r.name.Text = if found then string.format("%s  ·  +%s value", fibre.name, Format.percent(fibre.indexBonus)) else "??? (Tier " .. fibre.minTier .. "+)"
			r.desc.Text = if found then fibre.description else string.format("About 1 in %s threads", Format.number(1 / fibre.chance))
			r.swatch.BackgroundTransparency = if found then 0 else 0.7
		end
	end
	return { frame = frame, refresh = refresh, firstButton = tabButtons.cosy }
end

---------------------------------------------------------------- Shop

local function buildShop(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local list = scroller(frame)
	listIn(list)
	text(list, { Text = "Passes — forever boosts", Size = UDim2.new(1, -12, 0, 26), LayoutOrder = 0 })
	local passRows = {}
	local first: GuiObject? = nil
	for i, key in Monetisation.passOrder do
		local pass = Monetisation.passes[key]
		local r = row(list, i, 84)
		iconBox(r, pass.icon, Theme.colors.cream)
		text(r, { Text = pass.name, Size = UDim2.new(1, -270, 0, 28), Position = UDim2.fromOffset(88, 12) })
		text(r, { Text = pass.description, Size = UDim2.new(1, -270, 0, 36), Position = UDim2.fromOffset(88, 42), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft, TextWrapped = true })
		local button, label = Kit.button({
			text = "",
			color = "purple",
			size = UDim2.fromOffset(150, 56),
			position = UDim2.new(1, -12, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			parent = r,
			onClick = function()
				State.purchase("pass", key)
			end,
		})
		first = first or button
		passRows[key] = { button = button, label = label }
	end
	text(list, { Text = "Treats", Size = UDim2.new(1, -12, 0, 26), LayoutOrder = 50 })
	local productRows = {}
	for i, key in Monetisation.productOrder do
		local product = Monetisation.products[key]
		local r = row(list, 50 + i, 84)
		iconBox(r, product.icon, Theme.colors.cream)
		text(r, { Text = product.name, Size = UDim2.new(1, -270, 0, 28), Position = UDim2.fromOffset(88, 12) })
		local desc = text(r, { Text = product.description, Size = UDim2.new(1, -270, 0, 36), Position = UDim2.fromOffset(88, 42), Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft, TextWrapped = true })
		local button, label = Kit.button({
			text = "",
			color = "pink",
			size = UDim2.fromOffset(150, 56),
			position = UDim2.new(1, -12, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			parent = r,
			onClick = function()
				State.purchase("product", key)
			end,
		})
		productRows[key] = { button = button, label = label, desc = desc }
	end
	local function refresh(data: any)
		for key, r in passRows do
			local pass = Monetisation.passes[key]
			if data.passes[key] then
				r.label.Text = "OWNED"
				Kit.setButtonColor(r.button, "grey")
			elseif pass.assetId == 0 then
				r.label.Text = "Soon"
				Kit.setButtonColor(r.button, "grey")
			else
				r.label.Text = "R$ " .. pass.priceHint
				Kit.setButtonColor(r.button, "purple")
			end
		end
		for key, r in productRows do
			local product = Monetisation.products[key]
			r.label.Text = if product.assetId == 0 then "Soon" else "R$ " .. product.priceHint
			Kit.setButtonColor(r.button, if product.assetId == 0 then "grey" else "pink")
			if product.kind == "coins" then
				r.desc.Text = string.format("%s coins right now (%s)", Format.number(data.income * product.amount), product.description)
			end
		end
	end
	return { frame = frame, refresh = refresh, firstButton = first }
end

---------------------------------------------------------------- Daily

local function buildDaily(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	text(frame, { Text = "Come back every day for bigger gifts. Miss two days and the streak restarts.", Size = UDim2.new(1, -20, 0, 24), Position = UDim2.fromOffset(10, 4), TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.bodyFont })
	local strip = Kit.new("Frame", { Size = UDim2.new(1, -20, 0, 150), Position = UDim2.fromOffset(10, 40), BackgroundTransparency = 1, Parent = frame })
	Kit.new("UIListLayout", { FillDirection = Enum.FillDirection.Horizontal, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center, SortOrder = Enum.SortOrder.LayoutOrder, Parent = strip })
	local days = {}
	for i, reward in Progression.dailyRewards do
		local card = Kit.card({ Size = UDim2.fromOffset(76, 140), BackgroundColor3 = Theme.colors.paper, LayoutOrder = i, Parent = strip })
		text(card, { Text = "Day " .. i, Size = UDim2.new(1, -8, 0, 24), Position = UDim2.fromOffset(4, 6), TextXAlignment = Enum.TextXAlignment.Center })
		Kit.label({ Text = if reward.boostMinutes > 0 then "🔥" else "🪙", Size = UDim2.fromOffset(44, 44), Position = UDim2.new(0.5, 0, 0, 36), AnchorPoint = Vector2.new(0.5, 0), Stroke = false, Parent = card })
		text(card, { Text = if reward.boostMinutes > 0 then reward.boostMinutes .. "m 2x" else Format.duration(reward.coinsSeconds), Size = UDim2.new(1, -8, 0, 20), Position = UDim2.fromOffset(4, 88), TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.boldFont })
		text(card, { Text = "of income", Size = UDim2.new(1, -8, 0, 16), Position = UDim2.fromOffset(4, 110), TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.bodyFont, TextColor3 = Theme.colors.inkSoft, Visible = reward.boostMinutes == 0 })
		days[i] = card
	end
	local claim, claimLabel = Kit.button({
		text = "CLAIM",
		color = "green",
		size = UDim2.fromOffset(260, 64),
		position = UDim2.new(0.5, 0, 0, 210),
		anchor = Vector2.new(0.5, 0),
		parent = frame,
		onClick = function()
			State.action("Daily")
		end,
	})
	local function refresh(data: any)
		for i, card in days do
			card.BackgroundColor3 = if i == data.dailyDay then Theme.colors.yellow else Theme.colors.paper
		end
		if data.dailyReady then
			claimLabel.Text = "CLAIM 🪙 " .. Format.number(data.dailyCoins)
			Kit.setButtonColor(claim, "green")
		else
			claimLabel.Text = "Next gift in " .. Format.duration(data.nextDaily - State.now())
			Kit.setButtonColor(claim, "grey")
		end
	end
	return { frame = frame, refresh = refresh, firstButton = claim }
end

---------------------------------------------------------------- Re-Spin

local function buildRespin(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	text(frame, {
		Text = "Re-Spin rewinds your coins, upgrades, equipment and machines for Golden Threads.\nEach Golden Thread gives +10% yarn value and +3% pull speed forever.\nYour collection, Fibre Index and passes are kept.",
		Size = UDim2.new(1, -40, 0, 96),
		Position = UDim2.fromOffset(20, 6),
		TextXAlignment = Enum.TextXAlignment.Center,
		Font = Theme.bodyFont,
		TextWrapped = true,
		TextScaled = true,
	})
	local reward = text(frame, { Text = "", Size = UDim2.new(1, -40, 0, 44), Position = UDim2.fromOffset(20, 116), TextXAlignment = Enum.TextXAlignment.Center, TextColor3 = Theme.colors.yellowDark })
	local owned = text(frame, { Text = "", Size = UDim2.new(1, -40, 0, 24), Position = UDim2.fromOffset(20, 164), TextXAlignment = Enum.TextXAlignment.Center, Font = Theme.boldFont })
	local armed = false
	local button, label
	button, label = Kit.button({
		text = "RE-SPIN",
		color = "yellow",
		size = UDim2.fromOffset(280, 66),
		position = UDim2.new(0.5, 0, 0, 206),
		anchor = Vector2.new(0.5, 0),
		parent = frame,
		onClick = function()
			local data = State.data
			if not data or data.respinReward < 1 then
				return
			end
			if not armed then
				armed = true
				label.Text = "TAP AGAIN TO CONFIRM"
				Kit.setButtonColor(button, "pink")
				task.delay(4, function()
					armed = false
					if State.data then
						Panels.refresh(State.data)
					end
				end)
				return
			end
			armed = false
			State.action("Respin")
		end,
	})
	local function refresh(data: any)
		reward.Text = if data.respinReward >= 1
			then string.format("Re-Spin now for 🌟 %s Golden Threads", Format.number(data.respinReward))
			elseif data.tier < Progression.RESPIN_MIN_TIER then "Unlocks with the Grand Loom (Tier " .. Progression.RESPIN_MIN_TIER .. ")"
			else "Earn more coins this run to earn Golden Threads"
		owned.Text = string.format("You have 🌟 %s  ·  Re-Spins: %d", Format.number(data.goldenThreads), data.respins)
		if not armed then
			label.Text = "RE-SPIN"
			Kit.setButtonColor(button, if data.respinReward >= 1 then "yellow" else "grey")
		end
	end
	return { frame = frame, refresh = refresh, firstButton = button }
end

---------------------------------------------------------------- Settings

local function buildSettings(): Panel
	local frame = Kit.new("Frame", { Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	local list = scroller(frame)
	listIn(list)
	local toggles = {}
	local first: GuiObject? = nil
	for i, item in { { "music", "🎵 Music" }, { "sfx", "🔊 Sound effects" }, { "lowDetail", "📱 Low detail (fewer particles)" } } do
		local r = row(list, i, 64)
		text(r, { Text = item[2], Size = UDim2.new(1, -200, 0, 30), Position = UDim2.new(0, 16, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5) })
		local button, label = Kit.button({
			text = "ON",
			color = "green",
			size = UDim2.fromOffset(120, 46),
			position = UDim2.new(1, -12, 0.5, 0),
			anchor = Vector2.new(1, 0.5),
			parent = r,
			onClick = function()
				State.action("Toggle", item[1])
			end,
		})
		first = first or button
		toggles[item[1]] = { button = button, label = label }
	end
	local stats = text(list, { Text = "", Size = UDim2.new(1, -12, 0, 140), LayoutOrder = 10, Font = Theme.bodyFont, TextWrapped = true, TextScaled = true, TextYAlignment = Enum.TextYAlignment.Top })
	local function refresh(data: any)
		for key, t in toggles do
			local on = data.settings[key] == true
			t.label.Text = if on then "ON" else "OFF"
			Kit.setButtonColor(t.button, if on then "green" else "grey")
		end
		stats.Text = table.concat({
			"Threads pulled: " .. Format.number(data.totalThreads),
			"Objects unwoven: " .. Format.number(data.totalObjects),
			"Coins earned (all time): " .. Format.number(data.totalCoins),
			"Yarn value: " .. Format.multiplier(data.valueMult) .. "   ·   Luck: " .. Format.multiplier(data.luck),
			"Pull speed: " .. Format.number(data.pullRate) .. " threads/s",
			if data.persistent then "Progress saves automatically." else "⚠️ Progress is NOT being saved on this server.",
		}, "\n")
	end
	return { frame = frame, refresh = refresh, firstButton = first }
end

---------------------------------------------------------------- framework

local builders: { [string]: () -> Panel } = {
	Upgrades = buildUpgrades,
	Equipment = buildEquipment,
	Machines = buildMachines,
	Collection = buildCollection,
	Shop = buildShop,
	Daily = buildDaily,
	Respin = buildRespin,
	Settings = buildSettings,
}

local titles = {
	Upgrades = "✋ Upgrades",
	Equipment = "🛠️ Equipment",
	Machines = "🤖 Machines",
	Collection = "📖 Collection",
	Shop = "🛍️ Shop",
	Daily = "🎁 Daily Gift",
	Respin = "✨ Re-Spin",
	Settings = "⚙️ Settings",
}

function Panels.isOpen(): boolean
	return current ~= nil
end

function Panels.close()
	if not current then
		return
	end
	current = nil
	local scale = window:FindFirstChildOfClass("UIScale") :: UIScale
	Kit.tween(scale, 0.15, { Scale = 0.85 }, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
	Kit.tween(overlay, 0.15, { BackgroundTransparency = 1 })
	task.delay(0.15, function()
		if not current then
			overlay.Visible = false
		end
	end)
	GuiService.SelectedObject = nil
	State.emit("UiClick")
end

function Panels.open(id: string)
	if current == id then
		Panels.close()
		return
	end
	local existing = panels[id]
	if not existing then
		local builder = builders[id]
		if not builder then
			return
		end
		local built = builder()
		built.frame.Parent = content
		panels[id] = built
		existing = built
	end
	local panel = existing :: Panel
	for key, p in panels do
		p.frame.Visible = key == id
	end
	current = id
	titleLabel.Text = titles[id] or id
	if State.data then
		panel.refresh(State.data)
	end
	overlay.Visible = true
	overlay.BackgroundTransparency = 1
	Kit.tween(overlay, 0.2, { BackgroundTransparency = 0.45 })
	local scale = window:FindFirstChildOfClass("UIScale") :: UIScale
	scale.Scale = 0.8
	Kit.tween(scale, 0.3, { Scale = 1 }, Enum.EasingStyle.Back)
	if UserInputService.GamepadEnabled and panel.firstButton then
		GuiService.SelectedObject = panel.firstButton
	end
	State.emit("UiClick")
end

function Panels.refresh(data: any)
	if current and panels[current] then
		panels[current].refresh(data)
	end
end

function Panels.build(root: Frame)
	overlay = Kit.new("Frame", {
		Name = "Overlay",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Theme.colors.shadow,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 20,
		Parent = root,
	})
	local blocker = Kit.new("TextButton", {
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Text = "",
		AutoButtonColor = false,
		Selectable = false,
		Parent = overlay,
	})
	blocker.Activated:Connect(Panels.close)

	window = Kit.card({
		Name = "Window",
		Size = UDim2.fromOffset(720, 500),
		Position = UDim2.fromScale(0.5, 0.52),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Parent = overlay,
	})
	Kit.new("UIScale", { Parent = window })
	Kit.new("UISizeConstraint", { MaxSize = Vector2.new(720, 500), Parent = window })
	local titleBar = Kit.new("Frame", {
		Size = UDim2.new(1, 0, 0, 56),
		BackgroundColor3 = Theme.colors.pink,
		Parent = window,
	})
	Kit.corner().Parent = titleBar
	Kit.stroke().Parent = titleBar
	titleLabel = Kit.label({ Text = "", Size = UDim2.new(1, -120, 0.7, 0), Position = UDim2.new(0, 18, 0.5, 0), AnchorPoint = Vector2.new(0, 0.5), TextXAlignment = Enum.TextXAlignment.Left, Stroke = 2.5, Parent = titleBar })
	Kit.button({
		text = "✕",
		color = "pink",
		size = UDim2.fromOffset(52, 46),
		position = UDim2.new(1, -8, 0.5, 0),
		anchor = Vector2.new(1, 0.5),
		parent = titleBar,
		onClick = Panels.close,
	})
	content = Kit.new("Frame", {
		Name = "Content",
		Size = UDim2.new(1, -24, 1, -76),
		Position = UDim2.fromOffset(12, 66),
		BackgroundTransparency = 1,
		Parent = window,
	})

	State.observe(Panels.refresh)
	-- Daily countdown keeps ticking while open.
	task.spawn(function()
		while true do
			task.wait(1)
			if current == "Daily" and State.data then
				Panels.refresh(State.data)
			end
		end
	end)
	UserInputService.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.ButtonB or input.KeyCode == Enum.KeyCode.Escape then
			Panels.close()
		end
	end)
end

return Panels
