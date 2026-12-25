--!strict
--[[
	EggConfig: the eggs that fill the Hatchery. The museum's generator lays them
	(ServerStorage/Museum/Eggs), EggModel shapes them, EggFeel opens them, and the
	level viewer (tools/level-viewer) runs the same three files, so a number
	changed here changes both. They only open: they do nothing to anyone yet.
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

	-- When they open
	Range = 12, -- studs: someone this near wakes it
	Leave = 3, -- studs further than Range before it counts as left alone
	Wave = 1.4, -- seconds: each waits its own share of this, so they open in a wave
	ShiverTime = 0.9, -- seconds it shivers before it opens
	OpenTime = 3, -- seconds the flaps take to open
	Linger = 4, -- seconds it stays open once everyone has left
	CloseTime = 5, -- seconds it takes to close

	-- How they open
	Shiver = 4, -- degrees it rocks as it shivers
	ShiverSpeed = 9, -- times a second
	Closed = 40, -- degrees a flap leans in over the top when shut
	Opened = 42, -- degrees it leans out when open
	Stagger = 0.18, -- the share of the opening each flap starts after the one before

	-- The glow inside
	Glow = 1, -- how bright, fully open
	Pulse = 0.25, -- the share of it that comes and goes
	PulseSpeed = 0.4, -- times a second
	GlowColor = { 0.62, 1, 0.42 },
	LightRange = 11, -- studs the glow lights the room
	LightBrightness = 0.9,
	Lights = 6, -- eggs that light the room at once, the most open first (the game)

	-- What can be tried live, in the game's debug window and in the viewer: { name, least, most, step }.
	Sliders = {
		{ "Range", 2, 40, 0.5 }, { "Leave", 0, 20, 0.5 }, { "Wave", 0, 6, 0.1 }, { "ShiverTime", 0, 4, 0.05 },
		{ "OpenTime", 0.2, 12, 0.1 }, { "Linger", 0, 30, 0.5 }, { "CloseTime", 0.2, 20, 0.1 },
		{ "Shiver", 0, 10, 0.25 }, { "ShiverSpeed", 1, 30, 0.5 }, { "Closed", 25, 55, 1 }, { "Opened", 0, 60, 1 },
		{ "Stagger", 0, 0.33, 0.01 },
		{ "Glow", 0, 3, 0.05 }, { "Pulse", 0, 1, 0.05 }, { "PulseSpeed", 0, 4, 0.05 },
		{ "LightRange", 0, 30, 0.5 }, { "LightBrightness", 0, 5, 0.1 }, { "Lights", 0, 16, 1 },
	} :: { { any } },
}) -- stylua: ignore
