--!strict
--[[
	East Asian Gallery (Room 33): the seated Buddha faces the Great Court door
	down a red runner, flanked by bonsai; the terracotta army beside it, samurai
	armour on the east wall, guardian lions inside the court door, stone lanterns
	by the west door, small pieces by the south wall.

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
		cabinets = { { 18, 4, "N" }, { 112, 28, "E" } },
		crawls = { { 66, 44, "W" } }, -- (the checks skip any that collide)
		kicker = "Japan & China",
		daisColor = L.colors.EAST_DAIS,
		exhibits = {
			{ kind = "dais", prop = "Statue_Buddha", x = 82, z = 10, h = 7.5, base = 1.5, max = 6, facing = S },
			{ kind = "plinth", prop = "Bonsai_Sakura", x = 74, z = 6, h = 2.2, base = 3.2, facing = S },
			{ kind = "plinth", prop = "Bonsai_Sakura", x = 90, z = 6, h = 2.2, base = 3.2, facing = S },
			{
				kind = "dais",
				prop = "Statue_TerracottaHorse",
				x = 38,
				z = 14,
				h = 6.5,
				base = 0.8,
				max = 8,
				facing = S,
			},
			{
				kind = "dais",
				prop = "Statue_TerracottaWarrior",
				x = 28,
				z = 12,
				h = 6,
				base = 0.8,
				max = 4,
				facing = S,
			},
			{
				kind = "dais",
				prop = "Statue_TerracottaArcher",
				x = 48,
				z = 12,
				h = 6.5,
				base = 0.8,
				max = 5,
				facing = S,
			},
			{ kind = "dais", prop = "Armour_SamuraiScan", x = 104, z = 28, h = 5.5, base = 1.2, max = 4, facing = W },
			{ kind = "dais", prop = "Armour_Samurai", x = 104, z = 18, h = 6, base = 0.8, max = 5, facing = W },
			{ kind = "plinth", prop = "Statue_WarDrummer", x = 110, z = 64, h = 4.5, base = 2.6, facing = W },
			{ kind = "dais", prop = "Statue_GuardianLion", x = 59, z = 79, h = 5.5, base = 0.6, max = 7, facing = S },
			{ kind = "dais", prop = "Statue_GuardianLion", x = 91, z = 79, h = 5.5, base = 0.6, max = 7, facing = S },
			{ kind = "dais", prop = "Lantern_Stone", x = 5, z = 20, h = 6, base = 0.3, max = 3.5, facing = E },
			{ kind = "dais", prop = "Lantern_Stone", x = 5, z = 46, h = 6, base = 0.3, max = 3.5, facing = E },
			{ kind = "dais", prop = "Sword_Katana", x = 26, z = 54, h = 0.45, base = 2.8, max = 4.5, facing = E },
			{ kind = "plinth", prop = "Stand_Katana", x = 26, z = 66, h = 1.1, base = 3, facing = E },
			{ kind = "case", prop = "Mask_Menpo", x = 26, z = 81, h = 1.6, facing = N },
			{ kind = "plinth", prop = "Head_Buddha", x = 42, z = 80, h = 2.5, base = 3.4, facing = N },
			{ kind = "plinth", prop = "Vase_Porcelain", x = 98, z = 80, h = 3, base = 3.2, facing = N },
			{ kind = "plinth", prop = "Vase_Baluster", x = 110, z = 80, h = 3, base = 3.2, facing = N },
		},
		build = function(room: any)
			room.box("Runner", 71, 0, 19, 79, 0.06, room.depth, L.colors.EAST_RUNNER, Enum.Material.Fabric) -- from the court door to the Buddha
		end,
	}
end
