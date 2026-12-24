--!strict
--!native
--[[
	Crafts: aircraft and spacecraft hung from the ceiling of the Flight Hall, as
	placeholder blocks. Staggered down the room, level with the lamps or over them,
	clear of them, their cords and the spotlights' beams, with nothing sticking
	through a wall or the roof.

	  Crafts.Kinds[kind]   its parts, { x, z, across, long, low, high } each, in studs
	                       from its middle and its lowest point; its nose is to -z
	  Crafts.Of(L) -> list, for a layout with .walls, .floors, .roofs, .lights and .spots
	    room, kind
	    x, z    its middle
	    y       its lowest point
	    high    its height
	    yaw     its turn, radians: its own x, z is at
	            x * cos - z * sin, x * sin + z * cos from its middle
	    wires   { x, z, low, high } each, as a list
]]

local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Surfaces = require(script.Parent.Surfaces)

local floor, sqrt = math.floor, math.sqrt

type Part = { number }

-- stylua: ignore
local KINDS: { [string]: { Part } } = {
	["propeller plane"] = { { 0, 0, 3, 18, 1, 4 }, { 0, -9.5, 2, 1, 1.6, 3.4 }, { 0, -10.2, 8, 0.4, 2.2, 2.8 }, { 0, -2, 26, 5, 3.2, 3.8 }, { 0, 8, 9, 3, 3, 3.5 }, { 0, 8, 0.6, 3, 4, 7 } },
	["space shuttle"] = { { 0, 0, 5, 22, 1, 6 }, { 0, -12.5, 3.4, 3, 1, 4.4 }, { 0, 6, 18, 9, 0.6, 1.2 }, { 0, -2, 9, 8, 0.6, 1.2 }, { 0, 8.5, 0.8, 5, 6, 10.5 }, { -1.4, 11.7, 1.6, 1.4, 1.6, 3.2 }, { 1.4, 11.7, 1.6, 1.4, 1.6, 3.2 }, { 0, 11.7, 1.6, 1.4, 3.8, 5.4 } },
	biplane = {
		{ 0, 0, 2.6, 15, 1, 3.8 }, { 0, -8, 7, 0.4, 2, 2.6 }, { 0, -3, 20, 4, 0.9, 1.4 }, { 0, -3, 22, 4, 5.8, 6.2 },
		{ -7, -3, 0.4, 2.5, 1.4, 5.8 }, { -1, -3, 0.4, 2.5, 1.4, 5.8 }, { 1, -3, 0.4, 2.5, 1.4, 5.8 }, { 7, -3, 0.4, 2.5, 1.4, 5.8 },
		{ 0, 6.5, 8, 2.6, 2.8, 3.2 }, { 0, 6.5, 0.5, 2.6, 3.8, 6 },
	},
	satellite = { { 0, 0, 4, 5, 0, 5.5 }, { -9, 0, 12, 4.5, 2.4, 2.8 }, { 9, 0, 12, 4.5, 2.4, 2.8 }, { 0, 0, 6, 0.5, 2.3, 2.9 }, { 0, -3, 5, 1, 0.5, 5 }, { 0, -4.4, 0.6, 2, 2.4, 3 } },
	jet = { { 0, 0, 3.4, 22, 1, 4.2 }, { 0, -12.5, 1.8, 3, 1.7, 3.4 }, { 0, -5, 2, 5, 4.2, 5.2 }, { 0, 3, 20, 7, 2, 2.5 }, { 0, 10, 11, 3.5, 2, 2.4 }, { -1.6, 9.5, 0.5, 4, 4.2, 7.5 }, { 1.6, 9.5, 0.5, 4, 4.2, 7.5 } },
	["lunar lander"] = {
		{ 0, 0, 8, 8, 2.4, 5 }, { 0, 0, 5.6, 5.6, 5, 9 }, { 0, -3.1, 2, 0.6, 5.4, 7.6 }, { 0, 0, 2.4, 2.4, 1.2, 2.4 },
		{ -5, -5, 0.5, 0.5, 0.3, 4.6 }, { -5, -5, 2, 2, 0, 0.3 }, { -4.25, -4.25, 2, 2, 4.2, 4.6 },
		{ 5, -5, 0.5, 0.5, 0.3, 4.6 }, { 5, -5, 2, 2, 0, 0.3 }, { 4.25, -4.25, 2, 2, 4.2, 4.6 },
		{ -5, 5, 0.5, 0.5, 0.3, 4.6 }, { -5, 5, 2, 2, 0, 0.3 }, { -4.25, 4.25, 2, 2, 4.2, 4.6 },
		{ 5, 5, 0.5, 0.5, 0.3, 4.6 }, { 5, 5, 2, 2, 0, 0.3 }, { 4.25, 4.25, 2, 2, 4.2, 4.6 },
	},
}
-- What hangs in which room: a plane, then a spacecraft, in turn.
local HANGS: { [string]: { string } } = {
	FlightHall = { "propeller plane", "space shuttle", "biplane", "satellite", "jet", "lunar lander" },
}

local FLOOR = 1500 -- studs of floor for each
local MOST = 6 -- in a room
local UNDER = 16 -- studs above the floor, at least
local LAMP = 5 -- from a lamp ...
local OVER = 3 -- ... unless over it by this much
local CORD = 1.2 -- and then from its cord
local BEAM = 2 -- from the middle of a spotlight's beam
local WALL = 8 -- from any wall
local GAP = 4 -- between two
local ROOF = 2 -- under the roof
local TILT = 20 -- degrees off the room's length, at most

-- From a place in line, how far to look for room, in tiles: the nearest first.
local NEAR: { { number } } = {}
for u = -5, 5 do
	for v = -5, 5 do
		table.insert(NEAR, { u, v })
	end
end
Lists.SortBy(NEAR, function(at)
	return at[1] * at[1] + at[2] * at[2]
end)

local Crafts = { Kinds = KINDS }

type Points = { x: { number }, z: { number }, top: { number }, far: number }

-- Points a stud and a half apart over all its parts, turned, and how high it is there.
local function pointsOf(parts: { Part }, cos: number, sin: number): Points
	local x, z, top, far = {}, {}, {}, 0
	local function steps(size: number): { number }
		local n, out = math.max(1, math.ceil(size / 1.5)), {}
		for k = 0, n do
			table.insert(out, (k / n - 0.5) * size)
		end
		return out
	end
	for _, part in parts do
		local deep = steps(part[4])
		for _, p in steps(part[3]) do
			for _, q in deep do
				local a, b = part[1] + p, part[2] + q
				table.insert(x, a * cos - b * sin)
				table.insert(z, a * sin + b * cos)
				table.insert(top, part[6])
				far = math.max(far, sqrt(a * a + b * b))
			end
		end
	end
	return { x = x, z = z, top = top, far = far }
end

-- Where its wires are tied: two along its body and one on each wing, { x, z, height } each.
local function wiresOf(parts: { Part }): { { number } }
	local body, wing = parts[1], parts[1]
	for _, p in parts do
		wing = if p[3] > wing[3] then p else wing
	end
	local out: { { number } } = {}
	local side = wing[3] * 0.35
	local ties =
		{ { 0, body[2] - body[4] * 0.35 }, { 0, body[2] + body[4] * 0.3 }, { -side, wing[2] }, { side, wing[2] } }
	for _, w in ties do
		local top = -math.huge
		for _, p in parts do
			if math.abs(p[1] - w[1]) <= p[3] / 2 and math.abs(p[2] - w[2]) <= p[4] / 2 then
				top = math.max(top, p[6])
			end
		end
		if top > -math.huge then
			table.insert(out, { w[1], w[2], top })
		end
	end
	return out
end

local function hang(L: any, s: any, roof: any): { any }
	local T = L.tile
	local whole: { [number]: boolean }, size, ground = {}, 0, -math.huge
	for _, t in L.floors[s.name] do
		if not t.shape and t.y then
			whole[Lists.Key(t.i, t.j)] = true
			size += 1
			ground = math.max(ground, t.y)
		end
	end
	local x0, x1, z0, z1 = s.box[1], s.box[2], s.box[3], s.box[4]
	local along = x1 - x0 >= z1 - z0
	local long, wide = if along then x1 - x0 else z1 - z0, if along then z1 - z0 else x1 - x0

	-- The lamps and spotlights that hang there, and points along every spotlight's beam.
	local cords, beams: { { number } } = {}, {}
	local lowest = ground + UNDER
	local over = lowest
	for _, list in { L.lights, L.spots } do
		for _, l in list do
			if l.room == s.name and l.roof then
				table.insert(cords, l)
				over = math.max(over, l.y + OVER)
			end
		end
	end
	for _, l in L.spots do
		if l.room == s.name then
			for k = 0, 19 do
				table.insert(beams, {
					l.x + (l.at[1] - l.x) * k / 20,
					l.y + (l.at[2] - l.y) * k / 20,
					l.z + (l.at[3] - l.z) * k / 20,
				})
			end
		end
	end

	-- The roof over a stud.
	local tops: { [number]: number } = {}
	local function ceiling(x: number, z: number): number
		local key = floor(x) * 4096 + floor(z)
		local known = tops[key]
		if not known then
			known = Surfaces.Under(roof, floor(x) + 0.5, floor(z) + 0.5) or s.top or s.height
			tops[key] = known
		end
		return known
	end
	-- Is a stud of the room far enough from its walls, angled ones and those over doorways too?
	local walls: { { number } } = {}
	local function wall(ax: number, az: number, bx: number, bz: number)
		if
			math.max(ax, bx) > x0 - 3
			and math.min(ax, bx) < x1 + 3
			and math.max(az, bz) > z0 - 3
			and math.min(az, bz) < z1 + 3
		then
			table.insert(walls, { ax * T, az * T, bx * T, bz * T })
		end
	end
	for _, e in L.walls.edges do
		wall(e.i, e.j, e.i + (if e.axis == "x" then 1 else 0), e.j + (if e.axis == "z" then 1 else 0))
	end
	for _, slant in L.walls.slants do
		wall(slant.a[1], slant.a[2], slant.b[1], slant.b[2])
	end
	local far = WALL + 1.2 -- half the wall, and half a stud's diagonal
	local function clear(x: number, z: number): boolean
		if not whole[Lists.Key(x // T, z // T)] then
			return false
		end
		local px, pz = floor(x) + 0.5, floor(z) + 0.5
		for _, w in walls do
			local ax, az, ux, uz = w[1], w[2], w[3] - w[1], w[4] - w[2]
			local t = math.max(0, math.min(1, ((px - ax) * ux + (pz - az) * uz) / (ux * ux + uz * uz)))
			local dx, dz = px - ax - ux * t, pz - az - uz * t
			if sqrt(dx * dx + dz * dz) < far then
				return false
			end
		end
		return true
	end
	local cleared: { [number]: boolean } = {}
	local function away(x: number, z: number): boolean
		local key = floor(x) * 4096 + floor(z)
		local known = cleared[key]
		if known == nil then
			known = clear(x, z)
			cleared[key] = known
		end
		return known
	end

	local mine: { { craft: any, points: Points } } = {}
	-- Is a place off the walls, for all its points?
	local function inRoom(points: Points, x: number, z: number): boolean
		for n, px in points.x do
			if not away(x + px, z + points.z[n]) then
				return false
			end
		end
		return true
	end
	-- And clear of the lamps, the beams, the roof and the others, at this height?
	local function fits(points: Points, x: number, y: number, z: number): boolean
		local pointsX, pointsZ, tall = points.x, points.z, points.top
		local count, reach = #pointsX, points.far + 0.1
		-- Is every point this far from a place? Its middle tells it of most places.
		local function off(ofX: number, ofZ: number, room: number): boolean
			local dx, dz = ofX - x, ofZ - z
			if sqrt(dx * dx + dz * dz) > reach + room then
				return true
			end
			for n = 1, count do
				local ex, ez = dx - pointsX[n], dz - pointsZ[n]
				if sqrt(ex * ex + ez * ez) < room then
					return false
				end
			end
			return true
		end
		for _, l in cords do
			if not off(l.x, l.z, if y < l.y + OVER then LAMP else CORD) then
				return false
			end
		end
		for _, b in beams do
			if b[2] > y - 1 and not off(b[1], b[3], BEAM) then
				return false
			end
		end
		for n = 1, count do
			if y + tall[n] + ROOF >= ceiling(x + pointsX[n], z + pointsZ[n]) then
				return false
			end
		end
		for _, m in mine do
			local dx, dz = m.craft.x - x, m.craft.z - z
			if sqrt(dx * dx + dz * dz) > m.points.far + reach + GAP then
				continue
			end
			for k, mx in m.points.x do
				if not off(m.craft.x + mx, m.craft.z + m.points.z[k], GAP) then
					return false
				end
			end
		end
		return true
	end

	local seed, kinds = math.abs(L.seed or 0), HANGS[s.name]
	local many = math.min(MOST, math.max(1, Lists.Round(size * T * T / FLOOR)))
	-- The n-th place in line, from 0: its own kind there, or the next one that fits.
	local function place(n: number)
		local a, b =
			((n + 0.5) / many - 0.5) * long, (if n % 2 == 1 then 0.2 else -0.2) * (if many > 1 then wide else 0)
		local lift = if n % 3 == 0 then 0 elseif n % 3 == 1 then 5 else 2.5
		local tilt = ((seed + n * 7) % 9 / 4 - 1) * TILT * math.pi / 180
		local yaw = (if along then math.pi / 2 else 0) + (if seed // 8 % 2 == 1 then math.pi else 0) + tilt
		local cos, sin = math.cos(yaw), math.sin(yaw)
		for k = 0, #kinds - 1 do
			local kind = kinds[(n + seed % 3 * 2 + k) % #kinds + 1]
			local parts = KINDS[kind]
			local points = pointsOf(parts, cos, sin)
			local off: { [number]: boolean } = {} -- which of NEAR are off the walls, as far as known
			for _, y in { lowest + lift, lowest, over } do -- low, where people see it, if it can
				for nth, at in NEAR do
					if off[nth] == false then
						continue
					end
					Pace.Rest()
					local i, j = if along then a + at[1] else b + at[2], if along then b + at[2] else a + at[1]
					local x, z = ((x0 + x1) / 2 + i) * T, ((z0 + z1) / 2 + j) * T
					if off[nth] == nil then
						off[nth] = inRoom(points, x, z)
					end
					if not off[nth] or not fits(points, x, y, z) then
						continue
					end
					local high = 0
					for _, p in parts do
						high = math.max(high, p[6])
					end
					local wires = {}
					for _, w in wiresOf(parts) do
						local wx, wz = x + (w[1] * cos - w[2] * sin), z + (w[1] * sin + w[2] * cos)
						table.insert(wires, { wx, wz, y + w[3], Surfaces.Under(roof, wx, wz) or s.top or s.height })
					end
					local craft =
						{ room = s.name, kind = kind, x = x, y = y, z = z, yaw = yaw, wires = wires, high = high }
					table.insert(mine, { craft = craft, points = points })
					return
				end
			end
		end
	end
	for n = 0, many - 1 do
		place(n)
	end
	return Lists.Map(mine, function(m)
		return m.craft
	end)
end

function Crafts.Of(L: any): { any }
	local all: { any } = {}
	for _, s in L.spaces do
		if not HANGS[s.name] then
			continue
		end
		for _, roof in L.roofs do
			if roof.space.name == s.name and not Fixtures.Stands[roof.kind] then
				Lists.Add(all, hang(L, s, roof))
				break
			end
		end
	end
	return all
end

return Crafts
