--!strict
--[[
	Furnish: what each kind of room is furnished with (Props places it). Data only;
	the names are PropKinds'.

	  Furnish.Rooms[room name]   a room's own
	  Furnish.Any                for a room that has none
	  Furnish.Corridor           for corridors
]]

export type Furnishing = {
	centre: string?, -- the one thing it is about
	middle: string?, -- the same right in the middle, its place kept free from the start: the ways go round it (PropGrid)
	around: string?, -- on two sides of the centre, facing it
	flank: string?, -- a pair beside up to two doorways
	cover: string?, -- tall, on the open floor
	floor: { string }?, -- the rest there
	wall: { string }, -- along the walls
	hide: string?, -- up to 3 to get into
	must: { string }?, -- what it isn't that room without, placed first
	most: number?, -- the share of the floor's places that get cover; half if not given
	lay: string?, -- how the floor is laid out: "mirror", the same on both sides of the room's middle; "rows", parallel, with aisles
	facing: string?, -- "centre": seats look at the centre
}

local function gallery(
	centre: string,
	cover: string,
	floor: { string },
	wall: { string },
	flank: string?,
	must: { string }?
): Furnishing
	return {
		centre = centre,
		must = must,
		around = "bench",
		flank = flank,
		cover = cover,
		floor = floor,
		wall = { "bench", table.unpack(wall) },
		hide = "cabinet",
		lay = "mirror",
	}
end

local function rows(
	cover: string,
	floor: { string },
	wall: { string },
	more: { must: { string }?, most: number?, hide: string? }
): Furnishing
	return {
		cover = cover,
		floor = floor,
		wall = wall,
		hide = more.hide or "cabinet",
		lay = "rows",
		must = more.must,
		most = more.most,
	}
end

-- stylua: ignore
local ROOMS: { [string]: Furnishing } = {
	GreatHall = gallery("grand statue", "screen", { "case", "statue" }, { "pedestal" }, "statue"),
	Atrium = gallery("info desk", "planter", { "statue", "case" }, {}, "statue"),
	GreekRooms = gallery("grand statue", "frieze", { "pedestal", "statue", "case" }, { "pedestal" }, "column", { "statue" }),
	EgyptianHall = gallery("obelisk", "hieroglyph wall", { "sarcophagus", "sarcophagus", "case" }, { "upright coffin" }, "guardian statue", { "sarcophagus" }),
	AssyrianRooms = gallery("winged bull", "relief slab", { "case", "pedestal" }, { "pedestal" }, "guardian statue"),
	EastAsianGallery = gallery("buddha", "folding screen", { "samurai armour", "case", "pedestal" }, { "samurai armour" }, "stone lion"),
	ArmsArmour = gallery("mounted knight", "banner wall", { "case", "suit of armour" }, { "weapon rack" }, "suit of armour"),
	HallOfFossils = gallery("skeleton", "fossil slab", { "case", "skull stand" }, { "skull stand" }),
	FlightHall = gallery("aircraft", "info wall", { "engine", "space capsule", "case" }, { "pedestal" }, nil, { "engine" }),
	DiscoveryRoom = gallery("globe", "info wall", { "hands-on table", "hands-on table", "case" }, {}, nil, { "hands-on table" }),
	HallOfLegends = gallery("creature", "screen", { "legend figure", "case" }, {}, "legend figure", { "legend figure" }),
	SculptureGarden = gallery("grand statue", "hedge", { "statue", "statue", "planter" }, {}, "statue"),
	Greenhouse = { centre = "tree", around = "bench", cover = "planter", floor = { "planting bed" }, wall = { "potting bench", "bench" }, hide = "cabinet", lay = "rows" },
	Lobby = { centre = "info desk", cover = "planter", floor = { "bench" }, wall = { "bench", "counter" }, lay = "mirror" },
	CoatCheck = rows("coat rack", { "counter" }, { "counter", "bench" }, { must = { "counter", "coat rack" } }),
	GiftShop = rows("gift shelf", { "display table", "till" }, { "gift shelf", "counter" }, { must = { "till", "display table" } }),
	Cafeteria = { cover = "planter", floor = { "dining table" }, most = 0.2, wall = { "serving counter", "vending machine", "bench" }, hide = "cabinet", lay = "mirror", must = { "serving counter", "serving counter", "dining table", "dining table" } },
	Restrooms = { cover = "partition", floor = {}, wall = { "sinks" }, hide = "toilet stall", lay = "rows", must = { "row of stalls", "sinks" } },
	Theater = { middle = "stage", facing = "centre", cover = "screen", most = 0, floor = { "seat row" }, wall = { "bench" }, hide = "cabinet", lay = "rows" },
	Planetarium = { centre = "projector", cover = "screen", most = 0.2, floor = { "seat row" }, wall = { "bench" }, hide = "cabinet", lay = "mirror", facing = "centre" },
	Library = rows("bookcase", { "reading table" }, { "bookcase", "bench" }, { most = 0.6, must = { "reading table" } }),
	Kitchen = rows("kitchen rack", { "prep table" }, { "stove", "fridge", "sinks" }, { most = 0.3, must = { "stove", "fridge", "sinks", "prep table" } }),
	Offices = rows("partition", { "desk" }, { "filing cabinet", "desk" }, { most = 0.35, must = { "desk", "desk" } }),
	RestorationLab = rows("tool shelf", { "workbench", "easel" }, { "workbench", "tool shelf" }, { most = 0.3, must = { "workbench", "easel" } }),
	SpecimenRoom = rows("specimen shelf", { "exam table", "specimen tank" }, { "specimen shelf", "specimen tank" }, { must = { "exam table", "specimen tank" } }),
	Archives = rows("archive shelf", { "reading table" }, { "archive shelf", "filing cabinet" }, { most = 0.7, must = { "reading table" } }),
	Hatchery = { wall = {} }, -- nothing but its eggs (Eggs), and nowhere to hide
	SecurityRoom = rows("partition", { "console" }, { "monitor wall", "filing cabinet" }, { hide = "locker", most = 0.2, must = { "monitor wall", "console" } }),
	Warehouse = rows("pallet rack", { "crate stack", "forklift", "pallet" }, { "pallet rack", "crate" }, { most = 0.6, must = { "forklift" } }),
	LoadingDock = rows("crate stack", { "forklift", "pallet", "crate" }, { "crate", "pallet" }, { must = { "forklift", "pallet" } }),
	BoilerRoom = { centre = "boiler", cover = "pipe rack", floor = { "water tank", "crate" }, wall = { "control panel", "pipe rack" }, hide = "cabinet", lay = "rows", must = { "control panel", "water tank" } },
	StorageVault = rows("art rack", { "crate", "crate stack" }, { "art rack", "safe", "crate" }, { most = 0.6, must = { "safe" } }),
}

return {
	Rooms = ROOMS,
	Any = gallery("grand statue", "screen", { "case", "case", "statue" }, { "pedestal" }),
	Corridor = { wall = { "bench" } } :: Furnishing,
}
