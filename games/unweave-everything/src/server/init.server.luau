--!strict
-- Server bootstrap. Each service exposes init() (create state, no yielding on other services)
-- and start() (connect events, begin loops). Order matters only for init.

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

local loaded = {}
for _, name in order do
	loaded[name] = require(Services:WaitForChild(name)) :: any
end
for _, name in order do
	loaded[name].init()
end
for _, name in order do
	loaded[name].start()
end

print("[Unweave Everything!] server ready")
