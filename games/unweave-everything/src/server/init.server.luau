--!strict
-- Server bootstrap. Each service exposes init() (create state, no yielding on other services)
-- and start() (connect events, begin loops). Order matters only for init.
--
-- Characters do not auto-load until the world is built (CharacterAutoLoads is false in
-- default.project.json), so nobody spawns into an empty map and falls.

local Players = game:GetService("Players")

local Services = script:WaitForChild("Services")

local order = {
	"DataService",
	"PlayerService",
	"WorkstationService",
	"UnravelService",
	"ShopService",
	"MonetisationService",
	"DebugService",
}

-- One failing service must not stop the rest from loading; report it loudly instead.
local function run(name: string, phase: string, fn: () -> ())
	local ok, err = pcall(fn :: any)
	if not ok then
		warn(string.format("[Unweave Everything!] %s.%s failed: %s", name, phase, tostring(err)))
	end
end

local loaded = {}
for _, name in order do
	run(name, "require", function()
		loaded[name] = require(Services:WaitForChild(name)) :: any
	end)
end
for _, name in order do
	if loaded[name] then
		run(name, "init", loaded[name].init)
	end
end
for _, name in order do
	if loaded[name] then
		run(name, "start", loaded[name].start)
	end
end

-- The world exists now: let characters spawn, including anyone who joined during startup.
Players.CharacterAutoLoads = true
for _, player in Players:GetPlayers() do
	if not player.Character then
		task.spawn(player.LoadCharacter, player)
	end
end

print("[Unweave Everything!] server ready")
