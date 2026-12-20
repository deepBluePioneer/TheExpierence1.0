--!strict
--[[
	DoorSide: are two points on the same side of a door? A door has a button on
	each side, close enough together to reach through the wall; each only works
	from its own side (DoorController hides the prompt, DoorService checks).
]]
local DoorSide = {}

local function side(door: BasePart, point: Vector3): boolean
	local closed = door:GetAttribute("DoorClosedCFrame")
	local frame = if typeof(closed) == "CFrame" then closed else door.CFrame
	return (point - frame.Position):Dot(frame.LookVector) >= 0
end

function DoorSide.Same(door: BasePart, a: Vector3, b: Vector3): boolean
	return side(door, a) == side(door, b)
end

return DoorSide
