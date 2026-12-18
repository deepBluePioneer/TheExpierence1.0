--!strict
--[[
	LightSwitchService (server)

	Light switches: each room's switch plate (Tags.LightSwitch, attribute Room,
	built by LevelBuilder's Lighting section) gets a ProximityPrompt at its
	PromptLocation. Using it toggles that room's lights for everyone.
	Every room with a switch starts dark: players find their way with their
	head lamps (FlashlightService) and switch rooms on.

	State is one table, RoomLights = { [room] = on }, one entry per room
	with a switch (rooms not in it, such as the elevator, are always lit),
	replicated as a Knit property so streaming doesn't matter. LightSwitchController turns the room's fixtures on and off,
	flips the toggle and plays the click; exit signs and emergency lamps stay
	lit.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetRoom(room, on) and
	SetAll(on), used by the debug window's "Light switches" section.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

local REACH = 8 -- studs (MaxActivationDistance)
local COOLDOWN = 0.35 -- seconds between uses of one switch

local LightSwitchService = Knit.CreateService({
	Name = "LightSwitchService",
	Client = {
		RoomLights = Knit.CreateProperty({}), -- { [room]: on } for every room with a switch
		SetRoom = Knit.CreateSignal(), -- (room, on), dev only
		SetAll = Knit.CreateSignal(), -- (on), dev only
	},
})

type Switch = { Plate: BasePart, Room: string, Prompt: ProximityPrompt, ReadyAt: number, Trove: any }

function LightSwitchService:KnitInit()
	self._trove = Trove.new()
	self._switches = {} :: { [BasePart]: Switch }
	self._state = {} :: { [string]: boolean } -- room -> on
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function LightSwitchService:IsOn(room: string): boolean
	return self._state[room] ~= false
end

function LightSwitchService:_publish()
	self.Client.RoomLights:Set(table.clone(self._state))
end

function LightSwitchService:SetRoom(room: string, on: boolean)
	if self._state[room] == on then
		return
	end
	self._state[room] = on
	self:_publish()
	for _, switch in self._switches do
		if switch.Room == room then
			switch.Prompt.ActionText = if on then "Turn off" else "Turn on"
		end
	end
end

function LightSwitchService:_onAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._switches[instance] then
		return
	end
	local room = instance:GetAttribute("Room")
	if typeof(room) ~= "string" then
		return
	end
	if self._state[room] == nil then
		self._state[room] = false -- rooms start dark
		self:_publish()
	end
	local trove = Trove.new()
	local prompt = trove:Add(Instance.new("ProximityPrompt"))
	prompt.Name = "LightSwitchPrompt"
	prompt.ActionText = if self:IsOn(room) then "Turn off" else "Turn on"
	prompt.ObjectText = "Lights"
	prompt.HoldDuration = 0
	prompt.MaxActivationDistance = REACH
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = PromptLocation.Parent(instance)
	local switch: Switch = { Plate = instance, Room = room, Prompt = prompt, ReadyAt = 0, Trove = trove }
	self._switches[instance] = switch

	trove:Connect(prompt.Triggered, function(player: Player)
		local now = time()
		if now < switch.ReadyAt then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			return
		end
		if (root.Position - PromptLocation.Position(instance)).Magnitude > REACH + 3 then
			return
		end
		switch.ReadyAt = now + COOLDOWN
		self:SetRoom(room, not self:IsOn(room))
	end)
end

function LightSwitchService:_onRemoved(instance: Instance)
	local switch = self._switches[instance :: BasePart]
	if switch then
		self._switches[instance :: BasePart] = nil
		switch.Trove:Destroy()
	end
end

function LightSwitchService:KnitStart()
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LightSwitch), function(instance)
		self:_onAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LightSwitch), function(instance)
		self:_onRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.LightSwitch) do
		self:_onAdded(instance)
	end

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetRoom, function(player: Player, room: unknown, on: unknown)
		if canTune(player) and typeof(room) == "string" and #room <= 60 and typeof(on) == "boolean" then
			self:SetRoom(room, on)
		end
	end)
	trove:Connect(self.Client.SetAll, function(player: Player, on: unknown)
		if not (canTune(player) and typeof(on) == "boolean") then
			return
		end
		for name in self._state do
			self:SetRoom(name, on)
		end
	end)
end

return LightSwitchService
