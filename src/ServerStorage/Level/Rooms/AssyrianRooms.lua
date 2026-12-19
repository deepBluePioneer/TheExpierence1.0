--!strict
--[[
	The Assyrian rooms (Rooms 6-10, Ancient Near East). No Assyrian models exist
	yet: the bull and the horse stand in for the reliefs' beasts.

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
		cabinets = { { 4, 13, "W" } },
		kicker = "Ancient Near East",
		exhibits = {
			{ kind = "dais", prop = "Statue_HorseLow", x = 20, z = 20, h = 6, base = 0.8, max = 7, facing = S },
			{ kind = "plinth", prop = "Head_Bull", x = 20, z = 4, h = 2.6, base = 4.5, facing = S },
			{ kind = "case", prop = "Vase_Ancient", x = 8, z = 5, h = 2.2, facing = S },
			{ kind = "case", prop = "Relic_Chalice", x = 32, z = 5, h = 1.4, facing = S },
		},
	}
end
