--!strict
--[[
	Restoration defaults (frozen). RestorationService (server) and
	RestorationController (client) each keep a live copy the debug window
	(F4, "Restoration") changes.

	The night: every painting in the museum starts under spider webs. Lift one
	down, stand it on an easel, wipe the web off and hang it back in its place.
	The crew leaves by the elevator whenever it likes; nothing carries over.
]]
return table.freeze({
	-- The most numbers one Wipe message may hold (12 points). The client sends no
	-- more and the server takes no more: one number, so the two can't drift apart.
	WipeNumbers = 24,

	-- Fees by the painting's CarrySize (studs): { below this size, dollars }
	Tiers = table.freeze({
		table.freeze({ Name = "Small", Below = 4, Fee = 100 }),
		table.freeze({ Name = "Medium", Below = 7, Fee = 200 }),
		table.freeze({ Name = "Large", Below = 10.5, Fee = 350 }),
		table.freeze({ Name = "Grand", Below = math.huge, Fee = 500 }),
	}),

	-- Wiping. Lengths are shares of the painting's own size (the square root of
	-- its area), so a big painting takes about as many strokes as a small one.
	BrushRadius = 0.11, -- the cloth's radius
	CleanShare = 1, -- share of the web that must be wiped off before it counts as clean (1 = every spot)
	WipeSpeed = 14, -- fastest wipe that still clears web (painting sizes per second)
	CleanPause = 1.8, -- seconds the clean painting shines on the easel before it goes into your hands

	-- Reaching things
	EaselReach = 10, -- studs: throw a painting onto an easel from this near and you start cleaning
	EaselZoneWidth = 10, -- studs: the square zone round an easel; a webbed painting let go of that enters it lands on the easel
	EaselZoneHeight = 11, -- studs: that zone's height, from the floor
	WallCatch = 5, -- studs: a clean painting let go of hangs itself when it passes this near its place (plus a quarter of its size)
	CatchTime = 4, -- seconds after letting go that it can still be caught
	StepAway = 3, -- walk this far (studs) while cleaning and you step back from the easel

	-- Ending
	FadeTime = 2, -- seconds the screen takes to fade to black when the crew leaves
	ResultsTime = 20, -- seconds on the results screen (it counts down) before everyone goes back to the Hub
	ReturnRetry = 15, -- seconds after that before anyone still here is sent again (the teleport failed)
	AllDonePause = 6, -- seconds between the last painting going up and the night ending by itself

	-- Client
	ShowMarkers = true, -- markers on the nearest easel and on a clean painting's place
	PlaceColor = Color3.fromRGB(45, 235, 205), -- where a clean painting goes back: its highlight and label (easels stay gilt)
	PlacePulse = 1.3, -- seconds per pulse of that highlight
	PlaceFill = 0.45, -- 0..1: how strongly the highlight fills the place at the top of a pulse
	ToastTime = 3.5, -- seconds a "restored" toast stays up
	ViewMargin = 1.15, -- the easel view fits the painting with this much room round it
	ViewTime = 0.35, -- seconds the camera takes to move in
	StickSpeed = 0.9, -- gamepad: how fast the cloth moves (painting sizes per second)
	WebResolution = 512, -- pixels along a web image's long side
	WebHaze = 0.8, -- 0..1: how much the dusty silk between the strands hides the painting
})
