--!strict
--[[
	HatchlingConfig: the Hatchlings, small mechanical spiders that pour out of
	every egg of the Hatchery and hunt players as a swarm, over floors, walls and
	ceilings, through the whole museum. SwarmMind is what they do (the game's
	server), CrawlMap where they can, and the level viewer (tools/level-viewer)
	runs the same files, so a number changed here changes both.

	They take no health and no lives, but they get on your face and spin a web
	over it (WebStruggle): shake them off in time, or you are wrapped in it and
	stuck for a while. Fire kills them, and a shut door stops them.

	The spider itself is a machine (Shared/Machines/SpiderFigure, made from its
	teardown model in tools/animatronic): how its legs move is its tapes, not
	numbers here.
]]

return table.freeze({
	-- How many
	Brood = 5, -- spiders in every egg (6 at most: the egg has air for six)
	Most = 200, -- alive at once, in the whole museum. What a frame costs goes by this (measured in Studio: see Near)
	SpareFar = 40, -- studs from everyone, and out of their room, before one may be taken away to make place for new ones

	-- How big, times the model's own size (a stud across)
	SizeLeast = 1.1,
	SizeMost = 1.4,

	-- How they run (a player does 16 studs a second)
	PaceLeast = 13,
	PaceMost = 18,
	CatchUp = 1.8, -- times faster, and straighter, the furthest behind run: straying costs them, and you would lose them
	CatchFar = 30, -- studs of way beyond Ring at which they run so; nearer it eases off
	RunLeast = 0.35, -- seconds between the split seconds it stands dead still, at least
	RunMost = 1.5,
	Still = 0.12, -- seconds it stands so, about
	WanderPace = 5, -- studs a second with nobody to hunt
	Turn = 14, -- how fast it turns to where it goes (times a second)

	-- The hunt
	Reach = 150, -- studs of way, over floors, walls and ceilings, at which one finds you
	Stray = 5, -- studs further than the best way that one may choose, so they spread out
	Ring = 13, -- studs of way from you within which it stops running at you and goes round you
	MillFor = 6, -- seconds they go on round a place you have hidden in

	-- The leap at a face
	Grips = 4, -- on one player at once, and in one struggle
	LeapEvery = 0.8, -- seconds between two leaps at the same player
	LeapRest = 5, -- seconds before the same spider leaps again
	LeapLeast = 2, -- studs from it to the face
	LeapMost = 10,
	LeapPace = 20, -- studs a second through the air
	Catch = 1.6, -- studs a face may have moved from where it aimed and still be caught
	Cling = 0.75, -- studs in front of the middle of a head it holds on
	Cover = 0.85, -- studs in front of your own eyes, on your own screen...
	CoverGrow = 1.9, -- ...drawn so many times as large, to fill it...
	CoverLean = 48, -- ...its head leaning in to you by so many degrees, so that you see its eyes and fangs
	CoverWrithe = 5, -- degrees it writhes
	FaceGrow = 0.5, -- then it crawls about over what you see, drawn so many times as large...
	FaceSide = 0.7, -- ...so many studs to either side at most...
	FaceUp = 0.34, -- ...and so many up and down
	DropNear = 7, -- studs to the side of you within which one lets go of the ceiling

	-- The web they spin over a face, and shaking them off (WebStruggle)
	WebFor = 36, -- seconds one spider takes to wrap a head; four take a quarter of that
	WebTear = 0.08, -- of the web that tears away with each one thrown off
	WebClear = 1.6, -- seconds in which it all comes off once you are free
	WebRest = 15, -- seconds after a struggle in which none leaps at you
	WrapFor = 6, -- seconds you are stuck, wrapped in it
	ShakeHits = 4, -- shakes from one end of the bar to the other that throw one off
	ShakeWide = 17, -- degrees your head turns from the middle of the bar to an end

	-- Fire
	Flame = 28, -- studs from the nozzle the flame kills
	Fear = 5, -- studs from a flame at which one runs from it
	FleeFor = 1.4, -- seconds
	DeadFor = 5, -- seconds a dead one lies there

	-- How they are drawn: parts of a spider by how near it is (the client)
	Near = 6, -- the nearest ones, drawn whole (98 parts)...
	NearRange = 25, -- ...within this many studs
	Middle = 40, -- the next ones, drawn simply (19 parts); any more are 6 parts
	SendRange = 180, -- studs from a player within which the server tells them of a spider

	-- Their shells as smooth meshes, made in code on each player's machine (Shared/Machines/Skin): the whole ones' and, of
	-- the simple ones, the body's. Off, or where a machine can't make them, they are balls and rods.
	Skin = {
		Smooth = true,
		Detail = 0.006, -- metres of the model: about how long a triangle's sides are
		Simple = 0.014, -- the simple ones'
	},

	-- To look at only (the debug window, the viewer): 1 knocks off its shells, 2 its leg guards, 3 its deck plates.
	Damage = 0,
	Eye = { 0.62, 1, 0.42 }, -- what its eyes light to: the eggs' glow

	-- What can be tried live, in the game's debug window and in the viewer: { name, least, most, step }.
	Sliders = {
		{ "Brood", 1, 6, 1 }, { "Most", 0, 400, 10 }, { "SpareFar", 10, 150, 5 },
		{ "SizeLeast", 0.3, 2, 0.05 }, { "SizeMost", 0.3, 2, 0.05 },
		{ "PaceLeast", 4, 30, 0.5 }, { "PaceMost", 4, 30, 0.5 }, { "CatchUp", 1, 3, 0.05 }, { "CatchFar", 5, 100, 5 },
		{ "RunLeast", 0.1, 3, 0.05 }, { "RunMost", 0.1, 5, 0.05 },
		{ "Still", 0, 1, 0.01 }, { "WanderPace", 1, 16, 0.5 }, { "Turn", 2, 40, 1 },
		{ "Reach", 20, 400, 10 }, { "Stray", 0, 20, 0.5 }, { "Ring", 4, 40, 1 }, { "MillFor", 0, 30, 0.5 },
		{ "Grips", 0, 8, 1 }, { "LeapEvery", 0, 5, 0.1 }, { "LeapRest", 0, 20, 0.5 }, { "LeapLeast", 0.5, 6, 0.1 }, { "LeapMost", 3, 14, 0.25 },
		{ "LeapPace", 6, 40, 1 }, { "Catch", 0.2, 5, 0.1 }, { "Cling", 0, 2, 0.05 }, { "Cover", 0.1, 3, 0.05 }, { "CoverGrow", 1, 4, 0.05 }, { "CoverLean", 0, 90, 1 }, { "CoverWrithe", 0, 30, 1 }, { "DropNear", 1, 20, 0.5 },
		{ "FaceGrow", 0.2, 2, 0.05 }, { "FaceSide", 0, 1.5, 0.05 }, { "FaceUp", 0, 1, 0.02 },
		{ "WebFor", 4, 90, 1 }, { "WebTear", 0, 0.5, 0.01 }, { "WebClear", 0.2, 6, 0.1 }, { "WebRest", 0, 60, 1 }, { "WrapFor", 0, 20, 0.5 },
		{ "ShakeHits", 1, 12, 1 }, { "ShakeWide", 5, 45, 1 },
		{ "Flame", 4, 40, 1 }, { "Fear", 0, 20, 0.5 }, { "FleeFor", 0, 6, 0.1 }, { "DeadFor", 0, 30, 0.5 },
		{ "Near", 0, 40, 1 }, { "NearRange", 5, 80, 1 }, { "Middle", 0, 200, 5 }, { "SendRange", 40, 400, 10 },
		{ "Damage", 0, 3, 1 },
	} :: { { any } },
}) -- stylua: ignore
