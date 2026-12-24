--!strict
--!native
--[[
	Sight: what can be seen from the ways through a museum, and what stands where.

	  Sight.Studs(L, props) -> { block, floor, roof, W, H, x0, z0, wide, low, high }
	    every square stud of a layout with .walls and .floors, these props standing
	    in it. Read stud x, z by Sight.At(studs.block, z * W + x), counted from the
	    first one's corner x0, z0. wide, low, high: the same in tiles.
	      block  how high it blocks the view (math.huge for walls)
	      floor  its height
	      roof   the ceiling or door top
	  Sight.Of(L, props) -> { seen, doors, side, longest }, functions to call with a dot:
	    seen(i, j)     studs of way that a body standing on the tile can be seen from
	    doors(i, j)    which of its room's own doorways see it, as bits (in the order of .way)
	    side(i, j)     over 0: it is seen mostly from the east or west, under 0: north or south
	    longest(name)  the longest open view from a space's ways, studs
	    Looks all round from every tile of way at eye height, a stud at a time.
	    Walls stop it; props, stairs and the tops of doorways hide what is behind.
	  Sight.Cover(L, view, name)
	    how far a room's cover is, by Sight.Of's results: with someone in one of its
	    doorways, the mean distance (studs) from where they can see you on a way to
	    the nearest floor they can't see
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Surfaces = require(script.Parent.Surfaces)

local readf32, writef32 = buffer.readf32, buffer.writef32

export type Studs = {
	block: buffer,
	floor: buffer,
	roof: buffer,
	W: number,
	H: number,
	x0: number,
	z0: number,
	wide: number,
	low: { number },
	high: { number },
}
export type View = {
	seen: (i: number, j: number) -> number,
	doors: (i: number, j: number) -> number,
	side: (i: number, j: number) -> number,
	longest: (name: string) -> number,
}

local Sight = {}

function Sight.At(studs: buffer, at: number): number
	return readf32(studs, at * 4)
end

local function filled(count: number, v: number): buffer
	local made = buffer.create(count * 4)
	if v ~= 0 then
		for at = 0, count - 1 do
			writef32(made, at * 4, v)
		end
	end
	return made
end

function Sight.Studs(L: any, props: { any }): Studs
	local T: number = L.tile
	local low, high = { math.huge, math.huge }, { -math.huge, -math.huge }
	for _, s in L.spaces do
		for k = 1, 2 do
			low[k] = math.min(low[k], s.box[k * 2 - 1] - 2)
			high[k] = math.max(high[k], s.box[k * 2] + 2)
		end
	end
	local wide: number = high[1] - low[1]
	local W: number, H: number, x0: number, z0: number = wide * T, (high[2] - low[2]) * T, low[1] * T, low[2] * T
	local block, floor, roof = filled(W * H, math.huge), filled(W * H, 0), filled(W * H, math.huge)
	local stairs = {}
	for _, s in L.stairs do
		stairs[s.name] = s
	end
	for _, s in L.spaces do
		local top, f = s.top or s.height, stairs[s.name]
		for _, t in L.floors[s.name] or {} do
			for z = t.j * T, t.j * T + T - 1 do
				for x = t.i * T, t.i * T + T - 1 do
					local mx: number, mz: number = x + 0.5, z + 0.5
					if t.shape and not Surfaces.Within(t.shape, mx / T, mz / T) then
						continue
					end
					local up = t.y
						or f.y0 + (f.y1 - f.y0) * ((if f.axis == "x" then mx else mz) / T - f.a0) / (f.a1 - f.a0)
					local at = ((z - z0) * W + x - x0) * 4
					writef32(block, at, up)
					writef32(floor, at, up)
					writef32(roof, at, top)
				end
			end
		end
	end
	Pace.Rest()
	-- Every stud along a line, near enough that there is no way through between two of them.
	local function line(ax: number, az: number, bx: number, bz: number, set: (at: number) -> ())
		local ux, uz = bx - ax, bz - az
		local long = ux * ux + uz * uz
		for z = math.floor(math.min(az, bz) - 1), math.ceil(math.max(az, bz) + 1) - 1 do
			for x = math.floor(math.min(ax, bx) - 1), math.ceil(math.max(ax, bx) + 1) - 1 do
				local dx, dz = x + 0.5 - ax, z + 0.5 - az
				local t = math.clamp((dx * ux + dz * uz) / long, 0, 1)
				dx -= ux * t
				dz -= uz * t
				if math.sqrt(dx * dx + dz * dz) <= 0.71 then
					set(((z - z0) * W + x - x0) * 4)
				end
			end
		end
	end
	local function edge(e: any, set: (at: number) -> ())
		local x = e.axis == "x"
		line(e.i * T, e.j * T, (e.i + (if x then 1 else 0)) * T, (e.j + (if x then 0 else 1)) * T, set)
	end
	local function shut(at: number)
		writef32(block, at, math.huge)
	end
	for _, e in L.walls.edges do
		if e.door then
			edge(e, function(at)
				writef32(roof, at, math.min(readf32(roof, at), e.door.height))
			end)
		end
	end
	for _, e in L.walls.edges do
		if not e.door then
			edge(e, shut)
		end
	end
	for _, s in L.walls.slants do
		line(s.a[1] * T, s.a[2] * T, s.b[1] * T, s.b[2] * T, shut)
	end
	for _, prop in props do
		for _, part in PropKinds.Named[prop.kind].parts do
			local w, d = (if prop.turned then part[2] else part[1]) / 2, (if prop.turned then part[1] else part[2]) / 2
			for z = Lists.Round(prop.z - d), Lists.Round(prop.z + d) - 1 do
				for x = Lists.Round(prop.x - w), Lists.Round(prop.x + w) - 1 do
					local at = ((z - z0) * W + x - x0) * 4
					writef32(block, at, math.max(readf32(block, at), prop.y + part[4]))
				end
			end
		end
	end
	return {
		block = block,
		floor = floor,
		roof = roof,
		W = W,
		H = H,
		x0 = x0,
		z0 = z0,
		wide = wide,
		low = low,
		high = high,
	}
end

local EYE, FAR, RAYS = 5.5, 160, 256
local WAYS: { { number } } = {} -- each ray's way
for r = 0, RAYS - 1 do
	table.insert(WAYS, { math.cos(r / RAYS * 2 * math.pi), math.sin(r / RAYS * 2 * math.pi) })
end

function Sight.Of(L: any, props: { any }): View
	local T: number = L.tile
	local grid = Sight.Studs(L, props)
	local block, floor, roof = grid.block, grid.floor, grid.roof
	local W: number, wide: number, x0: number, z0: number = grid.W, grid.wide, grid.x0, grid.z0
	local lowI: number, lowJ: number = grid.low[1], grid.low[2]
	local count = wide * (grid.high[2] - lowJ)
	local seen, doors, side = table.create(count, 0), table.create(count, 0), buffer.create(count * 4)
	local stamp, nth, longest = table.create(count, 0), {}, {}
	local roomAt: { [number]: string } = {}
	for t, name in L.walls.owner do
		local i, j = Lists.Of(t)
		roomAt[(j - lowJ) * wide + i - lowI + 1] = name
	end
	for n, w in L.way do
		if n % 8 == 0 then
			Pace.Rest()
		end
		local room = w.room
		local x: number, z: number = (w.i + 0.5) * T - x0, (w.j + 0.5) * T - z0
		local eye = readf32(floor, (math.floor(z) * W + math.floor(x)) * 4) + EYE
		local far: number, bit = longest[room] or 0, 0
		if w.door then
			nth[room] = (nth[room] or -1) + 1
			bit = 2 ^ nth[room]
		end
		for _, ray in WAYS do
			local dx: number, dz: number = ray[1], ray[2]
			local under, over = -math.huge, math.huge -- the slopes still open between what's hidden below and above
			local across = math.abs(dx) - math.abs(dz)
			for d = 1, FAR do
				local px, pz = math.floor(x + dx * d), math.floor(z + dz * d)
				local at = (pz * W + px) * 4
				local blocked = readf32(block, at)
				if blocked == math.huge then
					break
				end
				over = math.min(over, (readf32(roof, at) - eye) / d)
				local foot = readf32(floor, at) - eye
				if (foot + 5) / d > under and (foot + 1) / d < over then
					local tile = pz // T * wide + px // T + 1
					if d > far then
						far = d
					end
					if stamp[tile] ~= n then
						stamp[tile] = n
						seen[tile] += 1
						writef32(side, tile * 4 - 4, readf32(side, tile * 4 - 4) + across)
						if w.door and roomAt[tile] == room then
							doors[tile] = bit32.bor(doors[tile], bit)
						end
					end
				end
				under = math.max(under, (blocked - eye) / d)
				if under >= over then
					break
				end
			end
		end
		longest[room] = far
	end
	local function tileAt(i: number, j: number): number
		return (j - lowJ) * wide + i - lowI + 1
	end
	return {
		seen = function(i, j)
			return seen[tileAt(i, j)] * T
		end,
		doors = function(i, j)
			return doors[tileAt(i, j)]
		end,
		side = function(i, j)
			return readf32(side, tileAt(i, j) * 4 - 4)
		end,
		longest = function(name)
			return longest[name] or 0
		end,
	}
end

local NONE = 60 -- the distance to cover where there is none

function Sight.Cover(L: any, view: View, name: string): number
	local spots = Lists.Filter(L.props, function(p)
		return p.room == name
	end)
	local ways = Lists.Filter(L.way, function(t)
		return t.room == name
	end)
	local count, sum, met = 0, 0, 0
	for _, t in ways do
		count += if t.door then 1 else 0
	end
	for door = 0, count - 1 do
		local function seen(t: any): boolean
			return bit32.band(bit32.rshift(view.doors(t.i, t.j), door), 1) == 1
		end
		local hidden = Lists.Filter(spots, function(t)
			return not seen(t)
		end)
		for _, t in ways do
			if seen(t) then
				local best = NONE
				for _, h in hidden do
					local di, dj = h.i - t.i, h.j - t.j
					best = math.min(best, math.sqrt(di * di + dj * dj) * L.tile)
				end
				sum += best
				met += 1
			end
		end
	end
	return if met > 0 then sum / met else 0
end

return Sight
