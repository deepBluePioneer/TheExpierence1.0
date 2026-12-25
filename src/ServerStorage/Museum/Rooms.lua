--!strict
--[[
	Rooms: every room a museum can have, by zone, and how big, how high and in
	what shapes. The front rooms gather round the Lobby, the staff rooms
	together at the back, the rest round the court.
	(The lists' order matters to a seed.)
]]

export type Room = {
	Name: string,
	Zone: string,
	Wide: { number }, -- tiles, least and most
	Deep: { number },
	Height: number, -- studs
	Shapes: { string },
}

-- Galleries get the showpieces, working rooms simpler ones.
-- stylua: ignore
local ANY = { "L", "T", "U", "H", "cross", "step", "pinwheel", "pyramid", "octagon", "hexagon", "diamond",
	"round", "oval", "quatrefoil", "apse", "keyhole", "ring", "ring" }
local PLAIN = { "box", "L", "L", "T", "step", "H", "pinwheel", "octagon" }
local SMALL = { "octagon", "diamond", "apse", "oval" }
local ROUND = { "round", "oval", "octagon", "hexagon", "apse" }

local Rooms = {}

Rooms.Zones = { "entrance", "gallery", "front", "staff" }
Rooms.Named = {} :: { [string]: Room }
Rooms.In = {} :: { [string]: { string } } -- zone -> its rooms, in order

-- stylua: ignore
local ALL: { [string]: { { any } } } = {
	entrance = {
		{ "Lobby", { 16, 26 }, { 14, 22 }, 24, { "octagon", "oval", "apse", "pyramid", "cross" } },
		{ "Atrium", { 38, 52 }, { 32, 46 }, 44, { "octagon", "octagon", "hexagon", "oval", "round", "quatrefoil", "cross" } },
	},
	gallery = {
		{ "EgyptianHall", { 18, 30 }, { 22, 34 }, 32, ANY },
		{ "AssyrianRooms", { 10, 18 }, { 12, 20 }, 24, ANY },
		{ "GreekRooms", { 10, 18 }, { 12, 20 }, 24, ANY },
		{ "GreatHall", { 14, 20 }, { 26, 38 }, 24, ANY },
		{ "EastAsianGallery", { 22, 34 }, { 18, 26 }, 24, ANY },
		{ "FlightHall", { 26, 40 }, { 16, 22 }, 44, ANY },
		{ "HallOfFossils", { 16, 24 }, { 24, 36 }, 32, ANY },
		{ "ArmsArmour", { 20, 32 }, { 16, 24 }, 24, ANY },
		{ "Greenhouse", { 26, 42 }, { 16, 24 }, 32, ANY },
		{ "Theater", { 18, 26 }, { 22, 32 }, 36, { "pyramid", "apse", "hexagon", "keyhole" } },
		{ "Planetarium", { 18, 26 }, { 18, 26 }, 40, { "round" } },
		{ "Library", { 16, 26 }, { 18, 28 }, 32, ANY },
		{ "DiscoveryRoom", { 14, 22 }, { 14, 22 }, 20, ANY },
		{ "SculptureGarden", { 22, 34 }, { 18, 28 }, 32, ANY },
	},
	front = {
		{ "Cafeteria", { 18, 28 }, { 14, 22 }, 24, PLAIN },
		{ "Kitchen", { 10, 14 }, { 10, 16 }, 16, PLAIN },
		{ "GiftShop", { 12, 18 }, { 12, 18 }, 20, PLAIN },
		{ "CoatCheck", { 8, 12 }, { 8, 12 }, 16, SMALL },
		{ "Restrooms", { 10, 14 }, { 8, 12 }, 16, SMALL },
	},
	staff = {
		{ "Warehouse", { 20, 30 }, { 20, 28 }, 48, PLAIN },
		{ "Offices", { 14, 24 }, { 18, 26 }, 24, PLAIN },
		{ "StorageVault", { 16, 24 }, { 18, 28 }, 24, PLAIN },
		{ "RestorationLab", { 14, 22 }, { 14, 20 }, 20, PLAIN },
		{ "SpecimenRoom", { 12, 18 }, { 12, 20 }, 20, PLAIN },
		{ "SecurityRoom", { 8, 12 }, { 8, 14 }, 16, SMALL },
		{ "BoilerRoom", { 12, 18 }, { 12, 18 }, 24, PLAIN },
		{ "LoadingDock", { 18, 26 }, { 12, 18 }, 32, PLAIN },
		{ "Archives", { 10, 16 }, { 16, 24 }, 20, PLAIN },
		{ "Hatchery", { 16, 24 }, { 16, 24 }, 20, ROUND },
	},
}

local count = 0
for _, zone in Rooms.Zones do
	Rooms.In[zone] = {}
	for _, r in ALL[zone] do
		Rooms.Named[r[1]] = { Name = r[1], Zone = zone, Wide = r[2], Deep = r[3], Height = r[4], Shapes = r[5] }
		table.insert(Rooms.In[zone], r[1])
		count += 1
	end
end

-- How many a museum may have, the Lobby and the Atrium included.
Rooms.Fewest, Rooms.Most = 8, count

return Rooms
