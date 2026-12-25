--!strict
--[[
	StormService (server; every place, harmless where nothing is tagged StormWindow)

	The thunderstorm outside the museum. Every IntervalMin..IntervalMax seconds
	it picks a lightning strike and announces it on Workspace attributes, a
	little ahead of time (LeadTime) so every client flashes together:

	  StormStrikeAt        server time (workspace:GetServerTimeNow()) of the flash
	  StormStrikeSeed      seeds the flash's pulses (same on every client)
	  StormStrikePower     0..1, brightness and thunder volume
	  StormStrikeDistance  0..1, near to far: how long the thunder takes
	  StormStrikeLinger    stretches the flash's pulses (1 normal; the
	                       trailer's lightning cue lingers longer)
	  StormStrikeId        bumped last; clients react to it changing
	  StormEnabled         false stops the storm (rain and strikes)

	StormController (client) does everything you see and hear. The server only
	keeps the clock, so the storm costs nothing on the network but a few
	attributes every half minute.

	Dev only (Studio / DebugConfig.AllowedUserIds): StrikeNow, SetEnabled and
	SetInterval, used by the "Storm" section of the debug window.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)

local StormConfig = require(ReplicatedStorage.Source.Shared.StormConfig)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)

local CHECK_STEP = 0.25

local StormService = Knit.CreateService({
	Name = "StormService",
	Client = {},
})

local isDev = DevAccess.Allowed

function StormService:KnitInit()
	self._trove = Trove.new()
	self._tuning = table.clone(StormConfig) :: { [string]: any }
	self._random = Random.new()
	self._nextAt = 0
	self._id = 0
end

function StormService:_schedule(now: number)
	local t = self._tuning
	self._nextAt = now + self._random:NextNumber(t.IntervalMin, math.max(t.IntervalMin, t.IntervalMax))
end

-- Announce a strike LeadTime from now. linger > 1 holds the flash longer.
function StormService:Strike(power: number?, linger: number?)
	local t = self._tuning
	local now = Workspace:GetServerTimeNow()
	self._id += 1
	Workspace:SetAttribute("StormStrikeAt", now + t.LeadTime)
	Workspace:SetAttribute("StormStrikeSeed", self._random:NextInteger(1, 2 ^ 30))
	Workspace:SetAttribute("StormStrikePower", power or self._random:NextNumber(t.PowerMin, t.PowerMax))
	Workspace:SetAttribute("StormStrikeDistance", self._random:NextNumber())
	Workspace:SetAttribute("StormStrikeLinger", math.clamp(linger or 1, 0.25, 10))
	Workspace:SetAttribute("StormStrikeId", self._id)
	self:_schedule(now)
end

function StormService:SetEnabled(enabled: boolean)
	self._tuning.Enabled = enabled
	Workspace:SetAttribute("StormEnabled", enabled)
	if enabled then
		self:_schedule(Workspace:GetServerTimeNow())
	end
end

function StormService:_tick()
	if not self._tuning.Enabled or #Players:GetPlayers() == 0 then
		return
	end
	if Workspace:GetServerTimeNow() >= self._nextAt then
		self:Strike()
	end
end

function StormService:KnitStart()
	Workspace:SetAttribute("StormEnabled", self._tuning.Enabled)
	-- The first strike comes soon after the round starts.
	self._nextAt = Workspace:GetServerTimeNow() + self._random:NextNumber(6, 12)
	local timer = self._trove:Add(Timer.new(CHECK_STEP))
	timer.Tick:Connect(function()
		self:_tick()
	end)
	timer:StartNow()
end

---------------------------------------------------------------------------
-- Dev remotes (debug window)
---------------------------------------------------------------------------
function StormService.Client:StrikeNow(player: Player, power: unknown)
	if not isDev(player) then
		return
	end
	-- (power == power: a NaN gets through math.clamp and would reach every client)
	self.Server:Strike(if typeof(power) == "number" and power == power then math.clamp(power, 0, 1) else nil)
end

function StormService.Client:SetEnabled(player: Player, enabled: unknown)
	if not isDev(player) or typeof(enabled) ~= "boolean" then
		return
	end
	self.Server:SetEnabled(enabled)
end

function StormService.Client:SetInterval(player: Player, min: unknown, max: unknown)
	if not isDev(player) or typeof(min) ~= "number" or typeof(max) ~= "number" then
		return
	end
	if min ~= min or max ~= max then
		return -- NaN: the next strike's time would never come
	end
	local t = self.Server._tuning
	t.IntervalMin = math.clamp(min, 2, 600)
	t.IntervalMax = math.clamp(max, t.IntervalMin, 600)
	self.Server:_schedule(Workspace:GetServerTimeNow())
end

return StormService
