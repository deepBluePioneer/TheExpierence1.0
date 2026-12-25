--!strict
--[[
	CullConfig: what the client skips for things the camera can't see
	(Components/ViewCull, CullController). Only looks are skipped: sounds, timers
	and everything the server decides go on as they are.

	Sliders: the numbers the debug window's "Culling" section can change live,
	each { name, least, most, step }.
]]

return table.freeze({
	Enabled = true, -- false: everything is stepped every frame, as before
	Margin = 10, -- degrees wider than the screen each way, so nothing pops in at its edge
	Near = 10, -- studs round the camera where everything counts as seen (beside and behind you)

	-- How far away each kind of thing is still stepped while in view (studs)
	EggFar = 220,
	HatchlingFar = 260,
	MascotFar = 400, -- the Theater's cast (they stand still past MascotConfig.Far anyway)
	HeldFar = 160, -- other players' arms holding their tools

	-- The ball monster: within this of the camera its limbs are always moved (their
	-- shadows reach round you); further off they are moved only while on screen
	BallNear = 60,

	Sliders = table.freeze({
		table.freeze({ "Margin", 0, 45, 1 }),
		table.freeze({ "Near", 0, 60, 1 }),
		table.freeze({ "EggFar", 20, 1200, 10 }),
		table.freeze({ "HatchlingFar", 20, 1200, 10 }),
		table.freeze({ "MascotFar", 20, 1200, 10 }),
		table.freeze({ "HeldFar", 20, 1200, 10 }),
		table.freeze({ "BallNear", 0, 300, 5 }),
	}),
})
