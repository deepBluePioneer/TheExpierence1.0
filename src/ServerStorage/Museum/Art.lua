--!strict
--!native
--[[
	Art: hangs the paintings, each once, whole and in proportion, framed
	(Frames), in the slots of the painting grid (PaintGrid).

	  Art.Hang(L, art) -> { { art, frame, room, o, u, n, a0, a1, y0, y1, rail, bar } }
	    L    a layout with .walls, .examples and .lights
	    art  { { id, set, title, artist, aspect (its width by its height) } }
	    What hangs, studs: the outside of its frame goes from a0 to a1 along u from
	    the point o on the wall's face, and from y0 to y1 up; n is the way it looks.
	      art, frame  the artwork, and its frame's design (Frames.For)
	      rail        how wide the frame is; bar: with its liner. The picture is
	                  what is left inside it, Frames.Off out from the wall
	    A crest stands above y1, by Frames.Crest times rail.
]]

local Frames = require(script.Parent.Frames)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PaintGrid = require(script.Parent.PaintGrid)
local Rng = require(script.Parent.Rng)
local Sizes = require(script.Parent.Sizes)

export type Artwork = { id: string, set: string, title: string, artist: string, aspect: number, picture: number? }
export type Hung = {
	art: Artwork,
	frame: Frames.Design,
	room: string,
	o: { number },
	u: { number },
	n: { number },
	a0: number,
	a1: number,
	y0: number,
	y1: number,
	rail: number,
	bar: number,
}

-- Where each set of art hangs: in the first of these rooms the level has, and what doesn't fit there
-- in the next. Without any of them, or room in them, in the corridors.
-- stylua: ignore
local HOMES: { [string]: { string } } = {
	OldMasters = { "GreatHall", "Library" }, Portraits = { "Lobby", "GreatHall", "Offices" }, Landscapes = { "Atrium", "Lobby" },
	Nature = { "HallOfFossils", "SpecimenRoom", "DiscoveryRoom" }, Medieval = { "ArmsArmour" },
	EastAsian = { "EastAsianGallery" }, Hiroshige = { "EastAsianGallery" },
	Greek = { "GreekRooms" }, Egyptian = { "EgyptianHall" }, Assyrian = { "AssyrianRooms" }, Flight = { "FlightHall" },
	Waterfront = { "Warehouse", "LoadingDock" }, StillLife = { "Offices", "Cafeteria" },
	Monet = { "SculptureGarden", "Cafeteria" }, VanGogh = { "Cafeteria", "Theater" }, Cezanne = { "Library", "RestorationLab" },
	Homer = { "Theater", "StorageVault" }, Cats = { "DiscoveryRoom", "GiftShop" }, Turner = { "StorageVault" },
}
local FILL = 0.6 -- the share of a room's painting slots used at most
-- Studs:
local MOST, LEAST = 12, 4.5 -- a frame's longest and shortest long side
local EYE = 7 -- the best height for its middle
local CORNER = 1 -- between frames that meet in a corner
local APART = 16 -- further from the other paintings than this is no better

local CREST = Frames.Crest
local Art = {}

-- The slots of each room that are big enough, clear of the cornice and the door frames.
local function freeSlots(L: any, spaces: { [string]: any }): { [string]: { PaintGrid.Slot } }
	local T, free = L.tile, {} :: { [string]: { PaintGrid.Slot } }
	for _, slot in PaintGrid.Of(L).slots do
		Pace.Rest()
		local s, o, u, n = spaces[slot.room], slot.o, slot.u, slot.n
		slot.y1 = math.min(slot.y1, (s.top or s.height) - Sizes.CorniceRoom)
		for _, door in L.openings do
			local x = door.axis == "x"
			-- The doorway's ends, from o.
			local px, pz = (if x then door.s0 else door.line) * T - o[1], (if x then door.line else door.s0) * T - o[2]
			local qx, qz = (if x then door.s1 else door.line) * T - o[1], (if x then door.line else door.s1) * T - o[2]
			if math.abs(px * n[1] + pz * n[2] + 0.5) > 0.1 or math.abs(qx * n[1] + qz * n[2] + 0.5) > 0.1 then
				-- On another wall: clear of the frame where the two walls meet. from, to: the part of this one beside the doorway.
				local from, to = slot.a0, slot.a1
				local along = if x then 1 else 2
				for k = 1, 2 do
					local first, last = door.line, door.line
					if k == along then
						first, last = math.min(door.s0, door.s1), math.max(door.s0, door.s1)
					end
					local low, high = first * T - Sizes.DoorSide, last * T + Sizes.DoorSide
					if math.abs(u[k]) < 1e-6 then
						if o[k] <= low or o[k] >= high then
							to = -math.huge
						end
						continue
					end
					local a, b = (low - o[k]) / u[k], (high - o[k]) / u[k]
					from = math.max(from, math.min(a, b))
					to = math.min(to, math.max(a, b))
				end
				if from >= to then
					continue
				end
				if from - slot.a0 > slot.a1 - to then
					slot.a1 = from
				else
					slot.a0 = to
				end
				continue
			end
			local p, q = px * u[1] + pz * u[2], qx * u[1] + qz * u[2]
			if math.min(p, q) > slot.a0 then
				slot.a1 = math.min(slot.a1, math.min(p, q) - Sizes.DoorRoom)
			else
				slot.a0 = math.max(slot.a0, math.max(p, q) + Sizes.DoorRoom)
			end
		end
		if slot.a1 - slot.a0 > 1 then
			free[slot.room] = free[slot.room] or {}
			table.insert(free[slot.room], slot)
		end
	end
	Pace.Rest()
	-- Two frames in a corner don't meet.
	for _, slots in free do
		for _, slot in slots do
			for _, other in slots do
				local o, u, n = other.o, other.u, other.n
				if math.abs(n[1] * slot.n[1] + n[2] * slot.n[2]) > 0.98 then
					continue
				end
				local function clear(at: number): number -- how far this end of the slot must move
					local x, z = slot.o[1] + slot.u[1] * at - o[1], slot.o[2] + slot.u[2] * at - o[2]
					local off, along = x * n[1] + z * n[2], x * u[1] + z * u[2]
					local meets = off > -0.1
						and off < CORNER
						and along > other.a0 - CORNER
						and along < other.a1 + CORNER
					return if meets then CORNER - off else 0
				end
				slot.a0 += clear(slot.a0)
				slot.a1 -= clear(slot.a1)
			end
		end
	end
	return free
end

function Art.Hang(L: any, art: { Artwork }): { Hung }
	local spaces: { [string]: any }, corridors: { string } = {}, {}
	for _, s in L.spaces do
		spaces[s.name] = s
		if s.kind == "Corridor" then
			table.insert(corridors, s.name)
		end
	end
	local free = freeSlots(L, spaces)
	local left: { [string]: number } = {}
	for room, slots in free do
		left[room] = math.floor(#slots * FILL)
	end
	local random = Rng.Small((L.seed or 0) + 1)
	local frames = Frames.For(art)
	local inRoom: { [string]: { { number } } } = {} -- the middles of what hangs there
	local hung: { Hung } = {}

	-- The biggest frame round a picture of this shape in a slot -> its width, height, rail and bar, and how far its crest rises
	local function fit(slot: PaintGrid.Slot, piece: Artwork): (number, number, number, number, number)
		local design, aspect = frames[piece.id], piece.aspect
		local lined = if design.liner then 1 + design.lining else 1
		local crest = if design.crest then CREST else 0
		local rail, w = 0.3, 0
		for k = 1, 5 do
			local bar = rail * lined
			w = math.min(
				slot.a1 - slot.a0 - 2 * bar,
				(slot.y1 - slot.y0 - 2 * bar - crest * rail) * aspect,
				MOST * math.min(1, aspect) - 2 * bar
			)
			if k < 5 then
				rail = math.max(0.22, math.min(0.9, math.min(w, w / aspect) * 0.08 * design.wide))
			end
		end
		local bar = rail * lined
		return w + 2 * bar, w / aspect + 2 * bar, rail, bar, crest * rail
	end

	local function hang(piece: Artwork, rooms: { string }): boolean
		local best: PaintGrid.Slot?, bestScore = nil, 0
		for _, room in rooms do
			if (left[room] or 0) <= 0 then
				continue
			end
			local others, floor = inRoom[room] or {}, spaces[room].floor
			for _, slot in free[room] do
				local w, h = fit(slot, piece)
				if math.max(w, h) < LEAST then
					continue
				end
				-- Big, filling its slot, near eye height and away from the rest, with some chance.
				local mid = (slot.a0 + slot.a1) / 2
				local x, y, z = slot.o[1] + slot.u[1] * mid, (slot.y0 + slot.y1) / 2, slot.o[2] + slot.u[2] * mid
				local near = APART
				for _, p in others do
					local dx, dy, dz = p[1] - x, p[2] - y, p[3] - z
					near = math.min(near, math.sqrt(dx * dx + dy * dy + dz * dz))
				end
				local score = math.sqrt(w * h)
					* math.sqrt(w * h / ((slot.a1 - slot.a0) * (slot.y1 - slot.y0)))
					* (0.4 + 0.6 * near / APART)
					* (1 - 0.05 * math.abs(y - floor - EYE))
					* (0.8 + 0.4 * random())
				if not best or score > bestScore then
					best, bestScore = slot, score
				end
			end
		end
		if not best then
			return false
		end
		local slot: PaintGrid.Slot = best
		local room, w, h, rail, bar, crest = slot.room, fit(slot, piece)
		local mid, y = (slot.a0 + slot.a1) / 2, (slot.y0 + slot.y1) / 2
		table.remove(free[room], table.find(free[room], slot))
		left[room] -= 1
		inRoom[room] = inRoom[room] or {}
		table.insert(inRoom[room], { slot.o[1] + slot.u[1] * mid, y, slot.o[2] + slot.u[2] * mid })
		table.insert(hung, {
			art = piece,
			frame = frames[piece.id],
			room = room,
			o = slot.o,
			u = slot.u,
			n = slot.n,
			a0 = mid - w / 2,
			a1 = mid + w / 2,
			y0 = y - (h + crest) / 2,
			y1 = y + (h - crest) / 2,
			rail = rail,
			bar = bar,
		})
		return true
	end

	-- The hardest shapes choose first.
	local order = Lists.SortBy(table.clone(art), function(piece)
		return -math.max(piece.aspect, 1 / piece.aspect) -- no logarithm: its last digit differs between machines
	end)
	for _, piece in order do
		Pace.Rest()
		local done = false
		for _, room in HOMES[piece.set] or {} do
			done = done or hang(piece, { room })
		end
		if not done then
			hang(piece, corridors)
		end
	end
	return hung
end

return Art
