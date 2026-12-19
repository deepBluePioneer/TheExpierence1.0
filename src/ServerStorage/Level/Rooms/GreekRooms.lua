--!strict
--[[
	The Greek rooms (Rooms 11-16, Ancient Greece): Aphrodite at the south end,
	busts by the north wall.

	A room module: what stands in this room, in the room's own studs: x from
	its west wall face, z from its north wall face, y up from its floor.
	LevelBuilder's Rooms pass places it in the room's grid shell (MuseumPlan,
	Shell), so the room can move or resize in the plan without this file
	changing. Fields, all optional:
	  kicker      the second line on its plaques
	  daisColor   its daises' colour
	  exhibits    Exhibit rows (kind dais | plinth | case, prop, x, z, h, facing, base?, max?)
	  hangings    craft hung from the ceiling on cables
	  build(room) anything else (see the Rooms pass for what `room` offers)
]]

return function(L: any)
	local N, S, E, W, toward = L.N, L.S, L.E, L.W, L.toward
	local _ = { N, S, E, W, toward }
	return {
		cabinets = { { 4, 38, "W" } },
		kicker = "Ancient Greece",
		exhibits = {
			{ kind = "dais", prop = "Statue_Aphrodite", x = 20, z = 38, h = 9, base = 1, max = 5, facing = N },
			{ kind = "plinth", prop = "Bust_Greek", x = 10, z = 4, h = 2.6, base = 4, facing = S },
			{ kind = "plinth", prop = "Bust_Marble", x = 30, z = 4, h = 2.6, base = 4, facing = S },
			{ kind = "plinth", prop = "Column_Round", x = 27, z = 40, h = 3.4, base = 0.4, facing = N },
		},
	}
end
