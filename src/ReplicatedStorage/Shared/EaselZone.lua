--!strict
--[[
	EaselZone (pure): the box around an easel that catches paintings. The server
	makes a ZoneRoot Zone of it (RestorationService); the client draws it as a
	gizmo (RestorationController).
]]

local EaselZone = {}

local FLOOR = 2.2 -- studs from the easel's Rest part down to the floor
local BACK = 0.6 -- the easel's middle is this far behind its Rest part

-- easel: the Rest part (Tags.Easel). Returns the box's CFrame and size.
function EaselZone.Box(easel: BasePart, width: number, height: number): (CFrame, Vector3)
	local look = easel.CFrame.LookVector
	local flat = Vector3.new(look.X, 0, look.Z).Unit
	local middle = easel.Position - flat * BACK + Vector3.yAxis * (height / 2 - FLOOR)
	return CFrame.lookAt(middle, middle + flat), Vector3.new(width, height, width)
end

return table.freeze(EaselZone)
