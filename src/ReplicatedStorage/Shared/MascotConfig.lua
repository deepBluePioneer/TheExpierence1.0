--!strict
--[[
	MascotConfig: the Theater's cast, three mechanical figures that perform on
	its stage (Shared/Machines/DodoFigure, OwlFigure, MaestroFigure: made from
	their teardown models, tools/animatronic). What they do is Shared/CastMind:
	off until someone comes in, on and performing, and later in the night one at
	a time leaves the stage, patrols the museum and attacks whoever it finds.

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
	-- Switched off they hang as they do so many seconds into this tape, and don't move.
	Off = table.freeze({ Tape = "stunned", At = 1.9 }),
	Stands = "after", -- the tape of one that has to wait on its way
	Blend = 0.45, -- seconds from one tape into the next
	Follow = 14, -- how quickly what is drawn follows where the server has it (a second)
	Far = 140, -- studs from the camera past which they stand still, valves shut

	-- What they do (Shared/CastMind). Studs, studs a second, seconds, degrees.
	Mind = {
		Auto = true, -- by themselves; false: only what they are told
		Grace = 180, -- of the night before the first of them leaves the stage: and only once somebody has seen them perform
		Roaming = 1, -- at most so many off the stage at once
		Rest = 90, -- between one coming back and the next setting off
		Apart = 30, -- between two setting off, if more than one may roam
		PatrolFor = 150, -- off the stage, then it goes back
		ShowFor = 25, -- it performs at least so long before it leaves with somebody watching
		Wakes = 34, -- studs from its mark at which someone switches it on
		OffAfter = 8, -- with nobody there it goes off
		Walk = 4.5,
		Run = 11, -- (a player runs 16)
		Turn = 2.6, -- radians a second
		See = 70,
		Wide = 65, -- to either side of straight ahead
		Near = 9, -- nearer than this it notices you behind it too
		Lose = 5, -- out of sight that long, it gives up
		Look = 6, -- it looks about
		Reach = 5.5, -- it attacks from here
		Strike = 7.5, -- and hits as far as this
		Pause = 0.9, -- between two attacks
		Stagger = 3.5, -- having caught fire
		Hurts = 35, -- of a player's 100
		Knock = 45, -- studs a second they are thrown back
		-- Of each attack: the second at which it lands, and at which it is over.
		Lands = {
			Dodo = { attackRun = { 1.35, 4.4 }, attackRoam = { 1.25, 2.95 } },
			Owl = { attackRun = { 1.15, 3 }, attackRoam = { 0.85, 2.7 } },
			Maestro = { attackRun = { 1.5, 4.1 }, attackRoam = { 0.95, 2.8 } },
		},
	},
	MindSliders = table.freeze({
		table.freeze({ "Grace", 0, 900, 10 }),
		table.freeze({ "Roaming", 0, 3, 1 }),
		table.freeze({ "Rest", 0, 600, 10 }),
		table.freeze({ "Apart", 0, 300, 5 }),
		table.freeze({ "PatrolFor", 10, 900, 10 }),
		table.freeze({ "ShowFor", 0, 120, 5 }),
		table.freeze({ "Wakes", 5, 120, 1 }),
		table.freeze({ "OffAfter", 0, 60, 1 }),
		table.freeze({ "Walk", 1, 16, 0.5 }),
		table.freeze({ "Run", 1, 24, 0.5 }),
		table.freeze({ "Turn", 0.5, 10, 0.1 }),
		table.freeze({ "See", 5, 200, 5 }),
		table.freeze({ "Wide", 5, 180, 5 }),
		table.freeze({ "Near", 0, 40, 1 }),
		table.freeze({ "Lose", 0, 30, 0.5 }),
		table.freeze({ "Look", 0, 30, 0.5 }),
		table.freeze({ "Reach", 2, 15, 0.5 }),
		table.freeze({ "Strike", 2, 20, 0.5 }),
		table.freeze({ "Pause", 0, 10, 0.1 }),
		table.freeze({ "Stagger", 0, 15, 0.5 }),
		table.freeze({ "Hurts", 0, 100, 5 }),
		table.freeze({ "Knock", 0, 150, 5 }),
	}),
	-- Their shells as smooth meshes, made in code on each player's machine (Shared/Machines/Skin). Off, or where a
	-- machine can't make them, they are balls and rods, and scales once they burn.
	Skin = {
		Smooth = true,
		Detail = 0.05, -- metres of the model: about how long a triangle's sides are
	},
	-- How fire takes their shells off, over the whole of its Burn: holes that grow, in what is smooth
	-- (Shared/Machines/Skin), or else a scale at a time (Shell).
	Burn = {
		Scale = 0.17, -- metres of the model from one scale to the next
		Overlap = 0.8, -- how far each gets, for that
		Thick = 0.03,
		First = 0.05, -- how much has burnt as the first of it is gone
		Chars = 0.32, -- so much before it goes it begins to turn black...
		Shrinks = 0.07, -- ...and, a scale, to shrink...
		Embers = 0.05, -- ...and to glow, while it is on fire
		Char = { 0.045, 0.04, 0.037 },
		Ember = { 1, 0.36, 0.06 },
		Follow = 3, -- how quickly what is drawn follows the server's Burn (a second)
	},
	-- Their eyes glow by what they do.
	Glow = {
		Calm = { 0.1, 1, 0.28 },
		Angry = { 1, 0.07, 0.03 },
		States = { Show = "Calm", Patrol = "Calm", Search = "Calm", Return = "Calm", Hunt = "Angry", Attack = "Angry", Stunned = "Angry" }, -- (Off: dark)
		Fade = 0.5, -- seconds from one to the next
		Eyes = 0.95, -- how much of it they take on
	},
	Damage = 0, -- to look at only: 0 to 1, as if so much of them had burnt

	Sliders = table.freeze({
		table.freeze({ "Far", 20, 600, 5 }),
		table.freeze({ "Damage", 0, 1, 0.01 }),
		table.freeze({ "Blend", 0, 2, 0.05 }),
		table.freeze({ "Follow", 1, 40, 1 }),
	}),
	BurnSliders = table.freeze({
		table.freeze({ "Chars", 0, 1, 0.01 }),
		table.freeze({ "Shrinks", 0, 0.5, 0.01 }),
		table.freeze({ "Embers", 0, 0.5, 0.01 }),
		table.freeze({ "Follow", 0.5, 20, 0.5 }),
	}),
	GlowSliders = table.freeze({
		table.freeze({ "Fade", 0, 3, 0.05 }),
		table.freeze({ "Eyes", 0, 1, 0.05 }),
	}),
})
