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
	-- Studio / debug users only: the floor, wall and ceiling grid gizmos start
	-- on, with the Debug window's "Gizmos (all)" master switch (GridLevelController).
	ShowGridOnStart = true,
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

	-- Art (GridArt, server): every ArtCatalog artwork hangs once, in one painting
	-- slot of a space that shows its set. Sets per room as the museum build had
	-- them; long corridors (any space not listed) show ArtCorridorSets.
	ArtRooms = table.freeze({
		GreatHall = table.freeze({ "OldMasters", "Landscapes" }),
		Lobby = table.freeze({ "OldMasters", "StillLife" }),
		Offices = table.freeze({ "StillLife", "OldMasters" }),
		Atrium = table.freeze({ "Landscapes", "Nature" }),
		Warehouse = table.freeze({ "Landscapes" }),
		HallOfFossils = table.freeze({ "Nature" }),
		ArmsArmour = table.freeze({ "Medieval" }),
		EastAsianGallery = table.freeze({ "EastAsian" }),
		EgyptianHall = table.freeze({ "OldMasters" }),
		FlightHall = table.freeze({ "Landscapes" }),
		AssyrianRooms = table.freeze({ "OldMasters" }),
		GreekRooms = table.freeze({ "OldMasters", "Landscapes" }),
	}),
	ArtCorridorSets = table.freeze({ "Landscapes", "StillLife", "OldMasters" }),
	ArtSkip = table.freeze({ "Greenhouse", "HallOfLegends", "Elevator" }), -- spaces with no art
	ArtCorridorShare = 0.3, -- a corridor's pull on shared sets, against a room's 1
	ArtMaxSize = 12, -- studs: no frame bigger than this either way
	ArtMinSize = 2.5, -- studs: a slot that only fits a smaller picture isn't used
	ArtSeed = 1,
	FloorColor = Color3.fromRGB(110, 106, 100),
	CeilingColor = Color3.fromRGB(60, 60, 64),
	CorridorColor = Color3.fromRGB(80, 85, 90), -- corridor walls and posts (rooms use their own colour)
})
