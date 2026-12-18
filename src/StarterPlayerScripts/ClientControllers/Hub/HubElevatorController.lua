--!strict
--[[
	HubElevatorController (Hub Place only; client cosmetics + debug)

	Slides the reception elevators' door panels (Tags.HubElevatorDoor, built by
	HubBuilder with ClosedCFrame / OpenCFrame and Queue = the zone's name).
	A zone's doors stand open while it waits or counts down, and shut when the
	group is about to leave: DoorCloseLead seconds before QueueEndsAt, and
	while QueueState is "Teleporting". They open again once the zone empties
	(or the teleport fails). Door.Close / Door.Open / Elevator.Ding play from
	the doors through AudioController.

	Nobody is held in by the doors: queued players are kept in the cab by the
	QueueWall in the doorway (HubQueueService); everyone else walks in through
	open doors. Shut doors are only local parts, so they never block the server.

	Debug window (F4) section "Hub elevators": timing sliders (local), a
	"Hold every door shut" check, and gizmos for each door's travel.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local HubConfig = require(ReplicatedStorage.Source.Shared.HubConfig)

type Door = {
	Part: BasePart,
	Queue: string,
	Closed: CFrame,
	Open: CFrame,
	Progress: number, -- 0 shut .. 1 open
}

local Tuning = table.clone(HubConfig)
local TUNING = {
	{ "DoorCloseLead", 0, 10, 0.1 },
	{ "DoorTime", 0.2, 5, 0.1 },
}
local Debug = { HoldShut = false }
local DebugDraw = { Enabled = false, Travel = true }

local function smooth(t: number): number
	return t * t * (3 - 2 * t)
end

local HubElevatorController = Knit.CreateController({ Name = "HubElevatorController" })

function HubElevatorController:KnitInit()
	self._trove = Trove.new()
	self._doors = {} :: { [BasePart]: Door }
	self._zones = {} :: { [string]: BasePart }
	self._open = {} :: { [string]: boolean } -- last wanted state per zone, for the sounds
end

-- Should this zone's doors be open right now?
function HubElevatorController:_wantOpen(queue: string): boolean
	if Debug.HoldShut then
		return false
	end
	local zone = self._zones[queue]
	if zone == nil then
		return true
	end
	local state = zone:GetAttribute("QueueState")
	if state == "Teleporting" then
		return false
	end
	local endsAt = zone:GetAttribute("QueueEndsAt")
	if state == "Countdown" and typeof(endsAt) == "number" and endsAt > 0 then
		return endsAt - Workspace:GetServerTimeNow() > Tuning.DoorCloseLead
	end
	return true
end

function HubElevatorController:_step(dt: number)
	local rate = dt / math.max(Tuning.DoorTime, 0.05)
	local played: { [string]: boolean } = {}
	for part, door in self._doors do
		local open = self:_wantOpen(door.Queue)
		if self._open[door.Queue] ~= open and not played[door.Queue] then
			played[door.Queue] = true
			local first = self._open[door.Queue] == nil
			self._open[door.Queue] = open
			if not first then
				local audio = Knit.GetController("AudioController")
				audio:Play(if open then "Door.Open" else "Door.Close", part)
				if not open then
					audio:Play("Elevator.Ding", part)
				end
			end
		end
		local target = if open then 1 else 0
		if door.Progress ~= target then
			door.Progress = if open then math.min(1, door.Progress + rate) else math.max(0, door.Progress - rate)
			part.CFrame = door.Closed:Lerp(door.Open, smooth(door.Progress))
		end
	end
end

function HubElevatorController:_drawGizmos()
	if not DebugDraw.Enabled then
		return
	end
	for _, door in self._doors do
		if DebugDraw.Travel then
			Ceive.PushProperty("Color3", if door.Progress > 0.5 then Color3.fromRGB(90, 230, 120) else Color3.fromRGB(240, 80, 70))
			Ceive.Ray:Draw(door.Closed.Position, door.Open.Position)
			Ceive.Sphere:Draw(door.Part.CFrame, 0.4, 8, 360)
		end
	end
end

function HubElevatorController:_drawPanel()
	Iris.SeparatorText({ "Doors" })
	local zones = {}
	for name in self._zones do
		table.insert(zones, name)
	end
	table.sort(zones)
	for _, name in zones do
		Iris.Text({ string.format("%s: %s", name, if self._open[name] == false then "shut" else "open") })
	end
	IrisBind.Checkbox(Debug, "HoldShut", "Hold every door shut")
	Iris.SeparatorText({ "Timing (local)" })
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, e in TUNING do
			Tuning[e[1]] = (HubConfig :: any)[e[1]]
		end
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Travel", "Door travel (green open / red shut)")
end

function HubElevatorController:KnitStart()
	local trove = self._trove

	-- Door panels (tag pattern: they stream in and out with their elevator).
	local function addDoor(instance: Instance)
		if not instance:IsA("BasePart") then
			return
		end
		local closed, open, queue = instance:GetAttribute("ClosedCFrame"), instance:GetAttribute("OpenCFrame"), instance:GetAttribute("Queue")
		if typeof(closed) ~= "CFrame" or typeof(open) ~= "CFrame" or typeof(queue) ~= "string" then
			return
		end
		local wanted = self:_wantOpen(queue)
		self._doors[instance] = { Part = instance, Queue = queue, Closed = closed, Open = open, Progress = if wanted then 1 else 0 }
		instance.CFrame = if wanted then open else closed
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.HubElevatorDoor), addDoor)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.HubElevatorDoor), function(instance: Instance)
		self._doors[instance :: BasePart] = nil
	end)
	for _, instance in CollectionService:GetTagged(Tags.HubElevatorDoor) do
		addDoor(instance)
	end

	-- Queue zones by name, for their state.
	local function addZone(instance: Instance)
		if instance:IsA("BasePart") then
			self._zones[instance.Name] = instance
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TeleportQueue), addZone)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TeleportQueue), function(instance: Instance)
		if self._zones[instance.Name] == instance then
			self._zones[instance.Name] = nil
		end
	end)
	for _, instance in CollectionService:GetTagged(Tags.TeleportQueue) do
		addZone(instance)
	end

	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_step(dt)
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Hub elevators", function()
		self:_drawPanel()
	end))
end

function HubElevatorController:Destroy()
	self._trove:Destroy()
end

return HubElevatorController
