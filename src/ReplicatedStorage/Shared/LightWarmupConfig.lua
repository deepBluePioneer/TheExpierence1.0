--!strict
-- How a room's lights come on when its lever is pulled (frozen defaults;
-- LightSwitchController keeps a live copy the debug window tunes).
-- Each fixture starts at its own moment, blinks a few times at its own pace,
-- then holds steady. Turning a room off stays instant.
return table.freeze({
	Enabled = true,
	StaggerMax = 1.5, -- seconds: each fixture starts somewhere in 0..this after the pull
	BlinksMin = 1, -- flashes before it holds
	BlinksMax = 4,
	OnMin = 0.03, -- seconds a flash stays lit
	OnMax = 0.14,
	OffMin = 0.05, -- seconds dark between flashes
	OffMax = 0.35,
	PaceMin = 0.6, -- each fixture's own speed: its flash and gap lengths are scaled by 1/pace
	PaceMax = 1.7,
	FlickerSoundChance = 0.75, -- chance each flash ticks (Lights.Flicker); the hold always clunks (Lights.Settle)
})
