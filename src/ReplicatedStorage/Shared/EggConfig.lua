--!strict
--[[
	EggConfig: the eggs that fill the Hatchery. The museum's generator lays them
	(ServerStorage/Museum/Eggs), EggModel shapes them, EggFeel opens them, and the
	level viewer (tools/level-viewer) runs the same three files, so a number
	changed here changes both. Each bursts once, when someone comes near, and lets
	out its brood (HatchlingConfig).

	The egg itself is a machine (Shared/Machines/EggFigure, made from its
	teardown model in tools/animatronic): how it shivers, how its four petals
	fly open and how its lamp pulses are its tapes, not numbers here.
]]

return table.freeze({
	-- How they are laid. A change here changes the museum: build it again.
	Fill = 0.8, -- the share of the room's free floor tiles that get one
	Most = 150, -- eggs in a room, at most
	SizeLeast = 0.7, -- times the model's own size (2 studs wide, 3 high)
	SizeMost = 1.05,
	Tilt = 6, -- degrees one leans, at most
	Keep = 0.1, -- studs between an egg, fully open, and the edge of its tile
	Solid = 1.15, -- studs from an egg's middle to the side of what stops a walker, at size 1 (its foot)

	-- When they burst
	Range = 12, -- studs: someone in its room this near wakes it
	Wave = 1.4, -- seconds: each waits its own share of this, so they burst in a wave

	-- The glow inside
	Glow = 1, -- how bright its lamp is, lit
	GlowColor = { 0.62, 1, 0.42 },
	LightColor = { 1, 0.95, 0.72 }, -- what it casts on the room and on the eggs: paler, so that flesh looks like flesh in it
	LightRange = 11, -- studs the glow lights the room
	LightBrightness = 0.9,
	Lights = 6, -- eggs that light the room at once, the brightest first (the game)

	-- Its shell as smooth meshes, made in code on each player's machine (Shared/Machines/Skin). Off, or where a machine
	-- can't make them, it is flat plates.
	Skin = {
		Smooth = true,
		Detail = 0.065, -- metres of the model: about how long a triangle's sides are
	},

	-- To look at only (the debug window, the viewer): 1 knocks off its petal plates, 2 its staves, 3 its foot's skirt.
	Damage = 0,

	-- What can be tried live, in the game's debug window and in the viewer: { name, least, most, step }.
	Sliders = {
		{ "Range", 2, 40, 0.5 }, { "Wave", 0, 6, 0.1 },
		{ "Glow", 0, 3, 0.05 }, { "LightRange", 0, 30, 0.5 }, { "LightBrightness", 0, 5, 0.1 }, { "Lights", 0, 16, 1 },
		{ "Damage", 0, 3, 1 },
	} :: { { any } },
}) -- stylua: ignore
