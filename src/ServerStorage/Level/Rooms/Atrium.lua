--!strict
--[[
	The Great Court: the bronze sculpture court and the old Atrium's pieces in the
	four corners, clear of the doors, benches facing the
	drum. Its glass roof and the Reading Room drum are part of the shell
	(section Shell).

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
		cabinets = { { 4, 27, "W" }, { 178, 117, "E" }, { 30, 3, "N" }, { 150, 3, "N" } },
		crawls = { { 30, 22, "S" }, { 150, 22, "S" } },
		build = function(room: any)
			local pieces = room.group("CourtPieces")
			local function centre(x: number, z: number): Vector3
				return toward(x, z, 90, 72)
			end
			pieces.exhibitBase(
				14,
				14,
				2.8,
				"Statue_BronzeRay",
				3.2,
				centre(14, 14),
				5,
				centre(14, 14),
				L.colors.BRONZE_BASE,
				Enum.Material.Slate
			)
			pieces.exhibitBase(
				166,
				14,
				2.8,
				"Statue_BronzeWhale",
				5,
				centre(166, 14),
				7.5,
				centre(166, 14),
				L.colors.BRONZE_BASE,
				Enum.Material.Slate
			)
			pieces.exhibitBase(
				166,
				130,
				2.8,
				"Statue_BronzeShark",
				3.2,
				centre(166, 130),
				6,
				centre(166, 130),
				L.colors.BRONZE_BASE,
				Enum.Material.Slate
			)
			pieces.plinth(14, 130, 2, "Statue_RomanticWealth", 10, centre(14, 130))
			for _, spot in { { 50, 8 }, { 130, 8 }, { 50, 136 }, { 130, 136 } } do
				pieces.bench(spot[1], spot[2], toward(spot[1], spot[2], spot[1], 72))
			end
		end,
	}
end
