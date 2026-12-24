--!strict
--[[
	GridConfig: the tile grid the Chapter 1 level is generated on (GridLevel).

	One tile is Tile x Tile studs. Rooms, corridors and doorways are whole
	tiles (GridLayout); heights are whole studs on the same 4-stud step. Every
	tile gets one floor part and one ceiling part; every tile edge between two
	spaces (or a space and outside) gets one wall part, centred on the grid
	line, as a panel between two posts (a post on every grid point a wall
	reaches), so pieces meet face to face and never overlap.

	Shared so the client's debug gizmos draw the same grid the server built.
	Server tunables apply on Rebuild (debug panel "Grid level").
]]

return table.freeze({
	Tile = 4, -- studs per tile (the layout is in tiles: changing this scales the whole level)
	WallThickness = 1, -- studs, centred on the grid line (half in each tile)
	FloorThickness = 1, -- floor tiles hang below y = 0
	CeilingThickness = 1, -- ceiling tiles sit on top of a room's height
	DoorHeight = 16, -- studs, default opening height
	DoorWidth = 3, -- tiles, default opening width between two rooms
	OpenEnd = 4, -- tiles: a corridor meeting a room along this many tiles or fewer is open its full width
	-- true (Studio / debug users only): the floor, wall and ceiling grid gizmos start
	-- on, with the Debug window's "Gizmos (all)" master switch (GridLevelController).
	ShowGridOnStart = false,
	-- Painting slots on the wall grid (debug gizmos, GridSurfaces): each wall
	-- face's cells shared out into random-sized paintings that use every cell.
	PaintingBottom = 4, -- studs above the floor: the band's lowest edge (1 cell up)
	PaintingTopEdge = 16, -- studs above the floor: the band's highest edge (4 cells up; never above the ceiling)
	PaintingMaxWide = 4, -- cells (4 studs each)
	PaintingMaxHigh = 3, -- cells
	PaintingGap = 0.25, -- studs each painting is drawn in from its cells' edges
	PaintingSeed = 1, -- change for a different layout
	PaintingMinCorridor = 32, -- studs: corridors shorter than this (the short links between rooms) get none
	PaintingNone = table.freeze({ "Elevator" }), -- spaces that never get painting slots

	-- Art (GridArt, server): every ArtCatalog set hangs whole in one room, so
	-- each artwork (it's in one set) hangs exactly once. Set -> room.
	ArtSets = table.freeze({
		OldMasters = "GreatHall",
		Landscapes = "Atrium",
		Nature = "HallOfFossils",
		StillLife = "Offices",
		Medieval = "ArmsArmour",
		EastAsian = "EastAsianGallery",
	}),
	ArtSkip = table.freeze({ "Greenhouse", "HallOfLegends", "Elevator" }), -- spaces with no art
	ArtMaxSize = 12, -- studs: no frame bigger than this either way
	ArtMaxCells = 3, -- a painting's block of wall cells is at most this many each way
	ArtMinSize = 6, -- studs, long side: every painting is rescaled to at least this where a free slot allows
	ArtSmallest = 2.5, -- studs: below this a slot is never used
	ArtSeed = 0, -- 0: a new random layout every build (the report gives the seed); any other number repeats one
	ArtJitter = 0.5, -- how much chance moves the choice of each painting's spot and size (0: always the best)
	FloorColor = Color3.fromRGB(110, 106, 100),
	CeilingColor = Color3.fromRGB(60, 60, 64),
	CorridorColor = Color3.fromRGB(80, 85, 90), -- corridor walls and posts (rooms use their own colour)
})
