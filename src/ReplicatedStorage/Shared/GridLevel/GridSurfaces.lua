--!strict
--[[
	GridSurfaces: the tile grid projected onto a room's surfaces, as line
	segments for the debug gizmos (GridLevelController). Pure: worked out from
	the same GridMap the server built the level from, so it matches the parts.

	  - Floor:   the grid lines on the floor, stopping at the inside face of
	             any wall standing on it (posts too); where no wall stands (a
	             doorway) they run to the tile edge. Plus the floor's outline
	             along those faces.
	  - Walls:   on every inside wall face: horizontal lines every Tile studs
	             up to the ceiling, vertical lines on the grid points and at
	             the faces' ends (corners, door jambs, lintel edges).
	  - Ceiling: as the floor, on the ceiling's underside (a container's
	             ceiling covers the round room inside it).
	  - Paintings (when asked): every inside wall face's grid cells shared out
	             into rectangles, one painting each. Only cells the face fully
	             covers count (no doorways; the lintel over one does), in the
	             band from Bottom to TopEdge studs above the floor (the same in
	             every room, cut off by a lower ceiling). Corridors shorter than
	             MinCorridor studs (the short links between rooms) and the
	             spaces listed in None (the lift) get none. Each painting picks a random size
	             up to MaxWide x MaxHigh cells and shrinks to the biggest that
	             fits, so every cell is used. Seeded per face, so it's stable.

	Every end is exact: along any line the geometry only changes at k * Tile
	and k * Tile +- WallThickness / 2, so each stretch between those is
	tested once at its middle.

	local index = GridSurfaces.Index(map, settings)   -- once per build
	GridSurfaces.Build(index, roomName, paint?) -> { Floor, Walls, Ceiling, Paintings }
	  Floor, Walls, Ceiling: flat lists of points, segment k runs from
	  list[2k-1] to list[2k]. Paintings: { { CFrame, Size, Color } }, thin
	  boxes just off the wall (empty unless `paint` is given).
]]

local GridMap = require(script.Parent.GridMap)

export type Settings = {
	Tile: number,
	WallThickness: number,
	CeilingThickness: number,
	[string]: any,
}

export type Index = {
	T: number,
	half: number,
	map: GridMap.Map,
	edgesX: { [number]: { number } }, -- wall pieces along X: { bottom, top }
	edgesZ: { [number]: { number } },
	posts: { [number]: { number } },
	heights: { number }, -- every height a piece starts or stops at
}

export type Painting = {
	CFrame: CFrame,
	Size: Vector3,
	Color: Color3,
	Cells: Vector2,
	Face: Vector3, -- the middle of the slot on the wall face
	Normal: Vector3, -- out of the wall, into the room
}
export type Surfaces = { Floor: { Vector3 }, Walls: { Vector3 }, Ceiling: { Vector3 }, Paintings: { Painting } }

-- One wall face's cells in the painting band: rows R0..R1 (cell r spans r*T..(r+1)*T up),
-- columns K0..K1 along. Fits(r, k, w, h): those cells are all on the face. Rect(r, k, w,
-- h, gap): the face area they cover, gap in from each edge (along a0, a1; up y0, y1).
export type FaceGrid = {
	AlongX: boolean,
	Line: number,
	Side: number,
	Normal: Vector3,
	R0: number,
	R1: number,
	K0: number,
	K1: number,
	Cell: (number, number) -> boolean,
	Fits: (number, number, number, number) -> boolean,
	Rect: (number, number, number, number, number) -> (number, number, number, number),
}

-- How wall faces are shared out into paintings (GridConfig Painting*).
export type Paint = {
	Bottom: number, -- studs above the floor: the band's lowest edge
	TopEdge: number, -- studs above the floor: the band's highest edge (never above the ceiling)
	MaxWide: number, -- cells
	MaxHigh: number, -- cells
	Gap: number, -- studs each painting is drawn in from its cells' edges
	Seed: number,
	MinCorridor: number, -- studs: shorter corridors get no paintings
	None: { string }?, -- spaces that get no paintings
}

local EPS = 0.01 -- how far either side of a line to test
local OFFSET = 0.05 -- lines are drawn this far off their surface, into the room

local GridSurfaces = {}

local function key(i: number, j: number): number
	return i * 4096 + j
end

function GridSurfaces.Index(map: GridMap.Map, settings: Settings): Index
	local CT = settings.CeilingThickness
	local edgesX, edgesZ, posts = {}, {}, {}
	local seen: { [number]: boolean } = { [0] = true }
	local heights = { 0 }
	local function height(y: number)
		if not seen[y] then
			seen[y] = true
			table.insert(heights, y)
		end
	end
	for _, e in map.edges do
		local top = e.height + CT
		local bottom = if e.opening then e.opening.height else 0
		if bottom < top then
			local into = if e.axis == "x" then edgesX else edgesZ
			into[key(e.i, e.j)] = { bottom, top }
			height(bottom)
			height(top)
		end
	end
	for _, p in map.posts do
		posts[key(p.i, p.j)] = { p.bottom, p.height + CT }
		height(p.bottom)
	end
	for _, space in map.spaces do
		height(space.height)
	end
	table.sort(heights)
	return {
		T = settings.Tile,
		half = settings.WallThickness / 2,
		map = map,
		edgesX = edgesX,
		edgesZ = edgesZ,
		posts = posts,
		heights = heights,
	}
end

local function solid(span: { number }?, y: number): boolean
	return span ~= nil and span[1] < y and y < span[2]
end

-- Is the point inside a wall, lintel or post?
local function blocked(ix: Index, x: number, y: number, z: number): boolean
	local T, half = ix.T, ix.half
	local i, j = math.floor(x / T + 0.5), math.floor(z / T + 0.5)
	local nearX, nearZ = math.abs(x - i * T) < half, math.abs(z - j * T) < half
	if nearX and nearZ then
		return solid(ix.posts[key(i, j)], y)
	elseif nearX then
		return solid(ix.edgesZ[key(i, math.floor(z / T))], y)
	elseif nearZ then
		return solid(ix.edgesX[key(math.floor(x / T), j)], y)
	end
	return false
end

-- Is the point over the room's floor (roof: or under its ceiling, which also covers a room inside it)?
local function inRoom(ix: Index, x: number, z: number, room: string, roof: boolean): boolean
	local column = ix.map.tiles[math.floor(x / ix.T)]
	local name = column and column[math.floor(z / ix.T)]
	if name == nil then
		return false
	elseif name == room then
		return true
	end
	return roof and ix.map.spaces[name].inside == room
end

-- Every place along [k0 * T, k1 * T] the geometry can change: k * T and k * T +- half.
local function cuts(ix: Index, k0: number, k1: number): { number }
	local T, half = ix.T, ix.half
	local out = {}
	for k = k0, k1 do
		for _, v in { k * T - half, k * T, k * T + half } do
			if v >= k0 * T and v <= k1 * T and (#out == 0 or v > out[#out]) then
				table.insert(out, v)
			end
		end
	end
	return out
end

local function onGrid(ix: Index, v: number): boolean
	return math.abs(v - math.floor(v / ix.T + 0.5) * ix.T) < 1e-6
end

-- A point on line `c` (across) at `m` (along), `d` off it across. Lines run along X when alongX.
local function at(alongX: boolean, m: number, c: number, d: number): (number, number)
	if alongX then
		return m, c + d
	end
	return c + d, m
end

local function push(out: { Vector3 }, alongX: boolean, m0: number, m1: number, c: number, y0: number, y1: number)
	if alongX then
		table.insert(out, Vector3.new(m0, y0, c))
		table.insert(out, Vector3.new(m1, y1, c))
	else
		table.insert(out, Vector3.new(c, y0, m0))
		table.insert(out, Vector3.new(c, y1, m1))
	end
end

-- Grid and outline on a level surface of the room: pieces tested at height `test`, lines drawn at `draw`.
local function level(ix: Index, space: any, test: number, draw: number, roof: boolean, out: { Vector3 })
	local room = space.name
	local function isBlocked(x: number, z: number): boolean
		return blocked(ix, x, test, z)
	end
	local function free(x: number, z: number): boolean
		return inRoom(ix, x, z, room, roof) and not isBlocked(x, z)
	end
	for _, alongX in { true, false } do
		local along = if alongX then cuts(ix, space.x0, space.x1) else cuts(ix, space.z0, space.z1)
		local across = if alongX then cuts(ix, space.z0, space.z1) else cuts(ix, space.x0, space.x1)
		for _, c in across do
			local grid = onGrid(ix, c)
			local start: number? = nil
			for n = 1, #along - 1 do
				local m = (along[n] + along[n + 1]) / 2
				local px, pz = at(alongX, m, c, -EPS)
				local qx, qz = at(alongX, m, c, EPS)
				local show
				if grid then
					-- A grid line: open floor both sides, the room's on at least one.
					show = not isBlocked(px, pz)
						and not isBlocked(qx, qz)
						and (inRoom(ix, px, pz, room, roof) or inRoom(ix, qx, qz, room, roof))
				else
					-- A wall's inside face: the room's open floor one side, the wall the other.
					show = (free(px, pz) and isBlocked(qx, qz)) or (free(qx, qz) and isBlocked(px, pz))
				end
				if show then
					start = start or along[n]
				elseif start then
					push(out, alongX, start, along[n], c, draw, draw)
					start = nil
				end
			end
			if start then
				push(out, alongX, start, along[#along], c, draw, draw)
			end
		end
	end
end

-- Which side of face line `c` the room is on at (m, y): -1, 1, or 0 if no face of the room there.
local function faceSide(ix: Index, room: string, alongX: boolean, m: number, c: number, y: number): number
	local px, pz = at(alongX, m, c, -EPS)
	local qx, qz = at(alongX, m, c, EPS)
	local bp, bq = blocked(ix, px, y, pz), blocked(ix, qx, y, qz)
	if bq and not bp and inRoom(ix, px, pz, room, false) then
		return -1
	elseif bp and not bq and inRoom(ix, qx, qz, room, false) then
		return 1
	end
	return 0
end

-- A stable number for a face, to seed its paintings.
local function faceSeed(room: string, alongX: boolean, c: number, side: number, seed: number): number
	local h = seed * 7919 + (if alongX then 1 else 2) * 131 + side * 17 + math.floor(c * 2) * 101
	for k = 1, #room do
		h = (h * 31 + string.byte(room, k)) % 2147483647
	end
	return h
end

-- One wall face's grid cells (the room's side `side` of face line `c`), in the painting band.
local function faceGrid(
	ix: Index,
	alongX: boolean,
	c: number,
	side: number,
	along: { number },
	ys: { number },
	sides: { { number } },
	top: number,
	paint: Paint
): FaceGrid?
	local T = ix.T
	local n = #along - 1 -- stretches along
	-- Rows of cells: [r * T, (r + 1) * T], inside the band and under the ceiling.
	local r0 = math.ceil(paint.Bottom / T - 1e-6)
	local r1 = math.floor(math.min(paint.TopEdge, top) / T + 1e-6) - 1
	if r1 < r0 then
		return nil
	end
	-- Columns: the grid columns along, each with its middle stretch.
	local k0, k1 = math.floor(along[1] / T + 1e-6), math.ceil(along[#along] / T - 1e-6) - 1
	local mid: { [number]: number } = {}
	for i = 1, n do
		local m = (along[i] + along[i + 1]) / 2
		local k = math.floor(m / T)
		local centre = (k + 0.5) * T
		if mid[k] == nil or math.abs(m - centre) < math.abs((along[mid[k]] + along[mid[k] + 1]) / 2 - centre) then
			mid[k] = i
		end
	end
	-- face[r][i]: stretch i is this face over the whole of row r.
	local face: { [number]: { boolean } } = {}
	for r = r0, r1 do
		local y0, y1 = r * T, (r + 1) * T
		local row = table.create(n, true)
		for b = 1, #ys - 1 do
			if ys[b] < y1 - 1e-6 and ys[b + 1] > y0 + 1e-6 then
				local band = sides[b]
				for i = 1, n do
					if band[i] ~= side then
						row[i] = false
					end
				end
			end
		end
		face[r] = row
	end
	local function cell(r: number, k: number): boolean
		local i = mid[k]
		return i ~= nil and face[r][i]
	end
	-- Cells k and k + 1 join along row r when the face runs unbroken between their middles.
	local function joins(r: number, k: number): boolean
		local a, b = mid[k], mid[k + 1]
		if a == nil or b == nil then
			return false
		end
		for i = a, b do
			if not face[r][i] then
				return false
			end
		end
		return true
	end
	-- Where a run of cells starts and ends along: out from the middles while the face goes on.
	local function reach(r: number, k: number, dir: number): number
		local i = mid[k]
		while
			i + dir >= 1
			and i + dir <= n
			and face[r][i + dir]
			and math.floor(((along[i + dir] + along[i + dir + 1]) / 2) / T) == k
		do
			i += dir
		end
		return if dir < 0 then along[i] else along[i + 1]
	end

	-- Whether cells k .. k + w - 1 of rows r .. r + h - 1 are all on the face, joined along.
	local function fits(r: number, k: number, w: number, h: number): boolean
		if r < r0 or r + h - 1 > r1 then
			return false
		end
		for rr = r, r + h - 1 do
			for kk = k, k + w - 1 do
				if not cell(rr, kk) then
					return false
				end
				if kk < k + w - 1 and not joins(rr, kk) then
					return false
				end
			end
		end
		return true
	end
	-- The face area those cells cover, `gap` in from every edge: along a0, a1 and height y0, y1.
	local function rect(r: number, k: number, w: number, h: number, gap: number): (number, number, number, number)
		local a0, a1 = -math.huge, math.huge
		for rr = r, r + h - 1 do
			a0 = math.max(a0, reach(rr, k, -1))
			a1 = math.min(a1, reach(rr, k + w - 1, 1))
		end
		return a0 + gap, a1 - gap, r * T + gap, (r + h) * T - gap
	end
	return {
		AlongX = alongX,
		Line = c,
		Side = side,
		Normal = if alongX then Vector3.new(0, 0, side) else Vector3.new(side, 0, 0),
		R0 = r0,
		R1 = r1,
		K0 = k0,
		K1 = k1,
		Cell = cell,
		Fits = fits,
		Rect = rect,
	}
end

-- The middle of a face area on the wall face, and the point `out` studs into the room.
function GridSurfaces.Point(grid: FaceGrid, along: number, y: number, out: number?): Vector3
	local d = grid.Line + grid.Side * (out or 0)
	return if grid.AlongX then Vector3.new(along, y, d) else Vector3.new(d, y, along)
end

-- Shares one face out into paintings of random sizes, every cell used.
local function fillFace(grid: FaceGrid, room: string, paint: Paint, out: { Painting })
	local alongX, c, side = grid.AlongX, grid.Line, grid.Side
	local r0, r1, k0, k1 = grid.R0, grid.R1, grid.K0, grid.K1
	local rng = Random.new(faceSeed(room, alongX, c, side, paint.Seed))
	local used: { [number]: { [number]: boolean } } = {}
	for r = r0, r1 do
		used[r] = {}
	end
	local function free(r: number, k: number, w: number, h: number): boolean
		if not grid.Fits(r, k, w, h) then
			return false
		end
		for rr = r, r + h - 1 do
			for kk = k, k + w - 1 do
				if used[rr][kk] then
					return false
				end
			end
		end
		return true
	end
	for r = r0, r1 do
		for k = k0, k1 do
			if not grid.Cell(r, k) or used[r][k] then
				continue
			end
			-- A random size, shrunk to the biggest that fits (1 x 1 always does).
			local wantW, wantH = rng:NextInteger(1, paint.MaxWide), rng:NextInteger(1, paint.MaxHigh)
			local bestW, bestH = 1, 1
			for h = wantH, 1, -1 do
				for w = wantW, 1, -1 do
					if w * h > bestW * bestH and free(r, k, w, h) then
						bestW, bestH = w, h
					end
				end
			end
			for rr = r, r + bestH - 1 do
				for kk = k, k + bestW - 1 do
					used[rr][kk] = true
				end
			end
			local a0, a1, y0, y1 = grid.Rect(r, k, bestW, bestH, paint.Gap)
			if a1 <= a0 or y1 <= y0 then
				continue
			end
			local m, y = (a0 + a1) / 2, (y0 + y1) / 2
			local thin = 0.04
			table.insert(out, {
				CFrame = CFrame.new(GridSurfaces.Point(grid, m, y, OFFSET + 0.02)),
				Size = if alongX then Vector3.new(a1 - a0, y1 - y0, thin) else Vector3.new(thin, y1 - y0, a1 - a0),
				Color = Color3.fromHSV(rng:NextNumber(), 0.55, 0.9),
				Cells = Vector2.new(bestW, bestH),
				Face = GridSurfaces.Point(grid, m, y),
				Normal = grid.Normal,
			})
		end
	end
end

-- grids: collect each face's cell grid instead of filling it with paintings.
local function walls(
	ix: Index,
	space: any,
	out: { Vector3 },
	paint: Paint?,
	paintings: { Painting },
	grids: { FaceGrid }?
)
	local room, T, top = space.name, ix.T, space.height
	-- Height bands: between every height a piece starts or stops at, up to the ceiling.
	local ys = {}
	for _, y in ix.heights do
		if y >= 0 and y < top then
			table.insert(ys, y)
		end
	end
	table.insert(ys, top)
	local function bandOf(y: number): number?
		for b = 1, #ys - 1 do
			if ys[b] < y and y < ys[b + 1] then
				return b
			end
		end
		return nil
	end
	for _, alongX in { true, false } do
		local along = if alongX then cuts(ix, space.x0, space.x1) else cuts(ix, space.z0, space.z1)
		local across = if alongX then cuts(ix, space.z0, space.z1) else cuts(ix, space.x0, space.x1)
		for _, c in across do
			if onGrid(ix, c) then
				continue -- faces stand half a wall off the grid lines
			end
			-- Which side the room's face is on, per stretch along and height band: sides[b][n].
			local sides: { { number } } = {}
			local any = false
			for b = 1, #ys - 1 do
				local y = (ys[b] + ys[b + 1]) / 2
				local row = table.create(#along - 1, 0)
				for n = 1, #along - 1 do
					local sd = faceSide(ix, room, alongX, (along[n] + along[n + 1]) / 2, c, y)
					row[n] = sd
					any = any or sd ~= 0
				end
				sides[b] = row
			end
			if not any then
				continue
			end
			if paint then
				for _, side in { -1, 1 } do
					local grid = faceGrid(ix, alongX, c, side, along, ys, sides, top, paint)
					if grid and grids then
						table.insert(grids, grid)
					elseif grid then
						fillFace(grid, room, paint, paintings)
					end
				end
			end
			-- Horizontal lines every T studs up (the floor and ceiling outlines are drawn with those).
			for y = T, top - 1e-6, T do
				local above, below = bandOf(y + EPS), bandOf(y - EPS)
				local start: number? = nil
				local side = 0
				for n = 1, #along - 1 do
					local s = if above then sides[above][n] else 0
					if s == 0 and below then
						s = sides[below][n] -- the bottom edge of a lintel
					end
					if s ~= 0 and (start == nil or s == side) then
						start, side = start or along[n], s
					else
						if start then
							push(out, alongX, start, along[n], c + side * OFFSET, y, y)
						end
						start, side = if s ~= 0 then along[n] else nil, s
					end
				end
				if start then
					push(out, alongX, start, along[#along], c + side * OFFSET, y, y)
				end
			end
			-- Vertical lines: on grid points across a face, and where a face ends.
			for v = 1, #along do
				local here = along[v]
				local y0: number? = nil
				local runSide = 0
				for b = 1, #ys - 1 do
					local sl = if v > 1 then sides[b][v - 1] else 0
					local sr = if v < #along then sides[b][v] else 0
					local side = 0
					if sl ~= sr then
						side = if sl ~= 0 then sl else sr -- a face ends here
					elseif sl ~= 0 and onGrid(ix, here) then
						side = sl -- a grid point across a face
					end
					if side ~= 0 and (y0 == nil or side == runSide) then
						y0, runSide = y0 or ys[b], side
					else
						if y0 then
							push(out, alongX, here, here, c + runSide * OFFSET, y0, ys[b])
						end
						y0, runSide = if side ~= 0 then ys[b] else nil, side
					end
				end
				if y0 then
					push(out, alongX, here, here, c + runSide * OFFSET, y0, ys[#ys])
				end
			end
		end
	end
end

-- The painting settings for a space, or nil where it gets none (short corridors, the None list).
local function paintFor(ix: Index, space: any, paint: Paint?): Paint?
	local long = math.max(space.x1 - space.x0, space.z1 - space.z0) * ix.T
	local short = space.kind == "Corridor" and long < (if paint then paint.MinCorridor else 0)
	local listed = paint ~= nil and paint.None ~= nil and table.find(paint.None, space.name) ~= nil
	return if short or listed then nil else paint
end

function GridSurfaces.Build(ix: Index, room: string, paint: Paint?): Surfaces
	local space = ix.map.spaces[room]
	local surfaces: Surfaces = { Floor = {}, Walls = {}, Ceiling = {}, Paintings = {} }
	if space == nil then
		return surfaces
	end
	level(ix, space, EPS, OFFSET, false, surfaces.Floor)
	level(ix, space, space.height - EPS, space.height - OFFSET, true, surfaces.Ceiling)
	walls(ix, space, surfaces.Walls, paintFor(ix, space, paint), surfaces.Paintings)
	return surfaces
end

-- Every wall face's cell grid in the painting band (none where the room gets no paintings).
function GridSurfaces.Faces(ix: Index, room: string, paint: Paint): { FaceGrid }
	local space = ix.map.spaces[room]
	local grids: { FaceGrid } = {}
	local hung = space and paintFor(ix, space, paint)
	if hung then
		walls(ix, space, {}, hung, {}, grids)
	end
	return grids
end

return GridSurfaces
