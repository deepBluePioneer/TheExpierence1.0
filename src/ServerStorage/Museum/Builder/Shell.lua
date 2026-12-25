--!strict
--[[
	Shell: the museum's floors, stairs, walls and roofs as parts, in as few as will
	do (Regions). A wall is two skins back to back, each with the finish of the room
	on its side and in that room's Model.

	  Shell.Build(L, room)   for a finished layout (Museum.Generate)
	    room(name) -> the Model for a space's parts
	Part names: Floor, Step, Wall, Post, Ceiling, RoofGlass, RoofBar.
	Its Walls hold the wall's openings: windows, alcoves and doorways are left free.
]]

local Finishes = require(script.Parent.Parent.Finishes)
local Lists = require(script.Parent.Parent.Lists)
local Materials = require(script.Parent.Materials)
local Pace = require(script.Parent.Parent.Pace)
local Regions = require(script.Parent.Regions)
local Roofs = require(script.Parent.Parent.Roofs)
local Solids = require(script.Parent.Solids)

type Look = Materials.Look

local HALF = 0.5 -- studs: half a wall
local FLOOR, ROOF, PANE, SIDE = 1, 0.6, 0.2, 0.4 -- how thick
local BARS = 8 -- studs between the bars of a glass roof
local STAIR = Materials.Of("MarbleFloor", "#ccc7bd")
local BAR = Materials.Plain("#4d5761", Enum.Material.Metal)
-- Not the Glass material: that hides the rain behind it.
local GLASS: Look =
	table.freeze({ color = Color3.fromRGB(120, 140, 160), material = Enum.Material.SmoothPlastic, clear = 0.75 })

local Shell = {}
Shell.Glass = GLASS

local function vector(p: { number }): Vector3
	return Vector3.new(p[1], p[2], p[3])
end

local function floors(L: any, room: (string) -> Instance)
	local T = L.tile
	for _, space in L.spaces do
		local pieces, look = {}, Materials.Of(unpack(Finishes.Of(space).floor))
		for _, tile in L.floors[space.name] or {} do
			if not tile.y then
				continue
			end
			local i, j = tile.i, tile.j
			local shape = tile.shape or { { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j + 1 } }
			table.insert(pieces, {
				points = Lists.Map(shape, function(p: any)
					return { p[1] * T, tile.y, p[2] * T }
				end),
				look = 1,
			})
		end
		local parent = room(space.name)
		for _, facet in Regions.Facets(pieces) do
			for _, r in facet.rects do
				Solids.Slab(parent, "Floor", vector(r[1]), vector(r[2]), vector(r[4]), FLOOR, -Vector3.yAxis, look)
			end
			for _, t in facet.triangles do
				Solids.Triangle(parent, "Floor", vector(t[1]), vector(t[2]), vector(t[3]), FLOOR, -Vector3.yAxis, look)
			end
		end
		Pace.Rest()
	end
	for _, s in L.stairs do
		local low, steps = math.min(s.y0, s.y1), math.abs(s.y1 - s.y0)
		local deep, middle = (s.a1 - s.a0) * T / steps, (s.b0 + s.b1) / 2 * T
		for n = 0, steps - 1 do
			local from = s.a0 * T + n * deep
			local up = if s.y1 > s.y0 then n + 1 else steps - n
			local function at(a: number): { number }
				return if s.axis == "x" then { a, middle } else { middle, a }
			end
			Solids.Wall(
				room(s.name),
				"Step",
				at(from),
				at(from + deep),
				low - FLOOR,
				low + up,
				(s.b1 - s.b0) * T / 2,
				STAIR
			)
		end
	end
end

local function walls(L: any, room: (string) -> Instance)
	local T, W = L.tile, L.walls
	local spaces: { [string]: any } = {}
	for _, s in L.spaces do
		spaces[s.name] = s
	end
	-- The finish of a wall on a space's side; nil: outdoors.
	local function lookOf(name: string?): Look
		local finish = if name then Finishes.Of(spaces[name]).wall else Finishes.Outside
		return Materials.Of(finish[1], finish[2])
	end
	-- Each skin: rectangles along a line and up, by line, side and space.
	type Skin = { axis: string, line: number, side: number, name: string?, owner: string, cells: { { number } } }
	local skins: { Skin }, skinOf: { [string]: Skin } = {}, {}
	local function add(axis: string, line: number, side: number, name: string?, owner: string, cell: { number })
		if cell[2] - cell[1] < 0.01 or cell[4] - cell[3] < 0.01 then
			return
		end
		local key = `{axis}{line} {side} {name or "-" .. owner}`
		local skin = skinOf[key]
		if not skin then
			skin = { axis = axis, line = line, side = side, name = name, owner = name or owner, cells = {} }
			skinOf[key] = skin
			table.insert(skins, skin)
		end
		table.insert(skin.cells, cell)
	end
	local function round(i: number, j: number): boolean
		local post = W.postAt[Lists.Key(i, j)]
		return post ~= nil and post.round == true
	end
	-- Edges, up to the posts or into the middle of a round one.
	for _, e in W.edges do
		local x = e.axis == "x"
		local line, first = if x then e.j else e.i, if x then e.i else e.j
		local from = first * T + (if round(e.i, e.j) then 0 else HALF)
		local to = (first + 1) * T - (if round(if x then e.i + 1 else e.i, if x then e.j else e.j + 1) then 0 else HALF)
		local y0, y1 = if e.door then e.door.height else e.base, e.top
		if y1 <= y0 then
			continue
		end
		local hole = e.hole or e.alcove
		for side, name in { e.p or false, e.q or false } do
			local function cell(a: number, b: number, low: number, high: number)
				add(e.axis, line, side, name or nil, e.space.name, { a, b, low, high })
			end
			if hole then
				local a, b = math.max(from, first * T + hole.from), math.min(to, first * T + hole.to)
				cell(from, a, y0, y1)
				cell(a, b, y0, hole.low)
				cell(a, b, hole.high, y1)
				cell(b, to, y0, y1)
			else
				cell(from, to, y0, y1)
			end
		end
	end
	-- Square posts, each part of the wall that runs through it.
	local function owner(i: number, j: number): string?
		return W.owner[Lists.Key(i, j)]
	end
	for key, post in W.postAt do
		local i, j = Lists.Of(key)
		if post.top <= post.bottom then
			continue
		end
		if post.round then
			Solids.Post(
				room(post.space.name),
				"Post",
				i * T,
				j * T,
				post.bottom,
				post.top,
				HALF,
				lookOf(post.space.name)
			)
			continue
		end
		local alongX = (if W.edgeAt.x[Lists.Key(i, j)] then 1 else 0)
			+ (if W.edgeAt.x[Lists.Key(i - 1, j)] then 1 else 0)
		local alongZ = (if W.edgeAt.z[Lists.Key(i, j)] then 1 else 0)
			+ (if W.edgeAt.z[Lists.Key(i, j - 1)] then 1 else 0)
		local x = alongX >= alongZ
		local middle, line = (if x then i else j) * T, if x then j else i
		for side = 1, 2 do
			local over = side - 2 -- the tiles before the line, or after it
			local name = if x
				then owner(i, j + over) or owner(i - 1, j + over)
				else owner(i + over, j) or owner(i + over, j - 1)
			local function cell(low: number, high: number)
				add(
					if x then "x" else "z",
					line,
					side,
					name,
					post.space.name,
					{ middle - HALF, middle + HALF, low, high }
				)
			end
			if post.hole then
				cell(post.bottom, post.hole.low)
				cell(post.hole.high, post.top)
			else
				cell(post.bottom, post.top)
			end
		end
	end
	for _, skin in skins do
		local at = skin.line * T + (if skin.side == 1 then -HALF / 2 else HALF / 2)
		local parent, look = room(skin.owner), lookOf(skin.name)
		for _, r in Regions.Rects(skin.cells) do
			local a, b = { r[1], at }, { r[2], at }
			if skin.axis == "z" then
				a, b = { at, r[1] }, { at, r[2] }
			end
			Solids.Wall(parent, "Wall", a, b, r[3], r[4], HALF / 2, look)
		end
		Pace.Rest()
	end
	-- Angled ones: the right of the way from a to b, then the left.
	for _, s in W.slants do
		local ax, az, bx, bz = s.a[1] * T, s.a[2] * T, s.b[1] * T, s.b[2] * T
		local long = Lists.Hypot(bx - ax, bz - az)
		local ux, uz = (bx - ax) / long, (bz - az) / long
		for side, name in { s.right or false, s.left or false } do
			local off = if side == 1 then HALF / 2 else -HALF / 2
			local parent, look = room(name or s.space.name), lookOf(name or nil)
			local function stretch(from: number, to: number, y0: number, y1: number)
				if to - from > 0.01 and y1 - y0 > 0.01 then
					local function on(d: number): { number }
						return { ax + ux * d - uz * off, az + uz * d + ux * off }
					end
					Solids.Wall(parent, "Wall", on(from), on(to), y0, y1, HALF / 2, look)
				end
			end
			local done = 0
			for _, hole in s.holes or {} do
				local from, to = math.max(0, hole.from), math.min(long, hole.to)
				stretch(done, from, s.base, s.top)
				stretch(from, to, s.base, hole.low)
				stretch(from, to, hole.high, s.top)
				done = to
			end
			stretch(done, long, s.base, s.top)
		end
	end
end

-- The upright sides of a roof, joined where they are in one plane.
local function sides(roof: any, parent: Instance, below: Look, wall: Look)
	type Plane = { u: Vector3, off: Vector3, into: Vector3?, name: string, look: Look, pieces: { any } }
	local planes: { Plane }, planeOf: { [string]: Plane } = {}, {}
	for _, side in roof.sides do
		local a, b = Vector3.new(side.a[1], 0, side.a[2]), Vector3.new(side.b[1], 0, side.b[2])
		local u = (b - a).Unit
		if u.X < -1e-4 or math.abs(u.X) <= 1e-4 and u.Z < 0 then
			u = -u
		end
		local n = u:Cross(Vector3.yAxis)
		local off, into = a:Dot(n), if side.into then Vector3.new(side.into[1], 0, side.into[2]) else nil
		local kind = if side.glass then "RoofGlass" else "CeilingSide"
		local key = string.format(
			"%d %d %d %s%d",
			math.round(u.X * 500),
			math.round(u.Z * 500),
			math.round(off * 20),
			kind,
			if into then math.sign(into:Dot(n)) else 0
		)
		local plane = planeOf[key]
		if not plane then
			plane = {
				u = u,
				off = n * off,
				into = into,
				name = kind,
				look = if side.glass then GLASS elseif side.edge then wall else below,
				pieces = {},
			}
			planeOf[key] = plane
			table.insert(planes, plane)
		end
		local p, q = a:Dot(u), b:Dot(u)
		local points: { { number } } = {}
		for _, v in { { p, side.low[1] }, { q, side.low[2] }, { q, side.high[2] }, { p, side.high[1] } } do
			local last = points[#points]
			if not last or math.abs(last[1] - v[1]) + math.abs(last[3] - v[2]) > 0.01 then
				table.insert(points, { v[1], 0, v[2] })
			end
		end
		if #points > 2 then
			table.insert(plane.pieces, { points = points, look = 1 })
		end
	end
	for _, plane in planes do
		local thick = if plane.name == "RoofGlass" then PANE else SIDE
		local out = plane.into or plane.u:Cross(Vector3.yAxis)
		-- Inside the wall's line at the edge; else with its middle on it.
		local shift = plane.off - (if plane.into then Vector3.zero else out * (thick / 2))
		local function at(p: { number }): Vector3
			return shift + plane.u * p[1] + Vector3.yAxis * p[3]
		end
		for _, facet in Regions.Facets(plane.pieces) do
			for _, r in facet.rects do
				Solids.Slab(parent, plane.name, at(r[1]), at(r[2]), at(r[4]), thick, out, plane.look)
			end
			for _, t in facet.triangles do
				Solids.Triangle(parent, plane.name, at(t[1]), at(t[2]), at(t[3]), thick, out, plane.look)
			end
		end
	end
end

-- The bars that hold a roof's glass, joined end to end: round it, and every few studs.
local function bars(roof: any, parent: Instance)
	type Line = { from: Vector3, u: Vector3, spans: { { number } } }
	local lines: { Line }, lineOf: { [string]: Line } = {}, {}
	-- All of an upright glass side's frame; of the glass's own bars, those on every BARS studs.
	local function add(bar: any, all: boolean)
		local a, b = vector(bar[1]), vector(bar[2])
		local level = if math.abs(a.X - b.X) < 1e-3 then a.X elseif math.abs(a.Z - b.Z) < 1e-3 then a.Z else nil
		if (b - a).Magnitude < 0.05 or not all and (not level or math.abs(level % BARS) > 0.01) then
			return
		end
		local u = (b - a).Unit
		if u.X + u.Z < 0 then
			u = -u
		end
		local foot = a - u * a:Dot(u)
		local key = string.format(
			"%d %d %d %d %d %d",
			math.round(u.X * 100),
			math.round(u.Y * 100),
			math.round(u.Z * 100),
			math.round(foot.X * 4),
			math.round(foot.Y * 4),
			math.round(foot.Z * 4)
		)
		local line = lineOf[key]
		if not line then
			line = { from = foot, u = u, spans = {} }
			lineOf[key] = line
			table.insert(lines, line)
		end
		local p, q = a:Dot(u), b:Dot(u)
		table.insert(line.spans, { math.min(p, q), math.max(p, q) })
	end
	for _, bar in roof.bars do
		add(bar, false)
	end
	for _, bar in roof.frame do
		add(bar, true)
	end
	for _, line in lines do
		table.sort(line.spans, function(a, b)
			return a[1] < b[1]
		end)
		local from, to = line.spans[1][1], line.spans[1][2]
		local function done()
			Solids.Ghost(
				Solids.Bar(parent, "RoofBar", line.from + line.u * from, line.from + line.u * to, 0.25, 0.25, BAR)
			)
		end
		for _, span in line.spans do
			if span[1] > to + 0.1 then
				done()
				from, to = span[1], span[2]
			else
				to = math.max(to, span[2])
			end
		end
		done()
	end
end

local function roofs(L: any, room: (string) -> Instance)
	for _, roof in Roofs.Of(L, 1) do
		local parent = room(roof.space.name)
		local color = roof.colors[2]
		local skin = Finishes.Roof(color, true)
		local below = Materials.Plain(color)
		if skin then
			below = Materials.Of(skin, "#" .. below.color:ToHex())
		end
		for _, facet in
			Regions.Facets(Lists.Map(roof.pieces, function(piece: any): any
				return { points = piece.points, look = piece.glass }
			end))
		do
			local name, thick, look = "Ceiling", ROOF, below
			if facet.look then
				name, thick, look = "RoofGlass", PANE, GLASS
			end
			for _, r in facet.rects do
				Solids.Slab(parent, name, vector(r[1]), vector(r[2]), vector(r[4]), thick, Vector3.yAxis, look)
			end
			for _, t in facet.triangles do
				Solids.Triangle(parent, name, vector(t[1]), vector(t[2]), vector(t[3]), thick, Vector3.yAxis, look)
			end
			Pace.Rest()
		end
		local finish = Finishes.Of(roof.space).wall
		sides(roof, parent, below, Materials.Of(finish[1], finish[2]))
		bars(roof, parent)
		Pace.Rest()
	end
end

function Shell.Build(L: any, room: (string) -> Instance)
	floors(L, room)
	walls(L, room)
	roofs(L, room)
end

return Shell
