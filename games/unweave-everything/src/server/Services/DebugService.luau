--!strict
-- Studio-only QA commands, typed in chat. Disabled in live servers, so they can never be
-- used to cheat. Useful for checking late-game objects and balance quickly.
--   /coins 1e9      add coins
--   /tier 5         set equipment tier
--   /object dragon  display a specific object
--   /fill           fill the spool
--   /reset          wipe your profile (this session only unless it saves)

local RunService = game:GetService("RunService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Objects = require(Shared.Config.Objects)
local Progression = require(Shared.Config.Progression)
local ProfileTemplate = require(Shared.ProfileTemplate)
local PlayerService = require(script.Parent.PlayerService)
local WorkstationService = require(script.Parent.WorkstationService)

local DebugService = {}

local function run(player: Player, message: string)
	local rt = PlayerService.get(player)
	if not rt then
		return
	end
	local command, rawArg = string.match(message, "^/(%a+)%s*(%S*)")
	if not command then
		return
	end
	local arg: string = rawArg or ""
	local p = rt.profile
	local plot = WorkstationService.getPlot(player)
	if command == "coins" then
		PlayerService.addCoins(rt, tonumber(arg) or 1e6)
	elseif command == "tier" then
		p.tier = math.clamp(tonumber(arg) or p.tier, 1, #Progression.equipment)
		p.bestTier = math.max(p.bestTier, p.tier)
		if plot then
			WorkstationService.refreshEquipment(plot, p.tier)
		end
	elseif command == "object" and Objects.byId[arg] then
		p.currentObject = arg
		p.currentProgress = 0
		rt.completing = false
		if plot then
			WorkstationService.setObject(plot, arg, 0)
		end
	elseif command == "fill" then
		p.spoolThreads = 1e300
	elseif command == "reset" then
		local fresh = ProfileTemplate.new()
		table.clear(p :: any)
		for k, v in fresh :: any do
			(p :: any)[k] = v
		end
		if plot then
			WorkstationService.refreshEquipment(plot, 1)
			WorkstationService.refreshBot(plot, false)
			WorkstationService.setObject(plot, "sock", 0)
		end
	else
		return
	end
	PlayerService.markDirty(rt)
end

function DebugService.init() end

function DebugService.start()
	if not RunService:IsStudio() then
		return
	end
	local function hook(player: Player)
		player.Chatted:Connect(function(message)
			run(player, message)
		end)
	end
	Players.PlayerAdded:Connect(hook)
	for _, player in Players:GetPlayers() do
		hook(player)
	end
	print("[Debug] Studio QA commands enabled: /coins /tier /object /fill /reset")
end

return DebugService
