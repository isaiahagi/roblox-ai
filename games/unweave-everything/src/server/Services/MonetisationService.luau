--!strict
-- Game passes and developer products.
--
-- * Pass ownership is checked on join and when a purchase completes in-game.
-- * ProcessReceipt is idempotent: each PurchaseId is recorded in the profile and saved before
--   the purchase is acknowledged, so a retry after a crash never grants twice.
-- * Items with assetId 0 (not created yet) are never prompted.

local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Monetisation = require(Shared.Config.Monetisation)
local DataService = require(script.Parent.DataService)
local PlayerService = require(script.Parent.PlayerService)
local WorkstationService = require(script.Parent.WorkstationService)
local UnravelService = require(script.Parent.UnravelService)
local RateLimiter = require(script.Parent.RateLimiter)

type Runtime = PlayerService.Runtime

local MonetisationService = {}

local passById: { [number]: string } = {}
local productById: { [number]: string } = {}
for key, pass in Monetisation.passes do
	if pass.assetId ~= 0 then
		passById[pass.assetId] = key
	end
end
for key, product in Monetisation.products do
	if product.assetId ~= 0 then
		productById[product.assetId] = key
	end
end

local function applyPasses(rt: Runtime)
	local plot = WorkstationService.getPlot(rt.player)
	if plot then
		WorkstationService.refreshSpool(plot, rt.passes.vipSpool == true)
	end
	PlayerService.markDirty(rt)
end

local function checkPasses(rt: Runtime)
	for key, pass in Monetisation.passes do
		if pass.assetId == 0 then
			continue
		end
		local ok, owns = pcall(MarketplaceService.UserOwnsGamePassAsync, MarketplaceService, rt.player.UserId, pass.assetId)
		if ok and owns then
			rt.passes[key] = true
		end
	end
	applyPasses(rt)
end

local function grantProduct(rt: Runtime, key: string): boolean
	local product = Monetisation.products[key]
	if not product then
		return false
	end
	local p = rt.profile
	if product.kind == "coins" then
		local amount = math.floor(Economy.incomePerSecond(p, PlayerService.context(rt)) * product.amount)
		PlayerService.addCoins(rt, amount)
		PlayerService.toast(rt, "Thank you! +" .. Format.number(amount) .. " coins", "reward")
	elseif product.kind == "boost" then
		p.boostUntil = math.max(p.boostUntil, os.time()) + product.amount * 60
		PlayerService.toast(rt, "🔥 Yarn Rush active! 2x yarn value", "reward")
	elseif product.kind == "finish" then
		if not UnravelService.finishNow(rt) then
			-- Object already finishing: give the equivalent as coins instead.
			local amount = math.floor(Economy.incomePerSecond(p, PlayerService.context(rt)) * 60)
			PlayerService.addCoins(rt, amount)
		end
	end
	PlayerService.markDirty(rt)
	return true
end

local function processReceipt(info: { [string]: any }): Enum.ProductPurchaseDecision
	local player = Players:GetPlayerByUserId(info.PlayerId)
	local rt = player and PlayerService.get(player)
	if not rt then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	local purchaseId = tostring(info.PurchaseId)
	if rt.profile.purchases[purchaseId] then
		return Enum.ProductPurchaseDecision.PurchaseGranted
	end
	local key = productById[info.ProductId]
	if not key or not grantProduct(rt, key) then
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	rt.profile.purchases[purchaseId] = true
	if DataService.isPersistent(rt.player) and not DataService.saveNow(rt.player) then
		-- Keep the record in memory so a retry this session is still idempotent.
		return Enum.ProductPurchaseDecision.NotProcessedYet
	end
	return Enum.ProductPurchaseDecision.PurchaseGranted
end

function MonetisationService.init()
	MarketplaceService.ProcessReceipt = processReceipt
end

function MonetisationService.start()
	PlayerService.onReady(checkPasses)

	MarketplaceService.PromptGamePassPurchaseFinished:Connect(function(player, passId, purchased)
		local key = passById[passId]
		local rt = PlayerService.get(player)
		if purchased and key and rt then
			rt.passes[key] = true
			applyPasses(rt)
			PlayerService.toast(rt, "✨ " .. Monetisation.passes[key].name .. " unlocked. Thank you!", "reward")
		end
	end)

	Net.event("Purchase").OnServerEvent:Connect(function(player: Player, kind: unknown, key: unknown)
		if type(kind) ~= "string" or type(key) ~= "string" then
			return
		end
		if not RateLimiter.allow(player, "purchase", 1, 3) then
			return
		end
		local rt = PlayerService.get(player)
		if not rt then
			return
		end
		if kind == "pass" then
			local pass = Monetisation.passes[key]
			if not pass or pass.assetId == 0 then
				PlayerService.toast(rt, "This pass is coming soon!", "info")
				return
			end
			if rt.passes[key] then
				PlayerService.toast(rt, "You already own " .. pass.name .. "!", "info")
				return
			end
			MarketplaceService:PromptGamePassPurchase(player, pass.assetId)
		elseif kind == "product" then
			local product = Monetisation.products[key]
			if not product or product.assetId == 0 then
				PlayerService.toast(rt, "This item is coming soon!", "info")
				return
			end
			MarketplaceService:PromptProductPurchase(player, product.assetId)
		end
	end)
end

return MonetisationService
