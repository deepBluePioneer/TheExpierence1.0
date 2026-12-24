--!strict
--!native
--[[
	Plan: a museum's rooms and corridors on the tile grid, from a seed: the same
	seed always gives the same plan, here and in the level viewer (steps
	1 to 8 of tools/level-viewer/GENERATION_RULES.md).

	1. The Front Hall (Lobby) with the lift on its south, then the Great Court
	   (Atrium) north of it, beside it, or beyond a first gallery.
	2. A mix of the other rooms (Rooms.lua), each in a random size and shape, is
	   put at the end of a short corridor off a wall of a room already placed. Of
	   many tries the most compact wins.
	3. Extra corridors join rooms far apart by foot, first the ones with a single
	   exit, so a chase has loops and no dead ends.
	A few whole layouts are tried and the best one kept: no dead ends, then no
	room that is the only way into part of the museum, then the most compact.

	  Plan.Make(seed, count) -> { Seed, Rooms, Spaces, Cuts, Links }, in the shape
	    of Shared/GridLevel/GridLayout, as the viewer's drafts have it too:
	    Spaces  { name, kind, x0, x1, z0, z1 (tiles), height (studs), circle, inside }
	    Cuts    { name, x0, x1, z0, z1 }: a box of tiles missing from a space
	    Links   { a, b, width, height, side }: a door between two spaces
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Rng = require(script.Parent.Rng)
local Rooms = require(script.Parent.Rooms)
local Shapes = require(script.Parent.Shapes)

type Box = Shapes.Box
type Point = { number }
type Room = { name: string, w: number, d: number, cuts: { Box }, height: number, drum: number? }
type Shaped = { box: Box, cuts: { Box }, parts: { Box } } -- a curved corridor

export type Space = {
	name: string,
	kind: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	height: number,
	circle: { cx: number, cz: number, radius: number }?,
	inside: string?,
}
export type Cut = { name: string, x0: number, x1: number, z0: number, z1: number }
export type Link = { a: string, b: string, width: number?, height: number?, side: string? }
export type Made = {
	Seed: number?,
	Rooms: number?,
	Spaces: { Space },
	Cuts: { Cut }?,
	Links: { Link },
	Floors: { [string]: number }?, -- studs, in a draft: rooms not at 0
}
local CORRIDOR = 4 -- tiles wide; room sizes are even so it centres on their walls
local HALF = CORRIDOR // 2
local CORRIDOR_HEIGHT, DRUM_HEIGHT, LIFT_HEIGHT = 24, 28, 16 -- studs
local ATTEMPTS = 25
local JOG = 4 -- tiles: the shortest sidestep a Z corridor makes (less looks like a kink)
local SIDES = { "N", "S", "W", "E" }
local OPPOSITE = { N = "S", S = "N", W = "E", E = "W" }
local EDGE = { W = 1, E = 2, N = 3, S = 4 } -- where a side is in a box
local UPRIGHT = { N = true, S = true, W = false, E = false }
local LOW = { N = true, W = true, S = false, E = false } -- the sides at a box's low end

local key, of = Lists.Key, Lists.Of

local function dist(p: Point, q: Point): number
	local x, z = p[1] - q[1], p[2] - q[2]
	return math.sqrt(x * x + z * z)
end

local function lengthOf(points: { Point }): number
	local sum = 0
	for n = 2, #points do
		sum += dist(points[n - 1], points[n])
	end
	return sum
end

local function ordered(a: number, b: number): (number, number)
	return math.min(a, b), math.max(a, b)
end

-- The rooms of this level besides the Lobby and the Atrium, in the order they are placed.
local function pickRooms(rng: any, count: number): { string }
	local left = count - 2
	local share = left / (Rooms.Most - 2)
	local front = rng:Sample(Rooms.In.front, Lists.RoundEven(share * #Rooms.In.front))
	local staff = rng:Sample(Rooms.In.staff, Lists.RoundEven(share * #Rooms.In.staff))
	local names = rng:Sample(Rooms.In.gallery, left - #front - #staff)
	local kitchen = table.find(front, "Kitchen")
	if kitchen then -- it comes with a cafeteria, placed after it
		table.remove(front, kitchen)
		table.insert(front, if table.find(front, "Cafeteria") then "Kitchen" else "Cafeteria")
	end
	return Lists.Add(Lists.Add(front, names), staff)
end

-- The biggest round room that fits in the middle of the court with room to walk round it.
local function drumRadius(mask: Shapes.Mask): number
	local a, b = #mask[1] / 2, #mask / 2
	local nearest = math.huge
	for z, row in mask do
		for x, solid in row do
			if not solid then
				nearest = math.min(nearest, dist({ x - 0.5, z - 0.5 }, { a, b }))
			end
		end
	end
	if nearest == math.huge then
		nearest = math.min(a, b)
	end
	return math.floor(math.min(nearest - Shapes.Arm, math.min(a, b) - 8))
end

local function makeRoom(rng: any, name: string): Room
	local spec = Rooms.Named[name]
	while true do
		local w = rng:Even(spec.Wide[1], spec.Wide[2])
		local d = rng:Even(spec.Deep[1], spec.Deep[2])
		local shape = rng:Choice(spec.Shapes)
		if shape == "round" or shape == "quatrefoil" then
			w = if name == "Atrium" then math.min(w, d) else math.min(math.max(w, d), 26)
			d = w
		end
		-- The Lobby stays upright (the lift is on its south); the others may be turned a quarter.
		local turned = name ~= "Lobby" and name ~= "Atrium" and rng:Random() < 0.5
		local mask = Shapes.Mask(rng, shape, w, d)
		if not mask then
			continue
		end
		if turned then
			mask = Shapes.Turned(mask)
			w, d = d, w
		end
		local room: Room = {
			name = name,
			w = w,
			d = d,
			cuts = Shapes.Cuts(mask),
			height = math.max(16, spec.Height + rng:Choice({ -4, 0, 0, 4, 8 })),
		}
		if name == "Atrium" then
			local drum = drumRadius(mask)
			if drum < 7 then
				continue
			end
			room.drum = drum
		end
		return room
	end
end

-- side -> where along that side (from the room's corner) a corridor's middle meets it.
local function ports(room: Room): { [string]: number }
	local found = {}
	for _, side in SIDES do
		local upright = UPRIGHT[side]
		local length = if upright then room.w else room.d
		local gone = {}
		for _, cut in room.cuts do
			local touches = if side == "N"
				then cut[3] == 0
				elseif side == "S" then cut[4] == room.d
				elseif side == "W" then cut[1] == 0
				else cut[2] == room.w
			if touches then
				for t = cut[if upright then 1 else 3], cut[if upright then 2 else 4] - 1 do
					gone[t] = true
				end
			end
		end
		local run, from = 0, 0
		local start: number? = nil
		for t = 0, length do
			if t < length and not gone[t] then
				start = start or t
			elseif start then
				if t - start > run then
					run, from = t - start, start
				end
				start = nil
			end
		end
		if run >= CORRIDOR then -- an odd stretch, only in a shaped room, puts it half a tile off the middle
			found[side] = from + run // 2
		end
	end
	return found
end

-- Points every quarter tile or so along a corridor's middle, its corners rounded to a radius.
local function sample(points: { Point }, radius: number): { Point }
	local line: { Point } = {}
	local function straight(p: Point, q: Point)
		local n = math.max(1, math.floor(dist(p, q) * 4))
		for i = 0, n do
			table.insert(line, { p[1] + (q[1] - p[1]) * i / n, p[2] + (q[2] - p[2]) * i / n })
		end
	end
	local at, last = points[1], #points
	for i = 2, last - 1 do
		local p, corner, q = points[i - 1], points[i], points[i + 1]
		local into, out = dist(p, corner), dist(corner, q)
		-- A leg between two corners is shared by both bends.
		local bend = math.min(radius, into / (if i == 2 then 1 else 2), out / (if i == last - 1 then 1 else 2))
		local ux, uz = (corner[1] - p[1]) / into, (corner[2] - p[2]) / into
		local vx, vz = (q[1] - corner[1]) / out, (q[2] - corner[2]) / out
		local sx, sz = corner[1] - ux * bend, corner[2] - uz * bend
		straight(at, { sx, sz })
		local n = math.max(1, math.floor(bend * 8))
		for k = 0, n do
			local t = math.pi / 2 * k / n
			local s, c = math.sin(t), 1 - math.cos(t)
			table.insert(line, { sx + bend * (ux * s + vx * c), sz + bend * (uz * s + vz * c) })
		end
		at = { corner[1] + vx * bend, corner[2] + vz * bend }
	end
	straight(at, points[last])
	return line
end

-- The tiles, from a point's own, that a corridor `wide` tiles to each side covers there (x, z: eighths of a tile).
local stamps: { [number]: { Point } } = {}
local function stamp(x: number, z: number, wide: number): { Point }
	local name = x * 1024 + z * 32 + wide
	local kept = stamps[name]
	if kept then
		return kept
	end
	local made = {}
	for u = -5, 5 do
		for v = -5, 5 do
			local a, b = u + 0.5 - x / 8, v + 0.5 - z / 8
			-- And always a 3 x 3 block, so nothing pinches where it runs diagonally.
			if a * a + b * b <= wide * wide + 0.01 or math.max(math.abs(a), math.abs(b)) <= 1.75 then
				table.insert(made, { u, v })
			end
		end
	end
	stamps[name] = made
	return made
end

-- An S from start to end, or for two facing points a bow `bow` tiles deep. It leaves both ends straight.
local function swing(from: Point, to: Point, upright: boolean, bow: number): { Point }
	local along, across = if upright then 2 else 1, if upright then 1 else 2
	local length, jog, line = to[along] - from[along], to[across] - from[across], {}
	local n = math.floor(math.abs(length) + math.abs(jog) + math.abs(bow)) * 6
	for i = 0, n do
		local t = i / n
		local point = { 0, 0 }
		point[along] = from[along] + length * t
		point[across] = from[across] + jog * (1 - math.cos(math.pi * t)) / 2 + bow * (1 - math.cos(2 * math.pi * t)) / 2
		table.insert(line, point)
	end
	return line
end

local function apart(a: Box, b: Box, gap: number): boolean
	return a[2] + gap <= b[1] or b[2] + gap <= a[1] or a[4] + gap <= b[3] or b[4] + gap <= a[3]
end

local Museum = {}
Museum.__index = Museum

local function newMuseum(rng: any): any
	return setmetatable({
		rng = rng,
		names = {}, -- rooms, in order
		rooms = {},
		boxes = {},
		free = {}, -- room -> side -> grid line position along it
		corridors = {},
		links = {},
		next = {}, -- room -> the rooms one corridor away, in order; and by name
		cuts = {}, -- curved corridors: their cuts,
		parts = {}, -- and the boxes their tiles fill
	}, Museum)
end

function Museum.put(self: any, room: Room, x: number, z: number)
	local name = room.name
	table.insert(self.names, name)
	self.rooms[name] = room
	self.boxes[name] = { x, x + room.w, z, z + room.d }
	local free = {}
	for side, at in ports(room) do
		free[side] = at + (if UPRIGHT[side] then x else z)
	end
	self.free[name] = free
	self.next[name] = {}
end

function Museum.clear(self: any, box: Box, a: string?, b: string?, gap: number?): boolean
	local space = gap or 1
	for name, other in self.boxes do
		if name == a or name == b or apart(box, other, space) then
			continue
		end
		local parts = self.parts[name]
		if not parts then
			return false
		end
		for _, part in parts do
			if not apart(box, part, space) then
				return false
			end
		end
	end
	return true
end

-- The grid line a room's side is on.
function Museum.edge(self: any, name: string, side: string): number
	return self.boxes[name][EDGE[side]]
end

-- The first row of tiles of a corridor off a room's free wall.
function Museum.stub(self: any, name: string, side: string): Box
	local line, mid = self:edge(name, side), self.free[name][side]
	local from = if LOW[side] then line - 1 else line
	if UPRIGHT[side] then
		return { mid - HALF, mid + HALF, from, from + 1 }
	end
	return { from, from + 1, mid - HALF, mid + HALF }
end

-- A set of tiles as a box and boxes in it: those of its tiles, or of those missing.
local function boxesOf(tiles: { [number]: boolean }, filled: boolean): (Box, { Box })
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for t in tiles do
		local x, z = of(t)
		x0, x1, z0, z1 = math.min(x0, x), math.max(x1, x + 1), math.min(z0, z), math.max(z1, z + 1)
	end
	local mask: Shapes.Mask = {}
	for z = z0, z1 - 1 do
		local row = {}
		for x = x0, x1 - 1 do
			table.insert(row, (tiles[key(x, z)] == true) ~= filled)
		end
		table.insert(mask, row)
	end
	return { x0, x1, z0, z1 }, Shapes.Cuts(mask)
end

-- A corridor along a line of points as one shaped space, or nil if it doesn't fit.
function Museum.curve(
	self: any,
	a: string,
	sideA: string,
	b: string,
	sideB: string,
	line: { Point },
	extra: string?
): Shaped?
	-- Rounded, and with a little room below: which tiles it covers mustn't hang on a last digit, which computers differ in.
	for _, p in line do
		p[1], p[2] = math.floor(p[1] * 65536 + 0.5) / 65536, math.floor(p[2] * 65536 + 0.5) / 65536
	end
	-- A cheap look along the middle first: most lines that don't fit stop here.
	for n = 17, #line - 16, 8 do
		local x, z = line[n][1], line[n][2]
		if not self:clear({ x - 1, x + 1, z - 1, z + 1 }) then
			return nil
		end
	end
	local length = lengthOf(line)
	local tiles: { [number]: boolean }, walked = {}, 0
	for n, p in line do
		if n > 1 then
			walked += dist(line[n - 1], p)
		end
		local wide = HALF + (if extra == "wide" and 4.001 < walked and walked < length - 4.001 then 1 else 0)
		local x, z = math.floor(p[1]), math.floor(p[2])
		for _, t in stamp(Lists.RoundEven(p[1] % 1 * 8), Lists.RoundEven(p[2] % 1 * 8), wide) do
			tiles[key(x + t[1], z + t[2])] = true
		end
	end
	if extra == "hall" then -- a round hall halfway
		local middle = line[#line // 2 + 1]
		local x, z = Lists.RoundEven(middle[1]), Lists.RoundEven(middle[2])
		local r = self.rng:Choice({ 5, 6, 7 })
		for tx = x - r, x + r - 1 do
			for tz = z - r, z + r - 1 do
				if (tx + 0.5 - x) ^ 2 + (tz + 0.5 - z) ^ 2 <= r * r then
					tiles[key(tx, tz)] = true
				end
			end
		end
	elseif extra == "alcoves" then -- niches 4 wide, on alternate sides
		local side = 1
		for n = 25, #line - 24, 28 do
			local p, q = line[n], line[n + 1]
			local dx, dz = math.abs(q[1] - p[1]), math.abs(q[2] - p[2])
			if dx < 0.02 or dz < 0.02 then -- only off a straight stretch
				local x, z, upright = Lists.RoundEven(p[1]), Lists.RoundEven(p[2]), dx < dz
				local near, far = ordered(side * HALF, side * (HALF + 2))
				for u = near, far - 1 do
					for v = -2, 1 do
						tiles[if upright then key(x + u, z + v) else key(x + v, z + u)] = true
					end
				end
				side = -side
			end
		end
	end
	local ends = { self:stub(a, sideA), self:stub(b, sideB) }
	for _, meets in { { a, sideA }, { b, sideB } } do
		local side = meets[2]
		local lineAt = self:edge(meets[1], side)
		for t in table.clone(tiles) do
			local x, z = of(t)
			local at = if UPRIGHT[side] then z else x
			if not (if LOW[side] then at < lineAt - 1 else at > lineAt) then
				tiles[t] = nil
			end
		end
	end
	if next(tiles) == nil then
		return nil
	end
	local whole, parts = boxesOf(tiles, true)
	for n, p in parts do
		parts[n] = { whole[1] + p[1], whole[1] + p[2], whole[3] + p[3], whole[3] + p[4] }
		if not self:clear(parts[n]) then
			return nil
		end
	end
	if not (self:clear(ends[1], a) and self:clear(ends[2], b)) then
		return nil
	end
	for _, e in ends do
		for x = e[1], e[2] - 1 do
			for z = e[3], e[4] - 1 do
				tiles[key(x, z)] = true
			end
		end
	end
	local box, cuts = boxesOf(tiles, false)
	return { box = box, cuts = cuts, parts = Lists.Add(parts, ends) }
end

-- A curved corridor along a route, with something extra if that fits; nil if no curve does.
function Museum.style(self: any, a: string, sideA: string, b: string, sideB: string, points: { Point }): Shaped?
	Pace.Rest()
	local rng, straight = self.rng, #points == 2
	local from, to = points[1], points[#points]
	local length = lengthOf(points)
	local aligned = straight and (from[1] == to[1] or from[2] == to[2])
	if aligned and length < 8 then
		return nil
	end
	local extras: { string } = {}
	if length >= 12 and rng:Random() < 0.6 then
		table.insert(extras, rng:Choice(if length >= 16 then { "hall", "alcoves", "wide" } else { "wide" }))
	end
	table.insert(extras, "")
	for _, extra in extras do
		for _ = 1, 3 do
			local line
			if straight then
				local bow = 0
				if aligned then
					local way = rng:Choice({ -1, 1 })
					bow = way * rng:Uniform(2, math.min(7, length / 3))
				end
				line = swing(from, to, UPRIGHT[sideA], bow)
			else
				line = sample(points, rng:Uniform(4, 16))
			end
			local shaped = self:curve(a, sideA, b, sideB, line, extra)
			if shaped then
				return shaped
			end
		end
	end
	return nil
end

-- door: its doors' width in tiles, or their usual one.
function Museum.join(self: any, a: string, sideA: string, b: string, sideB: string, pieces: { Box }, door: number?)
	local last = a
	for _, box in pieces do
		local name = `Corridor{#self.corridors + 1}`
		table.insert(self.corridors, name)
		self.boxes[name] = box
		table.insert(self.links, { a = last, b = name, width = door })
		last = name
	end
	table.insert(self.links, { a = last, b = b, width = door })
	self.free[a][sideA] = nil
	self.free[b][sideB] = nil
	if not table.find(self.next[a], b) then
		table.insert(self.next[a], b)
		table.insert(self.next[b], a)
	end
end

function Museum.joinCurve(self: any, a: string, sideA: string, b: string, sideB: string, shaped: Shaped)
	self:join(a, sideA, b, sideB, { shaped.box }, CORRIDOR)
	local name = self.corridors[#self.corridors]
	self.cuts[name], self.parts[name] = shaped.cuts, shaped.parts
end

-- Where a room would like to be, as the sum of its box's sides (twice its middle).
function Museum.pull(self: any, name: string): (number, number)
	local function middle(n: string): (number, number)
		local b = self.boxes[n]
		return b[1] + b[2], b[3] + b[4]
	end
	if not self.rooms.Atrium then
		return middle("Lobby")
	end
	if name == "Kitchen" then
		return middle("Cafeteria")
	end
	local zone = Rooms.Named[name].Zone
	if zone == "front" then
		return middle("Lobby")
	end
	local cx, cz = middle("Atrium")
	if zone == "staff" then -- with the first staff room, which goes across the court from the Lobby
		for _, n in self.names do
			if Rooms.Named[n].Zone == "staff" then
				return middle(n)
			end
		end
		local lx, lz = middle("Lobby")
		return 2 * cx - lx, 2 * cz - lz
	end
	return cx, cz
end

-- Puts a room at the end of a corridor off a placed one, close to the court.
function Museum.grow(self: any, room: Room, parents: { string }?, sides: string?): boolean
	Pace.Rest()
	local rng, name = self.rng, room.name
	local own = ports(room)
	local px, pz = self:pull(name)
	local spots: { { string } } = {}
	for _, n in parents or self.names do
		for _, side in SIDES do
			if self.free[n][side] and (not sides or string.find(sides, side, 1, true)) and own[OPPOSITE[side]] then
				table.insert(spots, { n, side })
			end
		end
	end
	-- Nothing goes far south of the entrance, but the court is too deep to stand beside it otherwise.
	local south = self.boxes.Lobby[4] + (if name == "Atrium" then 16 else 6)
	local swung = name ~= "Atrium" and name ~= "Kitchen" and rng:Random() < 0.45
	local best: any = nil
	for _ = 1, if #spots > 0 then 80 else 0 do
		local spot = rng:Choice(spots)
		local parent, side = spot[1], spot[2]
		local length = if swung then rng:Between(8, 12) else rng:Between(2, 7)
		local line, mid = self:edge(parent, side), self.free[parent][side]
		local offset = mid - own[OPPOSITE[side]] + (if swung then rng:Between(-8, 8) else 0)
		local far = if LOW[side] then line - length else line + length
		local low, high = ordered(line, far)
		local x, z, hall
		if UPRIGHT[side] then
			x, z = offset, if side == "N" then far - room.d else far
			hall = { mid - HALF, mid + HALF, low, high }
		else
			x, z = if side == "W" then far - room.w else far, offset
			hall = { low, high, mid - HALF, mid + HALF }
		end
		local box = { x, x + room.w, z, z + room.d }
		if box[4] > south or not self:clear(box, nil, nil, 2) or not swung and not self:clear(hall, parent) then
			continue
		end
		local cost = math.abs(box[1] + box[2] - px) + math.abs(box[3] + box[4] - pz) + rng:Random() * 40
		if not best or cost < best.cost then
			best = { cost = cost, parent = parent, side = side, x = x, z = z, hall = hall }
		end
	end
	if not best then
		return false
	end
	local parent, side = best.parent, best.side
	local other = OPPOSITE[side]
	self:put(room, best.x, best.z)
	if not swung then
		self:join(parent, side, name, other, { best.hall })
		return true
	end
	local ends = {}
	for _, meets in { { parent, side }, { name, other } } do
		local at, line = self.free[meets[1]][meets[2]], self:edge(meets[1], meets[2])
		table.insert(ends, if UPRIGHT[meets[2]] then { at, line } else { line, at })
	end
	local shaped = self:style(parent, side, name, other, ends)
	if shaped then
		self:joinCurve(parent, side, name, other, shaped)
		return true
	end
	table.remove(self.names)
	for _, held in { self.rooms, self.boxes, self.free, self.next } do
		held[name] = nil
	end
	return false
end

-- room -> corridors to walk to it from room a.
function Museum.walks(self: any, a: string): { [string]: number }
	local found, ring = { [a] = 0 }, { a }
	local n = 1
	while n <= #ring do
		local r = ring[n]
		for _, o in self.next[r] do
			if not found[o] then
				found[o] = found[r] + 1
				table.insert(ring, o)
			end
		end
		n += 1
	end
	return found
end

type Route = { points: { Point }, pieces: { Box }? }

-- Ways to join two free walls: the middle line's points, and the boxes of a square-cornered corridor (nil: only an S fits).
function Museum.routes(self: any, a: string, sa: string, b: string, sb: string): { Route }
	if not UPRIGHT[sa] and UPRIGHT[sb] then
		local found: { Route } = self:routes(b, sb, a, sa)
		for _, route in found do
			local p, q = route.points, route.pieces :: { Box }
			p[1], p[3] = p[3], p[1]
			q[1], q[2] = q[2], q[1]
		end
		return found
	end
	local ea, eb, pa, pb = self:edge(a, sa), self:edge(b, sb), self.free[a][sa], self.free[b][sb]
	local da, db = if LOW[sa] then -1 else 1, if LOW[sb] then -1 else 1
	if UPRIGHT[sa] ~= UPRIGHT[sb] then
		-- An L: a's corridor runs past the turn, b's meets its side.
		if (pb - ea) * da < HALF + 1 or (pa - eb) * db < HALF + 1 then
			return {}
		end
		local z0, z1 = ordered(ea, pb + da * HALF)
		local x0, x1 = ordered(eb, pa - db * HALF)
		return {
			{
				points = { { pa, ea }, { pa, pb }, { eb, pb } },
				pieces = { { pa - HALF, pa + HALF, z0, z1 }, { x0, x1, pb - HALF, pb + HALF } },
			},
		}
	end
	if sb ~= OPPOSITE[sa] or (eb - ea) * da < 2 then
		return {}
	end
	-- Drawn as if they ran north to south, and turned if they don't.
	local upright = UPRIGHT[sa]
	local function point(x: number, z: number): Point
		return if upright then { x, z } else { z, x }
	end
	local function piece(x0: number, x1: number, zA: number, zB: number): Box
		local z0, z1 = ordered(zA, zB)
		return if upright then { x0, x1, z0, z1 } else { z0, z1, x0, x1 }
	end
	if pa == pb then
		return { { points = { point(pa, ea), point(pb, eb) }, pieces = { piece(pa - HALF, pa + HALF, ea, eb) } } }
	end
	if math.abs(pa - pb) < CORRIDOR + JOG then -- too small a sidestep for square corners, not for an S
		if math.abs(eb - ea) >= math.max(6, math.abs(pa - pb)) then
			return { { points = { point(pa, ea), point(pb, eb) } } }
		end
		return {}
	end
	-- A Z: out of both walls, joined across at any depth between them.
	local low, high = math.min(pa, pb) + HALF, math.max(pa, pb) - HALF
	local found: { Route } = {}
	for turn = math.min(ea, eb) + HALF + 1, math.max(ea, eb) - HALF - 1 do
		table.insert(found, {
			points = { point(pa, ea), point(pa, turn), point(pb, turn), point(pb, eb) },
			pieces = {
				piece(pa - HALF, pa + HALF, ea, turn + da * HALF),
				piece(low, high, turn - HALF, turn + HALF),
				piece(pb - HALF, pb + HALF, eb, turn - da * HALF),
			},
		})
	end
	return found
end

function Museum.fits(self: any, a: string, b: string, pieces: { Box }): boolean
	for n, piece in pieces do
		if not self:clear(piece, if n == 1 then a else nil, if n == #pieces then b else nil) then
			return false
		end
	end
	return true
end

function Museum.addLoop(self: any, needDeadEnd: boolean): boolean
	local best: any = nil
	for i, a in self.names do
		local walks = self:walks(a)
		for n = i + 1, #self.names do
			local b = self.names[n]
			if table.find(self.next[a], b) or needDeadEnd and math.min(#self.next[a], #self.next[b]) > 1 then
				continue
			end
			local walk = walks[b]
			if not needDeadEnd and walk < 3 then
				continue
			end
			Pace.Rest()
			for _, sa in SIDES do
				for _, sb in SIDES do
					if not (self.free[a][sa] and self.free[b][sb]) then
						continue
					end
					for _, route in self:routes(a, sa, b, sb) do
						local length = lengthOf(route.points)
						local cost = length - 6 * walk
						if length > 60 or best and cost >= best.cost then
							continue
						end
						local shaped: Shaped? = nil
						if not route.pieces then -- only an S fits here
							shaped = self:style(a, sa, b, sb, route.points)
							if not shaped then
								continue
							end
						elseif not self:fits(a, b, route.pieces) then
							continue
						end
						best = { cost = cost, a = a, sa = sa, b = b, sb = sb, route = route, shaped = shaped }
					end
				end
			end
		end
	end
	if not best then
		return false
	end
	local a, sa, b, sb = best.a, best.sa, best.b, best.sb
	local shaped = best.shaped
	if not shaped and self.rng:Random() < 0.9 then
		shaped = self:style(a, sa, b, sb, best.route.points)
	end
	if shaped then
		self:joinCurve(a, sa, b, sb, shaped)
	else
		self:join(a, sa, b, sb, best.route.pieces)
	end
	return true
end

function Museum.deadEnds(self: any): number
	local count = 0
	for _, n in self.next do
		count += if #n < 2 then 1 else 0
	end
	return count
end

-- How many rooms are the only way into part of the museum.
function Museum.bottlenecks(self: any): number
	local count = 0
	for _, room in self.names do
		local start = self.next[room][1]
		local seen, stack, met = { [room] = true, [start] = true }, { start }, 1
		while #stack > 0 do
			for _, o in self.next[table.remove(stack) :: string] do
				if not seen[o] then
					seen[o] = true
					met += 1
					table.insert(stack, o)
				end
			end
		end
		count += if met < #self.names - 1 then 1 else 0
	end
	return count
end

-- Lower is better: dead ends, bottlenecks, then the ground the museum takes up.
function Museum.score(self: any): { number }
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for _, b in self.boxes do
		x0, x1, z0, z1 = math.min(x0, b[1]), math.max(x1, b[2]), math.min(z0, b[3]), math.max(z1, b[4])
	end
	return { self:deadEnds(), self:bottlenecks(), (x1 - x0) * (z1 - z0) }
end

local BESIDE = { north = "N", beside = "WE", beyond = "NWE" }

local function attempt(rng: any, plan: string, names: { string }): any
	local m = newMuseum(rng)
	local lobby = makeRoom(rng, "Lobby")
	m:put(lobby, -lobby.w // 2, 21)
	local z = m.boxes.Lobby[4]
	m.boxes.Elevator = { -2, 2, z, z + 4 }
	m.free.Lobby.S = nil
	local others, start = table.clone(names), "Lobby"
	if plan == "beyond" then
		for n, name in others do
			if Rooms.Named[name].Zone == "gallery" then
				start = name
				table.remove(others, n)
				break
			end
		end
		if not m:grow(makeRoom(rng, start)) then
			return nil
		end
	end
	if not m:grow(makeRoom(rng, "Atrium"), { start }, BESIDE[plan]) then
		return nil
	end
	for _, name in others do
		local placed = false
		for _ = 1, 4 do
			placed = m:grow(makeRoom(rng, name))
			if placed then
				break
			end
		end
		if not placed then
			return nil
		end
	end
	while m:deadEnds() > 0 and m:addLoop(true) do
	end
	for _ = 1, rng:Between(1, 4) + #m.names // 10 do
		m:addLoop(false)
	end
	return m
end

local Plan = {}

function Plan.Make(seed: number, count: number): Made
	assert(count >= Rooms.Fewest and count <= Rooms.Most, `A museum has {Rooms.Fewest} to {Rooms.Most} rooms`)
	local rng = Rng.Python(seed)
	local plan = rng:Choice({ "north", "beside", "beyond" })
	local names = pickRooms(rng, count)
	local best: any, bestScore: { number } = nil, {}
	-- A second to fourth round only when the first gave nothing without a weak spot.
	for _ = 1, 4 do
		for _ = 1, ATTEMPTS do
			local m = attempt(rng, plan, names)
			if m then
				local score = m:score()
				local better = best == nil
				for n = 1, 3 do
					if better or score[n] > bestScore[n] then
						break
					end
					better = score[n] < bestScore[n]
				end
				if better then
					best, bestScore = m, score
				end
			end
		end
		if best and bestScore[1] == 0 and bestScore[2] == 0 then
			break
		end
	end
	assert(best, "No layout fits that seed: try another.")

	-- Cuts go from their room's own corner to the grid's.
	local made: Made & { Cuts: { Cut } } = { Seed = seed, Rooms = count, Spaces = {}, Cuts = {}, Links = {} }
	local function add(name: string, kind: string, height: number, list: { Box }?)
		local box = best.boxes[name]
		table.insert(
			made.Spaces,
			{ name = name, kind = kind, x0 = box[1], x1 = box[2], z0 = box[3], z1 = box[4], height = height }
		)
		for _, c in list or {} do
			table.insert(
				made.Cuts,
				{ name = name, x0 = box[1] + c[1], x1 = box[1] + c[2], z0 = box[3] + c[3], z1 = box[3] + c[4] }
			)
		end
	end
	for _, name in best.names do
		add(name, "Room", best.rooms[name].height, best.rooms[name].cuts)
	end
	-- The round room in the middle of the court, and the lift behind the Front Hall.
	local court = best.boxes.Atrium
	local cx, cz, radius = (court[1] + court[2]) // 2, (court[3] + court[4]) // 2, best.rooms.Atrium.drum
	table.insert(made.Spaces, {
		name = "HallOfLegends",
		kind = "Room",
		x0 = cx - radius,
		x1 = cx + radius,
		z0 = cz - radius,
		z1 = cz + radius,
		height = DRUM_HEIGHT,
		circle = { cx = cx, cz = cz, radius = radius },
		inside = "Atrium",
	})
	add("Elevator", "Room", LIFT_HEIGHT)
	for _, name in best.corridors do
		add(name, "Corridor", CORRIDOR_HEIGHT, best.cuts[name])
	end
	for _, link in best.links do
		table.insert(made.Links, link)
	end
	for _, side in { "N", "S" } do
		table.insert(made.Links, { a = "Atrium", b = "HallOfLegends", width = 4, height = 16, side = side })
	end
	table.insert(made.Links, { a = "Lobby", b = "Elevator", width = 2, height = 12 })
	return made
end

return Plan
