--!strict
-- Client-side mirror of the server's player snapshot, plus a tiny event bus for server Events.
-- UI and visuals read from here; nothing here is authoritative.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Net = require(Shared.Net)

local State = {}

State.data = nil :: { [string]: any }?
State.serverOffset = 0 -- os.time() difference, for countdowns

local changed = Instance.new("BindableEvent")
State.changed = changed.Event

local listeners: { [string]: { (any) -> () } } = {}

-- Connects to snapshot changes and immediately replays the latest snapshot if one arrived
-- before the caller subscribed.
function State.observe(callback: (any) -> ()): RBXScriptConnection
	local connection = State.changed:Connect(callback)
	if State.data then
		task.spawn(callback, State.data)
	end
	return connection
end

-- Subscribe to a server Event kind ("Completed", "Fibres", "Sold", ...). Returns an unsubscribe.
function State.on(kind: string, callback: (any) -> ()): () -> ()
	listeners[kind] = listeners[kind] or {}
	table.insert(listeners[kind], callback)
	return function()
		local list = listeners[kind]
		local index = table.find(list, callback)
		if index then
			table.remove(list, index)
		end
	end
end

-- Lets client modules raise events locally (e.g. UI asking audio to play a click).
function State.emit(kind: string, payload: any?)
	local list = listeners[kind]
	if list then
		for _, callback in table.clone(list) do
			task.spawn(callback, payload)
		end
	end
end

function State.now(): number
	return os.time() + State.serverOffset
end

function State.action(name: string, arg: string?)
	Net.event("Action"):FireServer(name, arg)
end

function State.purchase(kind: "pass" | "product", key: string)
	Net.event("Purchase"):FireServer(kind, key)
end

function State.init()
	Net.event("State").OnClientEvent:Connect(function(snapshot)
		if type(snapshot) ~= "table" then
			return
		end
		State.data = snapshot
		if type(snapshot.serverTime) == "number" then
			State.serverOffset = snapshot.serverTime - os.time()
		end
		changed:Fire(snapshot)
	end)
	Net.event("Event").OnClientEvent:Connect(function(kind, payload)
		if type(kind) == "string" then
			State.emit(kind, payload)
		end
	end)
end

return State
