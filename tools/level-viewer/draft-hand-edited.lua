--!strict
--[[
	GridLayout: the Chapter 1 museum as spaces on the tile grid (GridConfig.Tile
	studs per tile). Same plan and sizes as Level/MuseumPlan, snapped to tiles;
	docs/GridPlan.png draws it. North = -Z, the main entrance south.

	Spaces: a box of tiles [x0, x1) x [z0, z1) (half-open: x1 is the first
	tile past the room), its height in studs and its kind. Rooms that touch
	share one wall on the tile edge between them: there are no double walls
	and no gaps. A Circle is a round room drawn in tiles (centre on a tile
	corner, radius in tiles) inside another space, which still roofs it.

	Links: the openings. { a, b } opens the wall the two spaces share:
	  - a corridor whose whole end (OpenEnd tiles or fewer) meets the other
	    space opens that whole end;
	  - otherwise a DoorWidth-tile door centred on the room's wall (the shorter
	    of the two when both are rooms; a round room's centre). An even-length
	    wall can only centre an even width, so the door grows by a tile there.
	  - width = tiles, height = studs, side = which side of b (for a round room,
	    whose wall with a meets it on every side).
	Corridors are placed so their ends meet the middle of the room walls they
	open into: GridMap warns about any door off the middle of a room wall
	that holds only that door.
	Every space must be reachable from the Lobby (GridMap checks).
]]

export type Space = {
	name: string,
	kind: "Room" | "Corridor",
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	height: number,
	color: Color3?,
	circle: { cx: number, cz: number, radius: number }?,
	inside: string?,
}

export type Link = {
	a: string,
	b: string,
	width: number?,
	height: number?,
	side: string?,
}

local Layout = {}

local function room(name: string, x0: number, x1: number, z0: number, z1: number, height: number, color: Color3?): Space
	return { name = name, kind = "Room", x0 = x0, x1 = x1, z0 = z0, z1 = z1, height = height, color = color }
end

local function corridor(name: string, x0: number, x1: number, z0: number, z1: number): Space
	return { name = name, kind = "Corridor", x0 = x0, x1 = x1, z0 = z0, z1 = z1, height = 24 }
end

Layout.Spaces = {
	-- The Great Court and the Reading Room drum in its middle.
	room("Atrium", -23, 23, -19, 19, 44, Color3.fromRGB(196, 190, 176)),
	{
		name = "HallOfLegends",
		kind = "Room",
		x0 = -11,
		x1 = 11,
		z0 = -11,
		z1 = 11,
		height = 28,
		color = Color3.fromRGB(46, 44, 50),
		circle = { cx = 0, cz = 0, radius = 11 },
		inside = "Atrium",
	},
	-- South: the Front Hall, the lift behind it, its side halls.
	room("Lobby", -10, 10, 21, 41, 24, Color3.fromRGB(95, 90, 85)),
	room("Elevator", -2, 2, 41, 45, 16, Color3.fromRGB(120, 112, 140)),
	corridor("FrontHallEastCorridor", 10, 22, 29, 33),
	corridor("FrontHallWestCorridor", -39, -10, 29, 33),
	-- West: Egyptian sculpture, the Assyrian and Greek rooms, the Parthenon gallery.
	room("EgyptianHall", -52, -29, -15, 15, 32, Color3.fromRGB(176, 148, 104)),
	room("AssyrianRooms", -65, -54, -15, -1, 24, Color3.fromRGB(150, 128, 98)),
	room("GreekRooms", -65, -54, 3, 15, 24, Color3.fromRGB(170, 160, 140)),
	room("GreatHall", -82, -67, -15, 15, 24, Color3.fromRGB(90, 80, 75)),
	-- North: Asia, Flight & Space, the warehouse and offices.
	room("EastAsianGallery", -15, 15, -45, -23, 24, Color3.fromRGB(104, 42, 36)),
	room("FlightHall", -57, -24, -32, -17, 44, Color3.fromRGB(70, 74, 82)),
	room("Warehouse", -13, 13, -72, -47, 48, Color3.fromRGB(85, 88, 80)),
	room("Offices", 26, 47, -72, -47, 24, Color3.fromRGB(100, 95, 85)),
	-- East: fossils, arms and armour.
	room("HallOfFossils", 28, 45, -15, 15, 32, Color3.fromRGB(150, 140, 120)),
	room("ArmsArmour", 22, 51, 21, 41, 24, Color3.fromRGB(70, 74, 82)),
	-- South-west: the glasshouse.
	room("Greenhouse", -79, -39, 21, 41, 32, Color3.fromRGB(122, 64, 50)),
	-- Corridors.
	corridor("CourtSouthCorridor", -2, 2, 19, 21),
	corridor("CourtWestCorridor", -29, -23, -2, 2),
	corridor("CourtEastCorridor", 23, 28, -2, 2),
	corridor("CourtNorthCorridor", -2, 2, -23, -19),
	corridor("AssyrianCorridor", -54, -52, -10, -6),
	corridor("GreekCorridor", -54, -52, 7, 11),
	corridor("ParthenonAssyrianCorridor", -67, -65, -10, -6),
	corridor("ParthenonGreekCorridor", -67, -65, 7, 11),
	corridor("EgyptFlightCorridor", -42, -39, -17, -15),
	corridor("EgyptGreenhouseCorridor", -42, -39, 15, 21),
	corridor("ParthenonGreenhouseCorridor", -76, -73, 15, 21),
	corridor("NorthWestCorridor", -76, -73, -26, -15), -- an L: north out of the Parthenon gallery,
	corridor("NorthWestCorridorEast", -73, -57, -26, -23), -- then east to Flight & Space
	corridor("AsiaWestCorridor", -57, -15, -36, -32),
	corridor("AsiaNorthCorridor", -2, 2, -47, -45),
	corridor("AsiaEastCorridor", 15, 35, -36, -32),
	corridor("StaffCorridor", 35, 38, -47, -15),
	corridor("LoadingCorridor", 13, 26, -61, -58),
	corridor("FossilsArmourCorridor", 35, 38, 15, 21),
} :: { Space }

local function link(a: string, b: string, width: number?, height: number?, side: string?): Link
	return { a = a, b = b, width = width, height = height, side = side }
end

Layout.Links = {
	-- The court to its four wings and the drum.
	link("Atrium", "CourtSouthCorridor"),
	link("CourtSouthCorridor", "Lobby"),
	link("Atrium", "CourtWestCorridor"),
	link("CourtWestCorridor", "EgyptianHall"),
	link("Atrium", "CourtEastCorridor"),
	link("CourtEastCorridor", "HallOfFossils"),
	link("Atrium", "CourtNorthCorridor"),
	link("CourtNorthCorridor", "EastAsianGallery"),
	link("Atrium", "HallOfLegends", 4, 16, "N"),
	link("Atrium", "HallOfLegends", 4, 16, "S"),
	-- The Front Hall.
	link("Lobby", "FrontHallEastCorridor"),
	link("FrontHallEastCorridor", "ArmsArmour"),
	link("Lobby", "FrontHallWestCorridor"),
	link("FrontHallWestCorridor", "Greenhouse"),
	link("Lobby", "Elevator", 2, 12),
	-- West wing.
	link("EgyptianHall", "AssyrianCorridor"),
	link("AssyrianCorridor", "AssyrianRooms"),
	link("EgyptianHall", "GreekCorridor"),
	link("GreekCorridor", "GreekRooms"),
	link("AssyrianRooms", "ParthenonAssyrianCorridor"),
	link("ParthenonAssyrianCorridor", "GreatHall"),
	link("GreekRooms", "ParthenonGreekCorridor"),
	link("ParthenonGreekCorridor", "GreatHall"),
	link("EgyptianHall", "EgyptFlightCorridor"),
	link("EgyptFlightCorridor", "FlightHall"),
	link("EgyptianHall", "EgyptGreenhouseCorridor"),
	link("EgyptGreenhouseCorridor", "Greenhouse"),
	link("GreatHall", "ParthenonGreenhouseCorridor"),
	link("ParthenonGreenhouseCorridor", "Greenhouse"),
	link("GreatHall", "NorthWestCorridor"),
	link("NorthWestCorridor", "NorthWestCorridorEast"),
	link("NorthWestCorridorEast", "FlightHall"),
	-- North wing.
	link("FlightHall", "AsiaWestCorridor"),
	link("AsiaWestCorridor", "EastAsianGallery"),
	link("EastAsianGallery", "AsiaNorthCorridor"),
	link("AsiaNorthCorridor", "Warehouse"),
	link("EastAsianGallery", "AsiaEastCorridor"),
	link("AsiaEastCorridor", "StaffCorridor"),
	link("StaffCorridor", "Offices"),
	link("StaffCorridor", "HallOfFossils"),
	link("Warehouse", "LoadingCorridor"),
	link("LoadingCorridor", "Offices"),
	-- East wing.
	link("HallOfFossils", "FossilsArmourCorridor"),
	link("FossilsArmourCorridor", "ArmsArmour"),
} :: { Link }

Layout.Start = "Lobby" -- every space must be reachable from here
Layout.Spawn = "Elevator" -- where players spawn (the round starts in the lift)

return Layout
