--!strict
--!native
--[[
	PaintGrid: where paintings could hang: each wall's face cut into cells a tile
	big, and those shared out into slots of random sizes.

	  PaintGrid.Of(L, drawn) -> { slots, cells }
	    for a layout with .walls and, once they are known, .examples and .lights:
	    tall things standing by a wall have no slots behind them, and lamps that
	    hang close to one have none next to them.
	      slots  { room, o, u, n, a0, a1, y0, y1, w, h }, studs: from a0 to a1 along
	             u from the point o, y0 to y1 up, on the face that looks towards
	             n. w, h: its size in cells; hue, 0 to 1, to draw it in
	      cells  every cell, as slots; only when it is to be drawn (the level viewer)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Rng = require(script.Parent.Rng)

export type Slot = {
	room: string,
	o: { number },
	u: { number },
	n: { number },
	a0: number,
	a1: number,
	y0: number,
	y1: number,
	w: number,
	h: number,
	hue: number,
}
type Face = { room: string, floor: number, o: { number }, u: { number }, n: { number } }
type Thing = { x: number, z: number, w: number, d: number }
type Hanging = { x: number, z: number, w: number, d: number, y0: number, y1: number }

local HALF = 0.5 -- studs: half a wall's thickness
local BEFORE = 1.5 -- tiles: a thing further from the wall than this hides nothing on it
local DEEP = 0.8 -- studs: how far a painting in its frame comes out, and a little air
local PRIME = 2147483647
local BOTTOM, TOP_EDGE = GridConfig.PaintingBottom, GridConfig.PaintingTopEdge

local key = Lists.Key
local PaintGrid = {}

local hypot = Lists.Hypot

-- Does a piece of wall fill these heights? And does it reach into them at all?
local function covers(piece: any, y0: number, y1: number): boolean
	return piece ~= nil and piece.bottom <= y0 and piece.top >= y1
end

local function touches(piece: any, y0: number, y1: number): boolean
	return piece ~= nil and piece.bottom < y1 and piece.top > y0
end

-- Things standing about that are taller than a painting hangs low, by room.
local function tallThings(L: any): { [string]: { Thing } }
	local tall: { [string]: { Thing } } = {}
	local function add(room: string, x: number, z: number, w: number, d: number)
		tall[room] = tall[room] or {}
		table.insert(tall[room], { x = x, z = z, w = w, d = d })
	end
	for _, prop in L.examples or {} do
		local across, deep = 0, 0
		for _, part in PropKinds.Named[prop.kind].parts do
			if part[4] > BOTTOM then
				across, deep = math.max(across, part[1] / 2), math.max(deep, part[2] / 2)
			end
		end
		if across > 0 then
			add(prop.room, prop.x, prop.z, if prop.turned then deep else across, if prop.turned then across else deep)
		end
	end
	for _, lamp in L.lights or {} do
		if lamp.tile then
			add(lamp.room, lamp.x, lamp.z, 1, 1)
		end
	end
	return tall
end

-- The parts of the lamps that hang, by room.
local function hangingParts(L: any): { [string]: { Hanging } }
	local hanging: { [string]: { Hanging } } = {}
	for _, lamp in L.lights or {} do
		if lamp.tile then
			continue
		end
		local fixture = Fixtures.Kinds[lamp.kind]
		hanging[lamp.room] = hanging[lamp.room] or {}
		for _, part in fixture.parts do
			local size, ring = part[1], part[5] or fixture.ring
			local w, d
			if type(size) == "table" then
				w, d = size[if lamp.turned then 2 else 1] / 2, size[if lamp.turned then 1 else 2] / 2
			else
				w = size + (if ring then ring[2] else 0)
				d = w
			end
			table.insert(
				hanging[lamp.room],
				{ x = lamp.x, z = lamp.z, w = w, d = d, y0 = lamp.y + part[2], y1 = lamp.y + part[3] }
			)
		end
	end
	return hanging
end

function PaintGrid.Of(L: any, drawn: boolean?): { slots: { Slot }, cells: { any } }
	local T, walls = L.tile, L.walls
	local tall, hanging = tallThings(L), hangingParts(L)
	local slots: { Slot }, cells: { any } = {}, {}
	local spaces: { [string]: any }, hangs: { [string]: boolean } = {}, {}
	for _, s in L.spaces do
		spaces[s.name] = s
		hangs[s.name] = not table.find(GridConfig.PaintingNone, s.name)
			and (
				s.kind ~= "Corridor"
				or math.max(s.box[2] - s.box[1], s.box[4] - s.box[3]) * T >= GridConfig.PaintingMinCorridor
			)
	end

	-- Is something tall before this face, from a0 to a1 studs along it?
	local function hidden(face: Face, a0: number, a1: number): boolean
		local o, u, n = face.o, face.u, face.n
		for _, t in tall[face.room] or {} do
			local dx, dz = t.x - o[1], t.z - o[2]
			local along, out = dx * u[1] + dz * u[2], dx * n[1] + dz * n[2]
			local wide = math.abs(u[1]) * t.w + math.abs(u[2]) * t.d
			local deep = math.abs(n[1]) * t.w + math.abs(n[2]) * t.d
			if out > 0 and out - deep < BEFORE * T and along + wide > a0 and along - wide < a1 then
				return true
			end
		end
		return false
	end

	-- Does a lamp hang so close to this face that a painting from y0 to y1 would touch it?
	local function lampAt(face: Face, a0: number, a1: number, y0: number, y1: number): boolean
		local o, u, n = face.o, face.u, face.n
		for _, t in hanging[face.room] or {} do
			if t.y0 >= y1 or t.y1 <= y0 then
				continue
			end
			local dx, dz = t.x - o[1], t.z - o[2]
			local along, out = dx * u[1] + dz * u[2], dx * n[1] + dz * n[2]
			local wide = math.abs(u[1]) * t.w + math.abs(u[2]) * t.d
			local deep = math.abs(n[1]) * t.w + math.abs(n[2]) * t.d
			if out > 0 and out - deep < DEEP and along + wide > a0 and along - wide < a1 then
				return true
			end
		end
		return false
	end

	-- Shares one face's cells out into slots of random sizes.
	-- cell(r, k): is it on the face? runs(r, k): does the face run on past the start of column k?
	local function fill(
		face: Face,
		columns: { number },
		cell: (r: number, k: number) -> boolean,
		runs: (r: number, k: number) -> boolean,
		seed: number
	)
		-- Rows of cells inside the band and under the ceiling.
		local s, floor = spaces[face.room], face.floor
		local r0 = math.ceil((floor + BOTTOM) / T)
		local r1 = math.floor(math.min(floor + TOP_EDGE, s.top or s.height) / T) - 1
		local used: { [number]: boolean } = {}
		local function free(r: number, k: number, w: number, h: number): boolean
			if r + h - 1 > r1 then
				return false
			end
			for rr = r, r + h - 1 do
				for kk = k, k + w - 1 do
					if not cell(rr, kk) or used[key(rr, kk)] or kk < k + w - 1 and not runs(rr, kk + 1) then
						return false
					end
				end
			end
			return true
		end
		for n = 1, #face.room do
			seed = (seed * 31 + string.byte(face.room, n)) % PRIME
		end
		local random = Rng.Small(seed)
		for r = r0, r1 do
			for _, k in columns do
				if not cell(r, k) then
					continue
				end
				if drawn then
					table.insert(cells, {
						room = face.room,
						o = face.o,
						u = face.u,
						n = face.n,
						a0 = k * T + (if runs(r, k) then 0 else HALF),
						a1 = (k + 1) * T - (if runs(r, k + 1) then 0 else HALF),
						y0 = r * T,
						y1 = (r + 1) * T,
					})
				end
				if used[key(r, k)] then
					continue
				end
				-- A random size, shrunk to the biggest that fits (1 x 1 always does).
				local wantW = 1 + math.floor(random() * GridConfig.PaintingMaxWide)
				local wantH = 1 + math.floor(random() * GridConfig.PaintingMaxHigh)
				local w, h = 1, 1
				for hh = wantH, 1, -1 do
					for ww = wantW, 1, -1 do
						if ww * hh > w * h and free(r, k, ww, hh) then
							w, h = ww, hh
						end
					end
				end
				local a0, a1 = -math.huge, math.huge
				for rr = r, r + h - 1 do
					for kk = k, k + w - 1 do
						used[key(rr, kk)] = true
					end
					a0 = math.max(a0, k * T + (if runs(rr, k) then 0 else HALF))
					a1 = math.min(a1, (k + w) * T - (if runs(rr, k + w) then 0 else HALF))
				end
				local gap = GridConfig.PaintingGap
				table.insert(slots, {
					room = face.room,
					o = face.o,
					u = face.u,
					n = face.n,
					a0 = a0 + gap,
					a1 = a1 - gap,
					y0 = r * T + gap,
					y1 = (r + h) * T - gap,
					w = w,
					h = h,
					hue = random(),
				})
			end
		end
	end

	-- Each room's faces on the grid: the walls it stands beside, by grid line, side and floor.
	local faces: { any } = {}
	local known: { [string]: { [number]: { any } } } = {}
	for _, e in walls.edges do
		local x = e.axis == "x"
		local line, k = if x then e.j else e.i, if x then e.i else e.j
		for way = 1, 2 do
			local room, floor = if way == 1 then e.p else e.q, e.floors[way]
			if not room or not hangs[room] or not floor then
				continue -- none on stairs
			end
			known[room] = known[room] or {}
			local at = key(line, if x then way else way + 2)
			local here = known[room][at]
			if not here then
				here = {}
				known[room][at] = here
			end
			local face
			for _, f in here do
				face = if f.floor == floor then f else face
			end
			if not face then
				face = { room = room, floor = floor, x = x, line = line, side = way * 2 - 3, columns = {}, edges = {} }
				table.insert(here, face)
				table.insert(faces, face)
			end
			table.insert(face.columns, k)
			face.edges[k] = e
		end
	end
	local edgeAt, postAt = walls.edgeAt, walls.postAt
	for _, f in faces do
		Pace.Rest()
		local line, side, x, edges = f.line, f.side, f.x, f.edges
		local c = line * T + side * HALF
		local face: Face = {
			room = f.room,
			floor = f.floor,
			o = if x then { 0, c } else { c, 0 },
			u = if x then { 1, 0 } else { 0, 1 },
			n = if x then { 0, side } else { side, 0 },
		}
		table.sort(f.columns)
		-- Clear of windows and of tall things.
		local open: { [number]: boolean } = {}
		for _, k in f.columns do
			open[k] = not edges[k].hole and not hidden(face, k * T, (k + 1) * T)
		end
		local function cell(r: number, k: number): boolean
			return open[k] == true
				and covers(edges[k], r * T, (r + 1) * T)
				and not lampAt(face, k * T, (k + 1) * T, r * T, (r + 1) * T)
		end
		-- Past grid point k: a post in the wall, and no wall coming out of it into the room?
		local out = if side > 0 then line else line - 1
		local function runs(r: number, k: number): boolean
			local post = postAt[if x then key(k, line) else key(line, k)]
			return covers(post, r * T, (r + 1) * T)
				and not post.round
				and not touches(if x then edgeAt.z[key(k, out)] else edgeAt.x[key(out, k)], r * T, (r + 1) * T)
		end
		fill(
			face,
			f.columns,
			cell,
			runs,
			GridConfig.PaintingSeed * 7919 + (if x then 1 else 2) * 131 + side * 17 + math.floor(c * 2) * 101
		)
	end

	-- The angled ones have no grid lines: as many whole cells as fit clear of both ends, centred.
	for _, s in walls.slants do
		Pace.Rest()
		local a, dx, dz = s.a, s.b[1] - s.a[1], s.b[2] - s.a[2]
		local long = hypot(dx, dz) * T
		local u = { dx * T / long, dz * T / long }
		local count = math.floor((long - 2 * HALF) / T)
		local start = (long - count * T) / 2
		for way = 1, 2 do
			local room, floor, side = if way == 1 then s.left else s.right, s.floors[way], 3 - way * 2
			if not room or not hangs[room] or not floor then
				continue
			end
			local n = { u[2] * side, -u[1] * side }
			local face: Face = {
				room = room,
				floor = floor,
				o = { a[1] * T + u[1] * start + n[1] * HALF, a[2] * T + u[2] * start + n[2] * HALF },
				u = u,
				n = n,
			}
			local columns, open = {}, {} :: { [number]: boolean }
			for k = 0, count - 1 do
				local cut = hidden(face, k * T, (k + 1) * T)
				for _, hole in s.holes or {} do
					cut = cut or hole.from < start + (k + 1) * T and hole.to > start + k * T
				end
				if not cut then
					table.insert(columns, k)
					open[k] = true
				end
			end
			fill(face, columns, function(r, k)
				return open[k] == true and not lampAt(face, k * T, (k + 1) * T, r * T, (r + 1) * T)
			end, function()
				return true
			end, GridConfig.PaintingSeed * 7919 + a[1] * 131 + a[2] * 17 + side)
		end
	end
	return { slots = slots, cells = cells }
end

return PaintGrid
