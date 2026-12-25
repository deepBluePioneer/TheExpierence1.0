--!strict
--[[
	Fixtures: every kind of lamp in the museum, as a few blocks each, and which room
	has which.

	  Fixtures.Kinds[kind] = { label, parts, ring, low, high, reach }
	    parts   { size, bottom, top, colour, ring }, heights in studs from the bulb.
	            size: a radius, or { width, depth } for a box. colour: 0 to 1 each, or
	            false for the glass that glows in the light's own colour.
	    ring    { how many, how far out }: the glowing parts stand in a ring. A part's
	            own ring goes before the lamp's.
	    low, high   its lowest and highest point, from the bulb
	    reach   { across, deep }: how far it reaches from its middle
	  Fixtures.Hung[kind]    the same for what else hangs: "spot", "speaker"
	  Fixtures.Rooms[name]   a room's recipe; Fixtures.Gallery for any other room,
	                         .Corridor for corridors, .Standing for the lamps that stand
	                         where nothing can hang
	    { kind, color, brightness, range (studs), hang (from the floor to the bulb,
	    or 14), lay (how they are arranged: Lights), main (what the one in the middle
	    has instead) }
	  Fixtures.Stands[roof kind]   nothing hangs from this roof: lamps stand by the walls
]]

export type Size = number | { number }
export type Kind = {
	label: string?,
	parts: { { any } },
	ring: { number }?,
	low: number,
	high: number,
	reach: { number },
}
export type Recipe = {
	kind: string,
	color: { number },
	brightness: number,
	range: number,
	hang: number?,
	lay: string?,
	main: { kind: string, brightness: number, range: number, hang: number }?,
}

local WARM, AMBER, FLAME = { 1, 0.81, 0.59 }, { 1, 0.67, 0.36 }, { 1, 0.55, 0.24 }
local PAPER_RED, COOL = { 1, 0.41, 0.22 }, { 0.8, 0.87, 1 }
local SODIUM, TUBE, COLD = { 1, 0.69, 0.33 }, { 0.89, 0.94, 1 }, { 0.73, 0.78, 0.91 }
local GREEN, BRASS, IRON = { 0.1, 0.36, 0.24 }, { 0.69, 0.55, 0.28 }, { 0.16, 0.15, 0.14 }
local BRONZE, ENAMEL = { 0.55, 0.38, 0.19 }, { 0.67, 0.67, 0.66 }

-- stylua: ignore
local KINDS: { [string]: any } = {
	chandelier = { label = "brass chandelier", ring = { 8, 2.7 }, parts = { { 3, -0.6, -0.3, BRASS }, { 0.45, -1, 1.6, BRASS }, { 0.28, -0.3, 0.7, false } } },
	dome = { label = "ceiling dome", parts = { { 1.4, 0, 0.3, BRASS }, { 1.15, -0.7, 0, false } } },
	oil = { label = "oil lamp", parts = { { 1.3, -0.8, -0.2, BRONZE }, { 0.35, -0.2, 0.7, false } } },
	lantern = { label = "paper lantern", parts = { { 0.75, 1.2, 1.5, IRON }, { 1.2, -1.2, 1.2, false }, { 0.75, -1.5, -1.2, IRON } } },
	candles = { label = "candle ring", ring = { 6, 1.7 }, parts = { { 2.1, -0.5, -0.25, IRON }, { 0.2, -0.25, 0.6, false } } },
	track = { label = "track light", parts = { { { 0.5, 8 }, 0, 0.35, IRON }, { 0.45, -0.7, 0, false } } },
	caged = { label = "caged pendant", parts = { { 1, 0.5, 1, IRON }, { 0.75, -0.9, 0.5, false } } },
	tube = { label = "fluorescent tube", parts = { { { 1.4, 5.2 }, 0.1, 0.5, ENAMEL }, { { 0.5, 4.8 }, -0.2, 0.1, false } } },
	grand = { label = "grand chandelier", parts = { { 5, -0.7, -0.3, BRASS }, { 2.8, 1.6, 1.9, BRASS }, { 0.5, -1.3, 3.4, BRASS }, { 0.32, -0.3, 0.9, false, { 14, 4.6 } }, { 0.3, 1.9, 2.9, false, { 8, 2.4 } } } },
	shade = { label = "green reading pendant", parts = { { 1.6, -0.1, 0.25, GREEN }, { 0.9, 0.25, 0.7, GREEN }, { 1.2, -0.35, -0.1, false } } },
	enamel = { label = "enamel pendant", parts = { { 1.6, 0, 0.25, ENAMEL }, { 0.8, 0.25, 0.9, ENAMEL }, { 1.2, -0.25, 0, false } } },
	globe = { label = "glass globe", parts = { { 0.5, 1, 1.3, BRASS }, { 0.75, 0.6, 1, false }, { 1.1, -0.6, 0.6, false }, { 0.75, -1, -0.6, false } } },
	bowl = { label = "alabaster bowl", parts = { { 1.7, -0.1, 0.15, BRONZE }, { 1.5, -0.5, -0.1, false }, { 0.9, -0.9, -0.5, false } } },
	standing = { label = "standing lamp", parts = { { 1, -10, -9.6, BRASS }, { 0.18, -9.6, -0.8, BRASS }, { 0.85, -0.8, 0.8, false } } },
}
local HUNG: { [string]: any } = {
	spot = { parts = { { 0.6, -1.1, 0.5 } } },
	speaker = { parts = { { 1.3, -0.54, 0 } } },
}

for _, list in { KINDS, HUNG } do
	for _, kind in list do
		local low, high, reach = math.huge, -math.huge, { 0, 0 }
		for _, part in kind.parts do
			local size, own = part[1], part[5] or kind.ring
			local out = if own then own[2] else 0
			low, high = math.min(low, part[2]), math.max(high, part[3])
			for k = 1, 2 do
				reach[k] = math.max(reach[k], (if type(size) == "table" then size[k] / 2 else size) + out)
			end
		end
		kind.low, kind.high, kind.reach = low, high, reach
	end
end

-- A recipe with some things changed.
local function with(recipe: any, changes: any): any
	local made = table.clone(recipe)
	for k, v in changes do
		made[k] = v
	end
	return made
end

-- stylua: ignore start
local CHANDELIER = {
	lay = "grand", kind = "chandelier", color = WARM, brightness = 0.6, range = 30, hang = 16,
	main = { kind = "grand", brightness = 0.75, range = 42, hang = 18 },
}
local GALLERY = { lay = "rows", kind = "dome", color = WARM, brightness = 0.5, range = 25 }
local OIL = { lay = "pairs", kind = "oil", color = FLAME, brightness = 0.85, range = 25 }
local GLOBE = { lay = "scatter", kind = "globe", color = WARM, brightness = 0.55, range = 24 }
local STORE = { lay = "rows", kind = "caged", color = SODIUM, brightness = 0.8, range = 26, hang = 17 }
local WORK = { lay = "rows", kind = "tube", color = TUBE, brightness = 0.65, range = 24 }
local COOL_TRACK = { lay = "pairs", kind = "track", color = COOL, brightness = 0.6, range = 30, hang = 17 }

local ROOMS: { [string]: Recipe } = {
	Lobby = CHANDELIER,
	GreatHall = CHANDELIER,
	EgyptianHall = OIL,
	AssyrianRooms = OIL,
	GreekRooms = { lay = "pairs", kind = "bowl", color = WARM, brightness = 0.55, range = 25 },
	EastAsianGallery = { lay = "scatter", kind = "lantern", color = PAPER_RED, brightness = 0.8, range = 24 },
	ArmsArmour = { lay = "pairs", kind = "candles", color = AMBER, brightness = 0.8, range = 25 },
	HallOfFossils = COOL_TRACK,
	FlightHall = with(COOL_TRACK, { range = 38, hang = 22 }),
	DiscoveryRoom = with(GLOBE, { lay = "ring", color = COOL, range = 26 }),
	HallOfLegends = { lay = "ring", kind = "caged", color = { 1, 0.27, 0.24 }, brightness = 0.5, range = 22 },
	SculptureGarden = with(GLOBE, { lay = "pairs", range = 26 }),
	Library = { lay = "rows", kind = "shade", color = WARM, brightness = 0.65, range = 22, hang = 12 },
	Theater = { lay = "sides", kind = "bowl", color = AMBER, brightness = 0.45, range = 25 },
	Cafeteria = { lay = "rows", kind = "enamel", color = WARM, brightness = 0.65, range = 22, hang = 12 },
	GiftShop = GLOBE,
	CoatCheck = with(GLOBE, { lay = "line" }),
	Warehouse = STORE,
	LoadingDock = STORE,
	BoilerRoom = with(STORE, { lay = "pairs", hang = 15 }),
	StorageVault = with(STORE, { hang = 14 }),
	Offices = WORK,
	RestorationLab = WORK,
	SpecimenRoom = WORK,
	Kitchen = WORK,
	Archives = WORK,
	Restrooms = with(WORK, { lay = "line" }),
	SecurityRoom = with(WORK, { lay = "line" }),
	Elevator = with(GALLERY, { lay = "line" }),
	Hatchery = { lay = "ring", kind = "caged", color = { 0.5, 0.9, 0.55 }, brightness = 0.35, range = 20 },
}
-- stylua: ignore end

return {
	Kinds = KINDS :: { [string]: Kind },
	Hung = HUNG :: { [string]: Kind },
	Rooms = ROOMS,
	Gallery = GALLERY :: Recipe,
	Corridor = { kind = "dome", color = COLD, brightness = 0.4, range = 30 } :: Recipe,
	Standing = { kind = "standing", color = WARM, brightness = 0.6, range = 40, hang = 10 } :: Recipe, -- over the planters
	-- All-glass roofs, and the planetarium's dome.
	Stands = { court = true, glasshouse = true, glasship = true, planetarium = true } :: { [string]: boolean },
}
