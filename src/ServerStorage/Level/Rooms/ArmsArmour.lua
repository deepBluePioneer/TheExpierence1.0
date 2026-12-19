--!strict
--[[
	Arms & Armour (Rooms 2-2a): the king's armour faces the Hall of Fossils door
	down a velvet runner; knights along the south wall under the banners, the rack
	and shields on the east wall, helmets in cases by the north wall.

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
		cabinets = { { 26, 80, "S" }, { 112, 12, "E" } },
		crawls = { { 54, 48, "W" } }, -- (the checks skip any that collide)
		kicker = "Arms & Armour",
		daisColor = L.colors.ARMOUR_DAIS,
		exhibits = {
			{ kind = "dais", prop = "Armour_HenryII", x = 75, z = 40, h = 6.5, base = 1.2, max = 4, facing = N },
			{ kind = "dais", prop = "Armour_Medieval", x = 100, z = 74, h = 6.2, base = 0.8, max = 5, facing = N },
			{ kind = "plinth", prop = "Armour_GermanHalf", x = 75, z = 77, h = 4, base = 3, facing = N },
			{ kind = "dais", prop = "Statue_Knight", x = 50, z = 74, h = 6.5, base = 0.8, max = 4, facing = N },
			{ kind = "dais", prop = "WeaponRack", x = 110, z = 40, h = 6, base = 0.5, max = 6, facing = W },
			{ kind = "plinth", prop = "Shield_Heater", x = 112, z = 22, h = 3.2, base = 3, facing = W },
			{ kind = "plinth", prop = "Shield_Round", x = 112, z = 58, h = 3, base = 3, facing = W },
			{ kind = "case", prop = "Helmet_BeakedVisor", x = 100, z = 5, h = 1.6, facing = S },
			{ kind = "case", prop = "Helmet_Medieval", x = 50, z = 5, h = 1.5, facing = S },
			{ kind = "dais", prop = "Sword_Arming", x = 26, z = 34, h = 0.12, base = 2.8, max = 4.5, facing = E },
		},
		build = function(room: any)
			room.box("Runner", 71, 0, 0, 79, 0.06, 35, L.colors.VELVET, Enum.Material.Fabric) -- from the north door to the king's armour
			-- Heraldic banners on the south wall.
			local colors = { Color3.fromRGB(120, 20, 28), Color3.fromRGB(28, 44, 110), Color3.fromRGB(150, 118, 40) }
			for i, x in { 22, 40, 58, 76, 94 } do -- between the window slots (Windows pass: 6 on this wall)
				local banner = room.part(
					"Banner",
					Vector3.new(3.2, 8, 0.1),
					CFrame.new(x, 15, room.depth - 0.1),
					colors[(i - 1) % #colors + 1],
					Enum.Material.Fabric
				)
				banner.CanCollide = false
				local pole = room.part(
					"BannerPole",
					Vector3.new(4, 0.25, 0.25),
					CFrame.new(x, 19.1, room.depth - 0.2),
					L.colors.BRASS,
					Enum.Material.Metal
				)
				pole.CanCollide = false
			end
		end,
	}
end
