--!strict
-- Every remote in one place. The server creates them; clients wait for them.
--
-- Client -> server (all validated and rate limited on the server):
--   Pull(holding: boolean)
--   Action(name: string, arg: string?)   -- shop, upgrades, settings, daily, Re-Spin...
--   Purchase(kind: "pass" | "product", key: string)
-- Server -> client:
--   State(snapshot)                      -- full player state, throttled
--   Event(kind: string, payload)         -- discoveries, completions, toasts

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Net = {}

local EVENTS = { "Pull", "Action", "Purchase", "State", "Event" }

local folder: Folder

if RunService:IsServer() then
	local existing = ReplicatedStorage:FindFirstChild("Remotes")
	if existing then
		existing:Destroy()
	end
	folder = Instance.new("Folder")
	folder.Name = "Remotes"
	for _, name in EVENTS do
		local remote = Instance.new("RemoteEvent")
		remote.Name = name
		remote.Parent = folder
	end
	folder.Parent = ReplicatedStorage
else
	folder = ReplicatedStorage:WaitForChild("Remotes") :: Folder
end

function Net.event(name: string): RemoteEvent
	return folder:WaitForChild(name) :: RemoteEvent
end

return Net
