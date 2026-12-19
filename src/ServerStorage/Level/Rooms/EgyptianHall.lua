--!strict
--[[
	Egyptian Sculpture (Room 4): the gilded coffin between the painted and wooden
	ones at the north end, a sand runner from it to the Glasshouse door; Thutmose
	and the sphinx on the east side, the colossal head and seated Anubis on the
	west, Anubis guardians by the south door, obelisks by the court door, small
	finds in cases along the west wall.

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
		cabinets = { { 78, 4, "N" }, { 78, 112, "S" } },
		crawls = { { 66, 94, "S" } }, -- (the checks skip any that collide)
		kicker = "Ancient Egypt",
		daisColor = L.colors.EGYPT_DAIS,
		exhibits = {
			{ kind = "dais", prop = "Sarcophagus_Gold", x = 41, z = 8, h = 7, base = 1.5, max = 4, facing = S },
			{ kind = "dais", prop = "Sarcophagus_Painted", x = 59, z = 8, h = 7, base = 0.8, max = 4, facing = S },
			{ kind = "dais", prop = "Sarcophagus_Wooden", x = 23, z = 8, h = 7, base = 0.8, max = 4, facing = S },
			{ kind = "dais", prop = "Statue_Thutmose", x = 67, z = 41, h = 9, base = 1, max = 6, facing = W },
			{ kind = "dais", prop = "Statue_Sphinx", x = 68, z = 72, h = 6, base = 1, max = 11, facing = W },
			{ kind = "dais", prop = "Statue_Amenhotep", x = 23, z = 41, h = 9, base = 1, max = 10, facing = E },
			{ kind = "dais", prop = "Statue_AnubisSeated", x = 13, z = 72, h = 7, base = 1, max = 5, facing = E },
			{ kind = "dais", prop = "Statue_Anubis", x = 54, z = 109, h = 6, base = 0.8, max = 5, facing = S },
			{ kind = "dais", prop = "Statue_Anubis", x = 26, z = 109, h = 6, base = 0.8, max = 5, facing = S },
			{ kind = "dais", prop = "Obelisk", x = 83, z = 26, h = 14, base = 0.5, max = 5, facing = W },
			{ kind = "dais", prop = "Obelisk", x = 83, z = 56, h = 14, base = 0.5, max = 5, facing = W },
			{ kind = "plinth", prop = "Statue_Bastet", x = 85, z = 90, h = 4, base = 2.6, facing = W },
			{ kind = "plinth", prop = "Statue_SacredCat", x = 85, z = 100, h = 2.5, base = 3, facing = W },
			{ kind = "plinth", prop = "Bust_Nefertiti", x = 85, z = 80, h = 2.5, base = 3.4, facing = W },
			{ kind = "case", prop = "Jar_Canopic", x = 5, z = 16, h = 1.6, facing = E },
			{ kind = "case", prop = "Jar_CanopicFalcon", x = 5, z = 26, h = 1.6, facing = E },
			{ kind = "case", prop = "Mask_CoffinLid", x = 5, z = 56, h = 3, facing = E },
			{ kind = "case", prop = "Figure_Ushabti", x = 5, z = 88, h = 1.2, facing = E },
			{ kind = "case", prop = "Scarab_Heart", x = 5, z = 62, h = 0.5, facing = E },
			{ kind = "case", prop = "Regalia_CaneFlail", x = 5, z = 112, h = 2.5, facing = E },
		},
		build = function(room: any)
			room.box("Runner", 37, 0, 14, 45, 0.06, room.depth, L.colors.EGYPT_RUNNER, Enum.Material.Sandstone) -- from the gilded coffin to the Glasshouse door
		end,
	}
end
