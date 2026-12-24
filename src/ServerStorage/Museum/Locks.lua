--!strict
--!native
--[[
	Locks: which rooms are locked, and where each key is: in an alcove behind a
	painting in a room next to it.

	  Locks.Of(L) -> { Lock }
	    for a layout with .walls, .hung and .signs. See Lock below.
	    Marks the walls that alcoves are cut into: edge.alcove = { from, to } studs
	    along the edge, { low, high } up.
	  Locks.Doorway(L, k) -> Door   the leaves for its opening k, from 1
	  Locks.Colors  { { name, color, sides } }: a lock's colour and shape

	One colour to a room: all the doorways into it. They are in the order they can
	be opened in: a key is never behind its own doors, and if it is behind others,
	then only behind ones before it. Everything can be reached in the end, and most
	of it without a key.

	Numbers of openings and paintings count from 0 here, as in the viewer: the
	lock's own opening is L.openings[door.opening + 1], its key's painting
	L.hung[key.hung + 1].
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Rng = require(script.Parent.Rng)
local Sizes = require(script.Parent.Sizes)

type Point = { number }
type Rooms = { [string]: boolean }
export type Key = {
	hung: number, -- its painting's number, from 0
	room: string,
	n: Point, -- out of the wall, into the room
	u: Point, -- along the wall
	wall: Point, -- { x, z } in the middle of the wall
	at: Point, -- { x, y, z } where the key is: the middle of the alcove's floor
	low: number, -- the alcove's foot and head
	high: number,
}
export type Door = {
	opening: number, -- its number, from 0
	x: number, -- its middle
	z: number,
	u: Point, -- along it
	n: Point, -- through it
	half: number, -- half its width
	y0: number, -- the leaves' foot and head
	y1: number,
	high: number, -- the doorway's top
}
export type Lock = {
	name: string,
	color: string,
	sides: number, -- its shape; 0: round
	room: string,
	key: Key,
	doors: { Door },
}
type Held = { key: Key, edge: any, tile: number, cut: { from: number, to: number, low: number, high: number } }
type Pair = { room: string, held: Held }

local ROOMS = 5 -- one room in so many is locked
local MOST = 6 -- locks
local OPEN = 0.6 -- the share of the paintings at least that need no key
local WORTH = 4 -- paintings a locked room has at least
local WAYS = 3 -- doorways it has at most
local POCKET = 1 -- tiles of plain wall on both sides of each, for its leaves to slide into (each is two panels, one behind the other)
-- A colour and a shape, on the lock and on the key: they can be told apart without colours.
local COLORS = {
	{ name = "red", color = "#d0392b", sides = 0 },
	{ name = "blue", color = "#2f6fd0", sides = 4 },
	{ name = "yellow", color = "#e8b720", sides = 3 },
	{ name = "green", color = "#2fa05a", sides = 6 },
	{ name = "purple", color = "#8a4fc4", sides = 5 },
	{ name = "white", color = "#eeeeea", sides = 8 },
}
local ALCOVE = Sizes.Alcove
local key = Lists.Key

local Locks = { Colors = COLORS }

-- The measures of the leaves that close opening k (from 1): up to the sign in it, if there is one.
function Locks.Doorway(L: any, k: number): Door
	local T, door = L.tile, L.openings[k]
	local x, mid = door.axis == "x", (door.s0 + door.s1) / 2 * T
	local atX, atZ = if x then mid else door.line * T, if x then door.line * T else mid
	local edge = if x then L.walls.edgeAt.x[key(door.s0, door.line)] else L.walls.edgeAt.z[key(door.line, door.s0)]
	local high = edge.door.height
	local head = high
	for _, sign in L.signs do
		if (sign.x - atX) ^ 2 + (sign.z - atZ) ^ 2 < 0.1 ^ 2 then
			head = sign.y0 - Sizes.Sign.edge
			break
		end
	end
	return {
		opening = k - 1,
		x = atX,
		z = atZ,
		u = if x then { 1, 0 } else { 0, 1 },
		n = if x then { 0, 1 } else { 1, 0 },
		half = (door.s1 - door.s0) * T / 2 - 0.5,
		y0 = high - door.height,
		y1 = head - Sizes.Leaf.sign,
		high = high,
	}
end

function Locks.Of(L: any): { Lock }
	local T, walls, hung, openings = L.tile, L.walls, L.hung, L.openings
	local spaces: { [string]: any }, hosts: Rooms, ways: { [string]: { number } } = {}, {}, {}
	for _, s in L.spaces do
		spaces[s.name] = s
		ways[s.name] = {} -- its doorways
		if s.inside then
			hosts[s.inside] = true
		end
	end
	for _, e in walls.edges do
		e.alcove = nil
	end
	for k, door in openings do
		table.insert(ways[door.a], k)
		table.insert(ways[door.b], k)
	end
	local hangs: { [string]: number } = {} -- how many paintings each room has
	for _, p in hung do
		hangs[p.room] = (hangs[p.room] or 0) + 1
	end
	local start = if spaces.Elevator then "Elevator" else "Lobby"
	local function past(k: number, name: string): string
		return if openings[k].a == name then openings[k].b else openings[k].a
	end
	local random = Rng.Small((L.seed or 0) * 31 + 7)
	local function shuffled<T>(list: { T }): { T }
		return Lists.SortBy(list, function()
			return random()
		end)
	end

	-- Everywhere one can get to from the start, but for these rooms.
	local function reach(shut: Rooms): Rooms
		local seen: Rooms, list = { [start] = true }, { start }
		local at = 1
		while list[at] do
			for _, k in ways[list[at]] do
				local to = past(k, list[at])
				if not shut[to] and not seen[to] then
					seen[to] = true
					table.insert(list, to)
				end
			end
			at += 1
		end
		return seen
	end
	local function paintings(rooms: Rooms): number
		local count = 0
		for room, many in hangs do
			count += if rooms[room] then many else 0
		end
		return count
	end
	local all = reach({})
	local total = paintings(all)
	-- The rooms next to one: through its doorways and along corridors, but not through other rooms.
	local function beside(name: string): Rooms
		local seen: Rooms, list, found: Rooms = { [name] = true }, { name }, {}
		local at = 1
		while list[at] do
			for _, k in ways[list[at]] do
				local to = past(k, list[at])
				if to == name then
					continue
				elseif spaces[to].kind == "Room" then
					found[to] = true
				elseif not seen[to] then
					seen[to] = true
					table.insert(list, to)
				end
			end
			at += 1
		end
		return found
	end

	local function edgeOf(axis: string, line: number, along: number): any
		return if axis == "x" then walls.edgeAt.x[key(along, line)] else walls.edgeAt.z[key(line, along)]
	end
	-- Has a doorway plain wall on both sides, for its leaves?
	local function slides(k: number): boolean
		local door = openings[k]
		for t = 0, POCKET - 1 do
			for _, along in { door.s0 - 1 - t, door.s1 + t } do
				local e = edgeOf(door.axis, door.line, along)
				if not e or e.door or e.hole then
					return false
				end
			end
		end
		return true
	end

	-- Where in the wall behind a painting there is room for an alcove: nothing but outside behind it.
	local taken: { [number]: boolean } = {}
	local half, edge = ALCOVE.half, ALCOVE.edge
	local function alcove(p: any, number: number): Held?
		-- c: along x or z; d: the other
		local c = if math.abs(p.u[1]) > 0.999 then 1 elseif math.abs(p.u[2]) > 0.999 then 2 else 0
		if c == 0 then
			return nil -- an angled wall
		end
		local d, x = 3 - c, c == 1
		local floor, face = spaces[p.room].floor or 0, p.n[d]
		local line = Lists.Round((p.o[d] - face / 2) / T)
		if math.abs(line * T + face / 2 - p.o[d]) > 0.05 then
			return nil
		end
		local a, b = p.o[c] + p.u[c] * p.a0, p.o[c] + p.u[c] * p.a1
		local from, to = math.min(a, b), math.max(a, b)
		local low = math.max(floor + ALCOVE.low, p.y0 + edge)
		local high = math.min(floor + ALCOVE.high + half, p.y1 - edge)
		if high - low < 2 * half then
			return nil
		end
		local middle = math.floor((from + to) / 2 / T)
		for _, t in { middle, middle - 1, middle + 1 } do
			local mid = (t + 0.5) * T
			local e = edgeOf(if x then "x" else "z", line, t)
			local out = if face > 0 then line - 1 else line
			local tile = if x then key(t, out) else key(out, t)
			if
				from > mid - half - edge
				or to < mid + half + edge
				or not e
				or e.door
				or e.hole
				or walls.owner[tile]
				or taken[tile]
			then
				continue
			end
			local back = line * T - face * (0.5 + ALCOVE.deep / 2)
			local ax, az = if x then mid else back, if x then back else mid
			local clear = true
			for _, s in walls.slants do
				local sx, sz = s.a[1] * T, s.a[2] * T
				local dx, dz = (s.b[1] - s.a[1]) * T, (s.b[2] - s.a[2]) * T
				local k = math.clamp(((ax - sx) * dx + (az - sz) * dz) / (dx * dx + dz * dz), 0, 1)
				local offX, offZ = sx + dx * k - ax, sz + dz * k - az
				clear = clear and math.sqrt(offX * offX + offZ * offZ) >= half + ALCOVE.shell + 1
			end
			if not clear then
				continue
			end
			local y = math.min(high, low + 2 * half + 0.4) - 2 * half
			return {
				edge = e,
				tile = tile,
				cut = { from = T / 2 - half, to = T / 2 + half, low = y, high = y + 2 * half },
				key = {
					hung = number - 1,
					room = p.room,
					n = p.n,
					u = if x then { 1, 0 } else { 0, 1 },
					wall = if x then { mid, line * T } else { line * T, mid },
					at = { ax, y, az },
					low = y,
					high = y + 2 * half,
				},
			}
		end
		return nil
	end

	local rooms = Lists.Filter(L.spaces, function(s)
		return s.kind == "Room"
	end)
	local locks: { Pair } = {}
	local want = math.min(MOST, math.max(1, Lists.Round(#rooms / ROOMS)))
	-- Can they all be opened, one key leading to the next? -> the order, or nil
	local function order(list: { Pair }): { Pair }?
		local left, done = table.clone(list), {}
		while #left > 0 do
			local shut: Rooms = {}
			for _, lock in left do
				shut[lock.room] = true
			end
			local here, first = reach(shut), nil :: number?
			for k, lock in left do
				if here[lock.held.key.room] then
					first = k
					break
				end
			end
			if not first then
				return nil
			end
			table.insert(done, table.remove(left, first))
		end
		return done
	end
	local function fit(worth: number, most: number): { any }
		return Lists.Filter(rooms, function(s)
			local name = s.name
			if name == start or name == "Lobby" or s.inside or hosts[name] or not all[name] then
				return false
			end
			if (hangs[name] or 0) < worth or #ways[name] == 0 or #ways[name] > most then
				return false
			end
			for _, k in ways[name] do
				if not slides(k) then
					return false
				end
			end
			return true
		end)
	end
	-- A small museum may have no such room: then one that is less worth it, or behind more doors.
	local choice, less = shuffled(fit(WORTH, WAYS)), shuffled(fit(1, WAYS + 2))
	for n, s in Lists.Add(table.clone(choice), less) do
		Pace.Rest()
		local open = if n > #choice then OPEN - 0.2 else OPEN
		if #locks == want or n > #choice and #locks > 0 then
			break
		end
		local shut: Rooms, used: { [number]: boolean } = { [s.name] = true }, {}
		for _, lock in locks do
			shut[lock.room] = true
			used[lock.held.key.hung] = true
		end
		if paintings(reach(shut)) < open * total then
			continue
		end
		local near, behind = beside(s.name), {}
		for k, p in hung do
			if near[p.room] and not used[k - 1] then
				table.insert(behind, k)
			end
		end
		for _, k in shuffled(behind) do
			local held = alcove(hung[k], k)
			if not held then
				continue
			end
			local with = table.clone(locks)
			table.insert(with, { room = s.name, held = held })
			if order(with) then
				taken[held.tile] = true
				held.edge.alcove = held.cut
				locks = with
				break
			end
		end
	end

	return Lists.Map(order(locks) or {}, function(lock, n)
		local doors = Lists.Map(ways[lock.room], function(k)
			return Locks.Doorway(L, k)
		end)
		local color = COLORS[n]
		return {
			name = color.name,
			color = color.color,
			sides = color.sides,
			room = lock.room,
			key = lock.held.key,
			doors = doors,
		}
	end)
end

return Locks
