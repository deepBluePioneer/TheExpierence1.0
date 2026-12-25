--!strict
--[[
	HoldConfig: how the arm holds a Tool (HoldController, tag HeldItem).

	Poses: by the Tool's Hold attribute ("Default" for any other). A pose is
	where the hand is, seen from the eye, for an arm of ArmLength (longer and
	shorter arms scale it, so it sits at the same place on screen):
	  X, Y, Z           studs right, up and back (ahead is -Z)
	  Pitch, Yaw, Roll  degrees the Tool's Handle is turned from where you look
	Tool.Grip says how the hand sits on the Handle: the fingers point along its
	-Z, and may only turn a little from the forearm (the wrist has limits).
]]

export type Pose = { X: number, Y: number, Z: number, Pitch: number, Yaw: number, Roll: number }

return table.freeze({
	Poses = table.freeze({
		Default = { X = 0.95, Y = -1.05, Z = -1.6, Pitch = 0, Yaw = 3, Roll = 0 },
		Torch = { X = 0.95, Y = -1.05, Z = -1.6, Pitch = 3, Yaw = 4, Roll = 0 }, -- level, a touch towards the middle
		Flamethrower = { X = 0.9, Y = -1, Z = -1.45, Pitch = 4, Yaw = 3, Roll = 0 }, -- a little nearer: it is long
		Map = { X = 0.55, Y = -0.75, Z = -1.5, Pitch = 70, Yaw = 0, Roll = 0 }, -- before you, its far edge up so that you look onto it
		Key = { X = 0.85, Y = -1, Z = -1.6, Pitch = -40, Yaw = 10, Roll = 8 }, -- bit up and ahead, its flat side to you
	}) :: { [string]: Pose },
	FistTop = 0.42, -- how far from the middle of the fist the item lies, towards its thumb side (share of the hand's size)
	ArmLength = 2.25, -- studs from shoulder to palm that the poses are made for
	EyeHeight = 1.7, -- studs above the middle of the body, for that arm (other people's, whose view you don't know)
	ElbowOut = 1, -- the elbow bends towards a point this far right of...
	ElbowDown = 3, -- ...and below the shoulder
	Edge = 0.75, -- never further right than this share of half the screen (a narrow window)
	BlendTime = 0.15, -- seconds to raise the arm when a Tool is taken out

	-- Your own arm in first person (HeldView, drawn over the world)
	ShowArm = true, -- your forearm and hand; false: only the item
	LampGain = 4, -- how strongly the lamps round you light it
	Fill = 0.7, -- share of that light that comes from all round...
	Shine = 0.4, -- ...and from the side the lamps are on
	TorchGlow = 0.1, -- light your own torch adds while it is on
	Darkest = 0.04, -- light there always is, so that you still see it in the dark
})
