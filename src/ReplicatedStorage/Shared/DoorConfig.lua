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

	-- Sounds (client); leave "" for none
	MoveSoundId = "",
	ButtonSoundId = "",
})
