--!strict
--!native
--[[
	WalkMap: where something as large as the Theater's cast can walk in a museum:
	the floors and stairs of its CrawlMap, kept only where a body that wide and
	tall gets through. For Shared/CastMind; the game's server and the level viewer
	make the same one.

	The rule: two patches of floor are linked if a body of WIDE studs either side
	of its middle can go from one to the other without touching a wall, a door
	post, a prop, a lamp, a painting or an egg, from its knees to its head.
	Doorways count as open: CastMind is told which are shut.

	  WalkMap.Of(L, ways, map) -> Walk     ways: the CrawlMap module; map: this museum's
	      a CrawlMap as far as its Field needs one (Count, Kind, First, To, Long, Door), and X, Y, Z, Room of each
	      patch, and Up, how it slopes ({ along x, along z }, studs up a stud); Rooms: { { Name, Node } }, a patch near the middle of every room that can be walked to, corridors
	      left out
	  WalkMap.Free(ways, map, closed, x0, y0, z0, x1, y1, z1) -> boolean      whether such a body gets along that line
]]

local Pace = require(script.Parent.Pace)

local FLOOR = 1
local WIDE = 1.9 -- studs from its middle to its side, going through somewhere narrow
local HEIGHTS = { 2.6, 6.2 } -- studs over the floor its middle is held at: with WIDE, from 0.7 to 8.1
local LEAST = 12 -- patches: a piece of floor smaller than this, cut off from the rest, is left out

local WalkMap = {}

function WalkMap.Free(ways: any, map: any, closed: { [number]: boolean }, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number): boolean
	for _, high in HEIGHTS do
		if not ways.Clear(map, closed, x0, y0 + high, z0, x1, y1 + high, z1, WIDE) then
			return false
		end
	end
	return true
end

function WalkMap.Of(L: any, ways: any, map: any): any
	local First, To, Long, Door = table.create(map.Count + 1, 0), {}, {}, {}
	local open = {}
	local n = 0
	local free: { [number]: boolean } = {} -- a pair of patches, asked once for both ways
	for k = 1, map.Count do
		First[k] = n + 1
		if map.Kind[k] ~= FLOOR then
			continue
		end
		if k % 40 == 0 then
			Pace.Rest()
		end
		for s = map.First[k], map.First[k + 1] - 1 do
			local to = map.To[s]
			if map.Kind[to] ~= FLOOR then
				continue
			end
			local pair = math.min(k, to) * 65536 + math.max(k, to)
			local goes = free[pair]
			if goes == nil then
				goes = WalkMap.Free(ways, map, open, map.X[k], map.Y[k], map.Z[k], map.X[to], map.Y[to], map.Z[to])
				free[pair] = goes
			end
			if goes then
				n += 1
				To[n], Long[n], Door[n] = to, map.Long[s], map.Door[s]
			end
		end
	end
	First[map.Count + 1] = n + 1

	-- Each piece of floor that hangs together, and the largest.
	local piece, sizes = table.create(map.Count, 0), {}
	for from = 1, map.Count do
		if piece[from] == 0 and First[from + 1] > First[from] then
			local list = { from }
			piece[from] = from
			local at = 1
			while at <= #list do
				local k = list[at]
				at += 1
				for s = First[k], First[k + 1] - 1 do
					if piece[To[s]] == 0 then
						piece[To[s]] = from
						table.insert(list, To[s])
					end
				end
			end
			sizes[from] = #list
		end
	end
	local walks = table.create(map.Count, false)
	for k = 1, map.Count do
		walks[k] = (sizes[piece[k]] or 0) >= LEAST
	end

	local up = table.create(map.Count, false :: any)
	for k = 1, map.Count do
		local normal = map.N[k]
		up[k] = if map.Kind[k] == FLOOR then { -normal[1] / normal[2], -normal[3] / normal[2] } else false
	end

	local walk = {
		Count = map.Count, Kind = map.Kind, X = map.X, Y = map.Y, Z = map.Z, Room = map.Room,
		First = First, To = To, Long = Long, Door = Door, Up = up, Piece = piece, Walks = walks, Rooms = {},
	} -- stylua: ignore
	for _, space in L.spaces do
		if space.kind ~= "Room" then
			continue
		end
		local x, z, count = 0, 0, 0
		for k = 1, map.Count do
			if walks[k] and map.Room[k] == space.name then
				x, z, count = x + map.X[k], z + map.Z[k], count + 1
			end
		end
		local best, least = nil, math.huge
		for k = 1, map.Count do
			if walks[k] and map.Room[k] == space.name then
				local far = (map.X[k] - x / count) ^ 2 + (map.Z[k] - z / count) ^ 2
				if far < least then
					best, least = k, far
				end
			end
		end
		if best then
			table.insert(walk.Rooms, { Name = space.name, Node = best })
		end
		Pace.Rest()
	end
	return walk
end

return WalkMap
