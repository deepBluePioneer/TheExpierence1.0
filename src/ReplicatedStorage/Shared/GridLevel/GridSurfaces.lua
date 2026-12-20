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

	Every end is exact: along any line the geometry only changes at k * Tile
	and k * Tile +- WallThickness / 2, so each stretch between those is
	tested once at its middle.

	local index = GridSurfaces.Index(map, settings)   -- once per build
	GridSurfaces.Build(index, roomName) -> { Floor, Walls, Ceiling }
	  each a flat list of points: segment k runs from list[2k-1] to list[2k].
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

export type Surfaces = { Floor: { Vector3 }, Walls: { Vector3 }, Ceiling: { Vector3 } }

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

local function walls(ix: Index, space: any, out: { Vector3 })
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

function GridSurfaces.Build(ix: Index, room: string): Surfaces
	local space = ix.map.spaces[room]
	local surfaces: Surfaces = { Floor = {}, Walls = {}, Ceiling = {} }
	if space == nil then
		return surfaces
	end
	level(ix, space, EPS, OFFSET, false, surfaces.Floor)
	level(ix, space, space.height - EPS, space.height - OFFSET, true, surfaces.Ceiling)
	walls(ix, space, surfaces.Walls)
	return surfaces
end

return GridSurfaces
