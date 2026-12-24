--!strict
--[[
	PropKinds: every kind of thing that can stand in a room, as placeholder blocks
	that mark where things go, to be swapped for models later.

	  PropKinds.Named[kind] = { role, tiles = { across, deep }, parts }
	    across is along its front; parts: { studs wide, deep, from, to (its
	    height), colour (0 to 1 each) }, the tallest first
]]

local TILE = 4
local WALL_ROOM = 1.15 -- studs from a wall's middle to the back of a prop: clear of the skirting, pilasters and curtains on it

local ROLES: { [string]: { number } } = {
	star = { 0.85, 0.66, 0.25 }, -- what the room is about
	exhibit = { 0.36, 0.55, 0.78 }, -- things to look at
	cover = { 0.88, 0.85, 0.78 }, -- stands across the view
	hide = { 0.6, 0.2, 0.2 }, -- you can get inside
	furniture = { 0.55, 0.37, 0.24 },
	storage = { 0.68, 0.52, 0.33 },
	machine = { 0.45, 0.49, 0.54 },
	plant = { 0.36, 0.58, 0.32 },
}

-- kind: role, tiles across, tiles deep, studs wide, deep, high
-- stylua: ignore
local KINDS: { [string]: { any } } = {
	bench = { "furniture", 2, 1, 7, 2, 2 },
	cabinet = { "hide", 1, 1, 3, 2.8, 8 },
	screen = { "cover", 2, 1, 7.6, 1, 9 },
	case = { "exhibit", 2, 1, 7, 3, 5.6 },
	pedestal = { "exhibit", 1, 1, 2.6, 2.6, 5.5 },
	statue = { "exhibit", 1, 1, 2.8, 2.8, 8 },
	-- Galleries
	["grand statue"] = { "star", 2, 2, 6, 6, 12 },
	column = { "exhibit", 1, 1, 3, 3, 12 },
	frieze = { "cover", 2, 1, 7.6, 1.2, 9 },
	obelisk = { "star", 2, 2, 6, 6, 16 },
	sarcophagus = { "exhibit", 2, 1, 7, 3, 4 },
	["upright coffin"] = { "exhibit", 1, 1, 3, 2, 8 },
	["hieroglyph wall"] = { "cover", 2, 1, 7.6, 1.2, 9 },
	["guardian statue"] = { "exhibit", 1, 1, 3, 3, 9 },
	["winged bull"] = { "star", 3, 2, 10, 5, 11 },
	["relief slab"] = { "cover", 2, 1, 7.6, 1.2, 9 },
	buddha = { "star", 2, 2, 7, 6, 10 },
	["folding screen"] = { "cover", 2, 1, 7.4, 1.4, 7 },
	["samurai armour"] = { "exhibit", 1, 1, 2.6, 2.6, 7 },
	["stone lion"] = { "exhibit", 1, 1, 2.8, 3, 6 },
	["mounted knight"] = { "star", 3, 2, 11, 5, 11 },
	["suit of armour"] = { "exhibit", 1, 1, 2.6, 2.6, 8 },
	["weapon rack"] = { "exhibit", 2, 1, 7, 1.4, 8 },
	["banner wall"] = { "cover", 2, 1, 7.6, 1, 10 },
	skeleton = { "star", 5, 2, 19, 7, 12 },
	["fossil slab"] = { "cover", 2, 1, 7.6, 1.6, 8 },
	["skull stand"] = { "exhibit", 1, 1, 3, 3, 5.5 },
	aircraft = { "star", 5, 4, 18, 15, 8 },
	["space capsule"] = { "exhibit", 2, 2, 6, 6, 8 },
	engine = { "exhibit", 2, 1, 6, 3, 5 },
	["info wall"] = { "cover", 2, 1, 7.6, 1, 9 },
	globe = { "star", 2, 2, 6, 6, 9 },
	["hands-on table"] = { "exhibit", 2, 1, 7, 3, 3 },
	creature = { "star", 2, 2, 5, 5, 11 },
	["legend figure"] = { "exhibit", 1, 1, 3, 3, 9 },
	tree = { "star", 2, 2, 7, 7, 12 },
	planter = { "plant", 2, 2, 7, 7, 7 },
	hedge = { "cover", 2, 1, 7.6, 2.6, 7 },
	["planting bed"] = { "plant", 3, 1, 11, 3, 3.5 },
	["potting bench"] = { "furniture", 2, 1, 7, 2.4, 3.4 },
	-- Visitors
	["info desk"] = { "furniture", 2, 2, 7, 7, 3.4 },
	counter = { "furniture", 2, 1, 7, 2.4, 3.4 },
	["coat rack"] = { "cover", 2, 1, 7, 2, 6.5 },
	till = { "furniture", 2, 1, 7, 3, 3.6 },
	["display table"] = { "furniture", 1, 1, 3.2, 3.2, 3 },
	["gift shelf"] = { "cover", 2, 1, 7, 2, 7 },
	["dining table"] = { "furniture", 2, 2, 7, 7, 3 },
	["serving counter"] = { "furniture", 2, 1, 7, 2.6, 3.8 },
	["vending machine"] = { "machine", 1, 1, 3.4, 2.8, 7 },
	stage = { "star", 5, 2, 19, 7.5, 2.4 },
	["seat row"] = { "furniture", 3, 1, 11, 2.6, 3.4 },
	projector = { "star", 2, 2, 5, 5, 8 },
	bookcase = { "cover", 2, 1, 7, 2, 9 },
	["reading table"] = { "furniture", 2, 1, 7, 3, 3 },
	["toilet stall"] = { "hide", 1, 1, 3, 3, 7 },
	["row of stalls"] = { "hide", 3, 1, 11, 3, 7 },
	sinks = { "machine", 2, 1, 7, 2, 3.4 },
	-- Staff
	stove = { "machine", 2, 1, 7, 2.8, 3.6 },
	fridge = { "machine", 1, 1, 3.4, 2.8, 8 },
	["prep table"] = { "furniture", 2, 1, 7, 3, 3.4 },
	["kitchen rack"] = { "cover", 2, 1, 7, 2, 7 },
	desk = { "furniture", 2, 1, 6, 3, 3 },
	partition = { "cover", 2, 1, 7.6, 0.8, 6.5 },
	["filing cabinet"] = { "storage", 1, 1, 3, 2.6, 4 },
	workbench = { "furniture", 2, 1, 7, 3, 3.4 },
	easel = { "exhibit", 1, 1, 3, 2.4, 7 },
	["tool shelf"] = { "cover", 2, 1, 7, 2, 7 },
	["specimen shelf"] = { "cover", 2, 1, 7, 2, 8 },
	["specimen tank"] = { "exhibit", 1, 1, 3, 3, 7 },
	["exam table"] = { "furniture", 2, 1, 7, 3, 3.2 },
	["archive shelf"] = { "cover", 2, 1, 7.6, 2.4, 9 },
	["monitor wall"] = { "machine", 2, 1, 7, 2, 7 },
	locker = { "hide", 1, 1, 3, 2.6, 7 },
	console = { "machine", 2, 1, 7, 3, 3.6 },
	-- Stores
	["pallet rack"] = { "cover", 3, 1, 11.4, 3, 12 },
	crate = { "storage", 1, 1, 3, 3, 3 },
	["crate stack"] = { "cover", 2, 2, 7, 7, 8 },
	forklift = { "machine", 2, 1, 7, 3, 7 },
	pallet = { "storage", 1, 1, 3.4, 3.4, 1.5 },
	boiler = { "star", 2, 2, 6.5, 6.5, 13 },
	["pipe rack"] = { "cover", 2, 1, 7.6, 2, 7 },
	["control panel"] = { "machine", 2, 1, 6, 1.4, 7 },
	["water tank"] = { "machine", 2, 2, 6, 6, 9 },
	["art rack"] = { "cover", 2, 1, 7.6, 2.6, 10 },
	safe = { "storage", 1, 1, 3.2, 2.8, 5 },
}

export type PropKind = { role: string, tiles: { number }, parts: { { any } } }

local PropKinds = { Roles = ROLES, Named = {} :: { [string]: PropKind } }

for kind, k in KINDS do
	-- A stud less than its tiles at most, to clear a wall on either side.
	local wide, deep = math.min(k[4], k[2] * TILE - 2), math.min(k[5], k[3] * TILE - WALL_ROOM)
	PropKinds.Named[kind] = { role = k[1], tiles = { k[2], k[3] }, parts = { { wide, deep, 0, k[6], ROLES[k[1]] } } }
end

return PropKinds
