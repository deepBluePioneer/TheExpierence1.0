--!strict
-- The thunderstorm outside the museum (frozen defaults). StormService picks the
-- strikes; StormController (client) flashes the windows, plays thunder and rain,
-- and keeps a live copy the debug window (F4, "Storm") can tune.
return table.freeze({
	-- Strikes (server)
	Enabled = true,
	IntervalMin = 15, -- seconds between strikes
	IntervalMax = 45,
	LeadTime = 0.25, -- strikes are announced this far ahead so every client flashes together
	PowerMin = 0.45, -- strike strength 0..1 (brightness, thunder volume)
	PowerMax = 1,

	-- Flash (client)
	FlashBrightness = 18, -- window SpotLight brightness at full power
	FlashRange = 60,
	FlashAngle = 75,
	RoofBrightness = 14, -- glass-roof sky lights (the Greenhouse, the Great Court)
	RoofRange = 95,
	FlashLength = 0.7, -- seconds the flicker lasts
	Pulses = 3, -- most bright pulses per strike
	OutdoorFlash = 0.85, -- how far the outdoor ambient jumps toward white
	ShadowWindows = 6, -- nearest windows whose flash casts shadows (the bars on the floor)
	MaxDistance = 220, -- windows further than this from the camera don't flash

	-- Thunder (client)
	ThunderDelayMin = 0.3, -- seconds after the flash (a close strike)
	ThunderDelayMax = 4, -- (a far one)
	NearDelay = 1.2, -- delays under this play the close crack
	ThunderWindows = 4, -- thunder sounds from this many of the nearest windows at once
	ThunderHear = 90, -- studs each window's thunder carries into the building

	-- Rain (client)
	RainRange = 70, -- rain loops and particles run for windows this close
	RainLoops = 8, -- at most this many windows play rain sounds at once (the nearest)
	OutsideRain = true, -- each window also lets in the downpour outside (Storm.RainDistant)
	OtherRoomGain = 0.25, -- rain and thunder from a window in another room (through the walls)
	OutsideHear = 45, -- studs the downpour carries in from each window
	ParticleRate = 320, -- raindrops per second per emitter (at full; fades with distance)
	RainFade = 30, -- studs over which rain fades in/out at the edge of RainRange

	-- Gusts (client): the rain swells and eases instead of a flat loop.
	GustAmount = 0.35, -- how far the rain rises and falls around its level (0 = steady)
	GustPeriod = 11, -- seconds, roughly, between swells
	StrikeSwell = 0.4, -- a downpour surge right after a strike...
	StrikeSwellTime = 9, -- ...that dies away over this many seconds
})
