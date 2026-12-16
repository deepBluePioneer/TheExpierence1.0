--!strict
--[[
	Doors (Server Authority simulation group)

	Moves every door panel tagged Tags.Door. The server's DoorService decides
	whether a door is open and when that changed (attributes, set OUTSIDE the
	simulation when a button is pressed); this group turns that into the
	panel's position every step, the same way on server and client, so a
	predicted character walking through a moving door collides with it the
	same on both sides (no snagging or snap-back).

	Door attributes (all set by DoorService):
	  DoorClosedCFrame  CFrame   where the panel sits when closed
	  DoorOpen          boolean  target state
	  DoorChangedAt     number   time() the target last changed
	  DoorOpenTime      number   seconds to fully open/close
	  DoorTravel        number   studs it moves when fully open
	  Style             string   "Slide" (along its RightVector) or "Lift" (up)
	  SlideSign         number   +1 / -1 slide direction

	The simulation only reads attributes and writes CFrame (allowed). Anchored
	parts aren't predicted on their own, so Start() forces prediction on.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Tags = require(ReplicatedStorage.Source.Tags)

local group = {}
group.Actions = {} -- doors take no player input; buttons are ProximityPrompts (server)

-- Membership only (which panels exist), not gameplay state.
local doors: { [BasePart]: boolean } = {}

-- 0 = closed, 1 = open. Shared with DoorService so it can reverse a door mid-move.
function group.Progress(door: BasePart, now: number): number
	local open = door:GetAttribute("DoorOpen") == true
	local changedAt = door:GetAttribute("DoorChangedAt")
	local openTime = door:GetAttribute("DoorOpenTime")
	local duration = math.max(if typeof(openTime) == "number" then openTime else 0.6, 1e-3)
	local since = now - (if typeof(changedAt) == "number" then changedAt else -math.huge)
	local t = math.clamp(since / duration, 0, 1)
	return if open then t else 1 - t
end

function group.OpenCFrame(door: BasePart, progress: number): CFrame?
	local closed = door:GetAttribute("DoorClosedCFrame")
	if typeof(closed) ~= "CFrame" then
		return nil
	end
	local travel = door:GetAttribute("DoorTravel")
	local distance = (if typeof(travel) == "number" then travel else 0) * progress * progress * (3 - 2 * progress)
	if door:GetAttribute("Style") == "Lift" then
		return closed + closed.UpVector * distance
	end
	local sign = door:GetAttribute("SlideSign")
	return closed + closed.RightVector * ((if typeof(sign) == "number" then sign else 1) * distance)
end

function group.Simulate(_deltaTime: number)
	local now = time()
	for door in doors do
		if door.Parent == nil then
			continue
		end
		if RunService:GetPredictionStatus(door) == Enum.PredictionStatus.None then
			continue -- on the client: not predicted (yet)
		end
		local target = group.OpenCFrame(door, group.Progress(door, now))
		if target and door.CFrame ~= target then
			door.CFrame = target
		end
	end
end

-- One-time setup, OUTSIDE the simulation.
function group.Start()
	local function add(instance: Instance)
		if not instance:IsA("BasePart") then
			return
		end
		doors[instance] = true
		if RunService:IsClient() then
			RunService:SetPredictionMode(instance, Enum.PredictionMode.On)
		end
	end
	CollectionService:GetInstanceAddedSignal(Tags.Door):Connect(add)
	CollectionService:GetInstanceRemovedSignal(Tags.Door):Connect(function(instance)
		doors[instance :: BasePart] = nil
	end)
	for _, instance in CollectionService:GetTagged(Tags.Door) do
		add(instance)
	end
end

return group
