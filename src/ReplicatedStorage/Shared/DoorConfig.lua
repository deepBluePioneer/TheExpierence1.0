--!strict
-- Door and wall-button defaults (frozen). DoorService keeps a live copy the
-- debug window can tune; a door's own attributes (DoorOpenTime, DoorTravel)
-- override these per door.
return table.freeze({
	OpenTime = 0.6, -- seconds to fully open or close
	LiftClearance = 2, -- lift doors rise their height minus this (bottom edge stays visible)
	PromptHoldDuration = 0.2, -- seconds to hold the prompt key
	MaxActivationDistance = 8, -- prompt range (studs)
	ButtonCooldown = 0.5, -- seconds between presses of one button
	BlockPadding = 0.4, -- extra size on the doorway volume checked before closing
	BlockLookAhead = 0.35, -- also stops for a tentacle ball about to roll in (seconds ahead)
	TrappedDepth = 0.75, -- a shut door with a ball this deep inside it opens again

	-- Button look (client)
	PressDepth = 0.12, -- how far the button pushes in
	PressTime = 0.18,
	OpenColor = Color3.fromRGB(70, 220, 110),
	ClosedColor = Color3.fromRGB(230, 60, 50),
	LockedColor = Color3.fromRGB(240, 170, 40),

	LockedDim = 0.8, -- how dark a button is while a lock holds it shut (0 = its key's full color, 1 = black)

	-- The lock on a button a key opens (client, ButtonLock)
	LockTurnTime = 0.25, -- seconds: the keyhole turns
	LockPopTime = 0.12, -- ... the shackle pops up
	LockDropTime = 0.5, -- ... the padlock falls away
	LatchTime = 0.35, -- ... the far side's latch swings up
	RattleTime = 0.45, -- ... it rattles when you press without the key
	RattleAngle = 9, -- degrees

	-- Sounds (client); leave "" for none
})
