--!strict
--[[
	HelmetConfig: the space suit's helmet round your eyes (HelmetController in the
	game, tools/level-viewer/first_person.mjs in the viewer): the numbers. Its shape is
	Shared/HelmetShape, its wear Shared/HelmetPaint, how it sways Shared/HelmetSway.
	Angles are in degrees, lengths in studs from the eye.
]]

return table.freeze({
	On = true,
	Shape = { "Bend", "BendFrom", "Wide", "High", "Rim", "Pad", "CollarDown", "CollarOut", "CollarThick", "Bolts" }, -- its meshes are made again for these

	-- Its shape. You look out of a glass sphere on a neck ring; the frame it sits in shows at the corners.
	Radius = 0.5, -- small enough to stay out of the walls you stand against
	Wide = 1.04, -- the opening's half width, as a share of half the screen's: over 1, so that only its corners show
	High = 1.25, -- and its half height
	Rim = 0.017, -- how thick the metal round the opening is
	Pad = 0.05, -- and the padding behind it
	CollarDown = 0.285, -- how far below the eye the neck ring lies
	CollarOut = 0.43, -- and how far out from the neck
	CollarThick = 0.036,
	Bolts = 17,

	-- The sphere's thick glass, near its edge, bends what is behind it. (What is see-through itself, like fire or the
	-- lettering of a sign, can't be seen there: Roblox leaves it out of its Glass.)
	BendFrom = 0.5, -- the share of the way to the opening's edge where it begins
	Bend = 1.4, -- how much, at the edge
	Thick = 0.45, -- how strongly it shows there, and is tinted, 0 to 1

	-- How it lags behind your head and swings back.
	SwayTurn = 0.075, -- seconds it is behind a turn
	SwayMost = 6, -- degrees behind, at most
	SwayStiff = 95, -- the harder, the quicker it is back
	SwayDamp = 11, -- the less, the longer it swings
	SwayRoll = 0.35, -- how much of a turn to the side also tips it
	BobUp = 0.0045, -- studs with each step
	BobRate = 0.62, -- steps a stud walked, in half turns
	Breath = 0.0016, -- studs, standing still
	BreathTime = 3.6, -- seconds a breath

	-- What is on the glass.
	Glow = 1.1, -- how bright the letters are
	Calm = 58, -- heartbeats a minute
	Fright = 142, -- and with what hunts you upon you
	Lamp = 0.35, -- the light they throw into the helmet
	Fog = 0.3, -- your breath on the glass, 0 to 1
	Wear = 1, -- how worn the glass is
	HuntNear = 60, -- studs: something that hunts you is told of within these

	Sliders = {
		{ "Bend", 0, 1.5, 0.05 },
		{ "BendFrom", 0.2, 0.95, 0.01 },
		{ "Thick", 0, 1, 0.05 },
		{ "Wide", 0.6, 1.3, 0.01 },
		{ "High", 0.7, 1.6, 0.01 },
		{ "Rim", 0.005, 0.05, 0.001 },
		{ "Pad", 0, 0.12, 0.005 },
		{ "CollarDown", 0.2, 0.4, 0.005 },
		{ "CollarOut", 0.3, 0.6, 0.01 },
		{ "CollarThick", 0.01, 0.08, 0.002 },
		{ "SwayTurn", 0, 0.3, 0.005 },
		{ "SwayMost", 0, 20, 0.5 },
		{ "SwayStiff", 10, 400, 5 },
		{ "SwayDamp", 1, 40, 0.5 },
		{ "SwayRoll", 0, 1.5, 0.05 },
		{ "BobUp", 0, 0.03, 0.0005 },
		{ "BobRate", 0, 3, 0.02 },
		{ "Breath", 0, 0.02, 0.0002 },
		{ "Glow", 0, 5, 0.1 },
		{ "Calm", 30, 120, 1 },
		{ "Fright", 60, 220, 1 },
		{ "Lamp", 0, 3, 0.05 },
		{ "Fog", 0, 1, 0.05 },
		{ "Wear", 0, 1, 0.05 },
		{ "HuntNear", 0, 200, 5 },
	},
})
