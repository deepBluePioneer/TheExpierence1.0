--!strict
--[[
	MuseumPlan: the floor plan of Chapter 1, laid out like the British Museum
	(docs/MuseumPlan.svg). 1 stud ~ 0.5 m; north = -Z, the main entrance south.

	Rooms: every space, in world coordinates on the 2-stud grid (Grid.lua):
	each box is a room's floor, its walls stand outside it (2 thick), and a door
	is a span of that wall (`at` its middle along the wall, its edges on the
	grid). LevelBuilder's Shell section paints them into a cell map (Cells.lua:
	it refuses overlapping rooms and doorways onto nothing) and builds the walls
	from it (Shell.lua). Each room's contents are its module in Level/Rooms.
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
	style: string?,
	color: Color3,
}

local Plan = {}

local LINK = Color3.fromRGB(80, 85, 90)
local DOOR = 10

---------------------------------------------------------------------------
-- Rooms, in world coordinates on the grid.
---------------------------------------------------------------------------
-- The court is the Atrium's box; the drum stands in its middle, its N and S
-- doors on the court's door line (x 1: 14-wide doors have their edges on the grid).
Plan.COURT = { x0 = -90, x1 = 92, z0 = -72, z1 = 74, height = 44 }
Plan.DRUM = { center = Vector3.new(1, 0, 1), radius = 42, height = 26, ring = 56, ringY = 24 }

Plan.ROOMS = {
	-- Great Court (the Atrium): doors to the four wings; the drum stands in its middle.
	{
		name = "Atrium",
		x0 = -90, x1 = 92, z0 = -72, z1 = 74, -- west wall 2 in from the Flight Hall's east wall, so they never share a face
		height = 44,
		color = Color3.fromRGB(196, 190, 176),
		doors = { { side = "S", at = 1 }, { side = "W", at = -17 }, { side = "E", at = 1 }, { side = "N", at = 25 } },
	},
	-- South: the Front Hall (main entrance; the portico doors are locked) and its side halls.
	{
		name = "Lobby",
		x0 = -40, x1 = 40, z0 = 84, z1 = 164,
		color = Color3.fromRGB(95, 90, 85),
		doors = { { side = "N", at = 1 }, { side = "E", at = 123 }, { side = "W", at = 123 }, { side = "S", at = 1, width = DOOR, height = 10 } }, -- S: the lifts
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
		x0 = -190, x1 = -100, z0 = -58, z1 = 58,
		height = 30,
		color = Color3.fromRGB(176, 148, 104),
		doors = { { side = "E", at = -17 }, { side = "W", at = 41 }, { side = "W", at = -17 }, { side = "N", at = -179 }, { side = "S", at = -149 } },
	},
	{
		name = "AssyrianRooms",
		x0 = -242, x1 = -202, z0 = -58, z1 = -6,
		color = Color3.fromRGB(150, 128, 98),
		doors = { { side = "E", at = -17 }, { side = "W", at = -27 } },
	},
	{
		name = "GreekRooms",
		x0 = -242, x1 = -202, z0 = 12, z1 = 58,
		color = Color3.fromRGB(170, 160, 140),
		doors = { { side = "E", at = 41 }, { side = "W", at = 27 } },
	},
	{
		name = "GreatHall",
		x0 = -312, x1 = -252, z0 = -60, z1 = 60,
		color = Color3.fromRGB(90, 80, 75),
		doors = { { side = "N", at = -281 }, { side = "S", at = -281 }, { side = "E", at = -27 }, { side = "E", at = 27 } },
	},
	-- North: Room 33 (Asia), the exhibitions gallery (Flight & Space), the north entrance (loading).
	{
		name = "EastAsianGallery",
		x0 = -50, x1 = 66, z0 = -172, z1 = -86,
		color = Color3.fromRGB(104, 42, 36),
		doors = { { side = "S", at = 25 }, { side = "W", at = -139 }, { side = "N", at = 11 }, { side = "E", at = -129 } },
	},
	{
		name = "FlightHall",
		x0 = -232, x1 = -94, z0 = -128, z1 = -68,
		height = 44,
		color = Color3.fromRGB(70, 74, 82),
		doors = { { side = "N", at = -179 }, { side = "W", at = -75 }, { side = "S", at = -179 } }, -- W door clear of the NE corner (z1 -68.5)
	},
	{
		name = "Warehouse",
		x0 = -50, x1 = 50, z0 = -280, z1 = -180,
		height = 46,
		color = Color3.fromRGB(85, 88, 80),
		doors = { { side = "S", at = 11 }, { side = "E", at = -229 } },
	},
	-- East: Room 1 (Enlightenment: fossils), Rooms 2-2a (arms & armour), back of house.
	{
		name = "HallOfFossils",
		x0 = 114, x1 = 180, z0 = -60, z1 = 60,
		height = 30,
		color = Color3.fromRGB(150, 140, 120),
		doors = { { side = "W", at = 1 }, { side = "N", at = 147 }, { side = "S", at = 147 } },
	},
	{
		name = "ArmsArmour",
		x0 = 72, x1 = 188, z0 = 84, z1 = 168,
		color = Color3.fromRGB(70, 74, 82),
		doors = { { side = "W", at = 135 }, { side = "N", at = 147 } },
	},
	{
		name = "Offices",
		x0 = 88, x1 = 168, z0 = -280, z1 = -180,
		color = Color3.fromRGB(100, 95, 85),
		doors = { { side = "W", at = -229 }, { side = "S", at = 147, width = DOOR } },
	},
	-- South-west forecourt: the glasshouse.
	{
		name = "Greenhouse",
		style = "Glasshouse", -- brick and glass walls, a glass roof (LevelBuilder GH.glassShell)
		x0 = -300, x1 = -140, z0 = 72, z1 = 152,
		height = 30,
		color = Color3.fromRGB(122, 64, 50),
		doors = { { side = "N", at = -281 }, { side = "N", at = -149 }, { side = "E", at = 87 } },
	},
	-- Links (14 wide, open at both ends; the rooms' doors are the openings).
	{ name = "CourtSouthCorridor", x0 = -6, x1 = 8, z0 = 76, z1 = 82, color = LINK, open = { "N", "S" } },
	{ name = "CourtWestCorridor", x0 = -98, x1 = -92, z0 = -24, z1 = -10, color = LINK, open = { "E", "W" } },
	{ name = "CourtEastCorridor", x0 = 94, x1 = 112, z0 = -6, z1 = 8, color = LINK, open = { "E", "W" } },
	{ name = "CourtNorthCorridor", x0 = 18, x1 = 32, z0 = -84, z1 = -74, color = LINK, open = { "N", "S" } },
	{ name = "AssyrianCorridor", x0 = -200, x1 = -192, z0 = -24, z1 = -10, color = LINK, open = { "E", "W" } },
	{ name = "GreekCorridor", x0 = -200, x1 = -192, z0 = 34, z1 = 48, color = LINK, open = { "E", "W" } },
	{ name = "ParthenonAssyrianCorridor", x0 = -250, x1 = -244, z0 = -34, z1 = -20, color = LINK, open = { "E", "W" } },
	{ name = "ParthenonGreekCorridor", x0 = -250, x1 = -244, z0 = 20, z1 = 34, color = LINK, open = { "E", "W" } },
	{ name = "EgyptFlightCorridor", x0 = -186, x1 = -172, z0 = -66, z1 = -60, color = LINK, open = { "N", "S" } },
	{ name = "EgyptGreenhouseCorridor", x0 = -156, x1 = -142, z0 = 60, z1 = 70, color = LINK, open = { "N", "S" } },
	{ name = "ParthenonGreenhouseCorridor", x0 = -288, x1 = -274, z0 = 62, z1 = 70, color = LINK, open = { "N", "S" } },
	{
		name = "NorthWestCorridor",
		x0 = -296, x1 = -234, z0 = -84, z1 = -64,
		color = LINK,
		open = { "E" },
		doors = { { side = "S", at = -281 } },
		-- The open east end is 2.5 wider than the Flight Hall (z1 -68.5 + its wall): close the rest.
		fills = { { x0 = -234, x1 = -232, z0 = -66, z1 = -62 } },
	},
	{
		name = "AsiaWestCorridor",
		x0 = -232, x1 = -52, z0 = -146, z1 = -132,
		color = LINK,
		open = { "E" },
		doors = { { side = "S", at = -179 } },
	},
	{ name = "AsiaNorthCorridor", x0 = 4, x1 = 18, z0 = -178, z1 = -174, color = LINK, open = { "N", "S" } },
	{ name = "AsiaEastCorridor", x0 = 68, x1 = 138, z0 = -136, z1 = -122, color = LINK, open = { "W", "E" } },
	{
		name = "StaffCorridor",
		x0 = 140, x1 = 154, z0 = -178, z1 = -62,
		color = LINK,
		open = { "N", "S" },
		doors = { { side = "W", at = -129 } },
	},
	{ name = "LoadingCorridor", x0 = 52, x1 = 86, z0 = -236, z1 = -222, color = LINK, open = { "E", "W" } },
	{ name = "FossilsArmourCorridor", x0 = 140, x1 = 154, z0 = 62, z1 = 82, color = LINK, open = { "N", "S" } },
} :: { Room }

-- Ground (y -2..0) under the new plan and the old layout (where the galleries are built first).
Plan.GROUND = { x0 = -330, x1 = 240, z0 = -300, z1 = 290 }

-- Wing signs: above a room's main door, on the side you approach from: inside
-- `room`, on its `side` wall over the door at `at`, naming the room beyond.
-- The Reading Room's hangs on the drum, so it gives its spot.
Plan.SIGNS = {
	{ room = "Atrium", side = "W", at = -17, title = "Egyptian Sculpture", subtitle = "Room 4  Ancient Egypt" },
	{ room = "Atrium", side = "E", at = 1, title = "Enlightenment", subtitle = "Room 1  Natural History" },
	{ room = "Atrium", side = "N", at = 25, title = "Asia", subtitle = "Room 33  Japan & China" },
	{ room = "Atrium", side = "S", at = 1, title = "Front Hall", subtitle = "Main Entrance" },
	{ room = "EgyptianHall", side = "N", at = -179, title = "Flight & Space", subtitle = "Room 30  Exhibitions" },
	{ room = "HallOfFossils", side = "S", at = 147, title = "Arms & Armour", subtitle = "Rooms 2-2a  Medieval Europe" },
	{ room = "EgyptianHall", side = "S", at = -149, title = "Glasshouse", subtitle = "Tropical Plants" },
	{ room = "AssyrianRooms", side = "W", at = -27, title = "Parthenon Gallery", subtitle = "Room 18  Ancient Greece" },
	{ at = Vector3.new(1, 17.8, 45.15), facing = Vector3.zAxis, title = "Hall of Legends", subtitle = "The Reading Room  Folklore" },
}
Plan.SIGN_Y = 17.5 -- a sign's centre above the floor
Plan.SIGN_OFF = 0.15 -- out from the wall face

local byName: { [string]: Room } = {}
for _, r in Plan.ROOMS do
	byName[r.name] = r
end

function Plan.Room(name: string): Room?
	return byName[name]
end

-- Where a wing sign hangs: its own spot, or on its room's wall face over its door, facing into the room.
function Plan.SignSpot(sign: any): (Vector3, Vector3)
	if sign.room == nil then
		return sign.at, sign.facing
	end
	local r = assert(byName[sign.room], "sign in an unknown room " .. tostring(sign.room))
	local y, off = Plan.SIGN_Y, Plan.SIGN_OFF
	if sign.side == "N" then
		return Vector3.new(sign.at, y, r.z0 + off), Vector3.zAxis
	elseif sign.side == "S" then
		return Vector3.new(sign.at, y, r.z1 - off), -Vector3.zAxis
	elseif sign.side == "W" then
		return Vector3.new(r.x0 + off, y, sign.at), Vector3.xAxis
	end
	return Vector3.new(r.x1 - off, y, sign.at), -Vector3.xAxis
end

return Plan
