--!strict
-- The heart of the game: server-authoritative unravelling.
--
-- Clients only say "I am holding" / "I let go". Ten times a second the server advances each
-- player's object by their pull rate (plus the Bobbin Bot), winds the threads onto the spool,
-- rolls for rare fibres and awards the completion bonus. Clients draw a smooth, predicted
-- animation from the replicated Progress / Rate attributes on the workstation.

local Players = game:GetService("Players")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Economy = require(Shared.Economy)
local Format = require(Shared.Format)
local Net = require(Shared.Net)
local Objects = require(Shared.Config.Objects)
local Fibres = require(Shared.Config.Fibres)
local Progression = require(Shared.Config.Progression)
local PlayerService = require(script.Parent.PlayerService)
local WorkstationService = require(script.Parent.WorkstationService)
local RateLimiter = require(script.Parent.RateLimiter)

type Runtime = PlayerService.Runtime

local TICK = 0.1
local NEXT_OBJECT_DELAY = 1.1 -- seconds between finishing an object and the next appearing

local UnravelService = {}

local rng = Random.new()
local function random(): number
	return rng:NextNumber()
end

local function inRange(rt: Runtime, plot: Model): boolean
	local character = rt.player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if not root then
		return false
	end
	local origin = WorkstationService.plotCFrame(plot)
	return (root.Position - origin.Position).Magnitude <= Progression.INTERACT_RANGE
end

-- Sells everything on the spool plus unsold fibres. Returns coins earned.
function UnravelService.sell(rt: Runtime, automatic: boolean?): number
	local p = rt.profile
	local amount = p.spoolValue + p.fibreValue
	if amount <= 0 then
		return 0
	end
	p.spoolThreads = 0
	p.spoolValue = 0
	p.fibreValue = 0
	table.clear(p.fibres)
	PlayerService.addCoins(rt, amount)
	rt.spoolFullNotified = false
	PlayerService.notify(rt, "Sold", { amount = amount, automatic = automatic == true })
	return amount
end

local function spawnNext(rt: Runtime, plot: Model)
	local p = rt.profile
	p.currentObject = Economy.chooseNextObject(p, random)
	p.currentProgress = 0
	WorkstationService.setObject(plot, p.currentObject, 0)
	rt.completing = false
	PlayerService.markDirty(rt)
end

local function complete(rt: Runtime, plot: Model, def: Objects.ObjectDef)
	local p = rt.profile
	local ctx = PlayerService.context(rt)
	rt.completing = true
	local bonus = Economy.completionBonus(p, ctx, def.bonus)
	PlayerService.addCoins(rt, bonus)
	p.totalObjects += 1
	local entry = p.collection[def.id]
	local isNew = entry == nil
	if not entry then
		entry = { count = 0, first = os.time() }
		p.collection[def.id] = entry
	end
	entry.count += 1

	local collectionDone = false
	if not p.completedCollections[def.collection] and Economy.isCollectionComplete(p, def.collection) then
		p.completedCollections[def.collection] = true
		collectionDone = true
	end

	PlayerService.notify(rt, "Completed", {
		objectId = def.id,
		bonus = bonus,
		isNew = isNew,
		collection = if collectionDone then def.collection else nil,
	})
	plot:SetAttribute("Progress", 1)
	plot:SetAttribute("CompletedSerial", plot:GetAttribute("Serial"))
	task.delay(NEXT_OBJECT_DELAY, function()
		if PlayerService.get(rt.player) == rt and WorkstationService.getPlot(rt.player) == plot then
			spawnNext(rt, plot)
		end
	end)
end

-- Advances one player's object by `threads`. Returns threads actually pulled.
local function pullThreads(rt: Runtime, plot: Model, def: Objects.ObjectDef, threads: number): number
	local p = rt.profile
	local ctx = PlayerService.context(rt)
	local capacity = Economy.capacity(p, ctx)
	local space = math.max(0, capacity - p.spoolThreads)
	local remaining = math.max(0, def.thread * (1 - p.currentProgress))
	local pulled = math.min(threads, space, remaining)
	if pulled <= 0 then
		return 0
	end
	local perThread = Economy.threadValue(p, ctx, def.value)
	p.spoolThreads += pulled
	p.spoolValue += pulled * perThread
	p.totalThreads += pulled
	p.currentProgress = math.min(1, p.currentProgress + pulled / def.thread)
	if remaining - pulled < 1e-6 then
		p.currentProgress = 1
	end

	-- One batched event per tick, however many fibres were found.
	local found = Economy.rollFibres(p, ctx, pulled, random)
	if next(found) then
		local firsts = {}
		local value = 0
		for id, count in found do
			local fibre = Fibres.byId[id]
			p.fibres[id] = (p.fibres[id] or 0) + count
			value += count * fibre.valueMult * perThread
			if not p.discovered[id] then
				p.discovered[id] = true
				table.insert(firsts, id)
			end
		end
		p.fibreValue += value
		PlayerService.notify(rt, "Fibres", { found = found, firsts = firsts, value = value })
	end

	PlayerService.markDirty(rt)
	return pulled
end

local function tickPlayer(rt: Runtime, dt: number)
	local plot = WorkstationService.getPlot(rt.player)
	if not plot then
		return
	end
	local p = rt.profile
	local def = Objects.byId[p.currentObject]
	if not def then
		p.currentObject = "sock"
		return
	end
	local ctx = PlayerService.context(rt)
	local holding = rt.holding and inRange(rt, plot)
	local manual = if holding then Economy.pullRate(p, ctx, def.difficulty) else 0
	local bot = Economy.bobbinRate(p, ctx, def.difficulty)
	local rate = manual + bot
	local capacity = Economy.capacity(p, ctx)
	local full = p.spoolThreads >= capacity - 1e-6

	if full and Economy.hasAutoSeller(p, ctx) and p.autoSellEnabled then
		UnravelService.sell(rt, true)
		full = false
	end

	local pulled = 0
	if not rt.completing and not full and rate > 0 then
		pulled = pullThreads(rt, plot, def, rate * dt)
		if p.currentProgress >= 1 then
			complete(rt, plot, def)
		end
	end

	if p.spoolThreads >= capacity - 1e-6 and not rt.spoolFullNotified then
		rt.spoolFullNotified = true
		PlayerService.notify(rt, "SpoolFull", nil)
	end

	local effective = if pulled > 0 then rate else 0
	if not rt.completing then
		plot:SetAttribute("Progress", math.floor(p.currentProgress * 100000) / 100000)
	end
	plot:SetAttribute("Rate", effective)
	plot:SetAttribute("Pulling", holding and pulled > 0)
	plot:SetAttribute("BotActive", bot > 0 and pulled > 0)
	plot:SetAttribute("SpoolFill", math.clamp(p.spoolThreads / math.max(1, capacity), 0, 1))
	plot:SetAttribute("ThreadsTotal", def.thread)
end

function UnravelService.finishNow(rt: Runtime): boolean
	local plot = WorkstationService.getPlot(rt.player)
	local def = Objects.byId[rt.profile.currentObject]
	if not plot or not def or rt.completing then
		return false
	end
	local p = rt.profile
	local ctx = PlayerService.context(rt)
	-- Award the remaining threads straight to coins (they would not fit on the spool).
	local remaining = def.thread * (1 - p.currentProgress)
	local value = remaining * Economy.threadValue(p, ctx, def.value)
	PlayerService.addCoins(rt, value)
	p.totalThreads += remaining
	p.currentProgress = 1
	complete(rt, plot, def)
	PlayerService.toast(rt, "Snip! +" .. Format.number(value) .. " coins", "reward")
	return true
end

-- Applies offline earnings from the Night Winder when the player joins.
local function grantOffline(rt: Runtime)
	local p = rt.profile
	if p.lastOnline <= 0 then
		return
	end
	local away = os.time() - p.lastOnline
	local earned = Economy.offlineEarnings(p, PlayerService.context(rt), away)
	if earned > 0 then
		PlayerService.addCoins(rt, earned)
		task.delay(3, function()
			PlayerService.notify(rt, "Offline", { coins = earned, seconds = math.min(away, Progression.OFFLINE_CAP_SECONDS) })
		end)
	end
end

function UnravelService.init() end

function UnravelService.start()
	Net.event("Pull").OnServerEvent:Connect(function(player: Player, holding: unknown)
		if type(holding) ~= "boolean" then
			return
		end
		if not RateLimiter.allow(player, "pull", 12, 20) then
			return
		end
		local rt = PlayerService.get(player)
		if rt then
			rt.holding = holding
			if holding then
				rt.holdStarted = os.clock()
			end
		end
	end)

	PlayerService.onReady(grantOffline)

	Players.PlayerRemoving:Connect(function(player)
		local rt = PlayerService.get(player)
		if rt then
			rt.holding = false
		end
	end)

	task.spawn(function()
		local last = os.clock()
		while true do
			task.wait(TICK)
			local now = os.clock()
			-- Clamp dt so a server hitch cannot award a burst of threads.
			local dt = math.min(now - last, 0.5)
			last = now
			for _, rt in PlayerService.all() do
				local ok, err = pcall(tickPlayer :: any, rt, dt)
				if not ok then
					warn("[Unravel] tick failed for " .. rt.player.Name .. ": " .. tostring(err))
				end
			end
		end
	end)
end

return UnravelService
