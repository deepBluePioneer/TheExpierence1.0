--!strict
--[[
	SwitchShape: where a light switch's toggle sits, so LevelBuilder (which builds
	it, off) and LightSwitchController (which swings it) agree.

	The toggle turns about the plate's X axis at Hub (from the plate's center);
	an angle of 0 is straight up, -90 degrees straight out of the wall.
]]
local SwitchShape = {
	On = math.rad(-38),
	Off = math.rad(-142),
	Hub = CFrame.new(0, -0.35, -0.04),
	Arm = 0.4, -- studs along the toggle to the middle of its arm
	Ball = 0.82, -- ... and to its ball
}

-- A piece of the toggle `along` studs out, for a plate at `plate`.
function SwitchShape.Pose(plate: CFrame, angle: number, along: number): CFrame
	return plate * SwitchShape.Hub * CFrame.Angles(angle, 0, 0) * CFrame.new(0, along, 0)
end

return table.freeze(SwitchShape)
