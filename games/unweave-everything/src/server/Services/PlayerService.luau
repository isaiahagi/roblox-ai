--!strict
-- Runtime state for each loaded player: their profile, owned passes, input state, and the
-- throttled State snapshot replicated to their client.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Objects = require(Shared.Config.Objects)
local Progression = require(Shared.Config.Progression)
local ProfileTemplate = require(Shared.ProfileTemplate)
local DataService = require(script.Parent.DataService)

type Profile = ProfileTemplate.Profile

export type Runtime = {
	player: Player,
	profile: Profile,
	passes: { [string]: boolean },
	holding: boolean,
	holdStarted: number,
	dirty: boolean,
	spoolFullNotified: boolean,
	completing: boolean,
	joinedAt: number,
	leaderCoins: StringValue,
	leaderTier: IntValue,
}

local PlayerService = {}

local runtimes: { [Player]: Runtime } = {}
local readyCallbacks: { (Runtime) -> () } = {}
local stateRemote = Net.event("State")
local eventRemote = Net.event("Event")

function PlayerService.get(player: Player): Runtime?
	return runtimes[player]
end

function PlayerService.all(): { [Player]: Runtime }
	return runtimes
end

function PlayerService.context(rt: Runtime): Economy.Context
	return { passes = rt.passes, now = os.time() }
end

function PlayerService.markDirty(rt: Runtime)
	rt.dirty = true
end

function PlayerService.notify(rt: Runtime, kind: string, payload: any?)
	eventRemote:FireClient(rt.player, kind, payload)
end

function PlayerService.toast(rt: Runtime, text: string, style: string?)
	eventRemote:FireClient(rt.player, "Toast", { text = text, style = style or "info" })
end

-- Runs `callback` for every player whose profile is ready, including ones already loaded.
function PlayerService.onReady(callback: (Runtime) -> ())
	table.insert(readyCallbacks, callback)
	for _, rt in runtimes do
		task.spawn(callback, rt)
	end
end

function PlayerService.addCoins(rt: Runtime, amount: number)
	if amount ~= amount or amount <= 0 then
		return
	end
	local p = rt.profile
	p.coins += amount
	p.lifetimeCoins += amount
	p.totalCoins += amount
	rt.dirty = true
end

local function snapshot(rt: Runtime): { [string]: any }
	local p = rt.profile
	local ctx = PlayerService.context(rt)
	local def = Objects.byId[p.currentObject] or Objects.list[1]
	local collectionCounts = {}
	for id, entry in p.collection do
		collectionCounts[id] = entry.count
	end
	local claim = Economy.dailyReward(p, ctx)
	return {
		coins = p.coins,
		lifetimeCoins = p.lifetimeCoins,
		spoolThreads = p.spoolThreads,
		spoolValue = p.spoolValue,
		capacity = Economy.capacity(p, ctx),
		fibres = p.fibres,
		fibreValue = p.fibreValue,
		discovered = p.discovered,
		upgrades = p.upgrades,
		tier = p.tier,
		bestTier = p.bestTier,
		automation = p.automation,
		autoSellEnabled = p.autoSellEnabled,
		bobbinEnabled = p.bobbinEnabled,
		hasAutoSeller = Economy.hasAutoSeller(p, ctx),
		collection = collectionCounts,
		completedCollections = p.completedCollections,
		currentObject = p.currentObject,
		pinnedObject = p.pinnedObject,
		goldenThreads = p.goldenThreads,
		respins = p.respins,
		respinReward = Economy.respinReward(p),
		boostUntil = p.boostUntil,
		dailyReady = claim ~= nil,
		dailyDay = if claim then claim.day else ((p.dailyStreak - 1) % #Progression.dailyRewards) + 1,
		dailyCoins = if claim then claim.coins else 0,
		nextDaily = p.lastDaily + Progression.DAILY_COOLDOWN,
		passes = rt.passes,
		pullRate = Economy.pullRate(p, ctx, def.difficulty),
		bobbinRate = Economy.bobbinRate(p, ctx, def.difficulty),
		valueMult = Economy.valueMultiplier(p, ctx),
		threadValue = Economy.threadValue(p, ctx, def.value),
		luck = Economy.luck(p, ctx),
		income = Economy.incomePerSecond(p, ctx),
		fibreIndexBonus = Economy.fibreIndexBonus(p),
		collectionBonus = Economy.collectionBonus(p),
		totalThreads = p.totalThreads,
		totalObjects = p.totalObjects,
		totalCoins = p.totalCoins,
		tutorialDone = p.tutorialDone,
		settings = p.settings,
		persistent = DataService.isPersistent(rt.player),
		serverTime = os.time(),
	}
end

function PlayerService.flush(rt: Runtime)
	rt.dirty = false
	stateRemote:FireClient(rt.player, snapshot(rt))
	rt.leaderCoins.Value = Format.number(rt.profile.coins)
	rt.leaderTier.Value = rt.profile.tier
end

function PlayerService.init() end

function PlayerService.start()
	DataService.onLoaded(function(player: Player, profile: Profile)
		local leaderstats = Instance.new("Folder")
		leaderstats.Name = "leaderstats"
		local coins = Instance.new("StringValue")
		coins.Name = "Coins"
		coins.Parent = leaderstats
		local tier = Instance.new("IntValue")
		tier.Name = "Tier"
		tier.Parent = leaderstats
		leaderstats.Parent = player

		local rt: Runtime = {
			player = player,
			profile = profile,
			passes = {},
			holding = false,
			holdStarted = 0,
			dirty = true,
			spoolFullNotified = false,
			completing = false,
			joinedAt = os.clock(),
			leaderCoins = coins,
			leaderTier = tier,
		}
		runtimes[player] = rt
		player:SetAttribute("Loaded", true)
		for _, callback in readyCallbacks do
			task.spawn(callback, rt)
		end
		PlayerService.flush(rt)
	end)

	DataService.beforeSave(function(player: Player, profile: Profile)
		local rt = runtimes[player]
		if rt then
			profile.playSeconds += os.clock() - rt.joinedAt
			rt.joinedAt = os.clock()
		end
		profile.lastOnline = os.time()
	end)

	Players.PlayerRemoving:Connect(function(player)
		runtimes[player] = nil
	end)

	-- Throttled state replication: at most 5 snapshots a second per player, only when dirty.
	task.spawn(function()
		while true do
			task.wait(0.2)
			for _, rt in runtimes do
				if rt.dirty then
					PlayerService.flush(rt)
				end
			end
		end
	end)
end

return PlayerService
