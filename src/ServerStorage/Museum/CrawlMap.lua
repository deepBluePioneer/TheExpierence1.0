--!strict
--!native
--[[
	CrawlMap: everywhere in a museum that something small can crawl: its floors,
	stairs, walls and the undersides of its roofs, for the Hatchlings' swarm
	(Shared/SwarmMind). Made from the layout alone, so the game's server and the
	level viewer make the same one.

	Every surface is cut into patches of about a tile (4 studs) each, and a patch
	is linked to those it can be crawled to from: along the surface, round every
	corner, up from the floor, over to the ceiling, through a doorway, and round
	a doorway's sides from one room's wall to the next one's.

	The rule: a patch with something on it is left out: a painting, a window and
	its curtains, a sign, a lamp's rod, a speaker, a pilaster, a beam, what is
	over a door, a prop. Where that thing covers only its edge, the patch stays
	and is narrower there. Skirting, panels, rails, pipes and cornices are not in
	the way: Out says how far they stand out, and whatever crawls goes over them.
	An egg keeps nothing but its foot: in a room with eggs there is a small patch
	at every crossing of the lines between the tiles too, so all of it can be
	crawled between them.

	  CrawlMap.Of(L, roofs?) -> Map      L: a finished layout (Museum.FitOut). roofs: the ones that are built, if not
	                                     L.roofs (the game builds coarser ones: Roofs.Of(L, 1))
	  CrawlMap.Out(map, face, y) -> studs            how far what is on a wall stands out from it at that height
	  CrawlMap.Sky(map, room, x, z) -> y?            the underside of that room's roof
	  CrawlMap.At(map, x, y, z) -> patch?            the floor patch under a point, or the nearest beside it
	  CrawlMap.Clear(map, closed, x, y, z, to x, y, z, spare) -> boolean   nothing solid within `spare` studs of that line
	  CrawlMap.About(map, patch) -> ceiling?, { walls }  the ceiling patch over a floor patch, and the walls beside it
	  CrawlMap.Field(map, field, from, closed, costs, reach, near?)       fills field[patch] with the studs from each patch to
	                                     `from` over the links, a stud on a floor, wall or ceiling counting costs[1], [2]
	                                     or [3]; nil further than reach. closed[k]: opening k of L.openings is shut
	                                     near: other patches that count as there too

	A patch is a number, 1 to map.Count; what is known of it is in lists by that
	number (see Map). Not strict about the layout's own types: L is plain data.
]]

local Crafts = require(script.Parent.Crafts)
local Fixtures = require(script.Parent.Fixtures)
local Frames = require(script.Parent.Frames)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Sizes = require(script.Parent.Sizes)
local TrimStyles = require(script.Parent.TrimStyles)

local FLOOR, WALL, CEILING = 1, 2, 3
local HALF = 0.5 -- studs: half a wall
local BODY = 0.65 -- studs from the middle of what crawls to its furthest foot
local OVER = 0.6 -- studs over a surface that it takes up
local LEAST = 0.05 -- studs either way of a patch's middle that must be free
local EASE = 1.35 -- studs over which it climbs on to a moulding
local ROW = 4 -- studs up a wall to each patch, about
local CELL = 8 -- studs: the boxes are looked up by squares this wide
local STEP = 1.5 -- studs: how finely Field sorts. No link is shorter
local JAMB = 0.82 -- studs from a doorway's end, the middle of its post, to its side with room to crawl
local BESIDE = 5.6 -- studs over stairs that their skirting and handrail take
local STEEP = 10 -- studs that half a tile of roof may rise and still be crawled on
local TUCK = 0.25 -- studs it cuts an inside corner short, so its legs reach both sides
local AIR = 0.42 -- studs over a surface that the middle of a way along it is held to be, to look for what is in it
local TAU = 2 * math.pi

local keyOf = Lists.Key

-- A thing in the way: a box, turned by u.
type Box = { x: number, z: number, ux: number, uz: number, hu: number, hv: number, y0: number, y1: number, wall: boolean, door: number?, frame: boolean? }
-- A corner a link goes round: where, which way out of it, the corner's own line, and the wall whose mouldings count.
export type Bend = { at: { number }, out: { number }, normal: { number }, along: { number }, face: number }
type Face = { floor: number, top: number, low: { { number } }, high: { { number } } }
export type Map = {
	Tile: number,
	Count: number,
	Kind: { number }, -- 1 a floor, 2 a wall, 3 a ceiling
	Room: { string },
	X: { number }, -- its middle, on the bare surface
	Y: { number },
	Z: { number },
	N: { { number } }, -- out of the surface
	A: { { number } }, -- two ways along it
	B: { { number } },
	A0: { number }, -- how far each way from its middle is free
	A1: { number },
	B0: { number },
	B1: { number },
	Face: { number }, -- a wall's (Out); 0 for others
	First: { number }, -- its links, First[k] to First[k + 1] - 1 of these:
	To: { number },
	Long: { number },
	Turn: { number }, -- which of Bends it goes round; negative: from its last to its first; 0: none
	Door: { number }, -- which opening it goes through, from 1; 0: none
	Bends: { { Bend } },
	Faces: { Face },
	Floors: { [string]: { [number]: number } }, -- room -> tile -> its floor patch
	Ceilings: { [string]: { [number]: number } }, -- and its ceiling patch
	Walls: { [string]: { [number]: { number } } }, -- and the lowest patches of the walls beside it
	Heights: { [string]: { [number]: { number } } }, -- room -> tile -> its roof at three by three points
	Pieces: Pieces,
	Corners: { [number]: { number } }, -- a tile with an egg -> the patches at its corners
	Cells: { [number]: { Box } },
}

local CrawlMap = {}

local function reversed(bends: { Bend }): { Bend }
	local back = {}
	for k = #bends, 1, -1 do
		table.insert(back, bends[k])
	end
	return back
end

-- ---------------------------------------------------------------- What is in the way
local function boxes(L: any): { Box }
	local T = L.tile
	local list: { Box } = {}
	local function add(x: number, z: number, ux: number, uz: number, hu: number, hv: number, y0: number, y1: number): Box
		local box: Box =
			{ x = x, z = z, ux = ux, uz = uz, hu = hu, hv = hv, y0 = y0, y1 = y1, wall = false }
		table.insert(list, box)
		return box
	end
	for _, p in L.examples do
		for _, part in PropKinds.Named[p.kind].parts do
			local w, d = part[1] / 2, part[2] / 2
			add(p.x, p.z, 1, 0, if p.turned then d else w, if p.turned then w else d, p.y + part[3], p.y + part[4])
		end
	end
	for _, l in L.lights do
		local kind = Fixtures.Kinds[l.kind]
		for _, part in kind.parts do
			local size: any, ring = part[1], part[5] or (if part[4] then nil else kind.ring)
			local hx, hz
			if typeof(size) == "table" then
				hx, hz = size[if l.turned then 2 else 1] / 2, size[if l.turned then 1 else 2] / 2
			else
				hx = size + (if ring then ring[2] else 0)
				hz = hx
			end
			add(l.x, l.z, 1, 0, hx, hz, l.y + part[2], l.y + part[3])
		end
		if l.roof then
			add(l.x, l.z, 1, 0, 0.1, 0.1, l.y, l.roof)
		end
	end
	for _, s in L.spots do
		add(s.x, s.z, 1, 0, 0.6, 0.6, s.y - 1.1, s.y + 0.5)
		if s.roof then
			add(s.x, s.z, 1, 0, 0.1, 0.1, s.y, s.roof)
		end
	end
	for _, p in L.speakers do
		add(p.x, p.z, 1, 0, Sizes.Speaker.wide, Sizes.Speaker.wide, p.y - Sizes.Speaker.thick, p.y)
		if p.roof > p.y then
			add(p.x, p.z, 1, 0, 0.1, 0.1, p.y, p.roof)
		end
	end
	for _, s in L.signs do
		add(s.x, s.z, s.u[1], s.u[2], s.wide / 2, 0.2, s.y0, s.y1 + 1.2)
	end
	for _, c in L.crafts do
		local cos, sin = math.cos(c.yaw), math.sin(c.yaw)
		for _, p in Crafts.Kinds[c.kind] do
			add(c.x + p[1] * cos - p[2] * sin, c.z + p[1] * sin + p[2] * cos, cos, sin, p[3] / 2, p[4] / 2, c.y + p[5], c.y + p[6])
		end
		for _, wire in c.wires do
			add(wire[1], wire[2], 1, 0, 0.06, 0.06, wire[3], wire[4])
		end
	end
	for _, c in L.cast or {} do -- a mascot, as wide as any of them reaches
		add(c.x, c.z, 1, 0, 4, 4, c.y, c.y + 10)
	end
	for _, h in L.hung do
		local mid, off = (h.a0 + h.a1) / 2, 0.3
		add(
			h.o[1] + h.u[1] * mid + h.n[1] * off,
			h.o[2] + h.u[2] * mid + h.n[2] * off,
			h.u[1],
			h.u[2],
			(h.a1 - h.a0) / 2,
			off,
			h.y0,
			h.y1 + (if h.frame.crest then Frames.Crest * h.rail else 0)
		)
	end
	for _, w in L.windows do
		add(w.x, w.z, w.u[1], w.u[2], Sizes.Window.width / 2, 0.7, w.low - 0.1, w.high)
	end
	for _, t in L.trim do
		local part = t.part
		if not t.by or not (part == "door" or part == "window" or part == "curtain" or part == "pilaster" or part == "beam") then
			continue
		end
		-- The box round it, along the way it is drawn out or else along its first side.
		local by, base = t.by, t.base
		local ux, uz = by[1], by[3]
		if math.abs(ux) + math.abs(uz) < 1e-6 then
			ux, uz = base[2][1] - base[1][1], base[2][3] - base[1][3]
		end
		local long = Lists.Hypot(ux, uz)
		if long < 1e-6 then
			ux, uz, long = 1, 0, 1
		end
		ux, uz = ux / long, uz / long
		local a0, a1, b0, b1, y0, y1 = math.huge, -math.huge, math.huge, -math.huge, math.huge, -math.huge
		for _, p in base do
			for k = 0, 1 do
				local x, y, z = p[1] + by[1] * k, p[2] + by[2] * k, p[3] + by[3] * k
				local a, b = x * ux + z * uz, z * ux - x * uz
				a0, a1 = math.min(a0, a), math.max(a1, a)
				b0, b1 = math.min(b0, b), math.max(b1, b)
				y0, y1 = math.min(y0, y), math.max(y1, y)
			end
		end
		local a, b = (a0 + a1) / 2, (b0 + b1) / 2
		add(a * ux - b * uz, a * uz + b * ux, ux, uz, (a1 - a0) / 2, (b1 - b0) / 2, y0, y1).frame = part == "door"
	end
	for _, e in L.eggs or {} do
		-- Its foot, which is all of it that reaches the floor, and over that all it reaches open.
		add(e.x, e.z, 1, 0, e.solid, e.solid, e.y, e.y + OVER)
		add(e.x, e.z, 1, 0, e.reach, e.reach, e.y + OVER + 0.01, e.y + e.high)
	end
	-- The walls, for Clear: nothing leaps through one. A shut door fills its opening.
	for _, e in L.walls.edges do
		local x = e.axis == "x"
		local mx, mz = (e.i + (if x then 0.5 else 0)) * T, (e.j + (if x then 0 else 0.5)) * T
		local ux, uz = if x then 1 else 0, if x then 0 else 1
		if e.door then
			local leaf = add(mx, mz, ux, uz, T / 2, HALF, e.base, e.door.height)
			leaf.wall, leaf.door = true, e.door.index + 1
		end
		add(mx, mz, ux, uz, T / 2 + HALF, HALF, if e.door then e.door.height else e.base, e.top).wall = true
	end
	for _, s in L.walls.slants do
		local ax, az, bx, bz = s.a[1] * T, s.a[2] * T, s.b[1] * T, s.b[2] * T
		local long = Lists.Hypot(bx - ax, bz - az)
		add((ax + bx) / 2, (az + bz) / 2, (bx - ax) / long, (bz - az) / long, long / 2 + HALF, HALF, s.base, s.top).wall =
			true
	end
	return list
end

local function cellsOf(list: { Box }): { [number]: { Box } }
	local cells: { [number]: { Box } } = {}
	for _, b in list do
		local rx = math.abs(b.ux) * b.hu + math.abs(b.uz) * b.hv
		local rz = math.abs(b.uz) * b.hu + math.abs(b.ux) * b.hv
		for i = (b.x - rx) // CELL, (b.x + rx) // CELL do
			for j = (b.z - rz) // CELL, (b.z + rz) // CELL do
				local k = keyOf(i, j)
				local cell = cells[k]
				if not cell then
					cell = {}
					cells[k] = cell
				end
				table.insert(cell, b)
			end
		end
	end
	return cells
end

-- Is anything within `spare` studs of a line? closed: walls too, and the doors that are shut in it; nil: things only.
local function struck(cells: { [number]: { Box } }, closed: { [number]: boolean }?, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, spare: number): boolean
	local dx, dy, dz = x1 - x0, y1 - y0, z1 - z0
	for i = (math.min(x0, x1) - spare) // CELL, (math.max(x0, x1) + spare) // CELL do
		for j = (math.min(z0, z1) - spare) // CELL, (math.max(z0, z1) + spare) // CELL do
			for _, b in cells[keyOf(i, j)] or {} do
				if b.wall and not closed or b.door and closed and not closed[b.door] then
					continue
				end
				-- Where the line is between each two sides of it: does it get between all six at once?
				local from, to = 0, 1
				local px, pz = x0 - b.x, z0 - b.z
				local out = false
				for axis = 1, 3 do
					local p, d, half
					if axis == 1 then
						p, d, half = px * b.ux + pz * b.uz, dx * b.ux + dz * b.uz, b.hu
					elseif axis == 2 then
						p, d, half = pz * b.ux - px * b.uz, dz * b.ux - dx * b.uz, b.hv
					else
						p, d, half = y0 - (b.y0 + b.y1) / 2, dy, (b.y1 - b.y0) / 2
					end
					half += spare
					if math.abs(d) < 1e-9 then
						if math.abs(p) > half then
							out = true
							break
						end
					else
						local s, t = (-half - p) / d, (half - p) / d
						from, to = math.max(from, math.min(s, t)), math.min(to, math.max(s, t))
						if from > to then
							out = true
							break
						end
					end
				end
				if not out then
					return true
				end
			end
		end
	end
	return false
end

-- ---------------------------------------------------------------- Roofs
-- Each tile's roof at three by three points, just inside its sides: two tiles beside each other may differ there.
local INSIDE = { -1.98, 0, 1.98 }

type Piece = { points: { { number } }, x: number, z: number, y: number } -- y at 0, 0, and how much more each stud along x and z
type Pieces = { [string]: { [number]: { Piece } } } -- room -> tile -> the pieces of roof that reach over it

local function within2(points: { { number } }, x: number, z: number): boolean
	local p = points[#points]
	for _, q in points do
		if (q[1] - p[1]) * (z - p[3]) - (q[3] - p[3]) * (x - p[1]) < -1e-6 then
			return false
		end
		p = q
	end
	return true
end

local function heightsOf(L: any, roofs: { any }): ({ [string]: { [number]: { number } } }, Pieces)
	local T = L.tile
	local found: { [string]: { [number]: { number } } } = {}
	local over: Pieces = {}
	for _, roof in roofs do
		local name = roof.space.name
		local mine: { [number]: { number } } = {}
		local parts: { [number]: { Piece } } = {}
		over[name] = parts
		for _, t in L.floors[name] or {} do
			mine[keyOf(t.i, t.j)] = table.create(9, 0 / 0)
		end
		for n, piece in roof.pieces do
			if n % 200 == 0 then
				Pace.Rest()
			end
			local points = piece.points
			local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
			for _, p in points do
				x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
				z0, z1 = math.min(z0, p[3]), math.max(z1, p[3])
			end
			-- Its normal, from all its points: the first few may be in one line.
			local a, nx, ny, nz = points[1], 0, 0, 0
			for m = 2, #points - 1 do
				local b, c = points[m], points[m + 1]
				local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
				local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
				nx, ny, nz = nx + uy * vz - uz * vy, ny + uz * vx - ux * vz, nz + ux * vy - uy * vx
			end
			if math.abs(ny) < 1e-6 then
				continue
			end
			local gx, gz = -nx / ny, -nz / ny
			local kept: Piece = { points = points, x = gx, z = gz, y = a[2] - gx * a[1] - gz * a[3] }
			for i = x0 // T, x1 // T do
				for j = z0 // T, z1 // T do
					local k = keyOf(i, j)
					local at = mine[k]
					if not at then
						continue
					end
					parts[k] = parts[k] or {}
					table.insert(parts[k], kept)
					for m = 1, 9 do
						if at[m] == at[m] then
							continue
						end
						local x = (i + 0.5) * T + INSIDE[(m - 1) % 3 + 1]
						local z = (j + 0.5) * T + INSIDE[(m - 1) // 3 + 1]
						if within2(points, x, z) then
							at[m] = kept.y + gx * x + gz * z
						end
					end
				end
			end
		end
		-- A tile an angled wall cuts has roof over a part of it only: the rest is as the nearest point of it.
		for k, at in mine do
			local any = false
			for m = 1, 9 do
				any = any or at[m] == at[m]
			end
			if not any then
				mine[k] = nil
				continue
			end
			local filled = table.clone(at)
			for m = 1, 9 do
				if at[m] ~= at[m] then
					local best, least = 0, math.huge
					for q = 1, 9 do
						local far = math.abs((q - 1) % 3 - (m - 1) % 3) + math.abs((q - 1) // 3 - (m - 1) // 3)
						if at[q] == at[q] and far < least then
							best, least = q, far
						end
					end
					filled[m] = at[best]
				end
			end
			mine[k] = filled
		end
		found[name] = mine
		Pace.Rest()
	end
	return found, over
end

-- The underside of a roof at a point; beside it, as the nearest points of that tile say.
local function skyOf(heights: { [number]: { number } }?, pieces: { [number]: { Piece } }?, T: number, x: number, z: number): number?
	local i, j = x // T, z // T
	for _, piece in if pieces then pieces[keyOf(i, j)] or {} else {} do
		if within2(piece.points, x, z) then
			return piece.y + piece.x * x + piece.z * z
		end
	end
	local at = if heights then heights[keyOf(i, j)] else nil
	if not at then
		return nil
	end
	local u = math.clamp((x - (i + 0.5) * T) / 1.98, -1, 1)
	local v = math.clamp((z - (j + 0.5) * T) / 1.98, -1, 1)
	local a = if u < 0 then 1 else 2
	local b = if v < 0 then 0 else 3
	u, v = u - (a - 2), v - (b / 3 - 1)
	local near, far = at[a + b] + (at[a + b + 1] - at[a + b]) * u, at[a + b + 3] + (at[a + b + 4] - at[a + b + 3]) * u
	return near + (far - near) * v
end

function CrawlMap.Sky(map: Map, room: string, x: number, z: number): number?
	return skyOf(map.Heights[room], map.Pieces[room], map.Tile, x, z)
end

-- ---------------------------------------------------------------- Mouldings
local function most(list: { { number } }, h: number): number
	local out = 0
	for _, e in list do
		local off = math.max(e[1] - h, h - e[2], 0)
		if off < EASE then
			out = math.max(out, e[3] * (1 - off / EASE))
		end
	end
	return out
end

local function outOf(face: Face, y: number): number
	return math.max(most(face.low, y - face.floor), most(face.high, face.top - y))
end

function CrawlMap.Out(map: Map, face: number, y: number): number
	return if face == 0 then 0 else outOf(map.Faces[face], y)
end

-- What Trim puts along a wall: { from, to, how far out }, heights over the floor and under the wall's top.
local function faceOf(space: any, floor: number | false, top: number): Face
	local style = TrimStyles.For(space)
	local crown = math.min(style.cornice[1], if floor then (top - floor) / 8 else 9)
	local face: Face = {
		floor = floor or -1e6,
		top = top,
		low = {},
		high = { { 0, crown * 0.45, style.cornice[2] }, { crown * 0.45, crown, style.cornice[2] * 0.45 } },
	}
	if not floor then
		return face
	end
	local low, skirt = face.low, style.skirt[1]
	table.insert(low, { 0, skirt, style.skirt[2] })
	if style.panel then
		table.insert(low, { skirt, style.panel[1], 0.1 })
		table.insert(low, { style.panel[1], style.panel[1] + 0.25, 0.28 })
	end
	if style.paint then
		table.insert(low, { style.paint[1], style.paint[1] + 0.15, 0.08 })
	end
	if style.rail and top - crown - floor > 21 then
		table.insert(low, { 20, 20.3, 0.18 })
	end
	if style.pipes and top - floor >= 20 then
		for k in style.pipes do
			table.insert(face.high, { crown + (k - 1) * 0.8 + 0.6, crown + (k - 1) * 0.8 + 1.1, 0.95 })
		end
	end
	return face
end

-- ---------------------------------------------------------------- The map
type Column = { nodes: { number? }, mid: { number }, u: { number }, n: { number }, half: number, top: number, room: string, face: number, door: number }

function CrawlMap.Of(L: any, roofs: { any }?): Map
	local T = L.tile
	local walls = L.walls
	local spaces: { [string]: any } = {}
	for _, s in L.spaces do
		spaces[s.name] = s
	end
	local heights, pieces = heightsOf(L, roofs or L.roofs)
	local cells = cellsOf(boxes(L))
	Pace.Rest()
	local map: Map = {
		Tile = T,
		Count = 0,
		Kind = {},
		Room = {},
		X = {},
		Y = {},
		Z = {},
		N = {},
		A = {},
		B = {},
		A0 = {},
		A1 = {},
		B0 = {},
		B1 = {},
		Face = {},
		First = {},
		To = {},
		Long = {},
		Turn = {},
		Door = {},
		Bends = {},
		Faces = {},
		Floors = {},
		Ceilings = {},
		Walls = {},
		Heights = heights,
		Pieces = pieces,
		Corners = {},
		Cells = cells,
	}

	local wideA: { number }, wideB: { number } = {}, {} -- how wide each would be with nothing on it
	-- A patch, as wide as what is on it leaves; nil when that is over its middle.
	-- halfA, halfB: how far each way it goes; feet: only what stands on the floor counts, and eggs' feet.
	local function patch(kind: number, room: string, x: number, y: number, z: number, n: { number }, a: { number }, b: { number }, halfA: number, halfB: number, face: number): number?
		local a0, a1, b0, b1 = -halfA, halfA, -halfB, halfB
		local reachA, reachB = halfA + BODY, halfB + BODY
		local rx = math.abs(a[1]) * reachA + math.abs(b[1]) * reachB + OVER
		local rz = math.abs(a[3]) * reachA + math.abs(b[3]) * reachB + OVER
		for i = (x - rx) // CELL, (x + rx) // CELL do
			for j = (z - rz) // CELL, (z + rz) // CELL do
				for _, box in cells[keyOf(i, j)] or {} do
					if box.wall or box.y0 > y + reachB + OVER or box.y1 < y - reachB - OVER then
						continue
					end
					-- How far it reaches along the patch, each way, and out of it.
					local dx, dy, dz, hy = box.x - x, (box.y0 + box.y1) / 2 - y, box.z - z, (box.y1 - box.y0) / 2
					local function span(v: { number }): (number, number)
						local mid = dx * v[1] + dy * v[2] + dz * v[3]
						local half = math.abs(v[1] * box.ux + v[3] * box.uz) * box.hu
							+ math.abs(v[3] * box.ux - v[1] * box.uz) * box.hv
							+ math.abs(v[2]) * hy
						return mid - half, mid + half
					end
					local n0, n1 = span(n)
					if n1 < 0.04 or n0 > OVER then
						continue
					end
					local p0, p1 = span(a)
					local q0, q1 = span(b)
					p0, p1, q0, q1 = p0 - BODY, p1 + BODY, q0 - BODY, q1 + BODY
					if p0 >= a1 or p1 <= a0 or q0 >= b1 or q1 <= b0 then
						continue
					end
					-- Give up the least of it that clears the thing.
					local cut = math.max(p0, -p1, q0, -q1)
					local beside = math.max(p0, -p1)
					if kind == WALL and beside > 0.5 then -- on a wall rather some of its width than the way up
						cut = beside
					end
					if cut < LEAST then
						return nil
					elseif cut == p0 then
						a1 = p0
					elseif cut == -p1 then
						a0 = p1
					elseif cut == q0 then
						b1 = q0
					else
						b0 = q1
					end
				end
			end
		end
		local k = map.Count + 1
		map.Count = k
		map.Kind[k], map.Room[k], map.Face[k] = kind, room, face
		map.X[k], map.Y[k], map.Z[k] = x, y, z
		map.N[k], map.A[k], map.B[k] = n, a, b
		map.A0[k], map.A1[k], map.B0[k], map.B1[k] = a0, a1, b0, b1
		wideA[k], wideB[k] = halfA, halfB
		return k
	end
	-- No further than this from a patch's middle, toward s along a (or b).
	local function narrow(k: number, along: boolean, s: number, far: number)
		far = math.max(far, 0)
		if along then
			if s > 0 then
				map.A1[k] = math.min(map.A1[k], far)
			else
				map.A0[k] = math.max(map.A0[k], -far)
			end
		elseif s > 0 then
			map.B1[k] = math.min(map.B1[k], far)
		else
			map.B0[k] = math.max(map.B0[k], -far)
		end
	end

	-- The angled walls, by the squares of CELL studs they are in.
	local slants: { [number]: { any } } = {}
	for _, s in walls.slants do
		local ax, az, bx, bz = s.a[1] * T, s.a[2] * T, s.b[1] * T, s.b[2] * T
		local long = Lists.Hypot(bx - ax, bz - az)
		local slant = { x = ax, z = az, ux = (bx - ax) / long, uz = (bz - az) / long, long = long }
		for i = (math.min(ax, bx) - T) // CELL, (math.max(ax, bx) + T) // CELL do
			for j = (math.min(az, bz) - T) // CELL, (math.max(az, bz) + T) // CELL do
				local k = keyOf(i, j)
				slants[k] = slants[k] or {}
				table.insert(slants[k], slant)
			end
		end
	end
	-- A floor's or ceiling's patch kept off the angled walls beside it, whose mouldings stand out so far.
	-- shaped: such a wall cuts its tile, so its middle may be moved first. -> x, z, how much of its size is left; nil: nothing
	local function beside(x: number, z: number, half: number, out: number, shaped: boolean): (number?, number, number)
		local near = slants[keyOf(x // CELL, z // CELL)] or {}
		local keep = HALF + out + BODY
		for try = 1, if shaped then 2 else 1 do
			for _, s in near do
				local along, off = (x - s.x) * s.ux + (z - s.z) * s.uz, (z - s.z) * s.ux - (x - s.x) * s.uz
				local side = if off < 0 then -1 else 1
				local lack = keep + 0.15 - math.abs(off)
				if shaped and along > -1 and along < s.long + 1 and lack > 0 then
					if try == 2 or lack > 1.2 then
						return nil, 0, 0
					end
					x, z = x - s.uz * side * lack, z + s.ux * side * lack
				end
			end
		end
		local left = 1
		for _, s in near do
			local along, off = (x - s.x) * s.ux + (z - s.z) * s.uz, (z - s.z) * s.ux - (x - s.x) * s.uz
			if along > -half - 1 and along < s.long + half + 1 then
				left = math.min(left, (math.abs(off) - keep) / (half * (math.abs(s.ux) + math.abs(s.uz))))
			end
		end
		if left * half < LEAST then
			return nil, 0, 0
		end
		return x, z, left
	end

	-- Links, both ways at once: from, to, bends, door; and for one from corner to corner, the two patches it passes between.
	local links: { { any } } = {}
	local function link(a: number, b: number, bends: { Bend }?, door: number?, one: number?, two: number?)
		table.insert(links, { a, b, bends or false, door or 0, one or 0, two or 0 })
	end

	-- ------------------------------------------------------------ Floors and stairs
	local UP, ALONG_X, ALONG_Z = { 0, 1, 0 }, { 1, 0, 0 }, { 0, 0, 1 }
	local stairs: { [string]: any } = {}
	for _, s in L.stairs do
		stairs[s.name] = s
	end
	-- Over the front edges of the steps: how high, and how steep.
	local function onStairs(s: any, x: number, z: number): (number, number)
		local low, high = math.min(s.y0, s.y1), math.max(s.y0, s.y1)
		local at, from, to = if s.axis == "x" then x else z, s.a0 * T, s.a1 * T
		local rising = s.y1 > s.y0
		local steep = (high - low) / (to - from)
		return math.min(high, low + 1 + (if rising then at - from else to - at) * steep), if rising then steep else -steep
	end
	local eggAt: { [number]: any } = {}
	local eggRooms: { [string]: boolean } = {}
	for _, e in L.eggs or {} do
		eggAt[e.tile] = e
		eggRooms[e.room] = true
	end
	local middles: { [string]: { [number]: { number } } } = {} -- room -> its cut tiles' middles
	local whole: { [string]: { [number]: number } } = {} -- room -> its whole flat tiles' heights
	for _, s in L.spaces do
		local name = s.name
		local mine: { [number]: number } = {}
		local flat: { [number]: number } = {}
		map.Floors[name], whole[name], map.Walls[name], middles[name] = mine, flat, {}, {}
		local skirt = TrimStyles.For(s).skirt[2]
		for _, t in L.floors[name] or {} do
			local k = keyOf(t.i, t.j)
			local x, z = (t.i + 0.5) * T, (t.j + 0.5) * T
			if t.shape then
				-- What an angled wall leaves of it: a small patch in its middle, if there is any to speak of.
				local area, cx, cz = 0, 0, 0
				local p = t.shape[#t.shape]
				for _, q in t.shape do
					local cross = p[1] * q[2] - q[1] * p[2]
					area += cross / 2
					cx += (p[1] + q[1]) * cross / 6
					cz += (p[2] + q[2]) * cross / 6
					p = q
				end
				if math.abs(area) > 0.45 then
					middles[name][k] = { cx / area * T, cz / area * T }
					local mx, mz, left = beside(cx / area * T, cz / area * T, 0.2, skirt, true)
					if t.y and mx then
						mine[k] = patch(FLOOR, name, mx, t.y, mz, UP, ALONG_X, ALONG_Z, 0.2 * left, 0.2 * left, 0) :: any
					end
				end
			elseif t.y then
				flat[k] = t.y
				local mx, _, left = beside(x, z, 1.6, skirt, false)
				if mx then
					mine[k] = patch(FLOOR, name, x, t.y, z, UP, ALONG_X, ALONG_Z, 1.6 * left, 1.6 * left, 0) :: any
				end
			elseif stairs[name] then
				local y, steep = onStairs(stairs[name], x, z)
				local long = math.sqrt(1 + steep * steep)
				local alongX = stairs[name].axis == "x"
				mine[k] = patch(
					FLOOR,
					name,
					x,
					y,
					z,
					if alongX then { -steep / long, 1 / long, 0 } else { 0, 1 / long, -steep / long },
					if alongX then { 1 / long, steep / long, 0 } else ALONG_X,
					if alongX then ALONG_Z else { 0, steep / long, 1 / long },
					1.2,
					1.2,
					0
				) :: any
				if mine[k] then -- the last of it is level already
					local high = math.max(stairs[name].y0, stairs[name].y1)
					narrow(mine[k], alongX, if steep > 0 then 1 else -1, (high - y) / math.abs(steep))
				end
			end
		end
		Pace.Rest()
	end

	-- ------------------------------------------------------------ Ceilings
	-- The tiles an upright side of a roof stands in: no flat patch there. (One along a tile's edge only parts two.)
	local broken: { [string]: { [number]: boolean } } = {}
	for _, roof in roofs or L.roofs do
		local mine: { [number]: boolean } = {}
		broken[roof.space.name] = mine
		for _, side in roof.sides do
			local a, b = side.a, side.b
			local x, z = (a[1] + b[1]) / 2, (a[2] + b[2]) / 2
			local onEdge = math.abs(a[1] - b[1]) < 0.01 and math.abs(x / T - Lists.Round(x / T)) < 0.01
				or math.abs(a[2] - b[2]) < 0.01 and math.abs(z / T - Lists.Round(z / T)) < 0.01
			if not side.edge and not onEdge and math.max(side.high[1] - side.low[1], side.high[2] - side.low[2]) > 0.2 then
				mine[keyOf(x // T, z // T)] = true
			end
		end
	end
	local ceilings: { [string]: { [number]: number } } = {}
	for _, s in L.spaces do
		local name = s.name
		local mine: { [number]: number } = {}
		ceilings[name], map.Ceilings[name] = mine, mine
		local crown = TrimStyles.For(s).cornice[2]
		local high = heights[name]
		if not high then
			continue
		end
		for _, t in L.floors[name] or {} do
			local k = keyOf(t.i, t.j)
			local at = high[k]
			if not at then
				continue
			end
			-- Flat enough to be one patch? An upright side may stand in it.
			local even = not broken[name][k]
			for m = 1, 9 do
				even = even
					and (m % 3 == 0 or math.abs(at[m + 1] - at[m]) < STEEP)
					and (m > 6 or math.abs(at[m + 3] - at[m]) < STEEP)
			end
			if not even then
				continue
			end
			local gx, gz = (at[6] - at[4]) / 3.96, (at[8] - at[2]) / 3.96
			local n, a, b = math.sqrt(1 + gx * gx + gz * gz), math.sqrt(1 + gx * gx), math.sqrt(1 + gz * gz)
			local half = if t.shape then 0.2 else 1.6
			local mid = if t.shape then middles[name][k] else { (t.i + 0.5) * T, (t.j + 0.5) * T }
			if not mid then
				continue
			end
			local mx, mz, left = beside(mid[1], mid[2], half, crown, t.shape ~= nil)
			if not mx then
				continue
			end
			half *= left
			mine[k] = patch(
				CEILING,
				name,
				mx,
				skyOf(high, pieces[name], T, mx, mz) or at[5],
				mz,
				{ gx / n, -1 / n, gz / n },
				{ 1 / a, gx / a, 0 },
				{ 0, gz / b, 1 / b },
				half,
				half,
				0
			) :: any
		end
		Pace.Rest()
	end

	-- ------------------------------------------------------------ Along the floors and ceilings
	-- The wall between a tile and the next along x (or z), if there is one.
	local function between(i: number, j: number, alongX: boolean): any
		return if alongX then walls.edgeAt.z[keyOf(i + 1, j)] else walls.edgeAt.x[keyOf(i, j + 1)]
	end
	local function joined(name: string, i: number, j: number, alongX: boolean): (number?, number)
		local wall = between(i, j, alongX)
		local other = if alongX then keyOf(i + 1, j) else keyOf(i, j + 1)
		if not wall then
			return map.Floors[name][other], 0
		elseif wall.door then
			local across = if wall.p == name then wall.q else wall.p
			return if across then map.Floors[across][other] else nil, wall.door.index + 1
		end
		return nil, 0
	end
	-- From a level floor on to stairs (or back): over the edge of the lowest step, or level up to where they reach the top.
	local function stepped(from: number, to: number, alongX: boolean): { Bend }?
		local one, two = map.N[from][2] < 0.999, map.N[to][2] < 0.999
		if one == two then
			return nil
		end
		local flat, on = if one then to else from, if one then from else to
		local s = stairs[map.Room[on]]
		if not s or (s.axis == "x") ~= alongX then
			return nil
		end
		local way = if alongX then map.X[on] - map.X[flat] else map.Z[on] - map.Z[flat]
		way = if way > 0 then 1 else -1
		local edge, y = (if alongX then map.X[flat] else map.Z[flat]) + way * T / 2, map.Y[flat]
		local across, n = if alongX then ALONG_Z else ALONG_X, map.N[on]
		local slant = Lists.Hypot(Lists.Hypot(n[1], n[2] + 1), n[3])
		local function bend(off: number, high: number): Bend
			local at = edge + way * off
			return {
				at = if alongX then { at, high, map.Z[flat] } else { map.X[flat], high, at },
				out = { 0, 0, 0 },
				normal = { n[1] / slant, (n[2] + 1) / slant, n[3] / slant },
				along = across,
				face = 0,
			}
		end
		local bends: { Bend }
		if map.Y[on] > y then
			bends = { bend(-0.45, y), bend(0, y + 1) }
		else
			local steep = math.abs(s.y1 - s.y0) / ((s.a1 - s.a0) * T)
			if steep < 0.55 then
				return nil
			end
			bends = { bend(1 / steep, y) }
		end
		if one then
			bends = reversed(bends)
		end
		return bends
	end
	for _, s in L.spaces do
		local name = s.name
		local mine, over, high = map.Floors[name], ceilings[name], heights[name]
		local skirt, crown = TrimStyles.For(s).skirt[2], TrimStyles.For(s).cornice[2]
		for _, t in L.floors[name] or {} do
			local i, j = t.i, t.j
			local here, k = mine[keyOf(i, j)], keyOf(i, j)
			for way = 1, 4 do -- a wall beside it: keep off its mouldings
				local alongX, side = way <= 2, if way % 2 == 1 then 1 else -1
				local wall = between(if alongX and side < 0 then i - 1 else i, if not alongX and side < 0 then j - 1 else j, alongX)
				if wall and here and not wall.door then
					narrow(here, alongX, side, 2 - HALF - skirt - BODY)
				end
				if wall and over[k] then
					narrow(over[k], alongX, side, 2 - HALF - crown - BODY)
				end
				if wall and wall.door and here then -- in front of a doorway: keep off its posts
					for _, turn in { -1, 1 } do
						local beside = if alongX
							then walls.edgeAt.z[keyOf(wall.i, wall.j + turn)]
							else walls.edgeAt.x[keyOf(wall.i + turn, wall.j)]
						if not (beside and beside.door and beside.door.index == wall.door.index) then
							narrow(here, not alongX, turn, 2 - HALF - BODY - 0.1)
							narrow(here, alongX, side, 2 - HALF - skirt - BODY)
						end
					end
				end
			end
			for n = 1, 2 do
				local alongX = n == 1
				if here then
					local to, door = joined(name, i, j, alongX)
					if to and math.abs(map.Y[to] - map.Y[here]) < 4.5 then
						link(here, to, stepped(here, to, alongX), door)
					end
				end
				local other = if alongX then keyOf(i + 1, j) else keyOf(i, j + 1)
				if over[k] and over[other] and not between(i, j, alongX) then
					-- The same height where they meet?
					local a, b = high[k], high[other]
					local meet = if alongX
						then math.max(math.abs(a[3] - b[1]), math.abs(a[6] - b[4]), math.abs(a[9] - b[7]))
						else math.max(math.abs(a[7] - b[1]), math.abs(a[8] - b[2]), math.abs(a[9] - b[3]))
					if meet < 0.7 then
						link(over[k], over[other])
					end
				end
			end
			-- Corner to corner, where both ways round are free too.
			for _, turn in { -1, 1 } do
				local far, one, two = keyOf(i + 1, j + turn), keyOf(i + 1, j), keyOf(i, j + turn)
				local low = if turn < 0 then j - 1 else j
				if between(i, j, true) or between(i, low, false) or between(i, j + turn, true) or between(i + 1, low, false) then
					continue
				end
				if here and mine[far] and mine[one] and mine[two] and whole[name][k] and whole[name][far] == whole[name][k] then
					link(here, mine[far], nil, 0, mine[one], mine[two])
				end
				if over[k] and over[far] and over[one] and over[two] and math.abs(map.Y[over[k]] - map.Y[over[far]]) < 2 then
					local a, b, c, d = high[k], high[far], high[one], high[two]
					local m, q = if turn > 0 then 9 else 3, if turn > 0 then 1 else 7
					local r, o = if turn > 0 then 7 else 1, if turn > 0 then 3 else 9
					if math.max(math.abs(a[m] - b[q]), math.abs(a[m] - c[r]), math.abs(a[m] - d[o])) < 0.5 then
						link(over[k], over[far], nil, 0, over[one], over[two])
					end
				end
			end
		end
		Pace.Rest()
	end

	-- ------------------------------------------------------------ Between the eggs
	for _, s in L.spaces do
		local name = s.name
		if not eggRooms[name] then
			continue
		end
		local flat, mine = whole[name], map.Floors[name]
		local at: { [number]: number } = {}
		local order: { { number } } = {}
		for _, t in L.floors[name] do
			local k, one, two, far = keyOf(t.i, t.j), keyOf(t.i + 1, t.j), keyOf(t.i, t.j + 1), keyOf(t.i + 1, t.j + 1)
			local y = flat[k]
			if y and flat[one] == y and flat[two] == y and flat[far] == y then
				local node = patch(FLOOR, name, (t.i + 1) * T, y, (t.j + 1) * T, UP, ALONG_X, ALONG_Z, 0.5, 0.5, 0)
				if node then
					at[keyOf(t.i + 1, t.j + 1)] = node
					table.insert(order, { t.i + 1, t.j + 1, node })
				end
			end
		end
		-- Free of all but an egg?
		local function open(i: number, j: number): boolean
			local k = keyOf(i, j)
			return mine[k] ~= nil or eggAt[k] ~= nil
		end
		for _, c in order do
			local i, j, node = c[1], c[2], c[3]
			if at[keyOf(i + 1, j)] and open(i, j - 1) and open(i, j) then
				link(node, at[keyOf(i + 1, j)])
			end
			if at[keyOf(i, j + 1)] and open(i - 1, j) and open(i, j) then
				link(node, at[keyOf(i, j + 1)])
			end
			for _, by in { { -1, -1 }, { 0, -1 }, { -1, 0 }, { 0, 0 } } do
				local k = keyOf(i + by[1], j + by[2])
				if mine[k] then
					link(node, mine[k])
				elseif eggAt[k] then
					map.Corners[k] = map.Corners[k] or {}
					table.insert(map.Corners[k], node)
				end
			end
		end
	end

	-- ------------------------------------------------------------ Walls
	local faceAt: { [string]: number } = {}
	local function faceFor(name: string, floor: number | false, top: number): number
		local k = `{name} {floor} {top}`
		if not faceAt[k] then
			table.insert(map.Faces, faceOf(spaces[name], floor, top))
			faceAt[k] = #map.Faces
		end
		return faceAt[k]
	end
	-- What meets at a grid point: each wall's way from it, and its first column on either side.
	type End = { u: { number }, angle: number, left: Column?, right: Column?, door: number }
	local ends: { [number]: { End } } = {}
	local points: { number } = {}
	local function meets(point: number, u: { number }, left: Column?, right: Column?, door: number)
		local list = ends[point]
		if not list then
			list = {}
			ends[point] = list
			table.insert(points, point)
		end
		table.insert(list, { u = u, angle = math.atan2(u[2], u[1]), left = left, right = right, door = door })
	end
	-- One column of patches, from bottom to top, with its links up, down, to the floor and to the ceiling.
	local function column(name: string, x: number, z: number, u: { number }, n: { number }, half: number, floor: number | false, top: number, from: number?, door: number): Column?
		local space = spaces[name]
		local fx, fz = x + n[1] * HALF, z + n[2] * HALF
		local sky = skyOf(heights[name], pieces[name], T, x + n[1] * 0.55, z + n[2] * 0.55)
		local bottom: number
		if from then
			bottom = from
		elseif floor then
			bottom = floor
		elseif stairs[name] then
			bottom = onStairs(stairs[name], x + n[1], z + n[2]) + BESIDE
		else
			return nil
		end
		-- Up to the roof, which may start higher than the wall does; or, against another room's wall, to its top.
		local meetsRoof = sky ~= nil and top > space.top
		local up = if meetsRoof then sky :: number else math.min(top, sky or space.top)
		local face = faceFor(name, floor, math.min(top, space.top))
		local many = math.max(1, Lists.Round((up - bottom) / ROW))
		local high = (up - bottom) / many
		local made: Column = { nodes = table.create(many), mid = { x, z }, u = u, n = n, half = half, top = up, room = name, face = face, door = door }
		if high < 1.5 then
			return made
		end
		local normal, along = { n[1], 0, n[2] }, { u[1], 0, u[2] }
		local before: number? = nil
		for r = 1, many do
			local node = patch(WALL, name, fx, bottom + (r - 0.5) * high, fz, normal, along, UP, half - 0.4, high / 2 - 0.35, face)
			made.nodes[r] = node or 0
			if node and before then
				link(before, node)
			end
			before = node
		end
		local first, last = made.nodes[1] :: number, made.nodes[many] :: number
		if floor and not from and first ~= 0 then
			for _, off in { 2, 1.2, 3 } do
				local to = map.Floors[name][keyOf((x + n[1] * off) // T, (z + n[2] * off) // T)]
				if to and math.abs(map.Y[to] - floor) < 0.1 then
					local slope = math.sqrt(0.5)
					local beside = map.Walls[name]
					local tile = keyOf((x + n[1] * off) // T, (z + n[2] * off) // T)
					beside[tile] = beside[tile] or {}
					table.insert(beside[tile], first)
					link(to, first, {
						{ at = { fx + n[1] * TUCK, floor + TUCK, fz + n[2] * TUCK }, out = normal, normal = { n[1] * slope, slope, n[2] * slope }, along = along, face = face },
					})
					break
				end
			end
		end
		if sky and meetsRoof and last ~= 0 then
			for _, off in { 2, 1.2, 3 } do
				local to = ceilings[name][keyOf((x + n[1] * off) // T, (z + n[2] * off) // T)]
				if to and math.abs(map.Y[to] - sky) < STEEP then
					local slope = math.sqrt(0.5)
					link(last, to, {
						{ at = { fx + n[1] * TUCK, sky - TUCK, fz + n[2] * TUCK }, out = normal, normal = { n[1] * slope, -slope, n[2] * slope }, along = along, face = face },
					})
					break
				end
			end
		end
		return made
	end
	-- From one column to the next along a wall: under the lower of their two roofs.
	local function under(c: Column, d: Column, one: number, two: number): boolean
		if math.abs(c.top - d.top) < 0.3 then
			return true
		end
		local spare = math.min(c.top, d.top) - BODY - 0.1
		if math.max(map.Y[one], map.Y[two]) > spare then
			return false
		end
		narrow(one, false, 1, spare - map.Y[one])
		narrow(two, false, 1, spare - map.Y[two])
		return true
	end
	for count, e in walls.edges do
		if count % 100 == 0 then
			Pace.Rest()
		end
		local x = e.axis == "x"
		local a = keyOf(e.i, e.j)
		local b = if x then keyOf(e.i + 1, e.j) else keyOf(e.i, e.j + 1)
		local mx, mz = (e.i + (if x then 0.5 else 0)) * T, (e.j + (if x then 0 else 0.5)) * T
		local u = if x then { 1, 0 } else { 0, 1 }
		local door = if e.door then e.door.index + 1 else 0
		local made: { Column | false } = { false, false }
		for side, name in { e.p or false, e.q or false } do
			if name then
				local s = if side == 1 then -1 else 1 -- before the line, or after it
				local n = if x then { 0, s } else { s, 0 }
				made[side] = column(name, mx, mz, u, n, T / 2, e.floors[side], e.top, if e.door then e.door.height else nil, door) or false
			end
		end
		-- Going along x, what is after the line (more z) is on the left as angles go round; along z it is on the right.
		local left, right = (if x then made[2] else made[1]) or nil, (if x then made[1] else made[2]) or nil
		meets(a, u, left :: any, right :: any, door)
		meets(b, { -u[1], -u[2] }, right :: any, left :: any, door)
	end
	for _, s in walls.slants do
		local ax, az, bx, bz = s.a[1] * T, s.a[2] * T, s.b[1] * T, s.b[2] * T
		local long = Lists.Hypot(bx - ax, bz - az)
		local u = { (bx - ax) / long, (bz - az) / long }
		local many = math.max(1, Lists.Round(long / T))
		local each = long / many
		local first: { Column | false }, last: { Column | false } = { false, false }, { false, false }
		for side, name in { s.right or false, s.left or false } do -- its right has the left as angles go round
			if not name then
				continue
			end
			local n = if side == 1 then { -u[2], u[1] } else { u[2], -u[1] }
			local before: Column? = nil
			for c = 1, many do
				local d = (c - 0.5) * each
				local made = column(name, ax + u[1] * d, az + u[2] * d, u, n, each / 2, s.floors[3 - side], s.top, nil, 0)
				if made and before then
					for r, node in made.nodes do
						local other = before.nodes[r]
						if node ~= 0 and other and other ~= 0 and under(before, made, other, node :: number) then
							link(other, node :: number)
						end
					end
				end
				if c == 1 then
					first[side] = made or false
				end
				if c == many then
					last[side] = made or false
				end
				before = made
			end
		end
		meets(keyOf(s.a[1], s.a[2]), u, first[1] or nil :: any, first[2] or nil :: any, 0)
		meets(keyOf(s.b[1], s.b[2]), { -u[1], -u[2] }, last[2] or nil :: any, last[1] or nil :: any, 0)
	end
	Pace.Rest()

	-- ------------------------------------------------------------ Round the corners
	-- Which of a column's patches is at that height, if any.
	local function rowAt(c: Column?, y: number): (number, number)
		local best, least, row = 0, 2.7, 0
		if c then
			for r, node in c.nodes do
				if node and node ~= 0 then
					local off = math.abs(map.Y[node] - y)
					if off < least then
						best, least, row = node, off, r
					end
				end
			end
		end
		return best, row
	end
	-- Is there wall at that height, whether or not it can be crawled on?
	local function stands(c: Column?, y: number): boolean
		if not c then
			return false
		end
		local face = map.Faces[c.face]
		return c.door == 0 or y > (L.openings[c.door].height + face.floor) and y < c.top + 0.5
	end
	for count, point in points do
		if count % 100 == 0 then
			Pace.Rest()
		end
		local list = ends[point]
		table.sort(list, function(p, q)
			return p.angle < q.angle
		end)
		local i, j = Lists.Of(point)
		local px, pz = i * T, j * T
		-- What stands where the walls meet, as a pilaster does: nothing goes round there.
		local posts: { Box } = {}
		for _, box in cells[keyOf(px // CELL, pz // CELL)] or {} do
			local dx, dz = px - box.x, pz - box.z
			if not box.wall and not box.frame and math.abs(dx * box.ux + dz * box.uz) < box.hu + HALF + BODY and math.abs(dz * box.ux - dx * box.uz) < box.hv + HALF + 0.1 then
				table.insert(posts, box)
			end
		end
		local function blocked(y0: number, y1: number): boolean
			for _, box in posts do
				if box.y0 < math.max(y0, y1) + BODY and box.y1 > math.min(y0, y1) - BODY then
					return true
				end
			end
			return false
		end
		for m, one in list do
			local c = one.left
			if not c then
				continue
			end
			for r, node in c.nodes do
				if not node or node == 0 then
					continue
				end
				local y = map.Y[node]
				-- The next wall round that stands at this height. Through a doorway's opening on the way.
				local door, through, lintel = 0, 0, math.huge -- lintel: the top of what it goes through
				for more = 1, #list do
					local two = list[(m + more - 1) % #list + 1]
					local d = two.right
					local tall = if d then stands(d, y) else two.door == 0
					if not tall then
						if two.door ~= 0 then
							if d then
								lintel = L.openings[two.door].height + map.Faces[d.face].floor
							end
							if d and y > L.openings[two.door].height + map.Faces[d.face].floor then
								break -- over the doorway, not through it
							end
							door, through = two.door, two.angle
						end
						continue
					end
					local other, row = rowAt(d, y)
					if not d or other == 0 or d.room ~= c.room and door == 0 then
						break
					end
					if lintel < math.huge then -- under it, not against it
						local spare = lintel - BODY - 0.2
						if math.max(y, map.Y[other]) > spare then
							break
						end
						narrow(node, false, 1, spare - y)
						narrow(other, false, 1, spare - map.Y[other])
					end
					local turn = (two.angle - one.angle) % TAU
					if turn < 1e-6 then
						turn = TAU
					end
					if math.abs(turn - math.pi) < 0.27 then -- straight on
						if blocked(y, map.Y[other]) then
							break
						end
						if not under(c, d, node, other) then
							break
						end
						link(node, other, nil, door)
						for _, by in { -1, 1 } do
							local mine, next = c.nodes[r + by], d.nodes[row + by]
							if mine and next and mine ~= 0 and next ~= 0 and not blocked(y, map.Y[next]) and under(c, d, node, next) then
								link(node, next, nil, door, mine, other)
							end
						end
						break
					end
					local bends: { Bend }
					local ym = (y + map.Y[other]) / 2
					-- How far the frame of the doorway it goes through stands along the wall, and out of it.
					local wide, deep = 0, HALF
					if door ~= 0 then
						for _, name in { c.room, d.room } do
							local style = TrimStyles.For(spaces[name]).door
							if style then
								wide = math.max(wide, if style[1] == "pylon" then 1.3 elseif style[1] == "beam" then 1 else Sizes.Casing)
								deep = 0.95
							end
						end
					end
					local n1, n2, u1, u2 = c.n, d.n, one.u, two.u
					local function corner(u: { number }, n: { number }, s: number, out: number, slant: number): Bend
						local nx, nz = n[1] - u[1] * slant, n[2] - u[2] * slant
						local size = Lists.Hypot(nx, nz)
						return {
							at = { px + u[1] * s + n[1] * out, ym, pz + u[2] * s + n[2] * out },
							out = { 0, 0, 0 },
							normal = { nx / size, 0, nz / size },
							along = UP,
							face = 0,
						}
					end
					if door ~= 0 and wide > 0 and turn > 1.2 * math.pi and turn < 1.6 * math.pi then
						-- From the wall the doorway is in, round its frame and through it, on to a wall beside it.
						local first = math.abs((through - one.angle) % TAU - math.pi) < 0.3
						local uf, nf, us, ns = if first then u1 else u2, if first then n1 else n2, if first then u2 else u1, if first then n2 else n1
						local last = corner(us, ns, deep + BODY, HALF, 0)
						last.out, last.face = { ns[1], 0, ns[2] }, if first then d.face else c.face
						bends = {
							corner(uf, nf, wide - HALF + 0.1, deep, 0),
							corner(uf, nf, -JAMB, deep, 1),
							last,
						}
						if not first then
							bends = reversed(bends)
						end
					elseif turn < 1.6 * math.pi then
						local half = one.angle + turn / 2
						local by = 1 / math.sin(turn / 2)
						local bx, bz = math.cos(half), math.sin(half)
						local tuck = if turn < 0.9 * math.pi then TUCK else 0
						bends = {
							{
								at = { px + bx * by * (HALF + tuck), ym, pz + bz * by * (HALF + tuck) },
								out = { bx * by, 0, bz * by },
								normal = { bx, 0, bz },
								along = UP,
								face = c.face,
							},
						}
						if turn < math.pi then -- in a corner, each keeps off the other's mouldings
							local spare = c.half - (HALF + 0.35 + BODY) / math.tan(math.min(turn, math.pi / 2) / 2)
							narrow(node, true, -(one.u[1] * c.u[1] + one.u[2] * c.u[2]), spare)
							narrow(other, true, -(two.u[1] * d.u[1] + two.u[2] * d.u[2]), spare)
						end
					else
						-- Round the end of a wall: over the frame of the doorway it is beside, and across.
						bends = {
							corner(u1, n1, wide - HALF + 0.1, deep, 0),
							corner(u1, n1, -JAMB, deep, 1),
							corner(u2, n2, -JAMB, deep, 1),
							corner(u2, n2, wide - HALF + 0.1, deep, 0),
						}
					end
					if door ~= 0 or not blocked(y, map.Y[other]) then
						link(node, other, bends, door)
					end
					break
				end
			end
		end
	end

	-- ------------------------------------------------------------ No wider than the next one
	-- A patch keeps inside its neighbours' free width as well as its own: then a straight way between two is free too.
	local a0, a1, b0, b1 = table.clone(map.A0), table.clone(map.A1), table.clone(map.B0), table.clone(map.B1)
	local function within(k: number, axis: { { number } }, low: { number }, high: { number }, low1: { number }, high1: { number }, to: number, dx: number, dy: number, dz: number)
		local v, w = axis[k], axis[to]
		if math.abs(dx * v[1] + dy * v[2] + dz * v[3]) > 0.15 then
			return
		end
		local same = v[1] * w[1] + v[2] * w[2] + v[3] * w[3]
		if same > 0.9 then
			low[k], high[k] = math.max(low[k], low1[to]), math.min(high[k], high1[to])
		elseif same < -0.9 then
			low[k], high[k] = math.max(low[k], -high1[to]), math.min(high[k], -low1[to])
		end
	end
	for _, l in links do
		local a, b = l[1], l[2]
		if (l[3] and map.Kind[a] ~= FLOOR) or map.Kind[a] ~= map.Kind[b] or l[5] ~= 0 then
			continue
		end
		local dx, dy, dz = map.X[b] - map.X[a], map.Y[b] - map.Y[a], map.Z[b] - map.Z[a]
		within(a, map.A, map.A0, map.A1, a0, a1, b, dx, dy, dz)
		within(b, map.A, map.A0, map.A1, a0, a1, a, dx, dy, dz)
		within(a, map.B, map.B0, map.B1, b0, b1, b, dx, dy, dz)
		within(b, map.B, map.B0, map.B1, b0, b1, a, dx, dy, dz)
	end
	-- Is it free all the way to where the next one begins? A thing may stand between the two.
	local function toward(k: number, to: number): boolean
		if map.Kind[k] == FLOOR and map.N[k][2] < 0.999 then
			return true
		end
		local dx, dy, dz = map.X[to] - map.X[k], map.Y[to] - map.Y[k], map.Z[to] - map.Z[k]
		local v, w = map.A[k], map.B[k]
		local s, t = dx * v[1] + dy * v[2] + dz * v[3], dx * w[1] + dy * w[2] + dz * w[3]
		if math.abs(s) > math.abs(t) then
			return (if s > 0 then a1[k] else -a0[k]) > math.min(math.abs(s) / 2 - 0.6, wideA[k] - 0.2)
		end
		return (if t > 0 then b1[k] else -b0[k]) > math.min(math.abs(t) / 2 - 0.6, wideB[k] - 0.2)
	end
	-- Is that way clear of all that hangs and stands? Along the middle and both edges of what is free.
	local function open(l: { any }): boolean
		local a, b, bends = l[1], l[2], l[3]
		local n, m = map.N[a], map.N[b]
		local stops: { { number } } = { { map.X[a] + n[1] * AIR, map.Y[a] + n[2] * AIR, map.Z[a] + n[3] * AIR } }
		for _, bend in bends or {} do
			local out = AIR + CrawlMap.Out(map, bend.face, bend.at[2]) * (if bend.out[1] ~= 0 or bend.out[3] ~= 0 then 1 else 0)
			table.insert(stops, { bend.at[1] + bend.normal[1] * out, bend.at[2] + bend.normal[2] * out, bend.at[3] + bend.normal[3] * out })
		end
		table.insert(stops, { map.X[b] + m[1] * AIR, map.Y[b] + m[2] * AIR, map.Z[b] + m[3] * AIR })
		local dx, dy, dz = map.X[b] - map.X[a], map.Y[b] - map.Y[a], map.Z[b] - map.Z[a]
		-- To the side of it: the way along the patch that it goes less.
		local v, low, high = map.A[a], map.A0[a], map.A1[a]
		if math.abs(dx * v[1] + dy * v[2] + dz * v[3]) > math.abs(dx * map.B[a][1] + dy * map.B[a][2] + dz * map.B[a][3]) then
			v, low, high = map.B[a], map.B0[a], map.B1[a]
		end
		for _, off in if bends then { 0 } else { low, 0, high } do
			for k = 1, #stops - 1 do
				local p, q = stops[k], stops[k + 1]
				if struck(cells, nil, p[1] + v[1] * off, p[2] + v[2] * off, p[3] + v[3] * off, q[1] + v[1] * off, q[2] + v[2] * off, q[3] + v[3] * off, if bends then AIR - 0.12 else AIR - 0.02) then
					return false
				end
			end
		end
		return true
	end
	-- Does a patch reach the corner it shares with three others, where a way from corner to corner passes it?
	local function reaches(k: number, x: number, y: number, z: number): boolean
		local dx, dy, dz = x - map.X[k], y - map.Y[k], z - map.Z[k]
		local v, w = map.A[k], map.B[k]
		local s, t = dx * v[1] + dy * v[2] + dz * v[3], dx * w[1] + dy * w[2] + dz * w[3]
		return (if s > 0 then map.A1[k] - s else s - map.A0[k]) > -0.5 and (if t > 0 then map.B1[k] - t else t - map.B0[k]) > -0.5
	end

	-- ------------------------------------------------------------ The links, by the patch they start at
	local count = table.create(map.Count + 1, 0)
	local seen: { [number]: boolean } = {}
	local kept = {}
	for _, l in links do
		local a, b = l[1], l[2]
		if l[5] ~= 0 then
			local x, y, z = (map.X[a] + map.X[b]) / 2, (map.Y[a] + map.Y[b]) / 2, (map.Z[a] + map.Z[b]) / 2
			if not reaches(l[5], x, y, z) or not reaches(l[6], x, y, z) then
				continue
			end
		elseif not l[3] and map.Kind[a] == FLOOR and map.Kind[b] == FLOOR and l[4] == 0 and not (toward(a, b) and toward(b, a)) then
			continue
		end
		if (map.Kind[a] ~= FLOOR or map.Kind[b] ~= FLOOR) and not open(l) then
			continue
		end
		local id = math.min(a, b) * 1048576 + math.max(a, b)
		if a ~= b and not (seen[id] and l[4] == 0) then
			seen[id] = true
			count[a] += 1
			count[b] += 1
			table.insert(kept, l)
		end
	end
	local at = 1
	for k = 1, map.Count + 1 do
		map.First[k] = at
		at += count[k]
	end
	local place = table.clone(map.First)
	for n, l in kept do
		if n % 5000 == 0 then
			Pace.Rest()
		end
		local a, b, bends, door = l[1], l[2], l[3], l[4]
		local long, x, y, z, turn = 0, map.X[a], map.Y[a], map.Z[a], 0
		local function on(p: number, q: number, r: number)
			long += math.sqrt((p - x) ^ 2 + (q - y) ^ 2 + (r - z) ^ 2)
			x, y, z = p, q, r
		end
		if bends then
			table.insert(map.Bends, bends)
			turn = #map.Bends
			for _, bend in bends do
				on(bend.at[1], bend.at[2], bend.at[3])
			end
		end
		on(map.X[b], map.Y[b], map.Z[b])
		for side = 1, 2 do
			local from, to = if side == 1 then a else b, if side == 1 then b else a
			local s = place[from]
			place[from] = s + 1
			map.To[s], map.Long[s], map.Turn[s], map.Door[s] = to, math.max(long, STEP), if side == 1 then turn else -turn, door
		end
	end
	return map
end

-- ---------------------------------------------------------------- Asking it
local AROUND = { { 0, 0 }, { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 1, 1 }, { 1, -1 }, { -1, 1 }, { -1, -1 } }

function CrawlMap.At(map: Map, x: number, y: number, z: number): number?
	local T = map.Tile
	local i, j = x // T, z // T
	local best: number?, least = nil, math.huge
	for _, mine in map.Floors do
		for _, by in AROUND do
			local node = mine[keyOf(i + by[1], j + by[2])]
			if node then
				local far = (map.X[node] - x) ^ 2 + 4 * (map.Y[node] - y) ^ 2 + (map.Z[node] - z) ^ 2
				if far < least then
					best, least = node, far
				end
			end
		end
	end
	return best
end

function CrawlMap.Clear(map: Map, closed: { [number]: boolean }, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, spare: number): boolean
	return not struck(map.Cells, closed, x0, y0, z0, x1, y1, z1, spare)
end

function CrawlMap.About(map: Map, patch: number): (number?, { number })
	local room = map.Room[patch]
	local key = keyOf(map.X[patch] // map.Tile, map.Z[patch] // map.Tile)
	local over, beside = map.Ceilings[room], map.Walls[room]
	-- The ceiling, or the nearest of it that is free: a lamp may hang right over them.
	local best: number?, least = nil, math.huge
	if over then
		local i, j = map.X[patch] // map.Tile, map.Z[patch] // map.Tile
		for di = -2, 2 do
			for dj = -2, 2 do
				local k = over[keyOf(i + di, j + dj)]
				if k and di * di + dj * dj < least and map.First[k + 1] > map.First[k] then
					best, least = k, di * di + dj * dj
				end
			end
		end
	end
	return best, if beside then beside[key] or {} else {}
end

function CrawlMap.Field(map: Map, field: { [number]: number }, from: number, closed: { [number]: boolean }, costs: { number }, reach: number, near: { number }?)
	table.clear(field)
	local First, To, Long, Door, Kind = map.First, map.To, map.Long, map.Door, map.Kind
	local waiting: { { number } } = { { from } } -- by how far, STEP at a time
	field[from] = 0
	for _, k in near or {} do
		field[k] = 0
		table.insert(waiting[1], k)
	end
	local n, last = 1, 1
	while n <= last do
		local list = waiting[n]
		if list then
			local m = 1
			while m <= #list do
				local k = list[m]
				m += 1
				local far = field[k]
				if far // STEP + 1 < n then -- since found nearer
					continue
				end
				for s = First[k], First[k + 1] - 1 do
					local door = Door[s]
					if door ~= 0 and closed[door] then
						continue
					end
					local to = To[s]
					-- What it costs is where the way leads from, to the player: the patch it is on now
					local next = far + Long[s] * costs[Kind[to]]
					local was = field[to]
					if next < reach and (not was or next < was) then
						field[to] = next
						local slot = next // STEP + 1
						local there = waiting[slot]
						if there then
							table.insert(there, to)
						else
							waiting[slot] = { to }
							last = math.max(last, slot)
						end
					end
				end
			end
		end
		n += 1
	end
end

return CrawlMap
