--!strict
-- Hand-over-hand pulling pose for every player who is pulling at their workstation.
--
-- Default Roblox animations keep playing; while a player's plot reports Pulling, their arms are
-- blended towards an alternating reach-and-draw motion by overriding the shoulder and elbow
-- Motor6D.Transform after the Animator has written it (RunService.Stepped). Works for R15 and R6.

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local CharacterAnimator = {}

type Rig = {
	character: Model,
	rightShoulder: Motor6D?,
	leftShoulder: Motor6D?,
	rightElbow: Motor6D?,
	leftElbow: Motor6D?,
	waist: Motor6D?,
	r6: boolean,
	blend: number,
	phase: number,
}

local rigs: { [Player]: Rig } = {}

local function find(character: Model, name: string): Motor6D?
	local motor = character:FindFirstChild(name, true)
	return if motor and motor:IsA("Motor6D") then motor else nil
end

local function bind(plr: Player, character: Model)
	local r6 = character:FindFirstChild("Torso") ~= nil
	rigs[plr] = {
		character = character,
		rightShoulder = find(character, if r6 then "Right Shoulder" else "RightShoulder"),
		leftShoulder = find(character, if r6 then "Left Shoulder" else "LeftShoulder"),
		rightElbow = if r6 then nil else find(character, "RightElbow"),
		leftElbow = if r6 then nil else find(character, "LeftElbow"),
		waist = if r6 then nil else find(character, "Waist"),
		r6 = r6,
		blend = 0,
		phase = math.random() * math.pi * 2,
	}
end

local function track(plr: Player)
	plr.CharacterAdded:Connect(function(character)
		-- Motors are created as the rig assembles; bind once the arms exist.
		character:WaitForChild(if character:FindFirstChild("Torso") then "Right Arm" else "RightUpperArm", 5)
		bind(plr, character)
	end)
	if plr.Character then
		task.spawn(bind, plr, plr.Character)
	end
end

local function isPulling(plr: Player, plots: Instance?): boolean
	local name = plr:GetAttribute("Plot")
	if not plots or type(name) ~= "string" then
		return false
	end
	local plot = plots:FindFirstChild(name)
	return plot ~= nil and plot:GetAttribute("Pulling") == true
end

-- Applies `extra` on top of whatever the Animator wrote this frame, weighted by `blend`.
local function overlay(motor: Motor6D?, extra: CFrame, blend: number)
	if motor then
		motor.Transform = motor.Transform:Lerp(motor.Transform * extra, blend)
	end
end

function CharacterAnimator.start()
	for _, plr in Players:GetPlayers() do
		track(plr)
	end
	Players.PlayerAdded:Connect(track)
	Players.PlayerRemoving:Connect(function(plr)
		rigs[plr] = nil
	end)

	RunService.Stepped:Connect(function(_, dt)
		local plots = Workspace:FindFirstChild("Plots")
		for plr, rig in rigs do
			if not rig.character.Parent then
				rigs[plr] = nil
				continue
			end
			local target = if isPulling(plr, plots) then 1 else 0
			rig.blend += (target - rig.blend) * (1 - math.exp(-10 * dt))
			if rig.blend < 0.01 then
				continue
			end
			rig.phase += dt * 9
			local b = rig.blend
			-- Each arm reaches forward and up, then draws back down; the two arms are half a cycle apart.
			local r = math.sin(rig.phase)
			local l = math.sin(rig.phase + math.pi)
			local reach = 1.25
			local swing = 0.45
			if rig.r6 then
				-- R6 shoulders rotate about their local Z axis; the sign differs per side.
				overlay(rig.rightShoulder, CFrame.Angles(0, 0, reach + r * swing), b)
				overlay(rig.leftShoulder, CFrame.Angles(0, 0, -(reach + l * swing)), b)
			else
				overlay(rig.rightShoulder, CFrame.Angles(reach + r * swing, 0, -0.15), b)
				overlay(rig.leftShoulder, CFrame.Angles(reach + l * swing, 0, 0.15), b)
				-- Elbows bend more on the draw stroke.
				overlay(rig.rightElbow, CFrame.Angles(0.35 - r * 0.35, 0, 0), b)
				overlay(rig.leftElbow, CFrame.Angles(0.35 - l * 0.35, 0, 0), b)
				-- A small lean back and twist with every pull.
				overlay(rig.waist, CFrame.Angles(0.12 + math.abs(r) * 0.06, r * 0.08, 0), b)
			end
		end
	end)
end

return CharacterAnimator
