--!strict
--[[
	The Great Hall (the King's Library wing): a sculpture gallery down its length,
	vases in cases, benches, rope lines, crates waiting to be unpacked at both
	ends, and shutters that lift in its north and south doors.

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
			{ "E", 20 },
			{ "E", 46 },
			{ "E", 74 },
			{ "E", 100 },
			{ "W", 30 },
			{ "W", 90 },
		},
		cabinets = { { 12, 8, "N" }, { 12, 112, "S" } },
		crawls = { { 28, 20, "S" }, { 28, 100, "N" } },
		doors = {
			{ id = "HallWest", label = "Shutter", side = "N", style = "Lift", buttonSide = 1 },
			{ id = "HallEast", label = "Shutter", side = "S", style = "Lift", buttonSide = 1 },
		},
		cameras = {
			{ "GreatHallCamNW", 60, 25, "E", "GreatHall", 0 },
			{ "GreatHallCamSE", 0, 95, "W", "GreatHall", 0.5 },
		},
		docks = { { "GreatHall", 60, 18, 80, "E" } }, -- off the east doors
		arena = "GreatHall",
		build = function(room: any)
			for _, z in { 6, 14, 106, 114 } do
				room.crate(54, z, 6)
			end
			room.crate(54, 6, 4, 6) -- stacked
			local gallery = room.group("GreatHallGallery")
			local runner = gallery.box("Runner", 2, 0, 56, 56, 0.06, 64, L.colors.VELVET, Enum.Material.Fabric)
			runner.CanCollide = false
			runner.CanQuery = false
			gallery.plinth(46, 30, 1.6, "Statue_ParthenonScan", 11, W)
			gallery.plinth(46, 90, 1.6, "Statue_Aphrodite", 9, W)
			gallery.plinth(4, 48, 4, "Bust_Greek", 2.6, E)
			gallery.plinth(4, 72, 4, "Bust_Marble", 2.6, E)
			gallery.case(14, 30, "Vase_Ancient", 2.2, E)
			gallery.case(14, 90, "Vase_Chinese", 2.2, E)
			gallery.case(14, 14, "Vase_Tall", 2.2, E)
			gallery.case(14, 106, "Vase_Brass02", 2.2, E)
			gallery.bench(42, 42, W)
			gallery.bench(42, 78, W)
			gallery.ropeLine(55.5, 20, 55.5, 53, 6)
			gallery.ropeLine(55.5, 67, 55.5, 100, 6)
		end,
	}
end
