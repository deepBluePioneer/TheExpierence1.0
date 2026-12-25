--!strict
--[[
	TrimStyles: what finishes each room off: skirting, cornices, panelling, door
	and window frames, inlaid floors, rugs, beams.

	  TrimStyles.For(space) -> style   space: one of a layout's; nil for the outside
	  TrimStyles.Tones                 the tones Trim uses by name

	A tone: a colour "#rrggbb", or { texture, colour }. A style, studs:
	  skirt, cornice   { height, how far it stands out, tone }
	  panel            { height, tone, its cap's }: raised boards round the foot of the walls
	  paint            { height, tone, the line's }: the same, only painted
	  rail             the tone of a line over the paintings
	  bands            painted stripes: { from, to, tone }
	  door             { its frame's kind, tone }: cased, steel, grand, temple, pylon, beam or hazard
	  frame            round the windows
	  curtains, border (inlaid round the floor), pilasters
	  rug              { field, edge }
	  medal            { star, dark, field }: a round inlay in the middle of the floor
	  beams            under a timber roof
	  pipes            round the top of the walls
]]

export type Tone = any
export type Style = {
	skirt: { any },
	cornice: { any },
	panel: { any }?,
	paint: { any }?,
	rail: Tone?,
	bands: { { any } }?,
	door: { any }?,
	frame: Tone?,
	curtains: Tone?,
	border: Tone?,
	pilasters: Tone?,
	rug: { any }?,
	medal: { any }?,
	beams: Tone?,
	pipes: { any }?,
}

-- A style with some of it changed; false takes a thing away.
local function with(style: any, changes: { [string]: any }): any
	local made = table.clone(style)
	for part, v in changes do
		made[part] = if v == false then nil else v
	end
	return made
end

-- stylua: ignore start
local CREAM, WHITE, GILT, STEEL_GREY, INK = "#e9e1cf", "#f0eee8", "#b8924a", "#6f757b", "#33302d"
local WALNUT, OLD_OAK = { "Cedar", "#5f4029" }, { "Cedar", "#6d4c30" }
local STONE, MARBLE, SANDSTONE = { "Granite", "#aaa598" }, { "MarbleFloor", "#dedad2" }, { "Granite", "#d3b581" }

local HOUSE = { skirt = { 0.9, 0.22, CREAM }, cornice = { 0.9, 0.55, CREAM }, door = { "cased", CREAM }, frame = CREAM }
local PLANT = { skirt = { 0.6, 0.25, { "Concrete", "#77736c" } }, cornice = { 0.6, 0.3, STEEL_GREY }, door = { "steel", STEEL_GREY }, frame = STEEL_GREY, pipes = { STEEL_GREY, "#8c4a36" } }
local WOODEN = { skirt = { 1, 0.25, WALNUT }, cornice = { 1.1, 0.65, WALNUT }, panel = { 3.4, { "WoodPanel", "#6b452c" }, WALNUT }, door = { "grand", WALNUT }, frame = WALNUT }
local TILED = { skirt = { 0.5, 0.12, "#4b5a60" }, cornice = { 0.5, 0.25, WHITE }, bands = { { 3.3, 3.7, "#4b6a73" } }, door = { "cased", WHITE }, frame = WHITE }

local ROOMS: { [string]: any } = {
	Lobby = with(HOUSE, { skirt = { 1.1, 0.28, MARBLE }, cornice = { 1.3, 0.8, CREAM }, panel = { 3.4, "#d2c4a6", CREAM }, rail = GILT, door = { "grand", CREAM }, border = INK, medal = { GILT, INK, { "MarbleFloor", "#cfc8ba" } }, curtains = "#7a2b2b" }),
	Atrium = { skirt = { 1.6, 0.35, STONE }, cornice = { 1.4, 0.8, STONE }, door = { "grand", STONE }, frame = STONE, border = { "Granite", "#6a6870" }, pilasters = STONE },
	Elevator = { skirt = { 0.8, 0.15, GILT }, cornice = { 0.6, 0.3, GILT }, door = { "cased", GILT } },
	HallOfLegends = { skirt = { 1.6, 0.35, { "Granite", "#3f3c42" } }, cornice = { 1.4, 0.8, { "Granite", "#3f3c42" } }, door = { "pylon", { "Granite", "#4b474e" } }, medal = { "#7d2222", "#26242a", { "Granite", "#4a464f" } }, pilasters = { "Granite", "#4b474e" } },
	EgyptianHall = { skirt = { 1.4, 0.3, SANDSTONE }, cornice = { 1.6, 0.9, SANDSTONE }, bands = { { 2.7, 3.0, "#a5502f" }, { 3.0, 3.4, "#2f6c80" }, { 3.4, 3.7, "#c79a3a" } }, door = { "pylon", SANDSTONE }, frame = SANDSTONE, border = "#2f6c80" },
	AssyrianRooms = { skirt = { 1.4, 0.3, { "Granite", "#8d6c4a" } }, cornice = { 1.2, 0.6, { "Granite", "#8d6c4a" } }, bands = { { 2.8, 3.6, "#2c5f86" }, { 3.6, 3.8, "#d0a748" } }, door = { "pylon", { "Granite", "#a07c55" } }, frame = { "Granite", "#a07c55" }, border = "#2c5f86" },
	GreekRooms = { skirt = { 1.2, 0.3, MARBLE }, cornice = { 1.4, 0.9, MARBLE }, rail = MARBLE, door = { "temple", MARBLE }, frame = MARBLE, border = "#47545e", pilasters = MARBLE },
	GreatHall = with(WOODEN, { cornice = { 1.4, 0.9, GILT }, rail = GILT, border = { "Granite", "#4d4540" }, rug = { "#7b2a2c", GILT }, curtains = "#6a2327" }),
	EastAsianGallery = { skirt = { 0.7, 0.18, WALNUT }, cornice = { 0.9, 0.4, WALNUT }, rail = WALNUT, door = { "beam", WALNUT }, frame = WALNUT, pilasters = WALNUT, beams = WALNUT },
	FlightHall = { skirt = { 0.8, 0.2, STEEL_GREY }, cornice = { 0.8, 0.4, STEEL_GREY }, bands = { { 3.0, 3.6, "#2e5877" } }, door = { "steel", STEEL_GREY }, frame = STEEL_GREY, border = "#d0a233" },
	HallOfFossils = with(WOODEN, { panel = { 3.4, { "WoodPanel", "#7a5638" }, OLD_OAK }, skirt = { 1, 0.25, OLD_OAK }, cornice = { 1.1, 0.65, CREAM }, rail = OLD_OAK, border = "#51402f" }),
	ArmsArmour = { skirt = { 1.4, 0.35, STONE }, cornice = { 1, 0.5, OLD_OAK }, door = { "beam", OLD_OAK }, frame = STONE, beams = OLD_OAK, rug = { "#4b2326", "#8f7a4c" } },
	Greenhouse = { skirt = { 1.8, 0.4, STONE }, cornice = { 0.8, 0.5, "#44594c" }, door = { "cased", "#44594c" }, border = STONE },
	Theater = with(WOODEN, { panel = false, rail = GILT, bands = { { 3.3, 3.6, GILT } }, door = { "grand", WALNUT } }),
	Planetarium = { skirt = { 1, 0.22, "#20264a" }, cornice = { 1, 0.6, "#20264a" }, rail = GILT, door = { "cased", GILT }, medal = { GILT, "#1c2146", "#46507f" } },
	Library = with(WOODEN, { rail = WALNUT, border = "#3e2a1c", rug = { "#2f5442", GILT }, curtains = "#2f4a3b" }),
	DiscoveryRoom = with(HOUSE, { bands = { { 2.8, 3.2, "#c8553d" }, { 3.2, 3.6, "#3d7ea6" } }, door = { "cased", "#3d7ea6" }, medal = { "#e0b13c", "#3d7ea6", "#c8553d" } }),
	SculptureGarden = { skirt = { 1.6, 0.35, STONE }, cornice = { 1.2, 0.7, STONE }, door = { "temple", STONE }, frame = STONE, border = STONE },
	Cafeteria = with(HOUSE, { paint = { 3.6, "#b5654a", CREAM }, rail = CREAM, border = "#7c5a45" }),
	Kitchen = TILED, Restrooms = TILED,
	GiftShop = with(HOUSE, { skirt = { 0.9, 0.22, WHITE }, cornice = { 1, 0.6, WHITE }, rail = WHITE, frame = WHITE, door = { "cased", WHITE }, rug = { "#4d7c82", WHITE }, curtains = "#4d7c82" }),
	CoatCheck = with(WOODEN, { panel = false, rail = WALNUT, door = { "cased", WALNUT } }),
	Warehouse = PLANT, StorageVault = PLANT,
	BoilerRoom = with(PLANT, { paint = { 3.6, "#5d3a30", INK } }),
	LoadingDock = with(PLANT, { door = { "hazard", "#d6a92e" }, border = "#d6a92e" }),
	SecurityRoom = with(PLANT, { paint = { 3.6, "#5c6870", INK } }),
	Offices = with(HOUSE, { paint = { 3.6, "#8fa09a", WHITE } }),
	RestorationLab = with(HOUSE, { bands = { { 3.3, 3.6, "#5d8a88" } }, skirt = { 0.7, 0.15, "#7d8a88" } }),
	SpecimenRoom = with(WOODEN, { panel = false, rail = WALNUT, door = { "cased", WALNUT }, beams = WALNUT }),
	Archives = with(WOODEN, { door = { "cased", WALNUT }, beams = WALNUT }),
	Hatchery = { skirt = { 1.6, 0.35, { "Granite", "#2b2e2a" } }, cornice = { 1.4, 0.8, { "Granite", "#2b2e2a" } }, door = { "pylon", { "Granite", "#353934" } }, pilasters = { "Granite", "#353934" } },
}
local CORRIDOR = with(HOUSE, { paint = { 3.6, "#7f8d86", "#5c5348" }, rail = "#8d8676" })
local OUTSIDE = { skirt = { 2, 0.35, { "Granite", "#9a9282" } }, cornice = { 1.1, 0.6, { "Granite", "#cfc4aa" } }, frame = { "Granite", "#cfc4aa" } }
-- stylua: ignore end

local TrimStyles = {
	Tones = {
		Cream = CREAM,
		Gilt = GILT,
		Ink = INK,
		Walnut = WALNUT,
		Threshold = { "Granite", "#5d5a55" },
	},
}

function TrimStyles.For(space: any?): Style
	if not space then
		return OUTSIDE
	end
	return ROOMS[space.name] or if space.kind == "Corridor" then CORRIDOR else HOUSE
end

return TrimStyles
