--!strict
-- Plays the sound hooks from Config/Visuals in response to client events. Missing ids are
-- skipped, and the player's music / sfx settings are respected.

local SoundService = game:GetService("SoundService")

local Shared = game:GetService("ReplicatedStorage"):WaitForChild("Shared")
local Visuals = require(Shared.Config.Visuals)
local State = require(script.Parent.State)
local InputController = require(script.Parent.InputController)

local AudioController = {}

local sounds: { [string]: Sound } = {}
local pullLoop: Sound? = nil
local music: Sound? = nil

local function settingOn(key: string): boolean
	local data = State.data
	return not data or data.settings[key] ~= false
end

local function make(name: string, volume: number, looped: boolean?): Sound?
	local id = (Visuals.sounds :: any)[name]
	if type(id) ~= "string" or id == "" then
		return nil
	end
	local sound = Instance.new("Sound")
	sound.Name = name
	sound.SoundId = id
	sound.Volume = volume
	sound.Looped = looped == true
	sound.Parent = SoundService
	return sound
end

function AudioController.play(name: string, pitch: number?)
	if not settingOn("sfx") then
		return
	end
	local sound = sounds[name]
	if sound then
		sound.PlaybackSpeed = pitch or (0.95 + math.random() * 0.1)
		SoundService:PlayLocalSound(sound)
	end
end

function AudioController.init()
	local volumes: { [string]: number } = { click = 0.4, pop = 0.35, complete = 0.6, sell = 0.5, upgrade = 0.5, unlock = 0.6, rare = 0.6, error = 0.35, notify = 0.4 }
	for name, volume in volumes do
		local sound = make(name, volume)
		if sound then
			sounds[name] = sound
		end
	end
	pullLoop = make("pull", 0.25, true)
	music = make("music", 0.25, true)
end

function AudioController.start()
	local rowPitch = 1
	State.on("UiClick", function()
		AudioController.play("click")
	end)
	State.on("RowPopped", function()
		rowPitch = math.min(1.5, rowPitch + 0.03)
		AudioController.play("pop", rowPitch)
	end)
	State.on("Completed", function()
		rowPitch = 1
		AudioController.play("complete", 1)
	end)
	State.on("ObjectLanded", function()
		AudioController.play("pop", 0.7)
	end)
	State.on("Sold", function()
		AudioController.play("sell")
	end)
	State.on("Upgraded", function()
		AudioController.play("upgrade")
	end)
	State.on("Unlocked", function()
		AudioController.play("unlock", 1)
	end)
	State.on("RareFound", function()
		AudioController.play("rare", 1)
	end)
	State.on("Error", function()
		AudioController.play("error", 1)
	end)
	State.on("Toast", function()
		AudioController.play("notify")
	end)

	InputController.holdChanged:Connect(function(holding)
		if pullLoop then
			if holding and settingOn("sfx") then
				pullLoop:Play()
			else
				pullLoop:Stop()
			end
		end
	end)

	State.observe(function()
		if music then
			local on = settingOn("music")
			if on and not music.IsPlaying then
				music:Play()
			elseif not on and music.IsPlaying then
				music:Stop()
			end
		end
	end)
end

return AudioController
