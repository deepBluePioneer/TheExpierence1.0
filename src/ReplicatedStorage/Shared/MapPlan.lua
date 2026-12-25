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
	  MapPlan.Labels(plan, scale, least, most) -> { label }     the rooms' names as written on it
	      scale: how many of your units (pixels) a tile is; least, most: the lettering's
	      size, in them. label: Name (the space's), Lines, X, Z (its middle, in tiles from
	      the plan's corner), Size, Wide, High (your units)

	The map looks down, north (-Z) up: u grows with X, v with Z. A plan:
	  Tile          studs a floor tile
	  I, J          the tile in its top left corner (one tile of margin all round)
	  Wide, High    tiles each way
	  Runs          { j, i0, i1, kind, ... }: whole floor tiles i0 to i1 of row j
	  Cuts          { i, j, kind, n, x1, z1, ... xn, zn, ... }: a tile cut by an angled
	                wall; the part that is floor, as points in tiles
	  Walls         { x0, z0, x1, z1, ... }: walls from grid point to grid point,
	                doorways left out
	  Names         { Name, Fits = { { x, z, size }, ... } } for each room: where its name
	                fits best in one line, in two, in three (its middle), and how large
	                the lettering can be there, all in tiles
	Kinds: 1 room, 2 corridor, 3 stairs that climb along X, 4 stairs that climb along Z.

	Rules (check_map.mjs): every floor tile of the layout is on the plan once and
	as its own kind, nothing else is; every wall edge is covered and no doorway
	is; all of it lies inside the margin; packing changes nothing by more than
	1/32 of a tile. No name lies over another, and one larger than the least size
	lies wholly on its own room's floor. On a very small map a room with no space left
	for its name goes without.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)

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
	Names: { RoomLabel },
}
export type RoomLabel = { Name: string, Fits: { { number } } }
export type Label = { Name: string, Lines: { string }, X: number, Z: number, Size: number, Wide: number, High: number }

MapPlan.Room, MapPlan.Corridor, MapPlan.StairsX, MapPlan.StairsZ = 1, 2, 3, 4

local SCALE = 32 -- parts of a tile a packed point is kept to
local MARGIN = 1 -- tiles round the plan
local LETTER = 0.62 -- how wide a letter is, on average, for its size
MapPlan.Line = 1.1 -- and how far apart lines are
local LARGEST, SMALLEST, FINER = 6, 0.5, 0.25 -- tiles: the lettering tried in a room, and by how much less each time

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

-- A name in so many lines, as even as they get; nil if it has fewer words than that.
local function wrapped(text: string, count: number): { string }?
	local words = string.split(text, " ")
	if #words < count then
		return nil
	end
	local best: { string }?, least = nil, math.huge
	local function split(from: number, left: number, lines: { string }, longest: number)
		if left == 1 then
			local last = table.concat(words, " ", from)
			longest = math.max(longest, #last)
			if longest < least then
				best, least = table.clone(lines), longest;
				(best :: { string })[count] = last
			end
			return
		end
		for to = from, #words - left + 1 do
			local line = table.concat(words, " ", from, to)
			lines[count - left + 1] = line
			split(to + 1, left - 1, lines, math.max(longest, #line))
		end
	end
	split(1, count, {}, 0)
	return best
end

local function measure(lines: { string }): (number, number)
	local longest = 0
	for _, line in lines do
		longest = math.max(longest, #line)
	end
	return longest * LETTER, #lines * MapPlan.Line
end

-- Where a room's name fits on its whole tiles in one, two and three lines: as large as it can be, nearest the
-- middle of the floor.
local function fitsOf(text: string, tiles: { any }): { { number } }
	local lowI, lowJ, highI, highJ = math.huge, math.huge, -math.huge, -math.huge
	local midI, midJ = 0, 0
	for _, t in tiles do
		lowI, lowJ, highI, highJ = math.min(lowI, t.i), math.min(lowJ, t.j), math.max(highI, t.i), math.max(highJ, t.j)
		midI += (t.i + 0.5) / #tiles
		midJ += (t.j + 0.5) / #tiles
	end
	local across, along = highI - lowI + 1, highJ - lowJ + 1
	-- How many tiles there are up to each corner, so that a whole rectangle is asked about at once.
	local row = across + 1
	local sum = table.create(row * (along + 1), 0)
	for _, t in tiles do
		sum[(t.j - lowJ + 1) * row + t.i - lowI + 2] = 1
	end
	for j = 1, along do
		for i = 1, across do
			local at = j * row + i + 1
			sum[at] += sum[at - 1] + sum[at - row] - sum[at - row - 1]
		end
	end
	local fits = {}
	for count = 1, 3 do
		local lines = wrapped(text, count)
		if not lines then
			break
		end
		local wide, high = measure(lines)
		local found = { midI, midJ, 0 } -- it fits nowhere
		for size = LARGEST, SMALLEST, -FINER do
			local w, h = math.ceil(wide * size), math.ceil(high * size)
			local least = math.huge
			for j = 0, along - h do
				for i = 0, across - w do
					local a, b = j * row + i + 1, (j + h) * row + i + 1
					if sum[b + w] - sum[b] - sum[a + w] + sum[a] == w * h then
						local x, z = lowI + i + w / 2, lowJ + j + h / 2
						local off = (x - midI) ^ 2 + (z - midJ) ^ 2
						if off < least then
							least = off
							found = { x, z, size }
						end
					end
				end
			end
			if least < math.huge then
				break
			end
		end
		table.insert(fits, found)
	end
	return fits
end

-- Every room's name (corridors have none).
local function namesOf(L: any): { RoomLabel }
	local names: { RoomLabel } = {}
	for _, space in L.spaces do
		local whole = {}
		for _, t in L.floors[space.name] or {} do
			if t.y ~= nil and t.y ~= false and not t.shape then
				table.insert(whole, t)
			end
		end
		if space.kind ~= "Corridor" and #whole > 0 then
			table.insert(names, { Name = space.name, Fits = fitsOf(RoomName(space.name), whole) })
		end
	end
	return names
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
		Names = namesOf(L),
	}
end

function MapPlan.Point(plan: Plan, x: number, z: number): (number, number)
	return (x / plan.Tile - plan.I) / plan.Wide, (z / plan.Tile - plan.J) / plan.High
end

function MapPlan.World(plan: Plan, u: number, v: number): (number, number)
	return (u * plan.Wide + plan.I) * plan.Tile, (v * plan.High + plan.J) * plan.Tile
end

-- The names as they are written at this scale: each in as few lines as let it be `most` large, else in as many as let
-- it be largest; never under `least`, though it may then reach past its room. The largest are written first, and one
-- that would lie over another is tried in other lines, or left out.
function MapPlan.Labels(plan: Plan, scale: number, least: number, most: number): { Label }
	local tries: { { Label } } = {}
	for _, room in plan.Names do
		local own: { Label } = {}
		for count, fit in room.Fits do
			local lines = wrapped(RoomName(room.Name), count) :: { string }
			local size = math.clamp(fit[3] * scale, least, math.max(least, most))
			local wide, high = measure(lines)
			table.insert(own, {
				Name = room.Name,
				Lines = lines,
				X = fit[1] - plan.I,
				Z = fit[2] - plan.J,
				Size = size,
				Wide = wide * size,
				High = high * size,
				Fit = fit[3] * scale,
			} :: any)
		end
		table.sort(own, function(a: any, b: any)
			if a.Size ~= b.Size then
				return a.Size > b.Size
			elseif a.Size == least and a.Fit ~= b.Fit then
				return a.Fit > b.Fit -- both too large for the room: the one that is so least
			end
			return #a.Lines < #b.Lines
		end)
		table.insert(tries, own)
	end
	table.sort(tries, function(a, b)
		if a[1].Size ~= b[1].Size then
			return a[1].Size > b[1].Size
		end
		return a[1].Name < b[1].Name
	end)
	local written: { Label } = {}
	for _, own in tries do
		for _, label in own do
			local free = true
			for _, other in written do
				if
					math.abs(label.X - other.X) * scale < (label.Wide + other.Wide) / 2
					and math.abs(label.Z - other.Z) * scale < (label.High + other.High) / 2
				then
					free = false
					break
				end
			end
			if free then
				table.insert(written, label)
				break
			end
		end
	end
	return written
end

--[[
	Packed, every number is two bytes. First Tile, I, J, Wide, High and how many
	numbers Runs, Cuts, Walls and Names have (those four unsigned). Then Runs with rows
	and tiles counted from J and I; Cuts the same, their points in 1/32 of a
	tile from the plan's corner; Walls in 1/32 too. Then each of Names: how many
	letters, the letters, how many fits, and each fit's three numbers in 1/32.
]]
local HEAD = 9

function MapPlan.Pack(plan: Plan): buffer
	local runs, cuts, walls = plan.Runs, plan.Cuts, plan.Walls
	local names: { number } = {}
	for _, room in plan.Names do
		table.insert(names, #room.Name)
		for n = 1, #room.Name do
			table.insert(names, (string.byte(room.Name, n)))
		end
		table.insert(names, #room.Fits)
		for _, fit in room.Fits do
			table.insert(names, (fit[1] - plan.I) * SCALE)
			table.insert(names, (fit[2] - plan.J) * SCALE)
			table.insert(names, fit[3] * SCALE)
		end
	end
	local packed = buffer.create(2 * (HEAD + #runs + #cuts + #walls + #names))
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
	count(#names)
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
	for _, value in names do
		put(value)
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
	local nRuns, nCuts, nWalls, nNames = count(), count(), count(), count()
	if size ~= 2 * (HEAD + nRuns + nCuts + nWalls + nNames) or tile <= 0 or wide <= 0 or high <= 0 or nRuns % 4 ~= 0 or nWalls % 4 ~= 0 then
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
	local names: { RoomLabel } = {}
	while at < size do
		local letters = take()
		if letters < 1 or at + 2 * (letters + 1) > size then
			return nil
		end
		local name = table.create(letters)
		for _ = 1, letters do
			table.insert(name, string.char(math.clamp(take(), 0, 255)))
		end
		local fits = {}
		local many = take()
		if many < 1 or many > 3 or at + 6 * many > size then
			return nil
		end
		for _ = 1, many do
			table.insert(fits, { take() / SCALE + i, take() / SCALE + j, take() / SCALE })
		end
		table.insert(names, { Name = table.concat(name), Fits = fits })
	end
	return { Tile = tile, I = i, J = j, Wide = wide, High = high, Runs = runs, Cuts = cuts, Walls = walls, Names = names }
end

return MapPlan
