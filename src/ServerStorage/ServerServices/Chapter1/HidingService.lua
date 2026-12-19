--!strict
--[[
	HidingService (server)

	Hiding itself runs in the Server Authority simulation (Simulation/Hiding:
	the spot's Hide prompt / the Leave button). This service only:
	  - starts the spot registry (HidingSpots.Watch) and warns about spots
	    with a missing or duplicate HideId
	  - Flush(spot): pulls whoever hides there out (the tentacle ball calls
	    HidingSpots.Flush directly; this is the same, for other systems)
	  - dev only (Studio / DebugConfig.AllowedUserIds): SetTuning keeps the
	    server's simulation tuning in step with the debug window, FlushAll
	    pulls everyone out
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)

-- Simulation tunables the client may change (dev only), with their allowed ranges.
local TUNABLE: { [string]: { number } } = table.freeze({
	Reach = { 1, 30 },
	StunTime = { 0, 10 },
	FlushPush = { 0, 200 },
	FlushLift = { 0, 100 },
})

local HidingService = Knit.CreateService({
	Name = "HidingService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		FlushAll = Knit.CreateSignal(), -- dev only
	},
})

function HidingService:KnitInit()
	self._trove = Trove.new()
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function HidingService:Flush(spot: BasePart)
	HidingSpots.Flush(spot)
end

function HidingService:_checkIds()
	local seen: { [string]: BasePart } = {}
	for _, instance in CollectionService:GetTagged(Tags.HidingSpot) do
		if not instance:IsA("BasePart") then
			continue
		end
		local id = HidingSpots.Id(instance)
		if id == "" then
			warn("HidingSpot without a HideId:", instance:GetFullName())
		elseif seen[id] then
			warn("Two HidingSpots share HideId", id, instance:GetFullName(), seen[id]:GetFullName())
		else
			seen[id] = instance
		end
	end
end

function HidingService:KnitStart()
	local trove = self._trove
	-- Hiding spots (and the one-off id check) once the level is built.
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		HidingSpots.Watch()
		self:_checkIds()
	end))

	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" then
			return
		end
		if key == "Enabled" then
			if typeof(value) == "boolean" then
				HidingSpots.Tuning.Enabled = value
			end
			return
		end
		local range = TUNABLE[key]
		if range == nil or typeof(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
			return
		end
		HidingSpots.Tuning[key] = value
	end)
	trove:Connect(self.Client.FlushAll, function(player: Player)
		if not canTune(player) then
			return
		end
		for spot in HidingSpots.All() do
			HidingSpots.Flush(spot)
		end
	end)
end

return HidingService
