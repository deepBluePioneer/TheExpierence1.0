--!strict
--!native
--[[
	Speakers: where the sound of every room comes from: round speakers on the ceiling,
	as a PA system has. They hang at the height of the tops of the walls, spread so that
	no part of the floor is far from one.

	  Speakers.Of(L) -> list, for a layout with .floors, .roofs, .signs, .lights, .spots
	  and .crafts
	    name        "Library_Speaker_1"
	    room, tag
	    x, z, y     its middle, and its top
	    roof        the height its rod hangs from
	    at          { x, y, z }, where the sound comes from
	    min, max    studs: heard in full up to here, and not at all from there
	Its measures are Sizes.Speaker.
]]

local Crafts = require(script.Parent.Crafts)
local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Signs = require(script.Parent.Signs)
local SPEAKER = require(script.Parent.Sizes).Speaker
local Surfaces = require(script.Parent.Surfaces)

local sqrt, readf32, writef32 = math.sqrt, buffer.readf32, buffer.writef32

local EDGE = SPEAKER.wide + 0.7 -- from its middle to a wire, a craft or the middle of a beam
local TURNS = 6 -- how often all may move to a better place

type Point = { number }

local Speakers = {}

-- Where to put this many of them, out of these places, by the numbers of the places: one at a
-- time to where they all do best, the farthest floor counting most, until none can move.
local function spread(places: { Point }, floor: { Point }, many: number): { number }
	local count = #floor
	local away: { buffer } = {} -- from each place to all of the floor
	for n, place in places do
		Pace.Rest()
		local held = buffer.create(count * 4)
		for k, p in floor do
			local dx, dz = p[1] - place[1], p[2] - place[2]
			writef32(held, k * 4 - 4, sqrt(dx * dx + dz * dz))
		end
		away[n] = held
	end
	local chosen: { number }, nearest = {}, buffer.create(count * 4)
	local function best(skip: number): number
		for at = 0, count * 4 - 4, 4 do
			writef32(nearest, at, 1e4)
		end
		for n, c in chosen do
			if n ~= skip then
				local reach = away[c]
				for at = 0, count * 4 - 4, 4 do
					writef32(nearest, at, math.min(readf32(reach, at), readf32(nearest, at)))
				end
			end
		end
		local found, least = 1, math.huge
		for c, reach in away do
			Pace.Rest()
			local far, sum = 0, 0
			for at = 0, count * 4 - 4, 4 do
				local d = math.min(readf32(reach, at), readf32(nearest, at))
				far = math.max(far, d)
				sum += d
			end
			local score = far + 0.5 * sum / count
			if score < least - 1e-6 then
				least, found = score, c
			end
		end
		return found
	end
	while #chosen < math.min(many, #places) do
		table.insert(chosen, best(0))
	end
	local moved, turn = #chosen > 1, 0
	while moved and turn < TURNS do
		moved = false
		turn += 1
		for n = 1, #chosen do
			local to = best(n)
			if to ~= chosen[n] then
				chosen[n] = to
				moved = true
			end
		end
	end
	return chosen
end

function Speakers.Of(L: any): { any }
	local T = L.tile
	local out: { any }, sights, roofs = {}, Signs.Sights(L), {} :: { [string]: any }
	for _, r in L.roofs do
		roofs[r.space.name] = r
	end
	for _, s in L.spaces do
		local roof = roofs[s.name]
		if s.kind ~= "Room" or not roof then
			continue
		end
		Pace.Rest()
		local tiles = Lists.Filter(L.floors[s.name], function(t)
			return t.y
		end)
		local whole: { [number]: boolean }, size = {}, 0
		for _, t in tiles do
			if not t.shape then
				whole[Lists.Key(t.i, t.j)] = true
				size += 1
			end
		end
		local y, signs = s.top or s.height, sights[s.name] or {}
		local many = math.max(1, math.min(SPEAKER.most, Lists.Round(size * T * T / SPEAKER.floor)))
		local function here(l: any): boolean
			return l.room == s.name
		end
		local lights, spots, crafts =
			Lists.Filter(L.lights, here), Lists.Filter(L.spots, here), Lists.Filter(L.crafts, here)

		-- Is a place clear of the signs, lamps, beams and what hangs?
		local function clear(place: Point): boolean
			local x, z = place[1], place[2]
			if Signs.Over(signs, "speaker", x, y, z) > 0 then
				return false
			end
			for _, l in lights do
				local dx, dz = l.x - x, l.z - z
				local near = if l.y > y - 4 then Fixtures.Kinds[l.kind].reach[1] + SPEAKER.wide + 0.5 else 0
				if sqrt(dx * dx + dz * dz) < math.max(3, near) then
					return false
				end
			end
			for _, l in spots do
				local dx, dy, dz = x - l.x, y - 0.3 - l.y, z - l.z
				if l.roof and sqrt(dx * dx + dz * dz) < 3 then
					return false
				end
				local ax, ay, az = l.at[1] - l.x, l.at[2] - l.y, l.at[3] - l.z -- its beam
				local t = (dx * ax + dy * ay + dz * az) / (ax * ax + ay * ay + az * az)
				t = math.max(0, math.min(1, t))
				dx -= ax * t
				dy -= ay * t
				dz -= az * t
				if sqrt(dx * dx + dy * dy + dz * dz) < EDGE then
					return false
				end
			end
			for _, c in crafts do
				for _, w in c.wires do
					local wx, wz = w[1] - x, w[2] - z
					if sqrt(wx * wx + wz * wz) < EDGE then
						return false
					end
				end
				local dx, dz, cos, sin = x - c.x, z - c.z, math.cos(c.yaw), math.sin(c.yaw)
				local a, b = dx * cos + dz * sin, dz * cos - dx * sin
				for _, p in Crafts.Kinds[c.kind] do
					if
						c.y + p[6] > y - 2
						and math.abs(a - p[1]) < p[3] / 2 + EDGE
						and math.abs(b - p[2]) < p[4] / 2 + EDGE
					then
						return false
					end
				end
			end
			return true
		end

		-- The corners of whole tiles, which glazing bars run along too; every other one in a big room, as with the floor tiles tried.
		local corners = Lists.Filter(tiles, function(t)
			local i, j = t.i, t.j
			return whole[Lists.Key(i, j)]
				and whole[Lists.Key(i - 1, j)]
				and whole[Lists.Key(i, j - 1)]
				and whole[Lists.Key(i - 1, j - 1)]
		end)
		local big = #corners > 150
		local places: { Point }, floor: { Point } = {}, {}
		for _, t in corners do
			if not big or t.i % 2 == 0 and t.j % 2 == 0 then
				table.insert(places, { t.i * T, t.j * T })
			end
		end
		local function middle(t: any): Point
			return { (t.i + 0.5) * T, (t.j + 0.5) * T }
		end
		if #places == 0 then
			for _, t in tiles do
				if not t.shape then
					table.insert(places, middle(t))
				end
			end
		end
		for _, t in tiles do
			if not big or (t.i + t.j) % 2 == 0 then
				table.insert(floor, middle(t))
			end
		end
		local free = Lists.Filter(places, clear)
		places = if #free > 0 then free else places

		type Speaker = { x: number, z: number, far: number }
		local placed: { Speaker }, taken: { [number]: boolean } = {}, {}
		for _, c in spread(places, floor, many) do
			if not taken[c] then
				taken[c] = true
				table.insert(placed, { x = places[c][1], z = places[c][2], far = 0 })
			end
		end
		-- The farthest floor that each is the nearest to.
		local level = math.huge
		for _, t in tiles do
			level = math.min(level, t.y)
			local at = middle(t)
			local own, d = Lists.Least(placed, function(p): number
				local dx, dz = p.x - at[1], p.z - at[2]
				return sqrt(dx * dx + dz * dz)
			end)
			if own then
				own.far = math.max(own.far, d)
			end
		end
		Lists.Sort(placed, function(a, b)
			return a.x < b.x or a.x == b.x and a.z < b.z
		end)
		for k, p in placed do
			local at = { p.x, y - SPEAKER.thick / 2 - SPEAKER.drop, p.z }
			local flat, up = p.far + T / 2 * math.sqrt(2), at[2] - level
			table.insert(out, {
				name = `{s.name}_Speaker_{k}`,
				room = s.name,
				tag = SPEAKER.tag,
				x = p.x,
				y = y,
				z = p.z,
				roof = math.max(y, Surfaces.Under(roof, p.x + 0.01, p.z + 0.01) or y),
				at = at,
				min = SPEAKER.near,
				max = math.ceil(sqrt(flat * flat + up * up) * 1.25 / 10) * 10,
			})
		end
	end
	return out
end

return Speakers
