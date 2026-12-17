--!strict
--[[
	HubQueueService (Hub Place only)

	Teleport queues on two packages:
	  - ZoneRoot (Zone): each zone part tagged TeleportQueue (attributes Place = a
	    Places key, MaxPlayers, Exit = CFrame just outside) becomes a Zone; its
	    playerEntered signal (and getPlayers() each step) puts players in the queue.
	  - TeleportQueue (TeleportQueueService): one queue per zone holds the group,
	    enforces MaxPlayers / no joining mid-teleport, and Flush() reserves a server
	    of the place and teleports the whole group into it.

	This service adds what the packages don't:
	  - The countdown (stepped by a Timer every StepInterval): QueueTime from the first join, cut to FullQueueTime when the
	    zone fills; at 0 the queue is flushed. A failed flush counts down again (RetryTime).
	  - Holding players in: queued characters go into the QueuedGroup collision
	    group, which collides with the zone's invisible walls (WallGroup); nobody
	    else does. Client.Leave (the "Leave queue" button) removes the player and
	    moves them to Exit; they can't rejoin for RejoinCooldown seconds.
	  - A full or leaving zone puts late arrivals back outside.

	Zone attributes for clients: QueueCount, QueueEndsAt (workspace:GetServerTimeNow()
	seconds, 0 if none), QueueState ("Waiting" | "Countdown" | "Teleporting").
	Player attribute QueueZone = the zone's name while queued (drives the button).
	Teleports don't work in Studio: there the group gets a notice and is let out.
	Client signals: Leave(); Notice(text); dev only: ForceStart(zone), SetTuning(key, value).
]]

local CollectionService = game:GetService("CollectionService")
local PhysicsService = game:GetService("PhysicsService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TeleportService = game:GetService("TeleportService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Timer = require(ReplicatedStorage.Packages.timer)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)
local TeleportQueueService = require(ReplicatedStorage.CustomPackages.TeleportQueue.TeleportQueueService)

local Tags = require(ReplicatedStorage.Source.Tags)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local HubConfig = require(ReplicatedStorage.Source.Shared.HubConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

type State = "Waiting" | "Countdown" | "Teleporting"
type Entry = {
	Part: BasePart,
	Place: string,
	Max: number,
	Zone: any, -- ZoneRoot Zone
	Queue: any, -- TeleportQueueService queue
	EndsAt: number?,
	State: State,
}

local Tuning = table.clone(HubConfig)
local TUNABLE: { [string]: { number } } = {
	QueueTime = { 1, 120 },
	FullQueueTime = { 0, 60 },
	RejoinCooldown = { 0, 10 },
	RetryTime = { 1, 60 },
}

local HubQueueService = Knit.CreateService({
	Name = "HubQueueService",
	Client = {
		Leave = Knit.CreateSignal(), -- () the "Leave queue" button
		Notice = Knit.CreateSignal(), -- (text) shown to one player
		ForceStart = Knit.CreateSignal(), -- (zone) dev only
		SetTuning = Knit.CreateSignal(), -- (key, value) dev only
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function now(): number
	return Workspace:GetServerTimeNow()
end

-- Registers the two groups: walls collide only with queued characters.
function HubQueueService.SetupCollisionGroups()
	for _, name in { HubConfig.WallGroup, HubConfig.QueuedGroup } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(HubConfig.WallGroup, group.name, group.name == HubConfig.QueuedGroup)
	end
end

local function alive(player: Player): boolean
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return humanoid ~= nil and humanoid.Health > 0 and character:FindFirstChild("HumanoidRootPart") ~= nil
end

local function setGroup(character: Model?, group: string)
	if character == nil then
		return
	end
	for _, part in character:GetDescendants() do
		if part:IsA("BasePart") then
			part.CollisionGroup = group
		end
	end
end

local function publish(entry: Entry)
	local part = entry.Part
	local count = #entry.Queue:GetPlayers()
	local endsAt = entry.EndsAt or 0
	if part:GetAttribute("QueueCount") ~= count then
		part:SetAttribute("QueueCount", count)
	end
	if part:GetAttribute("QueueEndsAt") ~= endsAt then
		part:SetAttribute("QueueEndsAt", endsAt)
	end
	if part:GetAttribute("QueueState") ~= entry.State then
		part:SetAttribute("QueueState", entry.State)
	end
end

function HubQueueService:KnitInit()
	self._trove = Trove.new()
	self._entries = {} :: { [BasePart]: Entry }
	self._entryOf = {} :: { [Player]: Entry }
	self._characterOf = {} :: { [Player]: Model }
	self._rejoinAt = {} :: { [Player]: number }
	HubQueueService.SetupCollisionGroups()
end

function HubQueueService:_moveOut(player: Player, entry: Entry)
	local character = player.Character
	local exit = entry.Part:GetAttribute("Exit")
	if character and typeof(exit) == "CFrame" then
		character:PivotTo(exit)
	end
end

-- Tries to put a player standing in the zone into its queue; a full or leaving zone puts them back out.
function HubQueueService:_tryJoin(player: Player, entry: Entry)
	if self._entryOf[player] or (self._rejoinAt[player] or 0) > now() or not alive(player) then
		return
	end
	local result = entry.Queue:Add(player)
	if result == TeleportQueueService.AddResult.Success then
		local t = now()
		entry.State = "Countdown"
		if entry.EndsAt == nil then
			entry.EndsAt = t + Tuning.QueueTime
		end
		if #entry.Queue:GetPlayers() >= entry.Max then
			entry.EndsAt = math.min(entry.EndsAt :: number, t + Tuning.FullQueueTime)
		end
		publish(entry)
	elseif result == TeleportQueueService.AddResult.QueueFull or result == TeleportQueueService.AddResult.QueueProcessing or entry.State == "Teleporting" then
		self:_moveOut(player, entry)
		self._rejoinAt[player] = now() + Tuning.RejoinCooldown
		self.Client.Notice:Fire(player, if result == TeleportQueueService.AddResult.QueueFull then "That queue is full" else "That group is leaving")
	end
end

-- TeleportQueue callbacks: keep collision group, attribute and countdown in step with membership.
function HubQueueService:_onAdded(entry: Entry, player: Player)
	self._entryOf[player] = entry
	self._characterOf[player] = player.Character :: Model
	setGroup(player.Character, Tuning.QueuedGroup)
	player:SetAttribute("QueueZone", entry.Part.Name)
end

function HubQueueService:_onRemoved(entry: Entry, player: Player)
	if self._entryOf[player] == entry then
		self._entryOf[player] = nil
	end
	setGroup(self._characterOf[player], "Default")
	self._characterOf[player] = nil
	if player.Parent == Players then
		player:SetAttribute("QueueZone", nil)
	end
	self._rejoinAt[player] = now() + Tuning.RejoinCooldown
	if #entry.Queue:GetPlayers() == 0 then
		entry.EndsAt = nil
		entry.State = "Waiting"
	end
	publish(entry)
end

function HubQueueService:_flush(entry: Entry)
	local place = Places.Get(entry.Place)
	local members = table.clone(entry.Queue:GetPlayers()) :: { Player }
	entry.State = "Teleporting"
	publish(entry)
	if place == nil or RunService:IsStudio() then
		for _, player in members do
			self.Client.Notice:Fire(player, if place
				then "Teleports only work in a live server (would go to " .. place.Name .. ")"
				else "This queue has no place set")
		end
		entry.State = "Countdown"
		for _, player in members do
			entry.Queue:Remove(player)
			self:_moveOut(player, entry)
		end
		return
	end
	for _, player in members do
		self.Client.Notice:Fire(player, "Entering " .. place.Name .. "...")
	end
	-- Tell the chapter how many are coming, so its start elevator waits for everyone.
	local options = entry.Queue:GetOption("TeleportOptions")
	if typeof(options) == "Instance" and options:IsA("TeleportOptions") then
		options:SetTeleportData({ From = Places.Current(), Queue = entry.Part.Name, Party = #members })
	end
	-- Flush yields (ReserveServer + teleport), so run it off the step.
	self._trove:AddPromise(Promise.new(function(resolve)
		resolve(entry.Queue:Flush())
	end):andThen(function(result: string, detail: any)
		if result ~= TeleportQueueService.FlushResult.Success then
			error(tostring(detail or result))
		end
		-- Players stay queued until they leave the server; TeleportInitFailed lets them out.
	end):catch(function(err)
		warn("Queue teleport to", place.Name, "failed:", err)
		for _, player in entry.Queue:GetPlayers() do
			self.Client.Notice:Fire(player, "Couldn't enter " .. place.Name .. ", trying again soon")
		end
		local any = #entry.Queue:GetPlayers() > 0
		entry.State = if any then "Countdown" else "Waiting"
		entry.EndsAt = if any then now() + Tuning.RetryTime else nil
		publish(entry)
	end))
end

function HubQueueService:_step()
	local t = now()
	-- Drop players who died or respawned (leaving the game is handled by the package).
	for player, entry in self._entryOf do
		if player.Character ~= self._characterOf[player] or not alive(player) then
			entry.Queue:Remove(player)
		end
	end
	for _, entry in self._entries do
		-- Anyone standing in the zone who isn't queued yet (e.g. a cooldown just ran out).
		if entry.State ~= "Teleporting" then
			for _, player in entry.Zone:getPlayers() do
				self:_tryJoin(player, entry)
			end
		end
		if entry.State == "Countdown" and entry.EndsAt ~= nil and t >= entry.EndsAt :: number then
			self:_flush(entry)
		end
		publish(entry)
	end
end

function HubQueueService:_addZone(part: BasePart)
	local placeKey = tostring(part:GetAttribute("Place"))
	local place = Places.Get(placeKey)
	if place == nil then
		warn("TeleportQueue zone with unknown Place", placeKey, part:GetFullName())
	end
	local maxAttribute = part:GetAttribute("MaxPlayers")
	local max = math.clamp(if typeof(maxAttribute) == "number" then math.floor(maxAttribute) else 1, 1, 50)
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ From = Places.Current(), Queue = part.Name })

	local entry: Entry = {
		Part = part,
		Place = placeKey,
		Max = max,
		Zone = Zone.new(part),
		Queue = nil :: any,
		EndsAt = nil,
		State = "Waiting",
	}
	entry.Queue = TeleportQueueService.new({
		PlaceId = if place then place.Id else 0,
		Id = part.Name,
		MaxPlayers = max,
		TeleportOptions = options,
		AllowedWithinQueue = function(_queue, player: Player)
			if entry.State == "Teleporting" then
				return false, "leaving"
			end
			return alive(player), "not alive"
		end,
		OnPlayerAdded = function(_queue, player: Player)
			self:_onAdded(entry, player)
		end,
		OnPlayerRemoved = function(_queue, player: Player)
			self:_onRemoved(entry, player)
		end,
	})
	entry.Zone:setAccuracy("High")
	entry.Zone.playerEntered:Connect(function(player: Player)
		self:_tryJoin(player, entry)
	end)
	self._entries[part] = entry
	publish(entry)
end

function HubQueueService:_removeZone(part: BasePart)
	local entry = self._entries[part]
	if entry == nil then
		return
	end
	self._entries[part] = nil
	entry.Queue:RemoveAll()
	entry.Zone:destroy()
end

function HubQueueService:KnitStart()
	local trove = self._trove

	local function onAdded(instance: Instance)
		if instance:IsA("BasePart") and self._entries[instance] == nil then
			self:_addZone(instance)
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TeleportQueue), onAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TeleportQueue), function(instance: Instance)
		if instance:IsA("BasePart") then
			self:_removeZone(instance)
		end
	end)
	for _, instance in CollectionService:GetTagged(Tags.TeleportQueue) do
		onAdded(instance)
	end

	-- The countdown and zone sweep run on a Timer (Zone's own signals handle instant joins).
	local stepTimer = trove:Add(Timer.new(HubConfig.StepInterval))
	stepTimer.TimeFunction = now
	trove:Connect(stepTimer.Tick, function()
		self:_step()
	end)
	stepTimer:StartNow()
	trove:Connect(self.Client.Leave, function(player: Player)
		local entry = self._entryOf[player]
		if entry and entry.State ~= "Teleporting" and entry.Queue:Remove(player) then
			self:_moveOut(player, entry)
		end
	end)
	trove:Connect(TeleportService.TeleportInitFailed, function(player: Player, result: Enum.TeleportResult, message: string)
		local entry = self._entryOf[player]
		if entry and entry.Queue:Remove(player) then
			self:_moveOut(player, entry)
		end
		self.Client.Notice:Fire(player, "Teleport failed (" .. result.Name .. "): " .. message)
	end)
	trove:Connect(Players.PlayerRemoving, function(player: Player)
		self._rejoinAt[player] = nil
	end)

	trove:Connect(self.Client.ForceStart, function(player: Player, part: unknown)
		if not canTune(player) or typeof(part) ~= "Instance" then
			return
		end
		local entry = self._entries[part :: BasePart]
		if entry and entry.State == "Countdown" then
			entry.EndsAt = now()
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" then
			return
		end
		local range = TUNABLE[key]
		if range == nil or typeof(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
			return
		end
		Tuning[key] = value
	end)
end

return HubQueueService
