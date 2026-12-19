--!strict
--[[
	Hall of Fossils (Room 1, Enlightenment): the T-Rex faces the Great Court door
	down the slate floor, skeletons either side of the aisle, cases along the walls.

	A room module: what stands in this room, in its own studs (x from its west
	wall face, z from its north wall face, y up from its floor). LevelBuilder's
	Rooms pass places it in the room's grid shell (MuseumPlan / Shell), so the
	room can move or resize in the plan without touching this file.

	Fields (all optional): kicker (plaque line), daisColor, exhibits (Exhibit
	rows: dais | plinth | case), hangings (craft on ceiling cables), build(room)
	for anything else. See Rooms/README in LevelBuilder's Rooms pass.
]]

return function(L: any)
	local N, S, E, W, toward = L.N, L.S, L.E, L.W, L.toward
	return {
		cabinets = { { 62, 14, "E" }, { 62, 106, "E" } },
		crawls = { { 8, 40, "S" } }, -- (the checks skip any that collide)
		kicker = "Natural History",
		exhibits = {
			-- Centre: the T-Rex on its diagonal, facing the entrance; a skeleton either side of the aisle.
			{ kind = "dais", prop = "Skeleton_TRex", x = 33, z = 61, h = 12, base = 1.2, max = 30, facing = W },
			{
				kind = "dais",
				prop = "Skeleton_Triceratops",
				x = 16,
				z = 26,
				h = 6.5,
				base = 0.8,
				max = 15,
				facing = toward(16, 26, 2, 61),
			},
			{
				kind = "dais",
				prop = "Skeleton_Mammoth",
				x = 16,
				z = 94,
				h = 9,
				base = 0.8,
				max = 14,
				facing = toward(16, 94, 2, 61),
			},
			{
				kind = "dais",
				prop = "Fossil_IrishDeer",
				x = 52,
				z = 26,
				h = 6.5,
				base = 0.8,
				max = 10,
				facing = toward(52, 26, 33, 61),
			},
			{
				kind = "dais",
				prop = "Fossil_LowpolySet",
				x = 52,
				z = 94,
				h = 1.4,
				base = 1,
				max = 12,
				facing = toward(52, 94, 33, 61),
			},
			-- Behind the T-Rex: the meteorites.
			{ kind = "plinth", prop = "Meteorite_VacaMuerta", x = 61, z = 46, h = 2.2, base = 2.4, facing = W },
			{ kind = "dais", prop = "Meteorite_Set", x = 62, z = 74, h = 1.2, base = 1, max = 13, facing = W },
			-- Wall cases and plinths, clear of the side doors.
			{ kind = "plinth", prop = "Skull_Dinosaur", x = 8, z = 5, h = 2.6, base = 3.4, facing = S },
			{ kind = "case", prop = "Skull_Lion", x = 18, z = 5, h = 1.6, facing = S },
			{ kind = "case", prop = "Skull_Tiger", x = 50, z = 5, h = 1.6, facing = S },
			{ kind = "plinth", prop = "Fossil_Archaeopteryx", x = 8, z = 115, h = 2.6, base = 3.4, facing = N },
			{ kind = "case", prop = "Fossil_Seashell", x = 18, z = 115, h = 1.2, facing = N },
			{ kind = "case", prop = "Skull_Spoonbill", x = 50, z = 115, h = 1.4, facing = N },
		},
		build = function(room: any)
			room.box("Runner", 0, 0, 0, room.width, 0.06, room.depth, L.colors.FOSSIL_FLOOR, Enum.Material.Slate)
		end,
	}
end
