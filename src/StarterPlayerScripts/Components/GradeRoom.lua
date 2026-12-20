--!strict
--[[
	GradeRoom (client component): one room box for the room colour grade.

	Made by GradeController for every part tagged AmbienceZone (the room and
	corridor boxes LevelBuilder "Audio" builds) and destroyed when the tag goes
	(or the box streams out). Its ZonePlus zone is built from the box's
	CFrame and Size (Zone.fromRegion: the zone's own queryable parts live
	outside Workspace, so the box stays CanQuery off and never blocks
	raycasts), and its localPlayerEntered / localPlayerExited events call
	onEnter / onExit.

	  GradeRoom.new(part, accuracy, onEnter, onExit) -> GradeRoom
	  room:Look(looks, default) -> string     the look's name: Grade attribute → room name → default
	  room:Destroy()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local GradeRoom = {}
GradeRoom.__index = GradeRoom

export type GradeRoom = typeof(setmetatable(
	{} :: {
		Part: BasePart,
		Name: string,
		Volume: number,
		CFrame: CFrame,
		Size: Vector3,
		_trove: any,
	},
	GradeRoom
))

function GradeRoom.new(
	part: BasePart,
	accuracy: string,
	onEnter: (GradeRoom) -> (),
	onExit: (GradeRoom) -> ()
): GradeRoom
	local self = setmetatable({
		Part = part,
		Name = tostring(part:GetAttribute("Room") or part.Name),
		Volume = part.Size.X * part.Size.Y * part.Size.Z,
		CFrame = part.CFrame,
		Size = part.Size,
		_trove = Trove.new(),
	}, GradeRoom)

	local zone = Zone.fromRegion(part.CFrame, part.Size)
	self._trove:Add(zone, "destroy")
	zone:setAccuracy(accuracy)
	-- Connected straight to the zone, not through the Trove: ZonePlus
	-- connections are strict tables that error when Trove looks for a
	-- Destroy method. zone:destroy() (in the Trove) disconnects them.
	zone.localPlayerEntered:Connect(function()
		onEnter(self)
	end)
	zone.localPlayerExited:Connect(function()
		onExit(self)
	end)
	return self
end

function GradeRoom.Look(self: GradeRoom, looks: { [string]: any }, default: string): string
	local override = self.Part:GetAttribute("Grade")
	if typeof(override) == "string" and looks[override] then
		return override
	end
	if looks[self.Name] then
		return self.Name
	end
	return default
end

function GradeRoom.Destroy(self: GradeRoom)
	self._trove:Destroy()
end

return GradeRoom
