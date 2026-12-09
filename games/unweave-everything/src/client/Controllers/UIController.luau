--!strict
-- Creates the ScreenGui, keeps it scaled for every screen size, and assembles the HUD,
-- panels and feedback layers.

local Players = game:GetService("Players")
local StarterGui = game:GetService("StarterGui")

local UI = script.Parent.Parent:WaitForChild("UI")
local Kit = require(UI.Kit)
local Hud = require(UI.Hud)
local Panels = require(UI.Panels)
local Feedback = require(UI.Feedback)

local UIController = {}

local REFERENCE = Vector2.new(1280, 760)

function UIController.init() end

function UIController.start()
	local player = Players.LocalPlayer
	local gui = Kit.new("ScreenGui", {
		Name = "UnweaveHud",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
		ScreenInsets = Enum.ScreenInsets.CoreUISafeInsets,
		Parent = player:WaitForChild("PlayerGui"),
	})

	-- The root frame is laid out at a 1280x760 reference size and scaled to fit the screen,
	-- so the same layout works on phones, tablets, monitors and TVs.
	local root = Kit.new("Frame", {
		Name = "Root",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Parent = gui,
	})
	local scale = Kit.new("UIScale", { Parent = root })
	-- Fit the safe area the ScreenGui actually gets (it excludes notches and the top bar).
	local function resize()
		local area = gui.AbsoluteSize
		if area.X <= 0 or area.Y <= 0 then
			return
		end
		local s = math.clamp(math.min(area.X / REFERENCE.X, area.Y / REFERENCE.Y), 0.45, 1.6)
		scale.Scale = s
		root.Size = UDim2.fromOffset(area.X / s, area.Y / s)
	end
	gui:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize)
	resize()

	local handles = Hud.build(root, Panels.open)
	Panels.build(root)
	Feedback.build(root, handles)

	pcall(function()
		StarterGui:SetCoreGuiEnabled(Enum.CoreGuiType.Backpack, false)
	end)
end

return UIController
