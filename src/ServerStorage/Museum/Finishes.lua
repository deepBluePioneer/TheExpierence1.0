--!strict
--[[
	Finishes: what the floor, the walls and the roof of every room are made of. The
	level viewer puts a texture on each (tools/level-viewer/looks.mjs), the builder one
	of Roblox's own materials (Builder/Materials).

	  Finishes.Of(space) -> { floor, wall }   for its name and kind: { surface, "#rrggbb" }
	  Finishes.Outside                        the outside of the walls
	  Finishes.Roof(color, below) -> surface? on a roof of that colour (Roofs), from
	                                          outside or from below; nil: plain
]]

export type Finish = { string }
export type Pair = { floor: Finish, wall: Finish }

-- stylua: ignore
local ROOMS: { [string]: Pair } = {
	Lobby = { floor = { "CheckerTile", "#b5ada2" }, wall = { "Plaster", "#e2d6be" } },
	Atrium = { floor = { "MarbleFloor", "#b4b3b8" }, wall = { "PaleBrick", "#d3c8b2" } },
	Elevator = { floor = { "TreadPlate", "#74767a" }, wall = { "WoodPanel", "#7d5138" } },
	HallOfLegends = { floor = { "Granite", "#5d5b5f" }, wall = { "StoneFloor", "#696567" } },
	EgyptianHall = { floor = { "Granite", "#bfa477" }, wall = { "SandBlocks", "#cfae78" } },
	AssyrianRooms = { floor = { "Granite", "#a98763" }, wall = { "PaleBrick", "#bd8c60" } },
	GreekRooms = { floor = { "CheckerTile", "#c2bdb4" }, wall = { "Plaster", "#8aa0b0" } },
	GreatHall = { floor = { "MarbleFloor", "#b9b3a8" }, wall = { "WallCloth", "#963f3a" } },
	EastAsianGallery = { floor = { "Tatami", "#a3966c" }, wall = { "Cedar", "#b98a56" } },
	FlightHall = { floor = { "SteelPlate", "#868a90" }, wall = { "Corrugated", "#a4acb4" } },
	HallOfFossils = { floor = { "WoodFloor", "#8b6d50" }, wall = { "Plaster", "#8f9c86" } },
	ArmsArmour = { floor = { "StoneFloor", "#9a9184" }, wall = { "StoneFloor", "#a39a8c" } },
	Greenhouse = { floor = { "PatternedPaving", "#a09a8c" }, wall = { "PaleBrick", "#cdd0be" } },
	Theater = { floor = { "Carpet", "#74303a" }, wall = { "WoodPanel", "#75462f" } },
	Planetarium = { floor = { "Carpet", "#343c62" }, wall = { "Plaster", "#4a5583" } },
	Library = { floor = { "Parquet", "#946f4e" }, wall = { "WallCloth", "#4f6e58" } },
	DiscoveryRoom = { floor = { "Rubber", "#5f7f94" }, wall = { "Plaster", "#e0c477" } },
	SculptureGarden = { floor = { "PatternedPaving", "#b0a793" }, wall = { "PaleBrick", "#d6cdb8" } },
	Cafeteria = { floor = { "FloorTile", "#c9ba9f" }, wall = { "Plaster", "#e4d2aa" } },
	Kitchen = { floor = { "FloorTile", "#a9a59c" }, wall = { "WallTile", "#e4e4de" } },
	GiftShop = { floor = { "WoodFloor", "#b08a62" }, wall = { "Plaster", "#b5cdc8" } },
	CoatCheck = { floor = { "Carpet", "#5d4a48" }, wall = { "WoodPanel", "#80543a" } },
	Restrooms = { floor = { "CheckerTile", "#a9b0b2" }, wall = { "WallTile", "#dfe6e4" } },
	Warehouse = { floor = { "Concrete", "#8f8a82" }, wall = { "RedBrick", "#9c6450" } },
	Offices = { floor = { "Carpet", "#74787c" }, wall = { "Plaster", "#d5d2c8" } },
	StorageVault = { floor = { "Concrete", "#87847e" }, wall = { "ConcreteWall", "#9a958c" } },
	RestorationLab = { floor = { "Rubber", "#aab2b0" }, wall = { "Plaster", "#dfe0da" } },
	SpecimenRoom = { floor = { "WoodFloor", "#7e5f43" }, wall = { "Plaster", "#9aada2" } },
	SecurityRoom = { floor = { "Rubber", "#55585c" }, wall = { "ConcreteWall", "#a2a8ae" } },
	BoilerRoom = { floor = { "TreadPlate", "#77736e" }, wall = { "RedBrick", "#8f5444" } },
	LoadingDock = { floor = { "Concrete", "#8c8a84" }, wall = { "ConcreteWall", "#a8a298" } },
	Archives = { floor = { "WoodFloor", "#86684a" }, wall = { "Plaster", "#cbbf9f" } },
	Hatchery = { floor = { "Concrete", "#3b3e39" }, wall = { "StoneFloor", "#4c5049" } },
}
local KINDS: { [string]: Pair } = {
	Room = { floor = { "Parquet", "#946f4e" }, wall = { "Plaster", "#ddd6c8" } },
	Corridor = { floor = { "Granite", "#8a867e" }, wall = { "Plaster", "#c9c3b6" } },
}
-- By colour in hundredths, as Roofs has them. Any other stays plain, as the planetarium's night.
local OUTSIDE: { [string]: string } = {
	["40,44,50"] = "RoofSlate",
	["70,42,32"] = "RoofClay",
	["55,57,60"] = "Corrugated",
	["80,70,52"] = "SandBlocks",
}
local BELOW: { [string]: string } = {
	["90,88,83"] = "Plaster",
	["50,36,25"] = "Cedar",
	["80,70,52"] = "SandBlocks",
	["60,62,64"] = "Corrugated",
}

local Finishes = {}

Finishes.Outside = { "PaleBrick", "#c4b699" } :: Finish

function Finishes.Of(space: { name: string, kind: string }): Pair
	return ROOMS[space.name] or KINDS[space.kind]
end

function Finishes.Roof(color: { number }, below: boolean): string?
	local name =
		string.format("%d,%d,%d", math.round(color[1] * 100), math.round(color[2] * 100), math.round(color[3] * 100))
	return (if below then BELOW else OUTSIDE)[name]
end

return Finishes
