--!strict
--[[
	The Warehouse: one open floor, shelving on the north wall, the yard landmark
	in the middle and the deaccession store (statues waiting on pallets, a crate
	of paintings) by the east door.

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
		paintings = { { "E", 76 }, { "E", 24 } },
		cabinets = { { 94, 64, "E" }, { 94, 36, "E" }, { 6, 20, "W" } }, -- lockers
		crawls = { { 60, 90, "E" }, { 20, 20, "E" } }, -- (the yard set fills the middle)
		build = function(room: any)
			for _, x in { 90, 78, 42 } do
				room.template("LevelObjects", "WarehouseShelf", x, 98, N)
			end
			room.template("LevelObjects", "WarehouseYard", 50, 54, S)
			-- The deaccession store: clear of the east door lane.
			-- The waiting statues face the east door, the first thing a player meets coming in.
			local store = room.group("DeaccessionStore")
			store.palletStatue(82, 26, "Statue_StagLow", 7, toward(82, 26, 100, 50), 5)
			store.box("Crate", 72, 0, 22, 76, 4, 28, L.colors.CRATE, Enum.Material.WoodPlanks)
			store.leaningFrames({ { "Frame_Hanging", 26.5, 3.6 }, { "Frame_Fancy", 23.5, 3.2 } }, 71.4, W)
			store.palletStatue(42, 58, "Statue_HorseLow", 7, toward(42, 58, 100, 50), 6)
			store.toppledStatue(33, 51, "Statue_FoxLow", 4.5, S, S) -- off its pallet, which lies to its south
			store.clipLamp(75.6, 4.3, 27.6, 82, 5, 26)
			store.clipLamp(44.6, 0.9, 60.6, 40, 5, 56)
		end,
	}
end
