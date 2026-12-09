--!strict
-- Hold-to-pull input for every platform:
--   PC       hold left mouse on your knitted object, or hold E / F
--   Touch    hold the big PULL button (or touch and hold your object)
--   Console  hold R2 or X / A on the PULL prompt
-- Several sources can hold at once; the player is pulling while any of them is held.
-- Only changes are sent to the server (and rate limited there).

local ContextActionService = game:GetService("ContextActionService")
local Players = game:GetService("Players")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local InputController = {}

local player = Players.LocalPlayer
local sources: { [string]: boolean } = {}
local holding = false
local holdChanged = Instance.new("BindableEvent")
InputController.holdChanged = holdChanged.Event

local function refresh()
	local any = next(sources) ~= nil
	if any ~= holding then
		holding = any
		Net.event("Pull"):FireServer(holding)
		holdChanged:Fire(holding)
	end
end

function InputController.isHolding(): boolean
	return holding
end

-- UI buttons (the PULL button) call this with their own source name.
function InputController.setSource(name: string, down: boolean)
	if down then
		sources[name] = true
	else
		sources[name] = nil
	end
	refresh()
end

local function myPlot(): Model?
	local plots = Workspace:FindFirstChild("Plots")
	local name = player:GetAttribute("Plot")
	return if plots and type(name) == "string" then plots:FindFirstChild(name) :: Model? else nil
end

local function pointerOnObject(position: Vector2): boolean
	local plot = myPlot()
	local camera = Workspace.CurrentCamera
	if not plot or not camera then
		return false
	end
	local display = plot:FindFirstChild("Display")
	if not display then
		return false
	end
	local ray = camera:ViewportPointToRay(position.X, position.Y)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { display, plot:FindFirstChild("Pedestal") :: Instance, plot:FindFirstChild("Cushion") :: Instance }
	local hit = Workspace:Raycast(ray.Origin, ray.Direction * 400, params)
	return hit ~= nil
end

function InputController.init()
	ContextActionService:BindAction("UnweavePull", function(_, state)
		if state == Enum.UserInputState.Begin then
			InputController.setSource("key", true)
		elseif state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel then
			InputController.setSource("key", false)
		end
		return Enum.ContextActionResult.Sink
	end, false, Enum.KeyCode.E, Enum.KeyCode.F, Enum.KeyCode.ButtonR2, Enum.KeyCode.ButtonX)

	UserInputService.InputBegan:Connect(function(input, processed)
		if processed then
			return
		end
		local isMouse = input.UserInputType == Enum.UserInputType.MouseButton1
		local isTouch = input.UserInputType == Enum.UserInputType.Touch
		if (isMouse or isTouch) and pointerOnObject(Vector2.new(input.Position.X, input.Position.Y)) then
			local key = if isTouch then "touch" .. tostring(input) else "mouse"
			InputController.setSource(key, true)
			local connection
			connection = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
				if input.UserInputState == Enum.UserInputState.End or input.UserInputState == Enum.UserInputState.Cancel then
					connection:Disconnect()
					InputController.setSource(key, false)
				end
			end)
		end
	end)

	UserInputService.InputEnded:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			InputController.setSource("mouse", false)
		end
	end)

	-- Never get stuck pulling when the window loses focus or the character resets.
	UserInputService.WindowFocusReleased:Connect(function()
		table.clear(sources)
		refresh()
	end)
	player.CharacterRemoving:Connect(function()
		table.clear(sources)
		refresh()
	end)
end

return InputController
