--!strict
--!native
--[[
	Walls: what stands on the grid lines. Stepped walls become flat angled ones,
	and walls reach from the lower floor beside them up past the ceiling.

	  Walls.Of(L) -> {
	    owner[tile]     the space it is (Lists.Key)
	    floorAt(name, i, j)  the height of a space's floor there, false on stairs
	    edges           { axis, i, j, p, q (the spaces beside it, before and
	                    after), floors { at p, at q } (false on stairs), space (whose
	                    wall it is), door { index, height }?, base, bottom, top }, in order
	    edgeAt.x, .z    the same by Lists.Key(i, j)
	    postAt[point]   { bottom, top, space, round? }: on every grid point a wall
	                    reaches; round where an angled wall starts
	    slants          { a, b, left, right, floors, space, base, top }: walls from
	                    grid point a to b that replace the stepped edges and posts there
	  }
	  Walls.Floors(L) -> space -> { { i, j, y, shape } }: its floor, cut along its
	    walls: the part of tile i, j that is the space's, as points in tiles; no
	    shape = all of it. y is its height, false on stairs.
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)

local key, of = Lists.Key, Lists.Of

local NEAR = 0.99 -- tiles: how far a flat wall may pass from the steps it replaces

type Point = { number }

local Walls = {}

-- The two grid points an edge joins.
local function endsOf(e: any): (number, number)
	return key(e.i, e.j), if e.axis == "x" then key(e.i + 1, e.j) else key(e.i, e.j + 1)
end

-- Follows each wall from door or junction to the next, and swaps its stepped
-- stretches for straight ones. Doors, corners, lone jogs and walls beside
-- stairs stay as they are.
local function flatten(walls: any)
	local at: { [number]: { any } }, points: { number } = {}, {} -- grid point -> its edges
	for _, e in walls.edges do
		local a, b = endsOf(e)
		for _, point in { a, b } do
			if not at[point] then
				at[point] = {}
				table.insert(points, point)
			end
			table.insert(at[point], e)
		end
	end
	-- The same all along a flat wall.
	local function alike(e: any, f: any): boolean
		return e.p == f.p and e.q == f.q and e.floors[1] == f.floors[1] and e.floors[2] == f.floors[2]
			or e.p == f.q and e.q == f.p and e.floors[1] == f.floors[2] and e.floors[2] == f.floors[1]
	end
	local function through(point: number): boolean
		local here = at[point]
		return #here == 2 and not here[1].door and not here[2].door and alike(here[1], here[2])
	end

	-- One straight wall if every corner is near enough to it, else two, split at the furthest.
	local function split(line: { Point }, path: { any }, stretch: { number })
		local from, to = stretch[1], stretch[#stretch]
		local a, b = line[from], line[to]
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local long = math.sqrt(dx * dx + dz * dz)
		local square = dx == 0 or dz == 0
		if square and #stretch == 2 then
			return -- already straight
		end
		local far, furthest = 0, 0
		for n = 2, #stretch - 1 do
			local p = line[stretch[n]]
			local x, z = p[1] - a[1], p[2] - a[2]
			local off = if long > 0 then math.abs(x * dz - z * dx) / long else math.sqrt(x * x + z * z)
			if off > far then
				far, furthest = off, n
			end
		end
		if far >= NEAR or square then
			split(line, path, table.move(stretch, 1, furthest, 1, {}))
			split(line, path, table.move(stretch, furthest, #stretch, 1, {}))
			return
		end
		local e, after = path[from], line[from + 1]
		-- Going +x, p (north) is on the left; going +z, q (east) is.
		local pLeft = if e.axis == "x" then after[1] > a[1] else after[2] < a[2]
		table.insert(walls.slants, {
			a = a,
			b = b,
			left = if pLeft then e.p else e.q,
			right = if pLeft then e.q else e.p,
			floors = if pLeft then e.floors else { [1] = e.floors[2], [2] = e.floors[1] },
			space = e.space,
			base = e.base,
			top = e.top,
		})
		for k = from, to - 1 do
			path[k].gone = true
			if k > from then
				walls.postAt[key(line[k][1], line[k][2])] = nil
			end
		end
		walls.postAt[key(a[1], a[2])].round = true
		walls.postAt[key(b[1], b[2])].round = true
	end

	local function straighten(line: { Point }, path: { any })
		-- The corners: where it turns, and which way (0 at its two ends).
		local last = #line
		local corners, turns = { 1 }, { 0 }
		for k = 2, last - 1 do
			local a, b, c = line[k - 1], line[k], line[k + 1]
			local turn = (b[1] - a[1]) * (c[2] - b[2]) - (b[2] - a[2]) * (c[1] - b[1])
			if turn ~= 0 then
				table.insert(corners, k)
				table.insert(turns, turn)
			end
		end
		table.insert(corners, last)
		table.insert(turns, 0)
		-- Steps turn left, right, left...; two turns the same way end a stretch.
		local n = 2
		while n < #corners do
			local m = n
			while turns[m + 1] == -turns[m] do
				m += 1
			end
			local stretch = table.move(corners, n, m, 1, {})
			if n == 2 and stretch[1] <= 3 then
				table.insert(stretch, 1, 1) -- a short bit left at a door joins in
			end
			if m == #corners - 1 and last - corners[m] <= 2 then
				table.insert(stretch, last)
			end
			local longest = 0
			for x = 2, #stretch do
				longest = math.max(longest, stretch[x] - stretch[x - 1])
			end
			if #stretch > 3 or #stretch == 3 and longest <= 3 then
				split(line, path, stretch)
			end
			n = m + 1
		end
	end

	local seen: { [any]: boolean } = {}
	local function follow(start: number, first: any)
		local line: { Point }, path = { { of(start) } }, {}
		local e, point = first, start
		while e and not seen[e] do
			seen[e] = true
			table.insert(path, e)
			local a, b = endsOf(e)
			point = if point == a then b else a
			table.insert(line, { of(point) })
			local here = at[point]
			e = if through(point) then (if here[1] == e then here[2] else here[1]) else nil
		end
		if path[1].floors[1] ~= false and path[1].floors[2] ~= false then
			straighten(line, path)
		end
	end
	for _, point in points do
		if not through(point) then
			for _, e in at[point] do
				if not e.door and not seen[e] then
					follow(point, e)
				end
			end
		end
	end
	for _, e in walls.edges do -- closed loops
		if not e.door and not seen[e] then
			follow((endsOf(e)), e)
		end
	end
	walls.edges = Lists.Filter(walls.edges, function(e: any)
		if e.gone then
			walls.edgeAt[e.axis][key(e.i, e.j)] = nil
		end
		return not e.gone
	end)
end

function Walls.Of(L: any): any
	local spaces: { [string]: any }, owner: { [number]: string } = {}, {}
	-- Boxes first, then the round room on top.
	for _, s in L.spaces do
		spaces[s.name] = s
		if s.tiles then
			for _, t in s.tiles do
				owner[key(t[1], t[2])] = s.name
			end
		else
			for i = s.box[1], s.box[2] - 1 do
				for j = s.box[3], s.box[4] - 1 do
					owner[key(i, j)] = owner[key(i, j)] or s.name
				end
			end
		end
	end
	-- A corridor with stairs has two levels.
	local levels: { [string]: { [number]: any } }, foot: { [string]: number } = {}, {}
	for _, s in L.stairs do
		local level: { [number]: any } = {}
		for _, t in s.beyond do
			level[key(t[1], t[2])] = s.past
		end
		for a = s.a0, s.a1 - 1 do
			for b = s.b0, s.b1 - 1 do
				level[if s.axis == "x" then key(a, b) else key(b, a)] = false
			end
		end
		levels[s.name] = level
		foot[s.name] = math.min(s.y0, s.y1)
	end
	local function floorAt(name: string, i: number, j: number): any
		local level, flat = levels[name], spaces[name].floor
		if not level then
			return flat
		end
		if owner[key(i, j)] == name then
			local y = level[key(i, j)]
			return if y == nil then flat else y
		end
		-- Beside an angled wall, a tile it gained: as the corridor's own next to it.
		-- stylua: ignore
		for _, by in { { -1, 0 }, { 1, 0 }, { 0, -1 }, { 0, 1 }, { -1, -1 }, { 1, -1 }, { -1, 1 }, { 1, 1 } } do
			if owner[key(i + by[1], j + by[2])] == name then
				return floorAt(name, i + by[1], j + by[2])
			end
		end
		return flat
	end
	local doorAt: { [string]: { [number]: any } } = { x = {}, z = {} }
	for index, o in L.openings do
		for t = o.s0, o.s1 - 1 do
			doorAt[o.axis][if o.axis == "x" then key(t, o.line) else key(o.line, t)] =
				{ index = index - 1, height = o.height }
		end
	end
	-- A room inside another walls itself in; else the taller space's wall.
	local function wallFor(p: string?, q: string?): any
		local a, b = p and spaces[p], q and spaces[q]
		if not a or not b then
			return a or b
		end
		if a.inside == q then
			return a
		elseif b.inside == p then
			return b
		end
		return if a.top > b.top or a.top == b.top and a.name < b.name then a else b
	end

	local walls: any =
		{ owner = owner, floorAt = floorAt, edges = {}, edgeAt = { x = {}, z = {} }, postAt = {}, slants = {} }
	for _, edge in L.edges do
		local axis, i, j = edge[1], edge[2], edge[3]
		local pi, pj = if axis == "x" then i else i - 1, if axis == "x" then j - 1 else j
		local p, q = owner[key(pi, pj)], owner[key(i, j)]
		local space = wallFor(p, q)
		if not space then
			continue
		end
		-- From the lower floor beside it up past the ceiling.
		local floorP, floorQ = p and floorAt(p, pi, pj), q and floorAt(q, i, j)
		local top, base = space.top + 1, math.huge
		if p then
			base = math.min(base, floorP or foot[p])
		end
		if q then
			base = math.min(base, floorQ or foot[q])
		end
		local opening = doorAt[axis][key(i, j)]
		local door = opening and { index = opening.index, height = base + opening.height }
		local bottom = if door then door.height else base
		local e: any = {
			axis = axis,
			i = i,
			j = j,
			p = p,
			q = q,
			floors = { [1] = floorP, [2] = floorQ },
			space = space,
			door = door,
			base = base,
			bottom = bottom,
			top = top,
		}
		table.insert(walls.edges, e)
		walls.edgeAt[axis][key(i, j)] = e
		local from, to = endsOf(e)
		for _, point in { from, to } do
			local post = walls.postAt[point]
			if not post then
				post = { bottom = math.huge, top = -math.huge }
				walls.postAt[point] = post
			end
			post.bottom = math.min(post.bottom, bottom)
			if top > post.top then
				post.top, post.space = top, space
			end
		end
	end
	flatten(walls)
	return walls
end

-- The part of a shape left (-1) or right (1) of x.
local function cut(shape: { Point }, x: number, keep: number): { Point }
	local out: { Point } = {}
	for k, p in shape do
		local q = shape[k % #shape + 1]
		if (p[1] - x) * keep >= 0 then
			table.insert(out, p)
		end
		if (p[1] - x) * (q[1] - x) < 0 then
			table.insert(out, { x, p[2] + (q[2] - p[2]) * (x - p[1]) / (q[1] - p[1]) })
		end
	end
	return out
end

function Walls.Floors(L: any): { [string]: { any } }
	local walls = L.walls
	-- space -> its rows, in order: { j, the walls crossing it, as x at its top and bottom }
	local rows: { [string]: { any } }, rowAt: { [string]: { [number]: any } } = {}, {}
	local function cross(name: string?, j: number, x0: number, x1: number)
		if not name then
			return
		end
		if not rows[name] then
			rows[name], rowAt[name] = {}, {}
		end
		local row = rowAt[name][j]
		if not row then
			row = { j = j, walls = {} }
			rowAt[name][j] = row
			table.insert(rows[name], row)
		end
		table.insert(row.walls, { x0, x1 })
	end
	for _, e in walls.edges do
		if e.axis == "z" then
			cross(e.p, e.j, e.i, e.i)
			cross(e.q, e.j, e.i, e.i)
		end
	end
	for _, slant in walls.slants do
		local a, b = slant.a, slant.b
		local n, s = if a[2] < b[2] then a else b, if a[2] < b[2] then b else a
		local by = (s[1] - n[1]) / (s[2] - n[2])
		for j = n[2], s[2] - 1 do
			for _, name in { slant.left or "", slant.right or "" } do
				cross(if name ~= "" then name else nil, j, n[1] + (j - n[2]) * by, n[1] + (j + 1 - n[2]) * by)
			end
		end
	end
	local floors: { [string]: { any } } = {}
	for name, list in rows do
		Pace.Rest()
		local tiles = {}
		for _, row in list do
			local j = row.j
			Lists.SortBy(row.walls, function(w: Point)
				return w[1] + w[2]
			end)
			for k = 1, #row.walls - 1, 2 do -- in through one wall, out through the next
				local from, to = row.walls[k], row.walls[k + 1]
				local a0, a1, b0, b1 = from[1], from[2], to[1], to[2]
				for i = math.floor(math.min(a0, a1)), math.ceil(math.max(b0, b1)) - 1 do
					local y = walls.floorAt(name, i, j)
					if i >= math.max(a0, a1) and i + 1 <= math.min(b0, b1) then
						table.insert(tiles, { i = i, j = j, y = y })
						continue
					end
					local shape = cut(cut({ { a0, j }, { b0, j }, { b1, j + 1 }, { a1, j + 1 } }, i, 1), i + 1, -1)
					if #shape > 2 then
						table.insert(tiles, { i = i, j = j, y = y, shape = shape })
					end
				end
			end
		end
		floors[name] = tiles
	end
	return floors
end

return Walls
