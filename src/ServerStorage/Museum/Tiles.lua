--!strict
--!native
--[[
	Tiles: a plan (Plan.Make) laid on the tile grid: which space each tile is, the
	wall edges between spaces and the doors in them. A port of
	tools/grid_plan.py, as the level viewer uses it.

	An edge { "x", i, j } runs along X on grid line j, from i to i + 1, between
	tiles (i, j - 1) and (i, j); { "z", i, j } along Z on line i, between tiles
	(i - 1, j) and (i, j).

	Doors are in the middle of the room's wall; a corridor's whole end is open.

	  Tiles.Lay(plan) -> { spaces, tiles, order, edges, openings, links, problems, warnings }
	    spaces    { name, kind, height, inside, box, shaped }, rooms first
	    tiles     tile (Lists.Key) -> space name; order: those keys, as laid
	    edges     every wall edge, in the order the viewer has them
	    openings  { a, b, axis, line, s0, s1, height }: a door through the wall on
	              that grid line, tiles s0 to s1 along it
	    problems  what can't be built; warnings: a room's only door on a wall, off
	              its middle
	The orders matter: later steps go by them.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Lists = require(script.Parent.Lists)
local Plan = require(script.Parent.Plan)

local key, of = Lists.Key, Lists.Of

local DOOR_WIDTH, DOOR_HEIGHT = 3, 16 -- tiles, studs
local FULL = 4 -- tiles: a corridor's end this wide or less is all door

export type Edge = { any } -- "x" or "z", i, j
export type Opening = { a: string, b: string, axis: string, line: number, s0: number, s1: number, height: number }
export type Laid = {
	spaces: { any },
	tiles: { [number]: string },
	order: { number },
	edges: { Edge },
	openings: { Opening },
	links: { { string } },
	problems: { string },
	warnings: { string },
}

local Tiles = {}

function Tiles.Lay(plan: Plan.Made): Laid
	local spaces, named, problems = {}, {}, {}
	local cuts: { [string]: { { number } } } = {}
	for _, cut in plan.Cuts or {} do
		cuts[cut.name] = cuts[cut.name] or {}
		table.insert(cuts[cut.name], { cut.x0, cut.x1, cut.z0, cut.z1 })
	end
	local round: { Plan.Space } = {} -- the round rooms: they come last, inside the others
	local function add(s: Plan.Space)
		local space = {
			name = s.name,
			kind = s.kind,
			height = s.height,
			box = { s.x0, s.x1, s.z0, s.z1 },
			shaped = cuts[s.name] ~= nil or s.circle ~= nil,
			inside = s.inside,
		}
		table.insert(spaces, space)
		named[s.name] = space
	end
	for _, s in plan.Spaces do
		if s.circle then
			table.insert(round, s)
		else
			add(s)
		end
	end

	local tiles: { [number]: string }, order: { number } = {}, {}
	for _, space in spaces do
		local box, gone = space.box, {}
		for _, cut in cuts[space.name] or {} do
			for i = cut[1], cut[2] - 1 do
				for j = cut[3], cut[4] - 1 do
					gone[key(i, j)] = true
				end
			end
		end
		for i = box[1], box[2] - 1 do
			for j = box[3], box[4] - 1 do
				local t = key(i, j)
				if gone[t] then
					continue
				end
				if tiles[t] then
					table.insert(problems, `overlap {space.name} / {tiles[t]} at tile {i},{j}`)
				else
					table.insert(order, t)
				end
				tiles[t] = space.name
			end
		end
	end
	local circles = {}
	for _, s in round do
		add(s)
		local circle = s.circle :: any
		local cx, cz, radius = circle.cx, circle.cz, circle.radius
		circles[s.name] = circle
		for i = cx - radius, cx + radius - 1 do
			for j = cz - radius, cz + radius - 1 do
				if (i + 0.5 - cx) ^ 2 + (j + 0.5 - cz) ^ 2 <= radius * radius then
					if tiles[key(i, j)] ~= s.inside then
						table.insert(problems, `{s.name} tile {i},{j} not inside {s.inside}`)
					end
					if not tiles[key(i, j)] then
						table.insert(order, key(i, j))
					end
					tiles[key(i, j)] = s.name
				end
			end
		end
	end

	-- The two tiles beside an edge, before it and after it.
	local function beside(axis: string, i: number, j: number): (string?, string?)
		return tiles[if axis == "x" then key(i, j - 1) else key(i - 1, j)], tiles[key(i, j)]
	end
	local edges: { Edge }, seen = {}, { x = {}, z = {} } :: { [string]: { [number]: boolean } }
	local walls: { [string]: { Edge } } = {} -- the edges between two spaces, "a b" by name
	local function pairOf(a: string, b: string): string
		return if a < b then a .. " " .. b else b .. " " .. a
	end
	for _, t in order do
		local i, j = of(t)
		for _, e: Edge in { { "x", i, j }, { "x", i, j + 1 }, { "z", i, j }, { "z", i + 1, j } } :: { Edge } do
			local axis, at = e[1], key(e[2], e[3])
			if seen[axis][at] then
				continue
			end
			seen[axis][at] = true
			local p, q = beside(axis, e[2], e[3])
			if p ~= q then
				table.insert(edges, e)
				if p and q then
					local pair = pairOf(p, q)
					walls[pair] = walls[pair] or {}
					table.insert(walls[pair], e)
				end
			end
		end
	end

	-- A box space's full side on this grid line: from and to along it, or nothing.
	local function wallOf(name: string, axis: string, line: number): (number?, number?)
		if circles[name] then
			return nil, nil
		end
		local first = if axis == "x" then 3 else 1
		for _, cut in cuts[name] or {} do
			if line == cut[first] or line == cut[first + 1] then
				return nil, nil -- not a full side
			end
		end
		local box = named[name].box
		if line == box[first] or line == box[first + 1] then
			local along = 4 - first
			return box[along], box[along + 1]
		end
		return nil, nil
	end

	local openings: { Opening } = {}
	local function open(a: string, b: string, width: number?, height: number, side: string?)
		local shared = walls[pairOf(a, b)] or {}
		if side then
			shared = Lists.Filter(shared, function(e)
				local p, q = beside(e[1], e[2], e[3])
				return e[1] == "x" and (if side == "N" then q == b else p == b)
			end)
			local pick = if side == "N" then math.huge else -math.huge
			for _, e in shared do
				pick = if side == "N" then math.min(pick, e[3]) else math.max(pick, e[3])
			end
			shared = Lists.Filter(shared, function(e)
				return e[3] == pick
			end)
		end
		if #shared == 0 then
			table.insert(problems, `link {a}-{b}: no shared wall`)
			return
		end
		local axis = shared[1][1]
		local function lineOf(e: Edge): number
			return if e[1] == "x" then e[3] else e[2]
		end
		local line, r0, r1 = lineOf(shared[1]), math.huge, -math.huge
		local lines: { string } = {}
		for _, e in shared do
			local own = `{e[1]} {lineOf(e)}`
			if not table.find(lines, own) then
				table.insert(lines, own)
			end
			local at = if axis == "x" then e[2] else e[3]
			r0, r1 = math.min(r0, at), math.max(r1, at + 1)
		end
		if #lines > 1 then
			table.insert(problems, `link {a}-{b}: shared wall on {#lines} lines, give side`)
			return
		end
		-- A corridor's whole end meeting the other space: open it all.
		local s0, s1 = r0, r1
		local whole = false
		for _, n in { a, b } do
			local w0, w1 = wallOf(n, axis, line)
			whole = whole or named[n].kind == "Corridor" and w0 == r0 and w1 == r1
		end
		if not (whole and r1 - r0 <= FULL and not width) then
			-- Centred on the shorter facing room wall (a round room: its centre).
			local twice, short = r0 + r1, math.huge
			if side then
				twice = 2 * (if axis == "x" then circles[b].cx else circles[b].cz)
			else
				for _, n in { a, b } do
					local w0, w1 = wallOf(n, axis, line)
					if named[n].kind == "Room" and w0 and w1 and w1 - w0 < short then
						twice, short = w0 + w1, w1 - w0
					end
				end
			end
			local n = width or DOOR_WIDTH
			if (twice - n) % 2 == 1 then
				n += 1 -- an even-length wall centres an even width
			end
			s0 = (twice - n) // 2
			s1 = s0 + n
			if s0 < r0 or s1 > r1 then
				table.insert(problems, `link {a}-{b}: centred door {s0}..{s1} doesn't fit the shared wall {r0}..{r1}`)
			end
		end
		table.insert(openings, { a = a, b = b, axis = axis, line = line, s0 = s0, s1 = s1, height = height })
	end
	for _, link in plan.Links do
		open(link.a, link.b, link.width, link.height or DOOR_HEIGHT, link.side)
	end

	-- A room wall with one door should have it in the middle.
	local warnings: { string }, count: { [string]: number } = {}, {}
	local function eachWall(work: (o: Opening, name: string, wall: string, w0: number, w1: number) -> ())
		for _, o in openings do
			for _, name in { o.a, o.b } do
				local w0, w1 = wallOf(name, o.axis, o.line)
				if w0 and w1 and named[name].kind == "Room" then
					work(o, name, `{name} {o.axis} {o.line}`, w0, w1)
				end
			end
		end
	end
	eachWall(function(_, _, wall)
		count[wall] = (count[wall] or 0) + 1
	end)
	eachWall(function(o, name, wall, w0, w1)
		local off = math.abs(o.s0 + o.s1 - w0 - w1)
		if count[wall] == 1 and off > 0 then
			local other = if name == o.a then o.b else o.a
			table.insert(
				warnings,
				`{name}: door to {other} is {off * GridConfig.Tile / 2} studs off the middle of its wall`
			)
		end
	end)
	-- Every space should be reachable from the Lobby.
	local reached, todo = { Lobby = true } :: { [string]: boolean }, { "Lobby" }
	while #todo > 0 do
		local here = table.remove(todo)
		for _, o in openings do
			local there = if o.a == here then o.b elseif o.b == here then o.a else nil
			if there and not reached[there] then
				reached[there] = true
				table.insert(todo, there)
			end
		end
	end
	for _, space in spaces do
		if not reached[space.name] then
			table.insert(problems, `{space.name} can't be reached from the Lobby`)
		end
	end

	return {
		spaces = spaces,
		tiles = tiles,
		order = order,
		edges = edges,
		openings = openings,
		links = Lists.Map(plan.Links, function(link)
			return { link.a, link.b }
		end),
		problems = problems,
		warnings = warnings,
	}
end

return Tiles
