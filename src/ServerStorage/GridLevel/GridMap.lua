--!strict
--[[
	GridMap: turns a GridLayout into a tile map: which space owns each tile,
	every wall edge, the doorways and the posts. Pure data (no instances), so
	it can be checked before anything is built. tools/grid_plan.py is its
	Python twin (the same rules) and draws docs/GridPlan.png.

	Tiles: tiles[i][j] = the space on tile (i, j), which covers world studs
	[i * Tile, (i + 1) * Tile) x [j * Tile, (j + 1) * Tile). Box spaces paint
	their box; round spaces (circle) paint the tiles whose centre is inside
	the circle, on top of the space they stand in.

	Edges: one per tile edge between two different spaces (or a space and
	outside, nil). An "x" edge runs along X on the grid line z = j, between
	tiles (i, j - 1) and (i, j); a "z" edge runs along Z on x = i, between
	tiles (i - 1, j) and (i, j). Each is a wall piece unless a doorway opens it.

	Doorways: a link opens edges of the wall its two spaces share (see
	GridLayout for the rules: corridor ends open whole, doors centred on the
	room's wall). Posts: every grid point a wall or lintel reaches. Pieces
	stop at the posts' faces (panels between pillars), so nothing overlaps
	and no two faces z-fight. A post between two lintels (inside a wide
	doorway) starts at the doors' top, so it doesn't block the way.

	GridMap.Build(layout, settings) -> Map
	  map.problems: the layout is broken (overlaps, links with no shared wall,
	    doors that don't fit, unreachable spaces). Build it anyway to look.
	  map.warnings: a door off the middle of a room wall it alone is on.
]]

local GridLayout = require(script.Parent.GridLayout)

type Space = GridLayout.Space
type Link = GridLayout.Link

export type Settings = {
	DoorHeight: number,
	DoorWidth: number,
	OpenEnd: number,
	[string]: any,
}

export type Opening = {
	a: string,
	b: string,
	axis: string, -- "x": the wall runs along X (a north/south wall)
	line: number, -- the wall's grid line (z for "x", x for "z"), in tiles
	s0: number, -- first tile along the wall
	s1: number, -- one past the last tile
	height: number, -- studs
}

export type Edge = {
	axis: string,
	i: number,
	j: number,
	p: string?, -- the space on the low side (smaller z for "x", smaller x for "z")
	q: string?, -- the space on the high side
	height: number, -- studs the wall must cover (below its ceiling's top)
	owner: string, -- the space whose model holds the piece
	opening: Opening?,
}

export type Post = {
	i: number,
	j: number,
	bottom: number, -- studs: 0, or the lowest door top when only lintels meet here
	height: number, -- studs: the tallest wall here (below its ceiling's top)
	owner: string,
}

export type Map = {
	tiles: { [number]: { [number]: string } },
	spaces: { [string]: Space },
	order: { string }, -- space names in layout order
	edges: { Edge },
	openings: { Opening },
	posts: { Post },
	tileCount: number,
	problems: { string },
	warnings: { string },
}

local GridMap = {}

local function get(map: Map, i: number, j: number): string?
	local column = map.tiles[i]
	return column and column[j]
end

local function set(map: Map, i: number, j: number, name: string)
	local column = map.tiles[i]
	if column == nil then
		column = {}
		map.tiles[i] = column
	end
	column[j] = name
end

-- The two tiles either side of an edge.
local function sides(axis: string, i: number, j: number): (number, number, number, number)
	if axis == "x" then
		return i, j - 1, i, j
	end
	return i - 1, j, i, j
end

local function along(e: Edge): number
	return if e.axis == "x" then e.i else e.j
end

local function lineOf(e: Edge): number
	return if e.axis == "x" then e.j else e.i
end

-- A box space's whole side on a grid line, as (start, end) along it.
local function wallOf(space: Space, axis: string, line: number): (number?, number?)
	if space.circle then
		return nil, nil
	end
	if axis == "x" and (line == space.z0 or line == space.z1) then
		return space.x0, space.x1
	elseif axis == "z" and (line == space.x0 or line == space.x1) then
		return space.z0, space.z1
	end
	return nil, nil
end

local function paint(map: Map, space: Space)
	local circle = space.circle
	if circle == nil then
		for i = space.x0, space.x1 - 1 do
			for j = space.z0, space.z1 - 1 do
				local other = get(map, i, j)
				if other then
					table.insert(map.problems, string.format("%s overlaps %s at tile %d, %d", space.name, other, i, j))
				end
				set(map, i, j, space.name)
			end
		end
		return
	end
	local r = circle.radius
	for i = circle.cx - r, circle.cx + r - 1 do
		for j = circle.cz - r, circle.cz + r - 1 do
			local dx, dz = i + 0.5 - circle.cx, j + 0.5 - circle.cz
			if dx * dx + dz * dz <= r * r then
				if get(map, i, j) ~= space.inside then
					table.insert(
						map.problems,
						string.format("%s tile %d, %d is not inside %s", space.name, i, j, tostring(space.inside))
					)
				end
				set(map, i, j, space.name)
			end
		end
	end
end

-- How high a wall between two spaces stands, and whose model holds it: a
-- room inside another only walls itself in; else the taller room's wall.
local function wallFor(map: Map, p: string?, q: string?): (number, string)
	local sp, sq = p and map.spaces[p], q and map.spaces[q]
	if sp == nil then
		return (sq :: Space).height, q :: string
	elseif sq == nil then
		return sp.height, p :: string
	elseif sp.inside == q then
		return sp.height, p :: string
	elseif sq.inside == p then
		return sq.height, q :: string
	elseif sp.height > sq.height or (sp.height == sq.height and (p :: string) < (q :: string)) then
		return sp.height, p :: string
	end
	return sq.height, q :: string
end

local function addEdges(map: Map)
	local seen: { [string]: boolean } = {}
	local function consider(axis: string, i: number, j: number)
		local key = string.format("%s:%d:%d", axis, i, j)
		if seen[key] then
			return
		end
		seen[key] = true
		local pi, pj, qi, qj = sides(axis, i, j)
		local p, q = get(map, pi, pj), get(map, qi, qj)
		if p == q then
			return
		end
		local height, owner = wallFor(map, p, q)
		table.insert(map.edges, { axis = axis, i = i, j = j, p = p, q = q, height = height, owner = owner })
	end
	for i, column in map.tiles do
		for j in column do
			consider("x", i, j)
			consider("x", i, j + 1)
			consider("z", i, j)
			consider("z", i + 1, j)
		end
	end
	table.sort(map.edges, function(a: Edge, b: Edge)
		if a.axis ~= b.axis then
			return a.axis < b.axis
		elseif a.i ~= b.i then
			return a.i < b.i
		end
		return a.j < b.j
	end)
end

-- The edges a link may open: the wall its spaces share; for a round b, only
-- its outermost row or column on that side.
local function sharedEdges(map: Map, link: Link): { Edge }
	local shared = {}
	for _, e in map.edges do
		if (e.p == link.a and e.q == link.b) or (e.p == link.b and e.q == link.a) then
			table.insert(shared, e)
		end
	end
	local side = link.side
	if side == nil then
		return shared
	end
	local onSide = {}
	local best: number? = nil
	for _, e in shared do
		local ok = (side == "N" and e.axis == "x" and e.q == link.b)
			or (side == "S" and e.axis == "x" and e.p == link.b)
			or (side == "W" and e.axis == "z" and e.q == link.b)
			or (side == "E" and e.axis == "z" and e.p == link.b)
		if ok then
			table.insert(onSide, e)
			local l = lineOf(e)
			local outer = side == "N" or side == "W"
			if best == nil or (outer and l < best) or (not outer and l > best) then
				best = l
			end
		end
	end
	local out = {}
	for _, e in onSide do
		if lineOf(e) == best then
			table.insert(out, e)
		end
	end
	return out
end

local function open(map: Map, link: Link, settings: Settings)
	local a, b = map.spaces[link.a], map.spaces[link.b]
	if a == nil or b == nil then
		table.insert(map.problems, string.format("link %s-%s: unknown space", link.a, link.b))
		return
	end
	local shared = sharedEdges(map, link)
	if #shared == 0 then
		table.insert(map.problems, string.format("link %s-%s: no shared wall", link.a, link.b))
		return
	end
	local axis, line = shared[1].axis, lineOf(shared[1])
	local r0, r1 = math.huge, -math.huge
	for _, e in shared do
		if e.axis ~= axis or lineOf(e) ~= line then
			table.insert(map.problems, string.format("link %s-%s: the shared wall bends; give a side", link.a, link.b))
			return
		end
		r0, r1 = math.min(r0, along(e)), math.max(r1, along(e) + 1)
	end

	local s0, s1
	local wholeEnd = false
	for _, space in { a, b } do
		local w0, w1 = wallOf(space, axis, line)
		if space.kind == "Corridor" and w0 == r0 and w1 == r1 then
			wholeEnd = true
		end
	end
	if wholeEnd and link.width == nil and r1 - r0 <= settings.OpenEnd then
		s0, s1 = r0, r1
	else
		-- Centre (doubled, to stay whole) on the round room's centre, else the
		-- shorter facing room wall, else the shared run.
		local centre2 = r0 + r1
		local circle = b.circle or a.circle
		if link.side and circle then
			centre2 = 2 * (if axis == "x" then circle.cx else circle.cz)
		else
			local shortest = math.huge
			for _, space in { a, b } do
				local w0, w1 = wallOf(space, axis, line)
				if space.kind == "Room" and w0 and w1 and w1 - w0 < shortest then
					shortest = w1 - w0
					centre2 = w0 + w1
				end
			end
		end
		local n = link.width or settings.DoorWidth
		if (centre2 - n) % 2 ~= 0 then
			n += 1 -- an even-length wall centres an even width
		end
		s0 = (centre2 - n) // 2
		s1 = s0 + n
		if s0 < r0 or s1 > r1 then
			table.insert(
				map.problems,
				string.format(
					"link %s-%s: a centred %d-tile door (%d..%d) doesn't fit the shared wall (%d..%d)",
					link.a,
					link.b,
					n,
					s0,
					s1,
					r0,
					r1
				)
			)
		end
	end

	local opening: Opening = {
		a = link.a,
		b = link.b,
		axis = axis,
		line = line,
		s0 = s0,
		s1 = s1,
		height = link.height or settings.DoorHeight,
	}
	for _, e in shared do
		local s = along(e)
		if s >= s0 and s < s1 then
			if e.opening then
				table.insert(
					map.problems,
					string.format("link %s-%s: overlaps the doorway to %s", link.a, link.b, e.opening.b)
				)
			end
			e.opening = opening
		end
	end
	table.insert(map.openings, opening)
end

-- A room wall holding only one doorway should have it in the middle.
local function checkCentres(map: Map)
	local count: { [string]: number } = {}
	local function key(name: string, o: Opening): string
		return string.format("%s:%s:%d", name, o.axis, o.line)
	end
	for _, o in map.openings do
		for _, name in { o.a, o.b } do
			local space = map.spaces[name]
			if space.kind == "Room" and wallOf(space, o.axis, o.line) then
				count[key(name, o)] = (count[key(name, o)] or 0) + 1
			end
		end
	end
	for _, o in map.openings do
		for _, name in { o.a, o.b } do
			local space = map.spaces[name]
			local w0, w1 = wallOf(space, o.axis, o.line)
			if space.kind == "Room" and w0 and w1 and count[key(name, o)] == 1 and o.s0 + o.s1 ~= w0 + w1 then
				table.insert(
					map.warnings,
					string.format(
						"%s: the doorway to %s is %g tiles off the middle of its wall",
						name,
						if name == o.a then o.b else o.a,
						math.abs((o.s0 + o.s1) - (w0 + w1)) / 2
					)
				)
			end
		end
	end
end

local function checkReachable(map: Map, start: string)
	local links: { [string]: { [string]: boolean } } = {}
	for name in map.spaces do
		links[name] = {}
	end
	for _, o in map.openings do
		links[o.a][o.b] = true
		links[o.b][o.a] = true
	end
	local seen, stack = { [start] = true }, { start }
	while #stack > 0 do
		local here = table.remove(stack) :: string
		for other in links[here] do
			if not seen[other] then
				seen[other] = true
				table.insert(stack, other)
			end
		end
	end
	for _, name in map.order do
		if not seen[name] then
			table.insert(map.problems, name .. " can't be reached from " .. start)
		end
	end
end

local function addPosts(map: Map)
	local byPoint: { [string]: Post } = {}
	local function touch(i: number, j: number, e: Edge)
		local key = i .. ":" .. j
		local post = byPoint[key]
		if post == nil then
			post = { i = i, j = j, bottom = math.huge, height = 0, owner = e.owner }
			byPoint[key] = post
		end
		local bottom = if e.opening then e.opening.height else 0
		post.bottom = math.min(post.bottom, bottom)
		if e.height > post.height then
			post.height, post.owner = e.height, e.owner
		end
	end
	for _, e in map.edges do
		touch(e.i, e.j, e)
		if e.axis == "x" then
			touch(e.i + 1, e.j, e)
		else
			touch(e.i, e.j + 1, e)
		end
	end
	for _, post in byPoint do
		table.insert(map.posts, post)
	end
end

function GridMap.Build(layout: typeof(GridLayout), settings: Settings): Map
	local map: Map = {
		tiles = {},
		spaces = {},
		order = {},
		edges = {},
		openings = {},
		posts = {},
		tileCount = 0,
		problems = {},
		warnings = {},
	}
	for _, space in layout.Spaces do
		if map.spaces[space.name] then
			table.insert(map.problems, "two spaces named " .. space.name)
		end
		map.spaces[space.name] = space
		table.insert(map.order, space.name)
	end
	-- Boxes first, then the round rooms standing in them.
	for _, space in layout.Spaces do
		if space.circle == nil then
			paint(map, space)
		end
	end
	for _, space in layout.Spaces do
		if space.circle then
			paint(map, space)
		end
	end
	for _, column in map.tiles do
		for _ in column do
			map.tileCount += 1
		end
	end
	addEdges(map)
	for _, link in layout.Links do
		open(map, link, settings)
	end
	checkCentres(map)
	checkReachable(map, layout.Start)
	addPosts(map)
	return map
end

return GridMap
