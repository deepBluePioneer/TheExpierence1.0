--!strict
--[[
	Flight & Space (Room 30, the exhibitions gallery): aviation at the west end,
	space at the east on a dark floor; aircraft and spacecraft hang on steel
	cables from the 44-high ceiling. No agency name or insignia on signs or plaques.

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
		cabinets = { { 4, 8, "W" }, { 134, 8, "E" } },
		crawls = { { 30, 52, "N" } }, -- (the checks skip any that collide)
		kicker = "Space Flight",
		daisColor = L.colors.SPACE_DAIS,
		exhibits = {
			{ kind = "dais", prop = "Craft_LunarModule", x = 98, z = 30, h = 9, base = 1, max = 10, facing = W },
			{ kind = "dais", prop = "Rocket_SaturnV", x = 130, z = 30, h = 26, base = 1, max = 6, facing = W },
			{ kind = "dais", prop = "Capsule_Apollo11", x = 116, z = 8, h = 5, base = 0.8, max = 7, facing = S },
			{ kind = "dais", prop = "Rover_Curiosity", x = 116, z = 52, h = 5, base = 0.8, max = 10, facing = N },
			{ kind = "plinth", prop = "Figure_Astronaut", x = 84, z = 6, h = 6, base = 2, facing = S },
			{ kind = "case", prop = "Helmet_Space", x = 70, z = 56, h = 1.5, facing = N },
			{ kind = "case", prop = "Gloves_Apollo11", x = 78, z = 56, h = 1.2, facing = N },
			{ kind = "case", prop = "Rock_Lunar10022", x = 86, z = 56, h = 0.9, facing = N },
			{ kind = "case", prop = "Rock_Lunar12019", x = 94, z = 56, h = 0.9, facing = N },
		},
		-- y: the craft's lowest point. plaque: { x, z, facing x, facing z } by a wall, facing the room.
		hangings = {
			{
				prop = "Craft_Shuttle",
				x = 66,
				z = 30,
				y = 24,
				h = 16,
				max = 30,
				facing = W,
				plaque = { 60, 4, 0, 1 },
				kicker = "Space Flight",
			},
			{
				prop = "Plane_WrightFlyer",
				x = 18,
				z = 22,
				y = 18,
				h = 5,
				max = 16,
				facing = E,
				plaque = { 14, 4, 0, 1 },
				kicker = "Flight",
			},
			{
				prop = "Plane_SpiritStLouis",
				x = 38,
				z = 42,
				y = 20,
				h = 5,
				max = 18,
				facing = toward(38, 42, 8, 28),
				plaque = { 38, 57, 0, -1 },
				kicker = "Flight",
			},
			{
				prop = "Plane_Stearman",
				x = 16,
				z = 48,
				y = 23,
				h = 5,
				max = 12,
				facing = E,
				plaque = { 22, 57, 0, -1 },
				kicker = "Flight",
			},
			{
				prop = "Plane_BellX1",
				x = 42,
				z = 12,
				y = 27,
				h = 5,
				max = 13,
				facing = toward(42, 12, 8, 38),
				plaque = { 36, 4, 0, 1 },
				kicker = "Flight",
			},
			{
				prop = "Craft_Hubble",
				x = 104,
				z = 14,
				y = 28,
				h = 13,
				max = 10,
				facing = W,
				plaque = { 100, 4, 0, 1 },
				kicker = "Space Flight",
			},
			{
				prop = "Craft_Voyager",
				x = 98,
				z = 48,
				y = 30,
				h = 8,
				max = 12,
				facing = W,
				plaque = { 104, 57, 0, -1 },
				kicker = "Space Flight",
			},
			{
				prop = "Craft_Sputnik",
				x = 84,
				z = 22,
				y = 32,
				h = 5,
				max = 6,
				facing = W,
				plaque = { 76, 4, 0, 1 },
				kicker = "Space Flight",
			},
			{
				prop = "Craft_GOES",
				x = 124,
				z = 50,
				y = 30,
				h = 9,
				max = 10,
				facing = W,
				plaque = { 130, 57, 0, -1 },
				kicker = "Space Flight",
			},
		},
		build = function(room: any)
			room.box("SpaceFloor", 78, 0, 0, room.width, 0.06, room.depth, L.colors.SPACE_FLOOR, Enum.Material.Slate) -- the space end
		end,
	}
end
