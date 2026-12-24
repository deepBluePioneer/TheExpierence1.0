--!strict
--!native
--[[
	Spotlights: up to three in a room, on its centrepiece, its star painting and an
	exhibit; and a floodlight on the floor for each thing that hangs from a ceiling.

	  Spotlights.Of(L) -> list       for a layout with .walls, .floors, .roofs, .way, .signs,
	                                 .lights, .examples, .sight and .hung
	  Spotlights.Floods(L) -> list   with .crafts too: add them to .spots
	    room
	    on              what it lights: a prop's kind, a painting's title, a craft's kind
	    x, y, z         where it is
	    at              { x, y, z }, the point it is aimed at
	    aim             { x, y, z }, the way there, 1 long
	    cone, soft      the cosines (from the middle) where its light ends and is full
	    color, brightness, range
	  and how it is held, one of:
	    roof            it hangs: the height of the roof over it, where its rod ends
	    wall            { x, z }: on an arm from this point of the wall
	    up              true: it stands on the floor (flood: true for a floodlight)
]]

local Crafts = require(script.Parent.Crafts)
local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Sight = require(script.Parent.Sight)
local Signs = require(script.Parent.Signs)
local Surfaces = require(script.Parent.Surfaces)

local floor, sqrt, readf32 = math.floor, math.sqrt, buffer.readf32

local SPOT = {
	color = { 1, 0.88, 0.7 },
	brightness = 1.5,
	most = 3, -- in a room
	apart = 16, -- studs between the things they light
	clear = 2, -- studs between two of them, or one's rod would go through the other
	lean = 0.55, -- how far to the side it hangs, by its height over what it lights
	shy = 10, -- studs from a hiding place
}
local FLOOD = {
	color = { 0.86, 0.92, 1 },
	brightness = 2.4,
	out = 9, -- studs to the side of what it lights, at best
	most = 24, -- and at most
	apart = 6, -- from another
	shy = 10, -- from a hiding place
}
local UNLIT: { [string]: boolean } = { boiler = true, projector = true } -- centrepieces that need none
local LAMP_CLEAR: { [string]: number } = { grand = 7, chandelier = 5, track = 5, candles = 3.6 } -- studs from a lamp's middle; 3 from any other

type Point = { number }

local Spotlights = {}

local function length(x: number, y: number, z: number): number
	return sqrt(x * x + y * y + z * z)
end

-- A light at one point, for something this many studs round at another.
local function lampAt(
	room: string,
	on: string,
	from: Point,
	to: Point,
	size: number,
	kind: any,
	half: number,
	far: number
): any
	local x, y, z = to[1] - from[1], to[2] - from[2], to[3] - from[3]
	local long = length(x, y, z)
	return {
		room = room,
		on = on,
		x = from[1],
		y = from[2],
		z = from[3],
		at = to,
		aim = { x / long, y / long, z / long },
		cone = math.cos(half * 1.2),
		soft = math.cos(half * 0.8),
		color = kind.color,
		brightness = kind.brightness,
		range = (long + size) * far,
	}
end

function Spotlights.Of(L: any): { any }
	local T = L.tile
	local grid = Sight.Studs(L, L.examples)
	local block, W, gridX, gridZ = grid.block, grid.W, grid.x0, grid.z0
	local spots: { any }, sights, roofs = {}, Signs.Sights(L), {} :: { [string]: any }
	local clear: { [number]: boolean } = {} -- the ways
	for _, r in L.roofs do
		roofs[r.space.name] = r
	end
	for _, t in L.way do
		clear[Lists.Key(t.i, t.j)] = true
	end
	local function tile(x: number, z: number): number
		return Lists.Key(x // T, z // T)
	end
	local function high(x: number, z: number): number
		return readf32(block, (floor(z - gridZ) * W + floor(x - gridX)) * 4)
	end
	-- Does nothing stand between a lamp and what it lights, up to near it?
	local function open(from: Point, to: Point, near: number): boolean
		local x, y, z = from[1], from[2], from[3]
		local dx, dy, dz = to[1] - x, to[2] - y, to[3] - z
		local long = length(dx, dy, dz)
		local d = 0.5
		while d < long - near do
			if high(x + dx * d / long, z + dz * d / long) > y + dy * d / long then
				return false
			end
			d += 0.5
		end
		return true
	end
	local function spotAt(room: string, on: string, from: Point, to: Point, size: number): any
		local long = length(to[1] - from[1], to[2] - from[2], to[3] - from[3])
		local half = math.max(0.2, math.min(0.75, math.atan((size + 0.8) / long)))
		return lampAt(room, on, from, to, size, SPOT, half, 1.8)
	end

	for _, s in L.spaces do
		local roof = roofs[s.name]
		if s.kind ~= "Room" or not roof then
			continue
		end
		Pace.Rest()
		local ceiling, hangs = s.top or s.height, not Fixtures.Stands[roof.kind]
		local signs, mine: { any } = sights[s.name] or {}, {}
		local stars, exhibits, hides = {}, {}, {}
		for _, p in L.examples do
			if p.room == s.name then
				local role = PropKinds.Named[p.kind].role
				if role == "star" and not UNLIT[p.kind] then
					table.insert(stars, p)
				elseif role == "exhibit" then
					table.insert(exhibits, p)
				elseif role == "hide" then
					table.insert(hides, p)
				end
			end
		end
		local paintings = Lists.Filter(L.hung, function(p)
			return p.room == s.name
		end)

		local function shy(x: number, z: number): boolean
			for _, p in hides do
				if length(p.x - x, 0, p.z - z) < SPOT.shy then
					return true
				end
			end
			return false
		end
		local function inside(x: number, z: number): boolean
			return L.walls.owner[tile(x, z)] == s.name and high(x, z) < math.huge
		end
		local function overSign(at: Point): boolean
			return Signs.Over(signs, "spot", at[1], at[2], at[3]) > 0
		end
		-- Would its rod touch the side of a step in the roof?
		local function step(x: number, z: number): boolean
			for _, side in roof.sides do
				if side.edge then
					continue
				end
				local a, b = side.a, side.b
				local ux, uz = b[1] - a[1], b[2] - a[2]
				local t = math.max(0, math.min(1, ((x - a[1]) * ux + (z - a[2]) * uz) / (ux * ux + uz * uz)))
				if length(x - a[1] - ux * t, 0, z - a[2] - uz * t) < 0.2 then
					return true
				end
			end
			return false
		end
		-- One hung over a point, to the side given. near: how near the point its beam must be free to, if not the thing's size.
		local function over(on: string, to: Point, size: number, dx: number, dz: number, near: number?): any
			local y = math.min(ceiling - 1, math.max(to[2] + size + 5, s.floor + 14))
			local out = (y - to[2]) * SPOT.lean + (if near then 0 else size * 0.5)
			while step(to[1] + dx * out, to[3] + dz * out) and out < 40 do
				out += 0.1
			end
			local x, z = to[1] + dx * out, to[3] + dz * out
			local from = { x, y, z }
			for _, l in L.lights do
				if length(l.x - x, 0, l.z - z) < (LAMP_CLEAR[l.kind] or 3) then
					return nil
				end
			end
			if y - to[2] < 3 or overSign(from) then
				return nil
			end
			if
				not (
					inside(x, z)
					and inside(x + 1.4, z)
					and inside(x - 1.4, z)
					and inside(x, z + 1.4)
					and inside(x, z - 1.4)
					and open(from, to, near or size + 0.5)
				)
			then
				return nil
			end
			local found = spotAt(s.name, on, from, to, size)
			found.roof = Surfaces.Under(roof, x, z) or ceiling
			return found
		end
		local function thing(p: any): any
			local part = PropKinds.Named[p.kind].parts[1]
			local w, d, top = part[1], part[2], part[4]
			local size, fx, fz = length(w, d, top) / 2, p.face[1], p.face[2]
			for _, side in { { fx, fz }, { -fx, -fz }, { fz, fx }, { -fz, -fx } } do
				if hangs then
					local found = over(p.kind, { p.x, p.y + top * 0.55, p.z }, size, side[1], side[2])
					if found then
						return found
					end
					continue
				end
				-- From the floor, a stud and a half off it, clear of the ways.
				local out = 1.5 + (if (side[1] ~= 0) == p.turned then d else w) / 2
				local x, z = p.x + side[1] * out, p.z + side[2] * out
				if inside(x, z) and not clear[tile(x, z)] then
					local found = spotAt(s.name, p.kind, { x, p.y + 0.8, z }, { p.x, p.y + top * 0.75, p.z }, top * 0.6)
					found.up = true
					return found
				end
			end
			return nil
		end
		local function painting(p: any): any
			local mid = (p.a0 + p.a1) / 2
			local x, z = p.o[1] + p.u[1] * mid, p.o[2] + p.u[2] * mid
			local to = { x, (p.y0 + p.y1) / 2, z }
			local size = length(p.a1 - p.a0, p.y1 - p.y0, 0) / 2
			if hangs then
				return over(p.art.title, to, size, p.n[1], p.n[2], 1.3)
			end
			local out, y = math.max(3, (p.y1 - p.y0) * 0.45), math.min(ceiling - 1, p.y1 + 2.5)
			local from = { x + p.n[1] * out, y, z + p.n[2] * out }
			if y > p.y1 + 0.5 and not overSign(from) and inside(from[1], from[3]) and open(from, to, 1.3) then
				local found = spotAt(s.name, p.art.title, from, to, size)
				found.wall = { x, z }
				return found
			end
			return nil
		end

		-- The best of a list that a spotlight can light, away from what is lit already.
		local function best(list: { any }, worth: (any) -> number, light: (any) -> any)
			local held: { { any } } = {}
			for _, item in list do
				local w = worth(item)
				if w > 0 then
					table.insert(held, { item, w })
				end
			end
			Lists.SortBy(held, function(h)
				return -h[2]
			end)
			for _, h in held do
				Pace.Rest()
				local found = light(h[1])
				if not found then
					continue
				end
				local apart = true
				for _, l in mine do
					apart = apart
						and length(l.at[1] - found.at[1], l.at[2] - found.at[2], l.at[3] - found.at[3]) >= SPOT.apart
						and length(l.x - found.x, 0, l.z - found.z) >= SPOT.clear
				end
				if apart then
					table.insert(mine, found)
					return
				end
			end
		end
		local function seen(x: number, z: number): number
			return 1 + math.min(1, L.sight.full.seen(x // T, z // T) / 200)
		end
		-- The star painting: the biggest, the more so where much of the ways sees it, not over a hiding place.
		local function star()
			best(paintings, function(p)
				local mid = (p.a0 + p.a1) / 2
				local x, z = p.o[1] + p.u[1] * mid + p.n[1] * 6, p.o[2] + p.u[2] * mid + p.n[2] * 6
				return if shy(x, z) then 0 else (p.a1 - p.a0) * (p.y1 - p.y0) * seen(x, z)
			end, painting)
		end
		local function exhibit()
			best(exhibits, function(p)
				return if shy(p.x, p.z) then 0 else seen(p.x + p.face[1] * T, p.z + p.face[2] * T)
			end, thing)
		end
		best(stars, function()
			return 1
		end, thing)
		star()
		-- Then an exhibit, and paintings or exhibits again while there is something left to light.
		for _, another in { exhibit, star, exhibit, star } do
			if #mine < SPOT.most then
				another()
			end
		end
		Lists.Add(spots, mine)
	end
	return spots
end

-- Each stands off the ways and clear of the props, best by a wall or a prop, where nothing blocks its beam.
function Spotlights.Floods(L: any): { any }
	local all: { any } = {}
	if #L.crafts == 0 then
		return all
	end
	local T = L.tile
	local grid = Sight.Studs(L, L.examples)
	local block, W, gridX, gridZ = grid.block, grid.W, grid.x0, grid.z0
	local clear: { [number]: boolean } = {}
	for _, t in L.way do
		clear[Lists.Key(t.i, t.j)] = true
	end
	local function stud(x: number, z: number): number
		return (floor(z - gridZ) * W + floor(x - gridX)) * 4
	end
	-- Is a point in one of a craft's parts?
	local function inCraft(c: any, x: number, y: number, z: number): boolean
		local dx, dz, cos, sin = x - c.x, z - c.z, math.cos(c.yaw), math.sin(c.yaw)
		local a, b = dx * cos + dz * sin, dz * cos - dx * sin
		for _, p in Crafts.Kinds[c.kind] do
			if
				math.abs(a - p[1]) < p[3] / 2
				and math.abs(b - p[2]) < p[4] / 2
				and y > c.y + p[5]
				and y < c.y + p[6]
			then
				return true
			end
		end
		return false
	end
	for _, c in L.crafts do
		local size, top = 0, 0
		for _, p in Crafts.Kinds[c.kind] do
			size = math.max(size, length(math.abs(p[1]) + p[3] / 2, 0, math.abs(p[2]) + p[4] / 2))
			top = math.max(top, p[6])
		end
		local to = { c.x, c.y + top / 2, c.z }
		local hides = Lists.Filter(L.examples, function(p)
			return p.room == c.room and PropKinds.Named[p.kind].role == "hide"
		end)
		-- Is the way free from there to the craft?
		local function open(x: number, y: number, z: number): boolean
			local dx, dy, dz = to[1] - x, to[2] - y, to[3] - z
			local long = length(dx, dy, dz)
			for d = 1, long, 0.5 do
				if d >= long then
					break
				end
				local px, py, pz = x + dx * d / long, y + dy * d / long, z + dz * d / long
				if readf32(block, stud(px, pz)) > py then
					return false
				end
				for _, o in L.crafts do
					if o ~= c and inCraft(o, px, py, pz) then
						return false
					end
				end
			end
			return true
		end
		local best: Point?, most = nil, -math.huge
		for _, t in L.floors[c.room] do
			local x, z = (t.i + 0.5) * T, (t.j + 0.5) * T
			local off = length(x - c.x, 0, z - c.z)
			if not t.y or off > FLOOD.most or clear[Lists.Key(t.i, t.j)] then
				continue
			end
			Pace.Rest()
			local near, free = false, true -- something beside it, and nothing on it
			local foot = readf32(grid.floor, stud(x, z)) + 0.5
			for u = -4, 4 do
				for v = -4, 4 do
					if readf32(block, stud(x + u, z + v)) > foot then
						near = true
						free = free and not (math.abs(u) < 2 and math.abs(v) < 2)
					end
				end
			end
			for _, l in all do
				free = free and length(l.x - x, 0, l.z - z) >= FLOOD.apart
			end
			if not free then
				continue
			end
			local shy = false
			for _, p in hides do
				shy = shy or length(p.x - x, 0, p.z - z) < FLOOD.shy
			end
			local score = -math.abs(off - FLOOD.out) + (if near then 3 else 0) - (if shy then 6 else 0)
			if score > most and open(x, t.y + 1.1, z) then
				most, best = score, { x, t.y + 1.1, z }
			end
		end
		if best then
			local long = length(to[1] - best[1], to[2] - best[2], to[3] - best[3])
			local half = math.max(0.25, math.min(0.75, math.atan(size / long)))
			local found = lampAt(c.room, c.kind, best, to, size, FLOOD, half, 1.7)
			found.up, found.flood = true, true
			table.insert(all, found)
		end
	end
	return all
end

return Spotlights
