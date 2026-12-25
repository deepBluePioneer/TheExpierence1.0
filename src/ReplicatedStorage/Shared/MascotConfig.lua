--!strict
--[[
	MascotConfig: the Theater's cast, three mechanical figures that perform on
	its stage (Shared/Machines/DodoFigure, OwlFigure, MaestroFigure: made from
	their teardown models, tools/animatronic). They only perform.

	Cast: who stands where on a stage: studs to their own left of the middle of
	its top, and forward of it (the same places as the teardown page's:
	tools/level-viewer/check_mascot.mjs holds them to it, and that each
	figure, as far as it reaches, fits the stage beside the others).

	Sliders: the numbers the debug window's "Stage cast" section can change
	live, each { name, least, most, step }.
]]

return table.freeze({
	Cast = table.freeze({
		table.freeze({ Figure = "Dodo", Left = 0, Ahead = 0 }),
		table.freeze({ Figure = "Owl", Left = 7.6, Ahead = 0 }),
		table.freeze({ Figure = "Maestro", Left = -8.6, Ahead = -1.8 }),
	}),
	Tape = "show", -- what they play
	Far = 140, -- studs from the camera past which they stand still, valves shut
	Damage = 0, -- to look at only: each step knocks more of their shells off (a figure's Damage)

	Sliders = table.freeze({
		table.freeze({ "Far", 20, 600, 5 }),
		table.freeze({ "Damage", 0, 5, 1 }),
	}),
})
