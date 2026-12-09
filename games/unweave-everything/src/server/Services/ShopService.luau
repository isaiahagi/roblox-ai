--!strict
-- Handles every player action that spends or changes progress: selling, upgrades, equipment,
-- automation, settings, pinning an object, daily rewards and Re-Spin.
-- All input is validated against config tables; the client is never trusted with prices.

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Objects = require(Shared.Config.Objects)
local Progression = require(Shared.Config.Progression)
local PlayerService = require(script.Parent.PlayerService)
local WorkstationService = require(script.Parent.WorkstationService)
local UnravelService = require(script.Parent.UnravelService)
local RateLimiter = require(script.Parent.RateLimiter)

type Runtime = PlayerService.Runtime

local ShopService = {}

local TOGGLES = {
	autoSell = "autoSellEnabled",
	bobbin = "bobbinEnabled",
}
local SETTINGS = { music = true, sfx = true, lowDetail = true }

local function result(rt: Runtime, action: string, ok: boolean, message: string?)
	PlayerService.notify(rt, "ActionResult", { action = action, ok = ok, message = message })
end

local function spend(rt: Runtime, cost: number): boolean
	local p = rt.profile
	if cost ~= cost or cost < 0 or p.coins < cost then
		return false
	end
	p.coins -= cost
	return true
end

local handlers: { [string]: (Runtime, string?) -> (boolean, string?) } = {}

handlers.Sell = function(rt)
	local amount = UnravelService.sell(rt, false)
	if amount <= 0 then
		return false, "Your spool is empty. Pull some thread first!"
	end
	return true, nil
end

handlers.Upgrade = function(rt, id)
	local def = id and Progression.upgrades[id]
	if not def or not id then
		return false, "Unknown upgrade."
	end
	local level = Economy.level(rt.profile, id)
	if level >= def.maxLevel then
		return false, def.name .. " is maxed out!"
	end
	if not spend(rt, Economy.upgradeCost(id, level)) then
		return false, "Not enough coins."
	end
	rt.profile.upgrades[id] = level + 1
	return true, nil
end

handlers.Equipment = function(rt)
	local p = rt.profile
	local nextEq = Economy.nextEquipment(p)
	if not nextEq then
		return false, "You already own the finest equipment in the universe."
	end
	if not spend(rt, nextEq.cost) then
		return false, "Not enough coins."
	end
	p.tier = nextEq.tier
	p.bestTier = math.max(p.bestTier, p.tier)
	local plot = WorkstationService.getPlot(rt.player)
	if plot then
		WorkstationService.refreshEquipment(plot, p.tier)
	end
	PlayerService.notify(rt, "TierUp", { tier = p.tier })
	return true, nil
end

handlers.Automation = function(rt, id)
	local def = id and Progression.automation[id]
	if not def or not id then
		return false, "Unknown machine."
	end
	local p = rt.profile
	if p.tier < def.unlockTier then
		return false, "Needs better equipment first."
	end
	local level = Economy.automationLevel(p, id)
	if level >= def.maxLevel then
		return false, def.name .. " is maxed out!"
	end
	if not spend(rt, Economy.automationCost(id, level)) then
		return false, "Not enough coins."
	end
	p.automation[id] = level + 1
	if id == "bobbin" then
		p.bobbinEnabled = true
		local plot = WorkstationService.getPlot(rt.player)
		if plot then
			WorkstationService.refreshBot(plot, true)
		end
	end
	return true, nil
end

handlers.Toggle = function(rt, key)
	if not key then
		return false, nil
	end
	local p = rt.profile :: any
	local field = TOGGLES[key]
	if field then
		p[field] = not p[field]
		return true, nil
	end
	if SETTINGS[key] then
		p.settings[key] = not p.settings[key]
		return true, nil
	end
	return false, nil
end

handlers.Pin = function(rt, id)
	local p = rt.profile
	if id == nil or id == "" then
		p.pinnedObject = ""
		return true, nil
	end
	if not Objects.byId[id] then
		return false, "Unknown object."
	end
	if not Economy.isUnlocked(p, id) then
		return false, "Unlock better equipment to unweave this."
	end
	p.pinnedObject = id
	return true, nil
end

handlers.Daily = function(rt)
	local p = rt.profile
	local claim = Economy.dailyReward(p, PlayerService.context(rt))
	if not claim then
		return false, "Come back later for your next gift!"
	end
	p.dailyStreak = claim.streak
	p.lastDaily = os.time()
	PlayerService.addCoins(rt, claim.coins)
	if claim.boostMinutes > 0 then
		p.boostUntil = math.max(p.boostUntil, os.time()) + claim.boostMinutes * 60
	end
	PlayerService.notify(rt, "Daily", claim)
	return true, nil
end

handlers.Respin = function(rt)
	local p = rt.profile
	local reward = Economy.respinReward(p)
	if reward < 1 then
		return false, "Reach the Grand Loom and earn more coins to Re-Spin."
	end
	p.goldenThreads += reward
	p.respins += 1
	p.coins = 0
	p.lifetimeCoins = 0
	p.spoolThreads, p.spoolValue, p.fibreValue = 0, 0, 0
	table.clear(p.fibres)
	table.clear(p.upgrades)
	table.clear(p.automation)
	p.tier = 1
	p.pinnedObject = ""
	p.currentObject = "sock"
	p.currentProgress = 0
	local plot = WorkstationService.getPlot(rt.player)
	if plot then
		WorkstationService.refreshEquipment(plot, 1)
		WorkstationService.refreshBot(plot, false)
		WorkstationService.setObject(plot, "sock", 0)
	end
	rt.completing = false
	PlayerService.notify(rt, "Respun", { reward = reward, total = p.goldenThreads })
	return true, nil
end

handlers.Tutorial = function(rt)
	rt.profile.tutorialDone = true
	return true, nil
end

function ShopService.init() end

function ShopService.start()
	Net.event("Action").OnServerEvent:Connect(function(player: Player, name: unknown, arg: unknown)
		if type(name) ~= "string" or (arg ~= nil and type(arg) ~= "string") then
			return
		end
		if arg and #(arg :: string) > 40 then
			return
		end
		if not RateLimiter.allow(player, "action", 8, 16) then
			return
		end
		local rt = PlayerService.get(player)
		local handler = handlers[name]
		if not rt or not handler then
			return
		end
		local ok, message = handler(rt, arg :: string?)
		PlayerService.markDirty(rt)
		result(rt, name, ok, message)
	end)

	-- A friendly nudge when the daily gift is ready.
	PlayerService.onReady(function(rt: Runtime)
		task.delay(8, function()
			if PlayerService.get(rt.player) ~= rt then
				return
			end
			local claim = Economy.dailyReward(rt.profile, PlayerService.context(rt))
			if claim then
				PlayerService.toast(rt, "🎁 Your daily gift is ready: " .. Format.number(claim.coins) .. " coins!", "reward")
			end
		end)
	end)
end

return ShopService
