--!strict
-- Paintings and hidden gold (frozen defaults). PaintingService keeps a live
-- copy the debug window can tune. A gold bar's Value attribute overrides
-- GoldPerBar for that bar.
return table.freeze({
	PullHoldDuration = 0.8, -- hold time to pull a hiding painting off the wall
	TakeHoldDuration = 0.4, -- hold time to take a gold bar
	MaxActivationDistance = 9, -- prompt range (studs)
	GoldPerBar = 10,
	DropOutSpeed = 5, -- how hard the painting tips away from the wall (studs/s)
	DropSpin = 2.5, -- how much it rotates as it falls (rad/s)

	-- Client
	ToastTime = 1.6, -- seconds the "+N gold" message shows
	DropSoundId = "", -- leave "" for none
	CollectSoundId = "",
})
