--!strict
--[[
	MapPlan: a museum's floor plan as the Map tool draws it. Plain maths, run by
	the game (MapService makes and sends it, MapController draws it) and by the
	level viewer's check (tools/level-viewer/check_map.mjs).

	  MapPlan.Of(L) -> plan       from a layout (Museum/Museum: tile, spaces, floors, walls, stairs)
	  MapPlan.Pack(plan) -> buffer, MapPlan.Unpack(buffer) -> plan
	      for the way to the client: two bytes a number, points to 1/32 of a tile
	  MapPlan.Point(plan, x, z) -> u, v     a place in the world, on the map (0 to 1 each way)
	  MapPlan.World(plan, u, v) -> x, z     and back

	The map looks down, north (-Z) up: u grows with X, v with Z. A plan:
	  Tile          studs a floor tile
	  I, J          the tile in its top left corner (one tile of margin all round)
	  Wide, High    tiles each way
	  Runs          { j, i0, i1, kind, ... }: whole floor tiles i0 to i1 of row j
	  Cuts          { i, j, kind, n, x1, z1, ... xn, zn, ... }: a tile cut by an angled
	                wall; the part that is floor, as points in tiles
	  Walls         { x0, z0, x1, z1, ... }: walls from grid point to grid point,
	                doorways left out
	Kinds: 1 room, 2 corridor, 3 stairs that climb along X, 4 stairs that climb along Z.

	Rules (check_map.mjs): every floor tile of the layout is on the plan once and
	as its own kind, nothing else is; every wall edge is covered and no doorway
	is; all of it lies inside the margin; packing changes nothing by more than
	1/32 of a tile.
]]

local MapPlan = {}

export type Plan = {
	Tile: number,
	I: number,
	J: number,
	Wide: number,
	High: number,
	Runs: { number },
	Cuts: { number },
	Walls: { number },
}

MapPlan.Room, MapPlan.Corridor, MapPlan.StairsX, MapPlan.StairsZ = 1, 2, 3, 4

local SCALE = 32 -- parts of a tile a packed point is kept to
local MARGIN = 1 -- tiles round the plan

-- Which way the stairs on a tile of this space climb, as a kind.
local function stairsAt(stairs: { any }, name: string, i: number, j: number): number
	for _, s in stairs do
		if s.name == name then
			local along = s.axis == "x"
			local a, b = if along then i else j, if along then j else i
			if a >= s.a0 and a <= s.a1 and b >= s.b0 and b <= s.b1 then
				return if along then MapPlan.StairsX else MapPlan.StairsZ
			end
		end
	end
	return MapPlan.StairsZ
end

-- Straight walls, joined end to end: `edges` of one axis, by the line they are on.
local function joined(into: { number }, edges: { any }, along: boolean)
	local byLine: { [number]: { number } }, lines: { number } = {}, {}
	for _, e in edges do
		local line, at = if along then e.j else e.i, if along then e.i else e.j
		if not byLine[line] then
			byLine[line] = {}
			table.insert(lines, line)
		end
		table.insert(byLine[line], at)
	end
	table.sort(lines)
	for _, line in lines do
		local list = byLine[line]
		table.sort(list)
		local from, to = list[1], list[1]
		for k = 2, #list + 1 do
			local at = list[k]
			if at ~= nil and at <= to + 1 then
				to = at
				continue
			end
			if along then
				table.insert(into, from)
				table.insert(into, line)
				table.insert(into, to + 1)
				table.insert(into, line)
			else
				table.insert(into, line)
				table.insert(into, from)
				table.insert(into, line)
				table.insert(into, to + 1)
			end
			if at ~= nil then
				from, to = at, at
			end
		end
	end
end

function MapPlan.Of(L: any): Plan
	local runs: { number }, cuts: { number }, walls: { number } = {}, {}, {}
	local lowI, lowJ, highI, highJ = math.huge, math.huge, -math.huge, -math.huge
	for _, space in L.spaces do
		local plain = if space.kind == "Corridor" then MapPlan.Corridor else MapPlan.Room
		local rows: { [number]: { any } }, order: { number } = {}, {}
		for _, t in L.floors[space.name] or {} do
			if t.y == nil then
				continue -- no floor there
			end
			local kind = if t.y == false then stairsAt(L.stairs or {}, space.name, t.i, t.j) else plain
			lowI, lowJ, highI, highJ = math.min(lowI, t.i), math.min(lowJ, t.j), math.max(highI, t.i), math.max(highJ, t.j)
			if t.shape then
				table.insert(cuts, t.i)
				table.insert(cuts, t.j)
				table.insert(cuts, kind)
				table.insert(cuts, #t.shape)
				for _, p in t.shape do
					table.insert(cuts, p[1])
					table.insert(cuts, p[2])
				end
				continue
			end
			if not rows[t.j] then
				rows[t.j] = {}
				table.insert(order, t.j)
			end
			table.insert(rows[t.j], { i = t.i, kind = kind })
		end
		table.sort(order)
		for _, j in order do
			local row = rows[j]
			table.sort(row, function(a, b)
				return a.i < b.i
			end)
			local from, to, kind = row[1].i, row[1].i, row[1].kind
			for k = 2, #row + 1 do
				local t = row[k]
				if t ~= nil and t.i == to + 1 and t.kind == kind then
					to = t.i
					continue
				end
				table.insert(runs, j)
				table.insert(runs, from)
				table.insert(runs, to)
				table.insert(runs, kind)
				if t ~= nil then
					from, to, kind = t.i, t.i, t.kind
				end
			end
		end
	end

	local alongX: { any }, alongZ: { any } = {}, {}
	for _, e in L.walls.edges do
		if not e.door then
			table.insert(if e.axis == "x" then alongX else alongZ, e)
		end
	end
	joined(walls, alongX, true)
	joined(walls, alongZ, false)
	for _, s in L.walls.slants do
		table.insert(walls, s.a[1])
		table.insert(walls, s.a[2])
		table.insert(walls, s.b[1])
		table.insert(walls, s.b[2])
	end
	for k = 1, #walls, 2 do
		lowI, lowJ = math.min(lowI, math.floor(walls[k])), math.min(lowJ, math.floor(walls[k + 1]))
		highI, highJ = math.max(highI, math.ceil(walls[k]) - 1), math.max(highJ, math.ceil(walls[k + 1]) - 1)
	end
	if lowI > highI then
		lowI, lowJ, highI, highJ = 0, 0, 0, 0 -- nothing there
	end
	return {
		Tile = L.tile,
		I = lowI - MARGIN,
		J = lowJ - MARGIN,
		Wide = highI - lowI + 1 + 2 * MARGIN,
		High = highJ - lowJ + 1 + 2 * MARGIN,
		Runs = runs,
		Cuts = cuts,
		Walls = walls,
	}
end

function MapPlan.Point(plan: Plan, x: number, z: number): (number, number)
	return (x / plan.Tile - plan.I) / plan.Wide, (z / plan.Tile - plan.J) / plan.High
end

function MapPlan.World(plan: Plan, u: number, v: number): (number, number)
	return (u * plan.Wide + plan.I) * plan.Tile, (v * plan.High + plan.J) * plan.Tile
end

--[[
	Packed, every number is two bytes. First Tile, I, J, Wide, High and how many
	numbers Runs, Cuts and Walls have (those three unsigned). Then Runs with rows
	and tiles counted from J and I; Cuts the same, their points in 1/32 of a
	tile from the plan's corner; Walls in 1/32 too.
]]
local HEAD = 8

function MapPlan.Pack(plan: Plan): buffer
	local runs, cuts, walls = plan.Runs, plan.Cuts, plan.Walls
	local packed = buffer.create(2 * (HEAD + #runs + #cuts + #walls))
	local at = 0
	local function put(value: number)
		buffer.writei16(packed, at, math.floor(value + 0.5))
		at += 2
	end
	local function count(value: number)
		buffer.writeu16(packed, at, value)
		at += 2
	end
	put(plan.Tile * SCALE)
	put(plan.I)
	put(plan.J)
	put(plan.Wide)
	put(plan.High)
	count(#runs)
	count(#cuts)
	count(#walls)
	for k = 1, #runs, 4 do
		put(runs[k] - plan.J)
		put(runs[k + 1] - plan.I)
		put(runs[k + 2] - plan.I)
		put(runs[k + 3])
	end
	local k = 1
	while k <= #cuts do
		local points = cuts[k + 3]
		put(cuts[k] - plan.I)
		put(cuts[k + 1] - plan.J)
		put(cuts[k + 2])
		put(points)
		for p = k + 4, k + 2 + 2 * points, 2 do
			put((cuts[p] - plan.I) * SCALE)
			put((cuts[p + 1] - plan.J) * SCALE)
		end
		k += 4 + 2 * points
	end
	for w = 1, #walls, 2 do
		put((walls[w] - plan.I) * SCALE)
		put((walls[w + 1] - plan.J) * SCALE)
	end
	return packed
end

-- nil for anything that isn't a whole packed plan.
function MapPlan.Unpack(packed: buffer): Plan?
	local size = buffer.len(packed)
	if size < 2 * HEAD or size % 2 ~= 0 then
		return nil
	end
	local at = 0
	local function take(): number
		local value = buffer.readi16(packed, at)
		at += 2
		return value
	end
	local function count(): number
		local value = buffer.readu16(packed, at)
		at += 2
		return value
	end
	local tile, i, j, wide, high = take() / SCALE, take(), take(), take(), take()
	local nRuns, nCuts, nWalls = count(), count(), count()
	if size ~= 2 * (HEAD + nRuns + nCuts + nWalls) or tile <= 0 or wide <= 0 or high <= 0 or nRuns % 4 ~= 0 or nWalls % 4 ~= 0 then
		return nil
	end
	local runs: { number }, cuts: { number }, walls: { number } = table.create(nRuns), table.create(nCuts), table.create(nWalls)
	for _ = 1, nRuns, 4 do
		table.insert(runs, take() + j)
		table.insert(runs, take() + i)
		table.insert(runs, take() + i)
		table.insert(runs, take())
	end
	local read = 0
	while read < nCuts do
		if read + 4 > nCuts then
			return nil
		end
		table.insert(cuts, take() + i)
		table.insert(cuts, take() + j)
		table.insert(cuts, take())
		local points = take()
		read += 4 + 2 * points
		if points < 0 or read > nCuts then
			return nil
		end
		table.insert(cuts, points)
		for _ = 1, points do
			table.insert(cuts, take() / SCALE + i)
			table.insert(cuts, take() / SCALE + j)
		end
	end
	for _ = 1, nWalls, 2 do
		table.insert(walls, take() / SCALE + i)
		table.insert(walls, take() / SCALE + j)
	end
	return { Tile = tile, I = i, J = j, Wide = wide, High = high, Runs = runs, Cuts = cuts, Walls = walls }
end

return MapPlan
