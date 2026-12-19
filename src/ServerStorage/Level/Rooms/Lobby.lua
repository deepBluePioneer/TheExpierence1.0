--!strict
--[[
	The Lobby: the landmark island in the middle, benches against the north and
	south walls, vases and a cat on plinths in the corners, paintings either side
	of every door. The lifts are in its south wall (section Elevator).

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
			{ "N", 18 },
			{ "N", 62 },
			{ "S", 18 },
			{ "S", 62 },
			{ "W", 18 },
			{ "W", 62 },
			{ "E", 18 },
			{ "E", 62 },
		},
		cabinets = { { 28, 10, "N" }, { 54, 70, "S" } }, -- 13 either side of the N and S doors, clear of the paintings
		crawls = { { 18, 24, "E" }, { 62, 56, "W" } },
		build = function(room: any)
			room.template("LevelObjects", "LobbyIsland", 40, 40)
			for _, x in { 12, 68 } do
				room.template("LevelObjects", "LobbyBench", x, 2.5, toward(x, 2.5, x, 40))
				room.template("LevelObjects", "LobbyBench", x, 77.5, toward(x, 77.5, x, 40))
			end
			-- Corners, clear of the doors and the benches, facing the island.
			local pieces = room.group("LobbyPieces")
			pieces.plinth(5, 8, 3, "Vase_Tall", 3, toward(5, 8, 40, 40))
			pieces.plinth(75, 8, 3, "Vase_Chinese", 2.6, toward(75, 8, 40, 40))
			pieces.plinth(5, 72, 3, "Statue_Cat", 2.6, toward(5, 72, 40, 40))
			pieces.plinth(75, 72, 3, "Vase_Tall", 3, toward(75, 72, 40, 40))
		end,
	}
end
