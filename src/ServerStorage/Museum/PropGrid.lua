--!strict
--!native
--[[
	PropGrid: where props can stand, and the ways to keep free between the doors.

	  PropGrid.Of(L) -> { spots, way, middles }   from a layout with .walls and .floors
	    spots  { room, i, j, y (its floor's height), kind }, room by room:
	             wall   against a wall
	             open   out on the floor
	             kept   for the room's middle piece (middles)
	             clear  keep free, so a way 3 tiles wide always joins every door of the room
	           Tiles cut by an angled wall aren't listed, nor are stairs or
	           spaces with no paintings (the lift).
	    way    the tiles along the middle of those ways, { room, i, j, door
	           (is it just inside a doorway?) }
	    middles  { [room] = { i, j, turned, face } }: where a room's middle piece
	           stands (Furnish: middle). Nothing else comes on it, and the ways go
	           round it.
	The order of both matters: later steps go by it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Furnish = require(script.Parent.Furnish)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)

local keyOf, tileOf = Lists.Key, Lists.Of

local DIAGONAL = math.sqrt(2)
local BY_WALL = 4 -- how many times as long a step beside a wall counts
local AROUND_MIDDLE = 3 -- tiles kept round what stands in a room's middle: one free, then a way 3 wide
local IN_MIDDLE = 2.5 -- tiles off the box's middle that still count as the middle (one of them for standing across the room)
local SHARED = 0.7 -- and one along a way there already is
local UP = keyOf(1, 0) - keyOf(0, 0) -- from a tile's key to the next one's along X

-- A tile and the eight around it, as steps from its key; the order matters where two ways are as long.
local AROUND = { -UP - 1, -UP, -UP + 1, -1, 0, 1, UP - 1, UP, UP + 1 }

export type Spot = { room: string, i: number, j: number, y: number, kind: string }
export type Middle = { i: number, j: number, turned: boolean, face: { number } }
export type WayTile = { room: string, i: number, j: number, door: boolean }

local PropGrid = {}

-- Every tile within `ring` of a piece w by d tiles that stands on tile i, j.
local function round(i: number, j: number, w: number, d: number, ring: number): { number }
	local tiles = {}
	for x = i - ring, i + w + ring - 1 do
		for z = j - ring, j + d + ring - 1 do
			table.insert(tiles, keyOf(x, z))
		end
	end
	return tiles
end

-- The middle of the room, where there is floor for it and for a way all round; best along the room's
-- longer side. In a room with no floor for it there (a keyhole's neck), the middle of its widest part.
-- It looks to where the most doors are.
local function middleOf(s: any, kind: string, whole: { [number]: boolean }, doors: { number }): Middle?
	local across, deep = PropKinds.Named[kind].tiles[1], PropKinds.Named[kind].tiles[2]
	local x0, x1, z0, z1 = s.box[1], s.box[2], s.box[3], s.box[4]
	-- The nearest place to the box's middle with this many tiles free round it, no further than `most` tiles.
	local function find(ring: number, most: number): Middle?
		local best: Middle?, least = nil, most
		for side = 1, 2 do
			local turned = side == 1
			local w, d = if turned then deep else across, if turned then across else deep
			for i = x0 + ring, x1 - w - ring do
				for j = z0 + ring, z1 - d - ring do
					local x, z = i + w / 2 - (x0 + x1) / 2, j + d / 2 - (z0 + z1) / 2
					local off = math.sqrt(x * x + z * z) + (if turned == (x1 - x0 > z1 - z0) then 0 else 1)
					if off >= least then
						continue
					end
					local fine = true
					for _, tile in round(i, j, w, d, ring) do
						if not whole[tile] then
							fine = false
							break
						end
					end
					if fine then
						best, least = { i = i, j = j, turned = turned, face = { 0, 0 } }, off
					end
				end
			end
		end
		return best
	end
	local best = find(AROUND_MIDDLE, IN_MIDDLE)
	if not best then
		for ring = math.min(x1 - x0, z1 - z0) // 2, 2, -1 do
			best = find(ring, math.huge)
			if best then
				break
			end
		end
	end
	if best then
		local w, d = if best.turned then deep else across, if best.turned then across else deep
		local ahead = 0
		for _, tile in doors do
			local i, j = tileOf(tile)
			ahead += if best.turned then i + 0.5 - best.i - w / 2 else j + 0.5 - best.j - d / 2
		end
		local way = if ahead < 0 then -1 else 1
		best.face = if best.turned then { way, 0 } else { 0, way }
	end
	return best
end

-- The shortest ways from one tile over a room's tiles, keeping off the walls and sharing where they can
--   -> the tile before each. Stops once it has been to all of these ends.
local function waysFrom(
	start: number,
	ends: { number },
	tiles: { [number]: boolean },
	middle: { [number]: boolean },
	way: { [number]: boolean }
): { [number]: number }
	local cost: { [number]: number }, from: { [number]: number } = { [start] = 0 }, {}
	local done: { [number]: boolean }, left: { [number]: boolean }, count = {}, {}, 0
	for _, t in ends do
		if not left[t] then
			left[t] = true
			count += 1
		end
	end
	-- The tiles to go on from, a heap: the nearest first, of equal ones the one put in first.
	local heapCost, heapTurn, heapTile = { 0 }, { 0 }, { start }
	local size, turn = 1, 0
	while size > 0 do
		local c, tile = heapCost[1], heapTile[1]
		-- The last goes in at the top and sinks to its place.
		local lastCost, lastTurn, lastTile = heapCost[size], heapTurn[size], heapTile[size]
		size -= 1
		local at = 1
		while at * 2 <= size do
			local child = at * 2
			if
				child < size
				and (
					heapCost[child + 1] < heapCost[child]
					or heapCost[child + 1] == heapCost[child] and heapTurn[child + 1] < heapTurn[child]
				)
			then
				child += 1
			end
			if lastCost < heapCost[child] or lastCost == heapCost[child] and lastTurn < heapTurn[child] then
				break
			end
			heapCost[at], heapTurn[at], heapTile[at] = heapCost[child], heapTurn[child], heapTile[child]
			at = child
		end
		heapCost[at], heapTurn[at], heapTile[at] = lastCost, lastTurn, lastTile

		if done[tile] then
			continue
		end
		done[tile] = true
		if left[tile] then
			count -= 1
			if count == 0 then
				break
			end
		end
		for n, step in AROUND do
			local to = tile + step
			if step == 0 or not tiles[to] then
				continue
			end
			local long = 1
			if n % 2 == 1 then -- a corner: not past the corner of a wall
				local x = if n < 5 then -UP else UP
				if not (tiles[tile + x] and tiles[tile + step - x]) then
					continue
				end
				long = DIAGONAL
			end
			local all = c + long * (if middle[to] then 1 else BY_WALL) * (if way[to] then SHARED else 1)
			local was = cost[to]
			if was and all >= was then
				continue
			end
			cost[to] = all
			from[to] = tile
			size += 1
			turn += 1
			local hole = size
			while hole > 1 and heapCost[hole // 2] > all do
				local above = hole // 2
				heapCost[hole], heapTurn[hole], heapTile[hole] = heapCost[above], heapTurn[above], heapTile[above]
				hole = above
			end
			heapCost[hole], heapTurn[hole], heapTile[hole] = all, turn, to
		end
	end
	return from
end

function PropGrid.Of(L: any): { spots: { Spot }, way: { WayTile }, middles: { [string]: Middle } }
	local middles: { [string]: Middle } = {}
	local spots: { Spot }, ways: { WayTile } = {}, {}

	-- The tiles just inside each doorway: by space, a list for each of its doors, in the order they come.
	local doorsOf: { [string]: { { number } } } = {}
	local doorAt: { [string]: { [number]: { number } } } = {}
	for _, s in L.spaces do
		doorsOf[s.name], doorAt[s.name] = {}, {}
	end
	for _, e in L.walls.edges do
		if not e.door then
			continue
		end
		for side = 1, 2 do
			local name = if side == 1 then e.p else e.q
			if not name then
				continue
			end
			local list = doorAt[name][e.door.index]
			if not list then
				list = {}
				doorAt[name][e.door.index] = list
				table.insert(doorsOf[name], list)
			end
			local before = side == 1 and e.q ~= name
			local i = if before and e.axis ~= "x" then e.i - 1 else e.i
			local j = if before and e.axis == "x" then e.j - 1 else e.j
			table.insert(list, keyOf(i, j))
		end
	end

	for _, s in L.spaces do
		if table.find(GridConfig.PaintingNone, s.name) then
			continue
		end
		Pace.Rest()
		local own = L.floors[s.name] or {}
		local tiles: { [number]: boolean }, whole: { [number]: boolean }, order = {}, {}, {}
		local clear: { [number]: boolean }, kept: { [number]: boolean } = {}, {}
		for _, t in own do
			local tile = keyOf(t.i, t.j)
			tiles[tile] = true
			if not t.y then -- the foot and top of stairs
				for _, step in AROUND do
					clear[tile + step] = true
				end
			elseif not t.shape and not whole[tile] then
				whole[tile] = true
				table.insert(order, t)
			end
		end
		local middle: { [number]: boolean } = {}
		for tile in whole do
			local inside = true
			for _, step in AROUND do
				if not whole[tile + step] then
					inside = false
					break
				end
			end
			if inside then
				middle[tile] = true
			end
		end

		-- From the middle of each doorway to the middle of every other.
		local starts: { number }, isStart: { [number]: boolean } = {}, {}
		local way: { [number]: boolean }, along: { number } = {}, {}
		local function add(tile: number)
			if not way[tile] then
				way[tile] = true
				table.insert(along, tile)
			end
		end
		for _, door in doorsOf[s.name] do
			for _, tile in door do
				clear[tile] = true
			end
			table.sort(door)
			local start = door[#door // 2 + 1]
			table.insert(starts, start)
			isStart[start] = true
			add(start)
		end
		local kind = if Furnish.Rooms[s.name] then Furnish.Rooms[s.name].middle else nil
		local at = if kind then middleOf(s, kind, whole, starts) else nil
		if kind and at then
			middles[s.name] = at
			local size = PropKinds.Named[kind].tiles
			local w, d = size[if at.turned then 2 else 1], size[if at.turned then 1 else 2]
			for _, tile in round(at.i, at.j, w, d, 1) do
				tiles[tile] = nil
				clear[tile] = true
			end
			for _, tile in round(at.i, at.j, w, d, 0) do
				kept[tile] = true
			end
		end
		for n = 1, #starts - 1 do
			local ends = table.move(starts, n + 1, #starts, 1, {})
			local from = waysFrom(starts[n], ends, tiles, middle, way)
			for _, last in ends do
				local t: number? = last
				while t do
					add(t)
					t = from[t]
				end
			end
			Pace.Rest()
		end
		for _, tile in along do
			local i, j = tileOf(tile)
			table.insert(ways, { room = s.name, i = i, j = j, door = isStart[tile] == true })
			for _, step in AROUND do
				clear[tile + step] = true
			end
		end

		for _, t in order do
			local tile = keyOf(t.i, t.j)
			local inside = whole[tile - UP] and whole[tile + UP] and whole[tile - 1] and whole[tile + 1]
			table.insert(spots, {
				room = s.name,
				i = t.i,
				j = t.j,
				y = t.y,
				kind = if kept[tile] then "kept" elseif clear[tile] then "clear" elseif inside then "open" else "wall",
			})
		end
	end
	return { spots = spots, way = ways, middles = middles }
end

return PropGrid
