--!strict
-- Flickering lamps and swaying chandeliers (frozen defaults). LightingController
-- keeps a live copy the debug window can tune. All of it is client cosmetics,
-- driven by the shared server clock so every player sees the same thing.
return table.freeze({
	-- Flicker (lamps tagged FlickerLight)
	BuzzAmount = 0.12, -- constant faint dimming wobble (0..1)
	BuzzRate = 9, -- how fast the buzz wobbles
	WindowTime = 4, -- seconds per flicker "event slot"; each slot rolls its own event
	StutterChance = 0.3, -- chance a slot starts with a stutter (Stutter and Dying lamps)
	StutterTime = 0.6, -- seconds of rapid on/off
	StutterRate = 22, -- on/off switches per second while stuttering
	DropoutChance = 0.25, -- chance a slot goes dark (Dying lamps)
	DropoutTime = 2.2, -- seconds fully dark
	SputterTime = 0.9, -- seconds of sputtering back on after a dropout
	BallRange = 60, -- lamps within this many studs of the tentacle ball flicker hard
	BallFlicker = 0.9, -- how hard (0..1) at point-blank range
	DarkColorBlend = 0.85, -- how far a dimmed lamp's glowing panel darkens

	-- Chandeliers (Models tagged Chandelier)
	SwayDegrees = 8, -- normal swing angle
	SwayNearBallDegrees = 16, -- swing angle with the ball right underneath
	SwayPeriod = 4.2, -- seconds per swing (a long chain swings slowly)
	CandleFlicker = 0.18, -- candle light wobble (0..1)
	MaxDistance = 300, -- skip lights and chandeliers further than this from the camera

	-- Shadow budget (fixture lights tagged LightFixture with WantsShadow)
	ShadowBudget = 24, -- most fixture lights casting shadows at once (the best few for the camera)
	ShadowRefresh = 0.2, -- seconds between re-picks
	ShadowReach = 40, -- a light is a candidate within its range plus this many studs of the camera
})
