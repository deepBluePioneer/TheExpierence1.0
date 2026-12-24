--!strict
--[[
	HoldPose: where the arm that holds a Tool goes, as plain maths. HeldItem and
	HeldView use it in the game, and so does the level viewer (tools/level-viewer),
	so that both hold things alike. The numbers are HoldConfig's.

	  Hand(settings, hold, scale, halfWidth, grip, palm) -> CFrame
	    The hand, seen from the eye. hold: the Tool's Hold attribute; scale: the arm's
	    length as a share of HoldConfig.ArmLength; halfWidth: half the screen's width,
	    1 stud ahead (math.huge: no screen); grip: Tool.Grip; palm: where the hand's
	    grip attachment is in it.
	  Elbow(shoulder, wrist, upper, fore, pole) -> Vector3
	    Both bones keep their length, bent towards the pole.
	  Fore(elbow, wrist, hand, inFore) -> CFrame
	    The forearm; inFore: where the wrist is in it.
]]

local HoldPose = {}

function HoldPose.Hand(
	settings: any,
	hold: string?,
	scale: number,
	halfWidth: number,
	grip: CFrame,
	palm: CFrame
): CFrame
	local pose = settings.Poses[hold or "Default"] or settings.Poses.Default
	local x = math.min(pose.X, -pose.Z * halfWidth * settings.Edge)
	return CFrame.new(Vector3.new(x, pose.Y, pose.Z) * scale)
		* CFrame.fromOrientation(math.rad(pose.Pitch), math.rad(pose.Yaw), math.rad(pose.Roll))
		* grip.Rotation
		* palm:Inverse()
end

function HoldPose.Elbow(shoulder: Vector3, wrist: Vector3, upper: number, fore: number, pole: Vector3): Vector3
	local way = wrist - shoulder
	local long = math.clamp(way.Magnitude, math.abs(upper - fore) + 0.01, upper + fore - 0.01)
	local along = way.Unit
	local out = pole - shoulder
	out -= along * out:Dot(along)
	local part = (upper * upper - fore * fore + long * long) / (2 * long)
	local bend = math.sqrt(math.max(0, upper * upper - part * part))
	return wrist - along * (long - part) + (if out.Magnitude > 1e-3 then out.Unit else -Vector3.yAxis) * bend
end

function HoldPose.Fore(elbow: Vector3, wrist: Vector3, hand: CFrame, inFore: Vector3): CFrame
	local up = (elbow - wrist).Unit
	local right = up:Cross(hand.ZVector).Unit
	local turn = CFrame.fromMatrix(Vector3.zero, right, up)
	return turn + (wrist - turn * inFore)
end

return HoldPose
