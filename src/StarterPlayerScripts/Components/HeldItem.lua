--!strict
--[[
	HeldItem (client): an arm holding one Tool (tag HeldItem), made by
	HoldController while the Tool is in a character's hand.

	An IKControl moves the right arm so the hand is where the Tool's pose
	(HoldConfig) puts it, seen from an eye, and turned so that the Handle points
	as the pose says. The Tool is welded to the hand (Tool.Grip), so it follows.
	Drawn on this client only: every client poses every arm for itself, and
	nothing is sent.

	The target hangs under the HumanoidRootPart, so walking never leaves the
	hand behind; Update sets it each frame, after the camera.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local HoldConfig = require(ReplicatedStorage.Source.Shared.HoldConfig)

local ARM = { "RightUpperArm", "RightLowerArm", "RightHand" }

local HeldItem = {}
HeldItem.__index = HeldItem

export type HeldItem = typeof(setmetatable(
	{} :: {
		Tool: Tool,
		Character: Model,
		Scale: number, -- this arm's length, as a share of HoldConfig.ArmLength
		Target: Attachment,
		Pole: Attachment,
		Root: BasePart,
		Arm: { BasePart }, -- upper arm, forearm, hand
		Grip: Attachment, -- the palm
		Shoulder: Attachment,
		Joints: { Upper: number, Fore: number, ForeWrist: Vector3, HandWrist: Vector3 }, -- lengths, and the wrist in each part
		_trove: any,
		_ik: IKControl,
	},
	HeldItem
))

local function attachment(part: Instance?, name: string): Attachment?
	local found = part and part:FindFirstChild(name)
	return if found and found:IsA("Attachment") then found else nil
end

-- nil for a body without an R15 arm (or one that is still loading).
function HeldItem.new(tool: Tool, character: Model): HeldItem?
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	local arm = {}
	for _, name in ARM do
		local part = character:FindFirstChild(name)
		if not (part and part:IsA("BasePart")) then
			return nil
		end
		table.insert(arm, part)
	end
	local grip = attachment(arm[3], "RightGripAttachment")
	local shoulder = attachment(character:FindFirstChild("UpperTorso"), "RightShoulderRigAttachment")
	if not (humanoid and humanoid:FindFirstChildOfClass("Animator") and grip and shoulder) then
		return nil
	end
	if not (root and root:IsA("BasePart")) then
		return nil
	end

	-- Joint to joint, so the arm's pose doesn't matter.
	local lengths, ends = {}, {}
	for i, joints in
		{
			{ "RightShoulderRigAttachment", "RightElbowRigAttachment" },
			{ "RightElbowRigAttachment", "RightWristRigAttachment" },
			{ "RightWristRigAttachment", "RightGripAttachment" },
		}
	do
		local from, to = attachment(arm[i], joints[1]), attachment(arm[i], joints[2])
		if not (from and to) then
			return nil
		end
		lengths[i] = (from.Position - to.Position).Magnitude
		ends[i] = { from.Position, to.Position }
	end

	local trove = Trove.new()
	local function mark(name: string): Attachment
		local made = trove:Add(Instance.new("Attachment"))
		made.Name = name
		made.Parent = root
		return made
	end
	local target, pole = mark("HoldTarget"), mark("HoldElbow")
	local ik = trove:Add(Instance.new("IKControl"))
	ik.Name = "Hold"
	ik.Type = Enum.IKControlType.Transform
	ik.ChainRoot = arm[1]
	ik.EndEffector = arm[3]
	ik.Target = target
	ik.Pole = pole
	ik.SmoothTime = 0 -- it would trail behind a walking body
	ik.Weight = 0
	ik.Parent = humanoid

	return setmetatable({
		Tool = tool,
		Character = character,
		Scale = (lengths[1] + lengths[2] + lengths[3]) / HoldConfig.ArmLength,
		Target = target,
		Pole = pole,
		Root = root,
		Arm = arm,
		Grip = grip,
		Shoulder = shoulder,
		Joints = { Upper = lengths[1], Fore = lengths[2], ForeWrist = ends[2][2], HandWrist = ends[3][1] },
		_trove = trove,
		_ik = ik,
	}, HeldItem) :: any
end

-- Where the pose puts the hand, seen from the eye.
-- halfWidth: half the screen's width, 1 stud ahead (math.huge for others).
function HeldItem.HandFrom(self: HeldItem, settings: any, halfWidth: number): CFrame
	local pose: HoldConfig.Pose = settings.Poses[self.Tool:GetAttribute("Hold")] or settings.Poses.Default
	local x = math.min(pose.X, -pose.Z * halfWidth * settings.Edge)
	return CFrame.new(Vector3.new(x, pose.Y, pose.Z) * self.Scale)
		* CFrame.fromOrientation(math.rad(pose.Pitch), math.rad(pose.Yaw), math.rad(pose.Roll))
		* self.Tool.Grip.Rotation
		* self.Grip.CFrame:Inverse()
end

-- 0 to 1: how far the arm has come up since the Tool was taken out.
function HeldItem.Raised(self: HeldItem): number
	return self._ik.Weight
end

-- eye: where the pose is seen from; nil = level, from this body's own eyes.
function HeldItem.Update(self: HeldItem, dt: number, settings: any, eye: CFrame?, halfWidth: number)
	local scale = self.Scale
	local from = if eye then self.Root.CFrame:ToObjectSpace(eye) else CFrame.new(0, settings.EyeHeight * scale, 0)
	self.Target.CFrame = from * self:HandFrom(settings, halfWidth)
	local shoulder = self.Root.CFrame:PointToObjectSpace(self.Shoulder.WorldPosition)
	self.Pole.Position = shoulder + Vector3.new(settings.ElbowOut, -settings.ElbowDown, 0) * scale
	self._ik.Weight = math.min(1, self._ik.Weight + dt / math.max(settings.BlendTime, 0.01))
end

-- How far the palm is from where the pose wants it, in studs.
function HeldItem.Miss(self: HeldItem): number
	return (self.Grip.WorldPosition - (self.Target.WorldCFrame * self.Grip.CFrame).Position).Magnitude
end

function HeldItem.Destroy(self: HeldItem)
	self._trove:Destroy()
end

return HeldItem
