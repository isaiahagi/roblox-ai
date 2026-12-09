--!strict
-- Small UI construction kit: declarative instance creation, chunky animated buttons,
-- progress bars and helpers shared by the HUD and panels.

local TweenService = game:GetService("TweenService")

local Theme = require(script.Parent.Theme)

local Kit = {}

type Props = { [string]: any }

-- Kit.new("Frame", { Size = ..., [Kit.Children] = {...} })
function Kit.new(className: string, props: Props?, children: { Instance }?): any
	local instance = Instance.new(className)
	local parent = nil
	if props then
		for key, value in props do
			if key == "Parent" then
				parent = value
			else
				(instance :: any)[key] = value
			end
		end
	end
	if children then
		for _, child in children do
			child.Parent = instance
		end
	end
	if parent then
		instance.Parent = parent
	end
	return instance
end

function Kit.corner(radius: UDim?): UICorner
	return Kit.new("UICorner", { CornerRadius = radius or Theme.radius })
end

function Kit.stroke(thickness: number?, color: Color3?): UIStroke
	return Kit.new("UIStroke", {
		Thickness = thickness or Theme.stroke,
		Color = color or Theme.colors.ink,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

function Kit.textStroke(thickness: number?, color: Color3?): UIStroke
	return Kit.new("UIStroke", {
		Thickness = thickness or 2,
		Color = color or Theme.colors.ink,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
	})
end

function Kit.padding(px: number): UIPadding
	local u = UDim.new(0, px)
	return Kit.new("UIPadding", { PaddingTop = u, PaddingBottom = u, PaddingLeft = u, PaddingRight = u })
end

function Kit.list(direction: Enum.FillDirection, gap: number, align: Enum.HorizontalAlignment?): UIListLayout
	return Kit.new("UIListLayout", {
		FillDirection = direction,
		Padding = UDim.new(0, gap),
		SortOrder = Enum.SortOrder.LayoutOrder,
		HorizontalAlignment = align or Enum.HorizontalAlignment.Center,
		VerticalAlignment = Enum.VerticalAlignment.Center,
	})
end

function Kit.label(props: Props): TextLabel
	local label = Kit.new("TextLabel", {
		BackgroundTransparency = 1,
		Font = Theme.font,
		TextColor3 = Theme.colors.white,
		TextScaled = true,
		Size = UDim2.fromScale(1, 1),
	})
	for key, value in props do
		if key ~= "Stroke" then
			(label :: any)[key] = value
		end
	end
	if props.Stroke ~= false then
		local stroke = Kit.textStroke(if type(props.Stroke) == "number" then props.Stroke else 2)
		stroke.Parent = label
	end
	return label
end

function Kit.maxText(label: TextLabel, max: number)
	Kit.new("UITextSizeConstraint", { MaxTextSize = max, Parent = label })
end

function Kit.tween(instance: Instance, time: number, props: Props, style: Enum.EasingStyle?, direction: Enum.EasingDirection?): Tween
	local tween = TweenService:Create(
		instance,
		TweenInfo.new(time, style or Enum.EasingStyle.Quad, direction or Enum.EasingDirection.Out),
		props
	)
	tween:Play()
	return tween
end

export type ButtonOptions = {
	text: string?,
	color: string?,
	size: UDim2?,
	position: UDim2?,
	anchor: Vector2?,
	textSize: number?,
	onClick: (() -> ())?,
	repeatWhileHeld: boolean?, -- keep firing while held (bulk buying)
	layoutOrder: number?,
	parent: Instance?,
	name: string?,
}

-- A chunky 3D-style button: coloured face over a darker "edge" that squashes when pressed.
function Kit.button(options: ButtonOptions): (TextButton, TextLabel)
	local palette = Theme.buttons[options.color or "pink"] or Theme.buttons.pink
	local button = Kit.new("TextButton", {
		Name = options.name or "Button",
		Size = options.size or UDim2.fromOffset(160, 52),
		Position = options.position or UDim2.new(),
		AnchorPoint = options.anchor or Vector2.zero,
		BackgroundColor3 = palette[2],
		AutoButtonColor = false,
		Text = "",
		LayoutOrder = options.layoutOrder or 0,
		Selectable = true,
	})
	Kit.corner(UDim.new(0, 12)).Parent = button
	Kit.stroke(Theme.stroke).Parent = button
	local scale = Kit.new("UIScale", { Parent = button })
	local face = Kit.new("Frame", {
		Name = "Face",
		Size = UDim2.new(1, 0, 1, -5),
		BackgroundColor3 = palette[1],
		Parent = button,
	})
	Kit.corner(UDim.new(0, 12)).Parent = face
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(225, 225, 225)),
		Rotation = 90,
		Parent = face,
	})
	local label = Kit.label({
		Name = "Label",
		Text = options.text or "",
		Size = UDim2.new(1, -12, 0.78, 0),
		Position = UDim2.fromScale(0.5, 0.5),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Parent = face,
	})
	if options.textSize then
		Kit.maxText(label, options.textSize)
	end

	local pressed = false
	local function press(down: boolean)
		pressed = down
		face.Position = if down then UDim2.fromOffset(0, 4) else UDim2.new()
		Kit.tween(scale, 0.08, { Scale = if down then 0.95 else 1 })
	end
	button.MouseEnter:Connect(function()
		if not pressed then
			Kit.tween(scale, 0.12, { Scale = 1.05 }, Enum.EasingStyle.Back)
		end
	end)
	button.MouseLeave:Connect(function()
		press(false)
	end)
	button.SelectionGained:Connect(function()
		Kit.tween(scale, 0.12, { Scale = 1.06 }, Enum.EasingStyle.Back)
	end)
	button.SelectionLost:Connect(function()
		Kit.tween(scale, 0.12, { Scale = 1 })
	end)

	local holdToken = 0
	button.MouseButton1Down:Connect(function()
		press(true)
		if options.repeatWhileHeld and options.onClick then
			holdToken += 1
			local token = holdToken
			task.delay(0.45, function()
				local interval = 0.16
				while pressed and token == holdToken do
					options.onClick()
					task.wait(interval)
					interval = math.max(0.05, interval * 0.85)
				end
			end)
		end
	end)
	button.MouseButton1Up:Connect(function()
		holdToken += 1
		press(false)
	end)
	button.Activated:Connect(function()
		if options.onClick then
			options.onClick()
		end
	end)
	if options.parent then
		button.Parent = options.parent
	end
	return button, label
end

function Kit.setButtonColor(button: TextButton, color: string)
	local palette = Theme.buttons[color] or Theme.buttons.pink
	button.BackgroundColor3 = palette[2]
	local face = button:FindFirstChild("Face") :: Frame?
	if face then
		face.BackgroundColor3 = palette[1]
	end
end

-- Rounded progress bar. Returns the frame and a setter(fraction, animate?).
function Kit.bar(props: Props, fillColor: Color3): (Frame, (number, boolean?) -> ())
	local frame = Kit.new("Frame", {
		BackgroundColor3 = Theme.colors.ink,
		BackgroundTransparency = 0.2,
	})
	for key, value in props do
		(frame :: any)[key] = value
	end
	Kit.corner(UDim.new(1, 0)).Parent = frame
	Kit.stroke(2).Parent = frame
	local fill = Kit.new("Frame", {
		Name = "Fill",
		BackgroundColor3 = fillColor,
		Size = UDim2.fromScale(0, 1),
		Parent = frame,
	})
	Kit.corner(UDim.new(1, 0)).Parent = fill
	Kit.new("UIGradient", {
		Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(210, 210, 210)),
		Rotation = 90,
		Parent = fill,
	})
	local function set(fraction: number, animate: boolean?)
		local size = UDim2.fromScale(math.clamp(fraction, 0, 1), 1)
		if animate then
			Kit.tween(fill, 0.25, { Size = size })
		else
			fill.Size = size
		end
	end
	return frame, set
end

-- A cream card with ink outline.
function Kit.card(props: Props): Frame
	local frame = Kit.new("Frame", {
		BackgroundColor3 = Theme.colors.cream,
	})
	for key, value in props do
		(frame :: any)[key] = value
	end
	Kit.corner().Parent = frame
	Kit.stroke().Parent = frame
	return frame
end

-- Small pop animation for feedback (numbers changing, items bought).
function Kit.pop(instance: GuiObject, amount: number?)
	local scale = instance:FindFirstChildOfClass("UIScale") or Kit.new("UIScale", { Parent = instance })
	scale.Scale = 1 + (amount or 0.15)
	Kit.tween(scale, 0.35, { Scale = 1 }, Enum.EasingStyle.Back)
end

return Kit
