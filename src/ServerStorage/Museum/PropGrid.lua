--!strict
--!native
--[[
	PropGrid: where props can stand, and the ways to keep free between the doors.

	  PropGrid.Of(L) -> { spots, way }   from a layout with .walls and .floors
	    spots  { room, i, j, y (its floor's height), kind }, room by room:
	             wall   against a wall
	             open   out on the floor
	             clear  keep free, so a way 3 tiles wide always joins every door of the room
	           Tiles cut by an angled wall aren't listed, nor are stairs or
	           spaces with no paintings (the lift).
	    way    the tiles along the middle of those ways, { room, i, j, door
	           (is it just inside a doorway?) }
	The order of both matters: later steps go by it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)

local keyOf, tileOf = Lists.Key, Lists.Of

local DIAGONAL = math.sqrt(2)
local BY_WALL = 4 -- how many times as long a step beside a wall counts
local SHARED = 0.7 -- and one along a way there already is
local UP = keyOf(1, 0) - keyOf(0, 0) -- from a tile's key to the next one's along X

-- A tile and the eight around it, as steps from its key; the order matters where two ways are as long.
local AROUND = { -UP - 1, -UP, -UP + 1, -1, 0, 1, UP - 1, UP, UP + 1 }

export type Spot = { room: string, i: number, j: number, y: number, kind: string }
export type WayTile = { room: string, i: number, j: number, door: boolean }

local PropGrid = {}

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

function PropGrid.Of(L: any): { spots: { Spot }, way: { WayTile } }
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
		local clear: { [number]: boolean } = {}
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
				kind = if clear[tile] then "clear" elseif inside then "open" else "wall",
			})
		end
	end
	return { spots = spots, way = ways }
end

return PropGrid
