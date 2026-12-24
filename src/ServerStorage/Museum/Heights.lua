--!strict
--!native
--[[
	Heights: rooms stand higher or lower, and the corridors between them get
	stairs.

	A room is all on one level, in steps of 4 studs. Doorways are always level. A
	corridor with two doors can hold one flight of stairs, across its full width,
	in its longest straight stretch; the rest of it is level. How long that
	stretch is limits how far apart the two ends can be.

	  Heights.Of(laid) -> heights, for what Tiles.Lay gives
	    heights:Choose(seed) -> { room = studs }: a generated museum's
	    heights:Build(rooms) -> floors, stairs, warnings: with those heights, or a
	      draft's own (rooms not at 0)
	    floors  space -> studs; a corridor's is that of its first door's end
	    stairs  { name, axis, a0, a1, b0, b1, y0, y1, beyond, past }: tiles a0 to
	            a1 along (axis: the way it runs) and b0 to b1 across, from y0 up or
	            down to y1; beyond: the corridor's tiles past the stairs, at `past`
]]

local Lists = require(script.Parent.Lists)
local Rng = require(script.Parent.Rng)
local Rooms = require(script.Parent.Rooms)
local Tiles = require(script.Parent.Tiles)

local key, of = Lists.Key, Lists.Of

local STEP = 4 -- studs: one tile, so wall and painting cells stay on the grid
local RISE = 2 -- studs a flight climbs per tile (1-stud steps, 2 studs deep)
local MAX_CLIMB = 12 -- studs, for one flight
local TRIES = 8 -- sets of heights tried; the one with the most stairs is kept
-- The heights a room may ask for; it gets the nearest its corridors can reach.
local WANTED: { [string]: { number } } = {
	gallery = { -8, -4, 4, 8, 8, 12 },
	front = { 0, 0, 4 },
	staff = { -12, -8, -8, -4 },
}

type Set = { [number]: boolean }
type Door = { other: string, tiles: { number } }
type Stretch = { axis: string, a0: number, a1: number, b0: number, b1: number }

export type Stairs = {
	name: string,
	axis: string,
	a0: number,
	a1: number,
	b0: number,
	b1: number,
	y0: number,
	y1: number,
	beyond: { { number } },
	past: number,
}

-- The tiles joined to these ones.
local function sideOf(tiles: Set, start: { number }): Set
	local seen: Set, todo = {}, {}
	for _, t in start do
		if tiles[t] and not seen[t] then
			seen[t] = true
			table.insert(todo, t)
		end
	end
	while #todo > 0 do
		local i, j = of(table.remove(todo) :: number)
		for _, t in { key(i + 1, j), key(i - 1, j), key(i, j + 1), key(i, j - 1) } do
			if tiles[t] and not seen[t] then
				seen[t] = true
				table.insert(todo, t)
			end
		end
	end
	return seen
end

-- A tile by how far along and across a corridor that runs along `axis` it is.
local function tile(axis: string, along: number, across: number): number
	return if axis == "x" then key(along, across) else key(across, along)
end

local function without(tiles: Set, axis: string, a0: number, a1: number, b0: number, b1: number): Set
	local left = table.clone(tiles)
	for a = a0, a1 - 1 do
		for b = b0, b1 - 1 do
			left[tile(axis, a, b)] = nil
		end
	end
	return left
end

-- A corridor's longest straight stretch clear of its doors.
local function stretchOf(own: Set, doors: { Door }): Stretch?
	local atDoor: Set = {}
	for _, door in doors do
		for _, t in door.tiles do
			atDoor[t] = true
		end
	end
	local best: Stretch? = nil
	for _, axis in { "x", "z" } do
		local rows: { [number]: { number } } = {}
		for t in own do
			local i, j = of(t)
			local along, across = if axis == "x" then i else j, if axis == "x" then j else i
			rows[along] = rows[along] or {}
			table.insert(rows[along], across)
		end
		-- Every run across it, wall to wall, as { from, to, along }.
		local runs: { { number } }, is: { [string]: boolean } = {}, {}
		for along, line in rows do
			table.sort(line)
			local start = 1
			for k = 2, #line + 1 do
				if k == #line + 1 or line[k] ~= line[k - 1] + 1 then
					local s0, s1, clear = line[start], line[k - 1] + 1, true
					for s = s0, s1 - 1 do
						clear = clear and not atDoor[tile(axis, along, s)]
					end
					if clear then
						table.insert(runs, { s0, s1, along })
						is[`{s0} {s1} {along}`] = true
					end
					start = k
				end
			end
		end
		table.sort(runs, function(p, q)
			for n = 1, 3 do
				if p[n] ~= q[n] then
					return p[n] < q[n]
				end
			end
			return false
		end)
		for _, run in runs do
			local s0, s1, along = run[1], run[2], run[3]
			if is[`{s0} {s1} {along - 1}`] then
				continue
			end
			local last = along
			while is[`{s0} {s1} {last}`] do
				last += 1
			end
			-- A flat tile where it bends or narrows, so the stairs open onto their full width.
			local function wide(a: number): boolean
				for s = s0, s1 - 1 do
					if not own[tile(axis, a, s)] then
						return false
					end
				end
				return true
			end
			local from, to = if wide(along - 1) then along else along + 1, if wide(last) then last else last - 1
			if from >= to or best and to - from <= best.a1 - best.a0 or #doors[2].tiles == 0 then
				continue
			end
			local reached = sideOf(without(own, axis, from, to, s0, s1), doors[1].tiles)
			local around = false
			for _, t in doors[2].tiles do
				around = around or reached[t] == true
			end
			if not around then
				best = { axis = axis, a0 = from, a1 = to, b0 = s0, b1 = s1 }
			end
		end
	end
	return best
end

local Heights = {}
Heights.__index = Heights
Heights.Step = STEP

function Heights.Of(laid: Tiles.Laid)
	local spaces = laid.spaces
	local own: { [string]: Set } = {}
	for t, name in laid.tiles do
		own[name] = own[name] or {}
		own[name][t] = true
	end
	local doors: { [string]: { Door } } = {}
	for _, space in spaces do
		doors[space.name] = {}
	end
	for _, o in laid.openings do
		for n, name in { o.a, o.b } do
			local inside = {}
			for s = o.s0, o.s1 - 1 do
				for _, t in { tile(if o.axis == "x" then "x" else "z", s, o.line - 1), tile(o.axis, s, o.line) } do
					if laid.tiles[t] == name then
						table.insert(inside, t)
					end
				end
			end
			table.insert(doors[name], { other = if n == 1 then o.b else o.a, tiles = inside })
		end
	end

	-- Places that must be level with each other, and the climbs between them.
	-- A place is a space, "Name 0", or a corridor's two ends, "Name 0" and "Name 1".
	local stretch: { [string]: Stretch }, group: { [string]: string } = {}, {}
	for _, space in spaces do
		local name = space.name
		group[name .. " 0"] = name .. " 0"
		if space.kind == "Corridor" and #doors[name] == 2 and own[name] then
			local found = stretchOf(own[name], doors[name])
			if found then
				stretch[name] = found
				group[name .. " 1"] = name .. " 1"
			end
		end
	end
	local function root(place: string): string
		while group[place] ~= place do
			place = group[place]
		end
		return place
	end
	for _, space in spaces do
		local name = space.name
		if space.inside then
			group[root(name .. " 0")] = root(space.inside .. " 0")
		end
		for n, door in doors[name] do
			local here = if stretch[name] then n - 1 else 0
			local there = 0
			if stretch[door.other] then
				for m, back in doors[door.other] do
					if back.other == name then
						there = m - 1
						break
					end
				end
			end
			group[root(`{name} {here}`)] = root(`{door.other} {there}`)
		end
	end
	local function climb(name: string): number
		local s = stretch[name]
		return math.min(MAX_CLIMB, (s.a1 - s.a0) * RISE // STEP * STEP)
	end
	-- How far apart in height any two places can be.
	local FAR = 1000000
	local reach: { [string]: { [string]: number } }, places: { string } = {}, {}
	for place in group do
		if group[place] == place then
			table.insert(places, place)
		end
	end
	for _, a in places do
		reach[a] = {}
		for _, b in places do
			reach[a][b] = if a == b then 0 else FAR
		end
	end
	for name in stretch do
		local a, b = root(name .. " 0"), root(name .. " 1")
		reach[a][b] = math.min(reach[a][b], climb(name))
		reach[b][a] = reach[a][b]
	end
	for _, k in places do
		for _, a in places do
			local first = reach[a][k]
			if first < FAR then
				for _, b in places do
					reach[a][b] = math.min(reach[a][b], first + reach[k][b])
				end
			end
		end
	end
	-- The height nearest `wanted` that stairs can join to every place already in `at`.
	local function fit(at: { [string]: number }, place: string, wanted: number): number
		local low, high = -math.huge, math.huge
		for p, y in at do
			low, high = math.max(low, y - reach[place][p]), math.min(high, y + reach[place][p])
		end
		return math.max(low, math.min(high, wanted))
	end

	return setmetatable({
		_spaces = spaces,
		_own = own,
		_doors = doors,
		_stretch = stretch,
		_root = root,
		_climb = climb,
		_reach = reach,
		_fit = fit,
	}, Heights)
end

function Heights.Choose(self: any, seed: number): { [string]: number }
	local root, fit, stretch = self._root, self._fit, self._stretch
	local rng, rooms, start = Rng.Python(`floors {seed}`), {}, {}
	for _, space in self._spaces do
		if space.kind == "Room" then
			table.insert(rooms, space.name)
			if space.name == "Lobby" or space.name == "Atrium" then -- these stay at 0
				table.insert(start, space.name)
			end
		end
	end
	local chosen: { [string]: number }, most = {}, -1
	for _ = 1, TRIES do
		local at: { [string]: number } = {}
		for _, name in start do
			at[root(name .. " 0")] = 0
		end
		rng:Shuffle(rooms)
		for _, name in rooms do
			local place = root(name .. " 0")
			if not at[place] then
				local room = Rooms.Named[name]
				at[place] = fit(at, place, rng:Choice(room and WANTED[room.Zone] or { 0 }))
			end
		end
		local count = 0
		for name in stretch do
			count += if (at[root(name .. " 0")] or 0) ~= (at[root(name .. " 1")] or 0) then 1 else 0
		end
		if count > most then
			most = count
			for _, name in rooms do
				chosen[name] = at[root(name .. " 0")]
			end
		end
	end
	return chosen
end

function Heights.Build(self: any, rooms: { [string]: number }): ({ [string]: number }, { Stairs }, { string })
	local spaces, own, doors, stretch = self._spaces, self._own, self._doors, self._stretch
	local root, climb, reach, fit = self._root, self._climb, self._reach, self._fit
	local warnings = {}
	local at: { [string]: number }, met = {}, {} -- met: at's keys, in order
	local function set(place: string, y: number)
		if not at[place] then
			at[place] = y
			table.insert(met, place)
		end
	end
	for _, space in spaces do
		if space.kind == "Room" then
			set(root(space.name .. " 0"), rooms[space.name] or 0)
		end
	end
	for _, space in spaces do -- where two corridors meet
		for k = 0, if stretch[space.name] then 1 else 0 do
			local place = root(`{space.name} {k}`)
			if not at[place] then
				local near = Lists.Least(met, function(p)
					return reach[place][p]
				end) :: string
				set(place, fit(at, place, at[near]))
			end
		end
	end
	local floors: { [string]: number }, stairs: { Stairs } = {}, {}
	for _, space in spaces do
		floors[space.name] = at[root(space.name .. " 0")]
	end
	for _, space in spaces do
		local name = space.name
		local s = stretch[name]
		local y0, y1 = floors[name], s and at[root(name .. " 1")]
		if not s or y0 == y1 then
			continue
		end
		if math.abs(y1 - y0) > climb(name) then
			local ends = `{doors[name][1].other} and {doors[name][2].other}`
			local can = `it can climb {climb(name)} studs, not {math.abs(y1 - y0)}`
			table.insert(warnings, `{name} is too short for stairs between {ends}: {can}`)
			-- Drawn anyway, as steep as it takes.
		end
		local long = s.a1 - s.a0
		local n = math.min(long, math.abs(y1 - y0) // RISE)
		local a0 = s.a0 + (long - n) // 2
		local past = sideOf(without(own[name], s.axis, a0, a0 + n, s.b0, s.b1), doors[name][2].tiles)
		local before = false
		for b = s.b0, s.b1 - 1 do
			before = before or past[tile(s.axis, a0 - 1, b)] == true
		end
		local beyond = {}
		for t in past do
			table.insert(beyond, t)
		end
		table.sort(beyond)
		table.insert(stairs, {
			name = name,
			axis = s.axis,
			a0 = a0,
			a1 = a0 + n,
			b0 = s.b0,
			b1 = s.b1,
			y0 = if before then y1 else y0, -- the floor at the a0 end, then at the a1 end
			y1 = if before then y0 else y1,
			beyond = Lists.Map(beyond, function(t)
				return { of(t) }
			end),
			past = y1,
		})
	end
	for _, space in spaces do
		local name, y = space.name, rooms[space.name] or 0
		if space.kind == "Room" and y ~= floors[name] then
			table.insert(
				warnings,
				`{name}'s floor is {floors[name]}, not {y}: nothing between it and a room at {floors[name]} has space for stairs`
			)
		end
	end
	return floors, stairs, warnings
end

return Heights
