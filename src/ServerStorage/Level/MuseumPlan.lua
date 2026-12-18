--!strict
--[[
	MuseumPlan: the floor plan of Chapter 1, laid out like the British Museum
	(docs/MuseumPlan.svg). 1 stud ~ 0.5 m; north = -Z, the main entrance south.

	Rooms: every space, in world coordinates, built by LevelBuilder's Plan
	section with its room() helper (box rooms) or drumWall (the drum).

	Moves: the galleries kept their size and their curated contents when the
	museum was relaid. Their content code still uses the old coordinates; while
	Plan.Active is set, LevelBuilder maps every position it places through
	Plan.Map, which moves a point from its old room to the same spot in the
	new one (a shift plus a turn of 0, 90, 180 or 270 degrees). A point in no
	moved room maps to nil: that content (old corridors, the old Atrium) is
	left out.
]]

export type Door = { side: string, at: number, width: number?, bottom: number?, height: number? }
export type Room = {
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	y: number?,
	height: number?,
	doors: { Door }?,
	open: { string }?,
	slab: boolean?,
	color: Color3,
}
type Move = { x0: number, x1: number, z0: number, z1: number, at: Vector3, turn: number }

local Plan = {}

local LINK = Color3.fromRGB(80, 85, 90)
local DOOR = 10

-- Old room box -> new centre and turn (degrees about +Y; -90 turns east to south).
local MOVES: { [string]: Move } = {
	Lobby = { x0 = -40, x1 = 40, z0 = -40, z1 = 40, at = Vector3.new(0, 0, 123), turn = 0 },
	GreatHall = { x0 = -60, x1 = 60, z0 = -170, z1 = -110, at = Vector3.new(-282, 0, 0), turn = -90 },
	Warehouse = { x0 = 130, x1 = 230, z0 = -50, z1 = 50, at = Vector3.new(0, 0, -230), turn = 180 },
	Offices = { x0 = -210, x1 = -130, z0 = -50, z1 = 50, at = Vector3.new(127, 0, -230), turn = 180 },
	HallOfFossils = { x0 = -60, x1 = 60, z0 = -250, z1 = -184, at = Vector3.new(147, 0, 0), turn = -90 },
	ArmsArmour = { x0 = -190, x1 = -75, z0 = -250, z1 = -165, at = Vector3.new(129.5, 0, 125.5), turn = 180 },
	EastAsianGallery = { x0 = 75, x1 = 190, z0 = -250, z1 = -165, at = Vector3.new(7.5, 0, -129.5), turn = 0 },
	EgyptianHall = { x0 = -190, x1 = -75, z0 = 100, z1 = 190, at = Vector3.new(-145, 0, 0), turn = -90 },
	FlightHall = { x0 = 62, x1 = 200, z0 = 62, z1 = 121.5, at = Vector3.new(-163, 0, -98.25), turn = 0 },
	Greenhouse = { x0 = -110, x1 = 50, z0 = 200, z1 = 280, at = Vector3.new(-220, 0, 112), turn = 0 },
	-- The start elevator (the cab and its fake shaft, x 13..37 behind the old south
	-- corridor's east wall, door at x 8, z 62): now the lifts behind the Front
	-- Hall's south wall, where the portico was, its doors opening north.
	Elevator = { x0 = 9.5, x1 = 41, z0 = 43.5, z1 = 80.5, at = Vector3.new(0, 0, 164), turn = -90, pivot = Vector3.new(8, 0, 62), margin = 0.5 } :: any,
}
local MARGIN = 2.5 -- old walls' thickness and a little: wall-mounted content maps too
Plan.MOVES = MOVES

local frames: { [string]: CFrame } = {}
for name, m in MOVES do
	local old = (m :: any).pivot or Vector3.new((m.x0 + m.x1) / 2, 0, (m.z0 + m.z1) / 2)
	frames[name] = CFrame.new(m.at) * CFrame.Angles(0, math.rad(m.turn), 0) * CFrame.new(-old)
end

Plan.Active = false -- set by LevelBuilder while it builds content that uses the old coordinates

-- Which old room an old point is in (nil: content of a space that no longer exists).
function Plan.MoveOf(point: Vector3): string?
	for name, m in MOVES do
		local margin = (m :: any).margin or MARGIN
		if point.X >= m.x0 - margin and point.X <= m.x1 + margin and point.Z >= m.z0 - margin and point.Z <= m.z1 + margin then
			return name
		end
	end
	return nil
end

function Plan.Map(cframe: CFrame, near: Vector3?): CFrame?
	local name = Plan.MoveOf(near or cframe.Position)
	return if name then frames[name] * cframe else nil
end

function Plan.MapPoint(point: Vector3): Vector3?
	local name = Plan.MoveOf(point)
	return if name then frames[name] * point else nil
end

-- A direction at an old point (facing, wall normal).
function Plan.MapDir(direction: Vector3, at: Vector3): Vector3?
	local name = Plan.MoveOf(at)
	return if name then frames[name]:VectorToWorldSpace(direction) else nil
end

-- The old -> new frame of a moved room (for code that maps a whole model).
function Plan.Frame(name: string): CFrame
	return frames[name]
end

---------------------------------------------------------------------------
-- Rooms, in world coordinates. Doors sit where each moved room had its doors
-- (so its curated contents stay clear of them) wherever the plan allows.
---------------------------------------------------------------------------
Plan.COURT = { x0 = -90, x1 = 92, z0 = -73, z1 = 73, height = 44 }
Plan.DRUM = { center = Vector3.new(0, 0, 0), radius = 42, height = 26, ring = 56, ringY = 24 }

Plan.ROOMS = {
	-- Great Court (the Atrium): doors to the four wings; the drum stands in its middle.
	{
		name = "Atrium",
		x0 = -90, x1 = 92, z0 = -73, z1 = 73, -- west wall 2 in from the Flight Hall's east wall, so they never share a face
		height = 44,
		color = Color3.fromRGB(196, 190, 176),
		doors = { { side = "S", at = 0 }, { side = "W", at = -17.5 }, { side = "E", at = 0 }, { side = "N", at = 25 } },
	},
	-- South: the Front Hall (main entrance; the portico doors are locked) and its side halls.
	{
		name = "Lobby",
		x0 = -40, x1 = 40, z0 = 83, z1 = 163,
		color = Color3.fromRGB(95, 90, 85),
		doors = { { side = "N", at = 0 }, { side = "E", at = 123 }, { side = "W", at = 123 }, { side = "S", at = 0, width = DOOR, height = 10 } }, -- S: the lifts
	},
	{
		name = "FrontHallEastCorridor",
		x0 = 44, x1 = 68, z0 = 110, z1 = 148,
		color = LINK,
		doors = { { side = "W", at = 123 }, { side = "E", at = 135 } },
	},
	{
		name = "FrontHallWestCorridor",
		x0 = -136, x1 = -44, z0 = 80, z1 = 130,
		color = LINK,
		doors = { { side = "W", at = 87 }, { side = "E", at = 123 } },
	},
	-- West: Room 4 (Egyptian sculpture), the Assyrian and Greek rooms, Room 18 (the Parthenon gallery).
	{
		name = "EgyptianHall",
		x0 = -190, x1 = -100, z0 = -57.5, z1 = 57.5,
		height = 30,
		color = Color3.fromRGB(176, 148, 104),
		doors = { { side = "E", at = -17.5 }, { side = "W", at = 40.5 }, { side = "W", at = -16.5 }, { side = "N", at = -179 }, { side = "S", at = -150 } },
	},
	{
		name = "AssyrianRooms",
		x0 = -242, x1 = -202, z0 = -57.5, z1 = -6,
		color = Color3.fromRGB(150, 128, 98),
		doors = { { side = "E", at = -16.5 }, { side = "W", at = -27 } },
	},
	{
		name = "GreekRooms",
		x0 = -242, x1 = -202, z0 = 12, z1 = 57.5,
		color = Color3.fromRGB(170, 160, 140),
		doors = { { side = "E", at = 40.5 }, { side = "W", at = 27 } },
	},
	{
		name = "GreatHall",
		x0 = -312, x1 = -252, z0 = -60, z1 = 60,
		color = Color3.fromRGB(90, 80, 75),
		doors = { { side = "N", at = -282 }, { side = "S", at = -282 }, { side = "E", at = -27 }, { side = "E", at = 27 } },
	},
	-- North: Room 33 (Asia), the exhibitions gallery (Flight & Space), the north entrance (loading).
	{
		name = "EastAsianGallery",
		x0 = -50, x1 = 65, z0 = -172, z1 = -87,
		color = Color3.fromRGB(104, 42, 36),
		doors = { { side = "S", at = 25 }, { side = "W", at = -139 }, { side = "N", at = 10 }, { side = "E", at = -129 } },
	},
	{
		name = "FlightHall",
		x0 = -232, x1 = -94, z0 = -128, z1 = -68.5,
		height = 44,
		color = Color3.fromRGB(70, 74, 82),
		doors = { { side = "N", at = -179 }, { side = "W", at = -75.5 }, { side = "S", at = -179 } }, -- W door clear of the NE corner (z1 -68.5)
	},
	{
		name = "Warehouse",
		x0 = -50, x1 = 50, z0 = -280, z1 = -180,
		height = 46,
		color = Color3.fromRGB(85, 88, 80),
		doors = { { side = "S", at = 10 }, { side = "E", at = -230 } },
	},
	-- East: Room 1 (Enlightenment: fossils), Rooms 2-2a (arms & armour), back of house.
	{
		name = "HallOfFossils",
		x0 = 114, x1 = 180, z0 = -60, z1 = 60,
		height = 30,
		color = Color3.fromRGB(150, 140, 120),
		doors = { { side = "W", at = 0 }, { side = "N", at = 147 }, { side = "S", at = 147 } },
	},
	{
		name = "ArmsArmour",
		x0 = 72, x1 = 187, z0 = 83, z1 = 168,
		color = Color3.fromRGB(70, 74, 82),
		doors = { { side = "W", at = 135 }, { side = "N", at = 147 } },
	},
	{
		name = "Offices",
		x0 = 87, x1 = 167, z0 = -280, z1 = -180,
		color = Color3.fromRGB(100, 95, 85),
		doors = { { side = "W", at = -230 }, { side = "S", at = 147, width = DOOR } },
	},
	-- South-west forecourt: the glasshouse.
	{
		name = "Greenhouse",
		x0 = -300, x1 = -140, z0 = 72, z1 = 152,
		height = 30,
		color = Color3.fromRGB(122, 64, 50),
		doors = { { side = "N", at = -282 }, { side = "N", at = -150 }, { side = "E", at = 87 } },
	},
	-- Links (14 wide, open at both ends; the rooms' doors are the openings).
	{ name = "CourtSouthCorridor", x0 = -7, x1 = 7, z0 = 75, z1 = 81, color = LINK, open = { "N", "S" } },
	{ name = "CourtWestCorridor", x0 = -98, x1 = -92, z0 = -24.5, z1 = -10.5, color = LINK, open = { "E", "W" } },
	{ name = "CourtEastCorridor", x0 = 94, x1 = 112, z0 = -7, z1 = 7, color = LINK, open = { "E", "W" } },
	{ name = "CourtNorthCorridor", x0 = 18, x1 = 32, z0 = -85, z1 = -75, color = LINK, open = { "N", "S" } },
	{ name = "AssyrianCorridor", x0 = -200, x1 = -192, z0 = -23.5, z1 = -9.5, color = LINK, open = { "E", "W" } },
	{ name = "GreekCorridor", x0 = -200, x1 = -192, z0 = 33.5, z1 = 47.5, color = LINK, open = { "E", "W" } },
	{ name = "ParthenonAssyrianCorridor", x0 = -250, x1 = -244, z0 = -34, z1 = -20, color = LINK, open = { "E", "W" } },
	{ name = "ParthenonGreekCorridor", x0 = -250, x1 = -244, z0 = 20, z1 = 34, color = LINK, open = { "E", "W" } },
	{ name = "EgyptFlightCorridor", x0 = -186, x1 = -172, z0 = -66.5, z1 = -59.5, color = LINK, open = { "N", "S" } },
	{ name = "EgyptGreenhouseCorridor", x0 = -157, x1 = -143, z0 = 59.5, z1 = 70, color = LINK, open = { "N", "S" } },
	{ name = "ParthenonGreenhouseCorridor", x0 = -289, x1 = -275, z0 = 62, z1 = 70, color = LINK, open = { "N", "S" } },
	{
		name = "NorthWestCorridor",
		x0 = -296, x1 = -234, z0 = -84, z1 = -64,
		color = LINK,
		open = { "E" },
		doors = { { side = "S", at = -282 } },
		-- The open east end is 2.5 wider than the Flight Hall (z1 -68.5 + its wall): close the rest.
		fills = { { x0 = -234, x1 = -232, z0 = -66.5, z1 = -62 } },
	},
	{
		name = "AsiaWestCorridor",
		x0 = -232, x1 = -52, z0 = -146, z1 = -132,
		color = LINK,
		open = { "E" },
		doors = { { side = "S", at = -179 } },
	},
	{ name = "AsiaNorthCorridor", x0 = 3, x1 = 17, z0 = -178, z1 = -174, color = LINK, open = { "N", "S" } },
	{ name = "AsiaEastCorridor", x0 = 67, x1 = 138, z0 = -136, z1 = -122, color = LINK, open = { "W", "E" } },
	{
		name = "StaffCorridor",
		x0 = 140, x1 = 154, z0 = -178, z1 = -62,
		color = LINK,
		open = { "N", "S" },
		doors = { { side = "W", at = -129 } },
	},
	{ name = "LoadingCorridor", x0 = 52, x1 = 85, z0 = -237, z1 = -223, color = LINK, open = { "E", "W" } },
	{ name = "FossilsArmourCorridor", x0 = 140, x1 = 154, z0 = 62, z1 = 81, color = LINK, open = { "N", "S" } },
} :: { Room }

-- Ground (y -2..0) under the new plan and the old layout (where the galleries are built first).
Plan.GROUND = { x0 = -330, x1 = 240, z0 = -300, z1 = 290 }

-- Wing signs: above a room's main door, on the side you approach from.
Plan.SIGNS = {
	{ at = Vector3.new(-89.85, 17.5, -17.5), facing = Vector3.xAxis, title = "Egyptian Sculpture", subtitle = "Room 4  Ancient Egypt" },
	{ at = Vector3.new(91.85, 17.5, 0), facing = -Vector3.xAxis, title = "Enlightenment", subtitle = "Room 1  Natural History" },
	{ at = Vector3.new(25, 17.5, -72.85), facing = Vector3.zAxis, title = "Asia", subtitle = "Room 33  Japan & China" },
	{ at = Vector3.new(0, 17.5, 72.85), facing = -Vector3.zAxis, title = "Front Hall", subtitle = "Main Entrance" },
	{ at = Vector3.new(-179, 17.5, -57.35), facing = Vector3.zAxis, title = "Flight & Space", subtitle = "Room 30  Exhibitions" },
	{ at = Vector3.new(147, 17.5, 59.85), facing = -Vector3.zAxis, title = "Arms & Armour", subtitle = "Rooms 2-2a  Medieval Europe" },
	{ at = Vector3.new(-150, 17.5, 57.35), facing = -Vector3.zAxis, title = "Glasshouse", subtitle = "Tropical Plants" },
	{ at = Vector3.new(-241.85, 17.5, -27), facing = Vector3.xAxis, title = "Parthenon Gallery", subtitle = "Room 18  Ancient Greece" },
	{ at = Vector3.new(0, 17.8, 44.15), facing = Vector3.zAxis, title = "Hall of Legends", subtitle = "The Reading Room  Folklore" },
}

-- Hiding spots in the new spaces ({ x, z, dir } as LevelBuilder's CABINET_SPOTS and
-- CRAWL_SPOTS: cabinets name the wall they back onto, tables their open side).
-- The moved galleries keep theirs; the build's checks skip any that collide.
Plan.CABINETS = {
	{ -86, -45, "W" }, { 88, 45, "E" }, { -60, -69, "N" }, { 60, -69, "N" }, -- Great Court
	{ -238, -45, "W" }, -- Assyrian rooms
	{ -238, 50, "W" }, -- Greek rooms
}
Plan.CRAWLS = {
	{ -60, -50, "S" }, { 60, -50, "S" }, -- Great Court
}

-- Exhibits in the new rooms (LevelBuilder Exhibit rows: kind "dais" | "plinth" | "case").
-- No Assyrian models exist yet: the bull and the horse stand in for the reliefs' beasts.
local N, S = -Vector3.zAxis, Vector3.zAxis
Plan.EXHIBITS = {
	{
		room = "AssyrianRooms",
		kicker = "Ancient Near East",
		list = {
			{ kind = "dais", prop = "Statue_HorseLow", x = -222, z = -38, h = 6, base = 0.8, max = 7, facing = S },
			{ kind = "plinth", prop = "Head_Bull", x = -222, z = -54, h = 2.6, base = 4.5, facing = S },
			{ kind = "case", prop = "Vase_Ancient", x = -234, z = -53, h = 2.2, facing = S },
			{ kind = "case", prop = "Relic_Chalice", x = -210, z = -53, h = 1.4, facing = S },
		},
	},
	{
		room = "GreekRooms",
		kicker = "Ancient Greece",
		list = {
			{ kind = "dais", prop = "Statue_Aphrodite", x = -222, z = 50, h = 9, base = 1, max = 5, facing = N },
			{ kind = "plinth", prop = "Bust_Greek", x = -232, z = 16, h = 2.6, base = 4, facing = S },
			{ kind = "plinth", prop = "Bust_Marble", x = -212, z = 16, h = 2.6, base = 4, facing = S },
			{ kind = "plinth", prop = "Column_Round", x = -210, z = 52, h = 3.4, base = 0.4, facing = N },
		},
	},
}

return Plan
