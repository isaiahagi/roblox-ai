--!strict
-- Player profile persistence with session locking.
--
-- * Load claims a session lock inside UpdateAsync so two servers never write the same
--   profile. A lock older than LOCK_EXPIRY is considered abandoned (crashed server).
-- * Saves go through UpdateAsync and refuse to overwrite a lock held by another server.
-- * Autosave every AUTOSAVE_INTERVAL, save + release on leave, save everyone on shutdown.
-- * In Studio without API access the game still runs with an unsaved temporary profile.

local DataStoreService = game:GetService("DataStoreService")
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local ProfileTemplate = require(Shared.ProfileTemplate)

type Profile = ProfileTemplate.Profile

local STORE_NAME = "UnweaveEverything_v1"
local AUTOSAVE_INTERVAL = 90
local LOCK_EXPIRY = 30 * 60
local MAX_ATTEMPTS = 5

local DataService = {}

local store: DataStore? = nil
local profiles: { [Player]: Profile } = {}
local persistent: { [Player]: boolean } = {}
local loadedCallbacks: { (Player, Profile) -> () } = {}
local beforeSaveCallbacks: { (Player, Profile) -> () } = {}

local function retry<T>(label: string, fn: () -> T): (boolean, T?)
	for attempt = 1, MAX_ATTEMPTS do
		local ok, result = pcall(fn)
		if ok then
			return true, result
		end
		warn(string.format("[DataService] %s failed (attempt %d): %s", label, attempt, tostring(result)))
		if attempt < MAX_ATTEMPTS then
			task.wait(math.min(2 ^ attempt, 15))
		end
	end
	return false, nil
end

local function key(player: Player): string
	return "player_" .. player.UserId
end

local function load(player: Player): (Profile, boolean)
	if not store then
		return ProfileTemplate.new(), false
	end
	local jobId = if game.JobId ~= "" then game.JobId else "studio"
	for _ = 1, MAX_ATTEMPTS do
		local lockedElsewhere = false
		local ok, result = retry("load " .. player.UserId, function()
			return (store :: DataStore):UpdateAsync(key(player), function(old: any)
				local data = if type(old) == "table" then old else {}
				local lock = data.__lock
				if type(lock) == "table" and lock.job ~= jobId and os.time() - (lock.time or 0) < LOCK_EXPIRY then
					lockedElsewhere = true
					return nil -- leave the record untouched
				end
				data.__lock = { job = jobId, time = os.time() }
				return data
			end)
		end)
		if not ok then
			return ProfileTemplate.new(), false
		end
		if not lockedElsewhere then
			local data = result :: any
			data.__lock = nil
			return ProfileTemplate.reconcile(data), true
		end
		-- Another server is still saving this player (e.g. fast server hop). Wait and retry.
		task.wait(6)
		if not player.Parent then
			break
		end
	end
	warn("[DataService] profile stayed locked; starting an unsaved session for " .. player.Name)
	return ProfileTemplate.new(), false
end

local function save(player: Player, release: boolean): boolean
	local profile = profiles[player]
	if not profile or not store or not persistent[player] then
		return false
	end
	for _, callback in beforeSaveCallbacks do
		callback(player, profile)
	end
	local jobId = if game.JobId ~= "" then game.JobId else "studio"
	local ok = retry("save " .. player.UserId, function()
		return (store :: DataStore):UpdateAsync(key(player), function(old: any)
			local lock = if type(old) == "table" then old.__lock else nil
			if type(lock) == "table" and lock.job ~= jobId then
				-- Someone else owns this profile now; never clobber their data.
				return nil
			end
			local copy = table.clone(profile) :: any
			copy.__lock = if release then nil else { job = jobId, time = os.time() }
			return copy
		end)
	end)
	return ok
end

function DataService.get(player: Player): Profile?
	return profiles[player]
end

function DataService.isPersistent(player: Player): boolean
	return persistent[player] == true
end

function DataService.onLoaded(callback: (Player, Profile) -> ())
	table.insert(loadedCallbacks, callback)
	for player, profile in profiles do
		task.spawn(callback, player, profile)
	end
end

-- Lets other services write runtime state into the profile right before it is saved.
function DataService.beforeSave(callback: (Player, Profile) -> ())
	table.insert(beforeSaveCallbacks, callback)
end

function DataService.saveNow(player: Player): boolean
	return save(player, false)
end

function DataService.init()
	local ok, result = pcall(function()
		return DataStoreService:GetDataStore(STORE_NAME)
	end)
	if ok then
		store = result
	else
		warn("[DataService] DataStores unavailable (enable Studio API access to test saving): " .. tostring(result))
	end
end

function DataService.start()
	local function onPlayer(player: Player)
		local profile, isPersistent = load(player)
		if not player.Parent then
			-- Left while loading: release the lock we just took so their next server can load.
			if isPersistent then
				profiles[player], persistent[player] = profile, true
				save(player, true)
				profiles[player], persistent[player] = nil, nil
			end
			return
		end
		profiles[player] = profile
		persistent[player] = isPersistent
		for _, callback in loadedCallbacks do
			task.spawn(callback, player, profile)
		end
	end
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayer, player)
	end

	Players.PlayerRemoving:Connect(function(player)
		save(player, true)
		profiles[player] = nil
		persistent[player] = nil
	end)

	task.spawn(function()
		while true do
			task.wait(AUTOSAVE_INTERVAL)
			for player in profiles do
				task.spawn(save, player, false)
			end
		end
	end)

	game:BindToClose(function()
		if RunService:IsStudio() and not store then
			return
		end
		local pending = 0
		for player in profiles do
			pending += 1
			task.spawn(function()
				save(player, true)
				pending -= 1
			end)
		end
		local deadline = os.clock() + 25
		while pending > 0 and os.clock() < deadline do
			task.wait(0.2)
		end
	end)
end

return DataService
