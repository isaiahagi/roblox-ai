--!strict
-- The saved player profile. Bump VERSION and add a step to `migrate` whenever the shape
-- changes, so old saves keep loading.

export type CollectionEntry = {
	count: number,
	first: number, -- os.time() of first completion
}

export type Profile = {
	version: number,
	coins: number,
	lifetimeCoins: number, -- this Re-Spin
	totalCoins: number, -- all time
	spoolThreads: number,
	spoolValue: number,
	fibres: { [string]: number }, -- unsold fibre counts
	fibreValue: number, -- coin value of unsold fibres
	discovered: { [string]: boolean }, -- fibre index
	upgrades: { [string]: number },
	tier: number,
	bestTier: number,
	automation: { [string]: number },
	autoSellEnabled: boolean,
	bobbinEnabled: boolean,
	collection: { [string]: CollectionEntry },
	completedCollections: { [string]: boolean },
	currentObject: string,
	currentProgress: number,
	pinnedObject: string,
	goldenThreads: number,
	respins: number,
	boostUntil: number,
	dailyStreak: number,
	lastDaily: number,
	lastOnline: number,
	totalThreads: number,
	totalObjects: number,
	playSeconds: number,
	tutorialDone: boolean,
	purchases: { [string]: boolean }, -- processed developer product receipts
	settings: { [string]: boolean },
}

local ProfileTemplate = {}

ProfileTemplate.VERSION = 1

function ProfileTemplate.new(): Profile
	return {
		version = ProfileTemplate.VERSION,
		coins = 0,
		lifetimeCoins = 0,
		totalCoins = 0,
		spoolThreads = 0,
		spoolValue = 0,
		fibres = {},
		fibreValue = 0,
		discovered = {},
		upgrades = {},
		tier = 1,
		bestTier = 1,
		automation = {},
		autoSellEnabled = true,
		bobbinEnabled = true,
		collection = {},
		completedCollections = {},
		currentObject = "sock",
		currentProgress = 0,
		pinnedObject = "",
		goldenThreads = 0,
		respins = 0,
		boostUntil = 0,
		dailyStreak = 0,
		lastDaily = 0,
		lastOnline = 0,
		totalThreads = 0,
		totalObjects = 0,
		playSeconds = 0,
		tutorialDone = false,
		purchases = {},
		settings = { music = true, sfx = true, lowDetail = false },
	}
end

-- Fills any missing keys from the template and upgrades old versions in place.
function ProfileTemplate.reconcile(data: any): Profile
	local fresh = ProfileTemplate.new() :: any
	if type(data) ~= "table" then
		return fresh
	end
	for key, value in fresh do
		if data[key] == nil or type(data[key]) ~= type(value) then
			data[key] = value
		elseif type(value) == "table" and key == "settings" then
			for k, v in value do
				if data[key][k] == nil then
					data[key][k] = v
				end
			end
		end
	end
	-- Numbers must be finite; a NaN that sneaks into a save would poison every formula.
	for key, value in data do
		if type(value) == "number" and (value ~= value or value == math.huge or value == -math.huge) then
			data[key] = fresh[key] or 0
		end
	end
	data.version = ProfileTemplate.VERSION
	return data :: Profile
end

return ProfileTemplate
