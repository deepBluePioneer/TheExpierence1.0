--!strict
--[[
	The Glasshouse: brick and glass (its shell style: MuseumPlan style
	"Glasshouse"), a pebble floor and three raised beds planted from the
	Greenhouse set (seeded, so every build is the same). Palms and money trees
	break the ball's line of sight; bushes on the bed edges hide a crouching player.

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
		cabinets = { { 156, 68, "E" } },
		crawls = { { 48, 73, "N" }, { 118, 73, "N" } }, -- (the checks skip any that collide)
		build = function(room: any)
			local GH = L.GH
			room.box("Flagstones", 0, 0, 0, room.width, 0.05, room.depth, GH.PATH, Enum.Material.Pebble)
			local beds = Instance.new("Folder")
			beds.Name = "Beds"
			beds.Parent = room.model
			local rng = Random.new(47)
			for _, bed in
				{
					{
						x0 = 62,
						x1 = 104,
						z0 = 28,
						z1 = 56,
						feature = { { "Palm_A", 72, 36 }, { "Palm_B", 83, 48 }, { "Palm_C", 95, 35 } },
						fill = { "Bush_Green", "Bush_Flowering", "Bush_Leafy", "Fern", "Bush_Berry", "FernSmall" },
						count = 18,
					},
					{
						x0 = 12,
						x1 = 44,
						z0 = 28,
						z1 = 56,
						feature = {
							{ "Tree_Pachira", 22, 36 },
							{ "Tree_Pachira", 35, 49 },
							{ "Pot_PlantLarge", 19, 51 },
						},
						fill = { "Fern", "FernSmall", "Bush_Berry", "Pot_Calathea", "Bush_Low", "Bush_Leafy" },
						count = 16,
					},
					{
						x0 = 124,
						x1 = 148,
						z0 = 28,
						z1 = 56,
						feature = { { "Tree_PachiraSmall", 132, 36 }, { "Pot_PlantLarge", 142, 50 } },
						fill = {
							"Bush_FlowerSmall",
							"Bush_Flowering",
							"Pot_Anthurium",
							"FernSmall",
							"Bush_Low",
							"Bush_Green",
						},
						count = 13,
					},
				}
			do
				GH.raisedBed(beds, room.worldBed(bed), rng)
			end
			-- Pots and dressing against the brick walls: { name, x, z, facing }.
			for _, d in
				{
					{ "PlanterBox", 40, 4, S },
					{ "PlanterBox", 60, 4, S },
					{ "PlanterBox", 100, 4, S },
					{ "PlanterBox", 120, 4, S },
					{ "Pot_Plant02", 4, 10, E },
					{ "Houseplant_A", 4, 62, E },
					{ "Pot_Plant04", 70, 77, N },
					{ "Houseplant_B", 80, 77, N },
					{ "Pot_AnthuriumSmall", 138, 77, N },
					{ "Pot_CalatheaSmall", 26, 77, N },
					{ "Pot_Plant02", 156, 34, W },
					{ "CompostBags", 156, 56, W },
				}
			do
				local at = room.at(d[2], d[3])
				GH.plant(beds, d[1], at.X, 0.05, at.Z, d[4])
			end
			-- Moonlight through the glass: a few cool spots from the roof.
			for _, x in { 30, 83, 136 } do
				room.moonlight(room.at(x, 42, room.height - 1))
			end
		end,
	}
end
