--!strict
--[[
	The Offices: a partition down the middle with two sliding doors. The west
	office has desks and a case; the east one is the curator's study (the
	CuratorDesk island and trophy heads on tall plinths).

	A room module: what stands in this room, in the room's own studs: x from
	its west wall face, z from its north wall face, y up from its floor.
	LevelBuilder's Rooms pass places it in the room's grid shell (MuseumPlan,
	Shell), so the room can move or resize in the plan without this file
	changing. Fields, all optional:
	  kicker      the second line on its plaques
	  daisColor   its daises' colour
	  exhibits    Exhibit rows (kind dais | plinth | case, prop, x, z, h, facing, base?, max?)
	  hangings    craft hung from the ceiling on cables
	  paintings   { side, at }: a painting on that wall's face, `at` along it
	  cabinets    { x, z, dir }: a hiding cabinet backing onto wall `dir`
	  crawls      { x, z, dir }: a crawlspace table, its open side toward `dir`
	  doors       a door in one of the room's plan doorways ({ id, label, side,
	              style, slideSign?, buttonSide? }) or in a wall of its own
	              ({ id, label, x, z, along = "X" | "Z", width, ... })
	  cameras, docks, arena   security cameras (parked: SECURITY_ENABLED)
	  build(room) anything else (see the Rooms pass for what `room` offers)
]]

return function(L: any)
	local N, S, E, W, toward = L.N, L.S, L.E, L.W, L.toward
	local _ = { N, S, E, W, toward }
	return {
		paintings = {
			{ "E", 70 },
			{ "E", 30 },
			{ "W", 76 },
			{ "W", 24 },
		},
		cabinets = { { 20, 90, "S" }, { 60, 10, "N" }, { 76, 38, "E" }, { 6, 32, "W" } },
		crawls = { { 60, 62, "W" }, { 20, 48, "E" } },
		doors = {
			-- The partition's doors slide into the wall to the south; buttons on both faces, north of each.
			{
				id = "OfficeNorth",
				label = "Office door",
				x = 41,
				z = 75,
				along = "Z",
				width = L.DOOR,
				style = "Slide",
				slideSign = 1,
			},
			{
				id = "OfficeSouth",
				label = "Office door",
				x = 41,
				z = 25,
				along = "Z",
				width = L.DOOR,
				style = "Slide",
				slideSign = 1,
			},
			{ id = "OfficeExit", label = "Office exit", side = "S", style = "Slide", slideSign = -1 },
		},
		build = function(room: any)
			room.wallLine(false, 40, 42, 0, room.depth, 0, room.height, {
				{ side = "E", at = 25, width = L.DOOR },
				{ side = "E", at = 75, width = L.DOOR },
			}, L.colors.OFFICES)
			for _, z in { 6, 94 } do
				room.template("LevelObjects", "OfficeDesk", 8, z, E)
				room.template("LevelObjects", "OfficeDesk", 72, z, W)
			end
			local pieces = room.group("OfficePieces")
			pieces.case(20, 82, "Vase_Chinese", 2.2, toward(20, 82, 0, 50)) -- facing the west door
			-- The curator's study: the desk island clear of the crawlspace and both partition doors.
			local study = room.group("CuratorStudy")
			study.template("LevelObjects", "CuratorDesk", 61, 48, S)
			study.exhibitBase(77, 80, 4.5, "Head_Bull", 2.6, W, 3, W, L.colors.DARK_WOOD, Enum.Material.Wood)
			study.exhibitBase(77, 20, 4.5, "Head_Horse", 2.6, W, 3, W, L.colors.DARK_WOOD, Enum.Material.Wood)
		end,
	}
end
