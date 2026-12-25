--!strict
--[[
	HatchlingConfig: the Hatchling, a head on six legs that climbs out of some of
	the Hatchery's eggs. The museum's generator picks its eggs (Museum/Eggs),
	HatchlingMind is what it does (the game's server), HatchlingBody its legs and
	parts (each client), and the level viewer (tools/level-viewer) runs the same
	three files, so a number changed here changes both. It only looks and moves:
	it does nothing to anyone yet.
]]

return table.freeze({
	-- Which eggs hold one. A change here changes the museum: build it again.
	Share = 0.1, -- of a Hatchery's eggs
	Least = 1, -- in a Hatchery that has eggs

	-- When it comes out
	Most = 3, -- out of their eggs at once, in a Hatchery
	HatchRange = 6, -- studs: someone this near its open egg
	HatchWait = 3, -- seconds they stay there before it comes
	HatchTime = 4, -- seconds it takes to climb out

	-- Its body
	Head = 1.3, -- studs across
	Ride = 2, -- studs its middle is over open floor
	Clear = 0.45, -- studs it keeps over an egg it crosses
	Rise = 9, -- how fast it comes up and down to that (times a second)
	WallKeep = 4, -- studs its middle keeps from walls, doorways and cut floor
	Apart = 3, -- studs two keep from each other

	-- Its legs
	Upper = 2.9, -- studs from hip to knee (as long as the other, so a leg can fold right up)
	Lower = 2.9, -- from knee to foot
	Thick = 0.2,
	Spread = 2.3, -- studs from its middle a foot wants to stand
	Stride = 1.2, -- studs a foot may be from there before it steps
	StepTime = 0.14, -- seconds a step takes
	Lift = 0.8, -- studs a foot rises in a step
	Lead = 0.1, -- seconds ahead of the body a foot steps to
	FootKeep = 0.25, -- studs a foot keeps from what stops a walker at an egg

	-- What it does
	Follow = 8, -- studs it keeps from whoever is nearest
	Slack = 1.5, -- studs more or less than that it lets be
	Speed = 7, -- studs a second, following
	Scare = 5, -- studs: come this near and it darts off
	DartSpeed = 20, -- studs a second (a player walks 16)
	DartFar = 18, -- studs away it darts to, when the room has it
	Calm = 2.5, -- seconds it waits there before it follows again
	Turn = 7, -- radians a second it turns to look

	-- Its look: stand-in parts
	Skin = { 0.74, 0.7, 0.6 },
	Limb = { 0.15, 0.13, 0.11 },
	Eye = { 0.62, 1, 0.42 }, -- the eggs' glow

	-- What can be tried live, in the game's debug window and in the viewer: { name, least, most, step }.
	Sliders = {
		{ "Most", 0, 8, 1 }, { "HatchRange", 1, 20, 0.5 }, { "HatchWait", 0, 15, 0.25 }, { "HatchTime", 0.5, 12, 0.1 },
		{ "Ride", 1.2, 3.5, 0.05 }, { "Clear", 0.2, 1.2, 0.05 }, { "Rise", 2, 30, 0.5 }, { "Apart", 0, 8, 0.25 },
		{ "Spread", 1.6, 2.8, 0.05 }, { "Stride", 0.4, 2, 0.05 }, { "StepTime", 0.04, 0.5, 0.01 }, { "Lift", 0, 2, 0.05 },
		{ "Lead", 0, 0.25, 0.01 },
		{ "Follow", 5.5, 20, 0.5 }, { "Slack", 0.25, 5, 0.25 }, { "Speed", 1, 16, 0.25 }, { "Scare", 1, 12, 0.25 },
		{ "DartSpeed", 4, 30, 0.5 }, { "DartFar", 4, 30, 0.5 }, { "Calm", 0, 15, 0.25 }, { "Turn", 1, 20, 0.5 },
	} :: { { any } },
}) -- stylua: ignore
