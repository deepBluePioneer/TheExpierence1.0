--!strict
--!native
--[[
	Roofs: each is a height over every point of a room, from its ceiling height
	up. It may use how far the point is from the nearest wall, so it follows any
	shape.

	  Roofs.Of(L, grain?) -> { { space, kind, label, colors, peak, pieces, sides, bars, frame } },
	    for a layout with .walls and .floors
	      peak    studs from the ceiling height to the highest point
	      pieces  { points { { x, y, z } }, glass }, in order as seen from above
	      sides   { a, b { x, z }, low, high { at a, at b }, glass, edge, into? }: upright,
	              between two heights or, edge, over a wall. An upright glass side
	              also has out: the way it faces, { x, z }.
	      bars    the glass's frame: { from, to }
	      frame   an upright glass side's own frame: { from, to }. A rail along its foot
	              and its top, and a post at each end of a run, at each corner, and
	              where it crosses a line POSTS studs apart: under the roof's bars.
	              Without it a clear upright side reads as a gap under the roof
	    grain: how many pieces to a tile each way (2, as the viewer has it). 1 is
	    for building it: every piece is flat, and curves are a few flat strips
	The round room's roof is under the court's, which covers both.
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Rng = require(script.Parent.Rng)

local round = Lists.Round

type Point = { number } -- x, z, and d, how far from the wall: studs
type Shape = { Point }
-- The room: deep (the biggest d), mid, half, across (1: x, 2: z), headroom (to the roof of the room it stands in).
type Room = { deep: number, mid: { number }, half: { number }, across: number, headroom: number }
type Value = (v: Point) -> number
type Kind = {
	label: string,
	colors: { { number } }, -- outside, inside
	axis: string?, -- a ridge: what a room that doesn't fill its box gets instead
	lattice: boolean?,
	square: boolean?, -- it goes by the room's box, not by how far the walls are
	sides: string?, -- "glass": the upright parts between two heights are
	curve: ((R: Room) -> (Value, number))?, -- what a curved one goes by, and how far it curves: coarse, it is a few flat strips
	cuts: ((R: Room) -> { any })?, -- { value, levels }: lines the roof is cut along, where it folds, jumps or turns to glass
	rise: (R: Room, v: Point, mid: Point) -> number, -- studs above the ceiling height at v; mid is the middle of the piece it's in
	glass: (R: Room, mid: Point) -> boolean,
}

local COPPER, SLATE, LEAD = { 0.43, 0.63, 0.55 }, { 0.4, 0.44, 0.5 }, { 0.6, 0.62, 0.64 }
local CLAY, SAND, PLASTER = { 0.7, 0.42, 0.32 }, { 0.8, 0.7, 0.52 }, { 0.9, 0.88, 0.83 }
local STEEL, OAK, NIGHT = { 0.55, 0.57, 0.6 }, { 0.5, 0.36, 0.25 }, { 0.13, 0.15, 0.3 }
local COFFER = 12 -- studs
local POSTS = 8 -- studs between the posts of an upright glass side
local CORNER = 0.35 -- two sides turn a corner past this (the sine of the angle between them)

local function fromWall(v: Point): number
	return v[3]
end
local function off(R: Room, v: Point): number
	return math.abs(v[R.across] - R.mid[R.across])
end
local function arc(t: number): number
	local a = 1 - math.min(1, t)
	return math.sqrt(math.max(0, 1 - a * a))
end
-- Lines a step apart, from the middle out.
local function every(step: number, R: Room, k: number): { number }
	local n, found = math.ceil(R.half[k] / step), {}
	for m = 0, 2 * n do
		table.insert(found, R.mid[k] + (m - n) * step)
	end
	return found
end
local function never(): boolean
	return false
end
local function always(): boolean
	return true
end
local function domeHeight(R: Room): number
	return math.min(30, R.deep * 0.7, R.headroom)
end
local function lantern(R: Room): number
	return math.max(6, R.deep * 0.45)
end
local function inCoffer(R: Room, v: Point, k: number): boolean
	local n = (v[k] - R.mid[k]) % COFFER
	return n > 1 and n < COFFER - 1
end
local function deepIn(R: Room): (Value, number)
	return fromWall, R.deep
end
local function fromRidge(R: Room): (Value, number)
	return function(v)
		return R.half[R.across] - off(R, v)
	end, R.half[R.across]
end
local function lowIn(): (Value, number)
	return fromWall, 8
end
local function low(v: Point): number -- a low vault's height
	return 3.5 * arc(v[3] / 8)
end

local KINDS: { [string]: Kind } = {
	court = {
		label = "Glass court roof",
		curve = deepIn,
		colors = { LEAD, LEAD },
		lattice = true,
		glass = always,
		rise = function(R, v)
			return 14 * (1 - (1 - v[3] / R.deep) ^ 2)
		end,
	},
	dome = {
		label = "Dome with a glass eye",
		curve = deepIn,
		colors = { COPPER, PLASTER },
		cuts = function(R)
			return { { fromWall, { R.deep * 0.72 } } }
		end,
		rise = function(R, v)
			return domeHeight(R) * arc(v[3] / R.deep)
		end,
		glass = function(R, mid)
			return mid[3] > R.deep * 0.72
		end,
	},
	planetarium = {
		label = "Closed dome",
		curve = deepIn,
		colors = { LEAD, NIGHT },
		glass = never,
		rise = function(R, v)
			return domeHeight(R) * arc(v[3] / R.deep)
		end,
	},
	vault = {
		label = "Barrel vault with a glass crown",
		square = true,
		curve = fromRidge,
		axis = "cove",
		colors = { LEAD, PLASTER },
		cuts = function(R)
			local function value(v: Point): number
				return off(R, v)
			end
			return { { value, { R.half[R.across] * 0.25 } } }
		end,
		rise = function(R, v)
			return math.min(18, R.half[R.across] * 0.6) * arc(1 - off(R, v) / R.half[R.across])
		end,
		glass = function(R, mid)
			return off(R, mid) < R.half[R.across] * 0.25
		end,
	},
	cove = {
		label = "Coved vault with a glass crown",
		curve = deepIn,
		colors = { LEAD, PLASTER },
		cuts = function(R)
			return { { fromWall, { R.deep * 0.65 } } }
		end,
		rise = function(R, v)
			return math.min(16, R.deep * 0.6) * arc(v[3] / R.deep)
		end,
		glass = function(R, mid)
			return mid[3] > R.deep * 0.65
		end,
	},
	glasshouse = {
		label = "Glasshouse ridge",
		square = true,
		axis = "glasship",
		colors = { LEAD, LEAD },
		glass = always,
		rise = function(R, v)
			return math.min(0.6, 22 / R.half[R.across]) * (R.half[R.across] - off(R, v))
		end,
	},
	glasship = {
		label = "Hipped glasshouse",
		colors = { LEAD, LEAD },
		glass = always,
		rise = function(R, v)
			return math.min(0.7, 22 / R.deep) * v[3]
		end,
	},
	gable = {
		label = "Timber gable",
		square = true,
		axis = "hip",
		colors = { CLAY, OAK },
		glass = never,
		rise = function(R, v)
			return math.min(0.55, 18 / R.half[R.across]) * (R.half[R.across] - off(R, v))
		end,
	},
	hip = {
		label = "Hipped roof with a flat top",
		colors = { CLAY, OAK },
		cuts = function(R)
			return { { fromWall, { math.min(14, R.deep * 0.7) } } }
		end,
		glass = never,
		rise = function(R, v)
			return 0.6 * math.min(v[3], 14, R.deep * 0.7)
		end,
	},
	lantern = {
		label = "Raised glass lantern",
		colors = { SLATE, PLASTER },
		sides = "glass",
		cuts = function(R)
			return { { fromWall, { lantern(R) } } }
		end,
		rise = function(R, v, mid)
			return if mid[3] < lantern(R) then 0 else 6 + 0.35 * (v[3] - lantern(R))
		end,
		glass = function(R, mid)
			return mid[3] > lantern(R)
		end,
	},
	steps = {
		label = "Stepped stone",
		colors = { SAND, SAND },
		sides = "stone",
		cuts = function(R)
			local levels = {}
			for n = 1, 5 do
				table.insert(levels, n * R.deep / 6)
			end
			return { { fromWall, levels } }
		end,
		rise = function(R, _, mid)
			return math.min(4, R.deep / 8) * math.floor(mid[3] / (R.deep / 6))
		end,
		glass = function(R, mid)
			return mid[3] > R.deep * 5 / 6
		end,
	},
	sawtooth = {
		label = "Sawtooth with north light",
		square = true,
		colors = { STEEL, LEAD },
		sides = "glass",
		cuts = function(R)
			local function value(v: Point): number
				return v[2]
			end
			return { { value, every(16, R, 2) } }
		end,
		glass = never,
		-- Highest at the north of each tooth, where the glass is.
		rise = function(R, v, mid)
			return 8 * (1 - (v[2] - (R.mid[2] + math.floor((mid[2] - R.mid[2]) / 16) * 16)) / 16)
		end,
	},
	coffers = {
		label = "Coffers, glass in the middle",
		square = true,
		colors = { SLATE, OAK },
		cuts = function(R)
			local found = {}
			for k = 1, 2 do
				local levels = {}
				for _, x in every(COFFER, R, k) do
					table.insert(levels, x - 1)
					table.insert(levels, x + 1)
				end
				local function value(v: Point): number
					return v[k]
				end
				table.insert(found, { value, levels })
			end
			return found
		end,
		rise = function(R, _, mid)
			return if inCoffer(R, mid, 1) and inCoffer(R, mid, 2) then 3 else 0
		end,
		glass = function(R, mid)
			for k = 1, 2 do
				if not inCoffer(R, mid, k) or math.abs(mid[k] - R.mid[k]) >= math.max(COFFER, R.half[k] * 0.5) then
					return false
				end
			end
			return true
		end,
	},
	waves = {
		label = "Acoustic waves",
		square = true,
		colors = { SLATE, OAK },
		glass = never,
		rise = function(R, v)
			return 2.5 * (1 - math.cos((v[2] - R.mid[2]) * math.pi / 12))
		end,
	},
	hall = {
		label = "Low vault",
		curve = lowIn,
		colors = { LEAD, PLASTER },
		glass = never,
		rise = function(_, v)
			return low(v)
		end,
	},
	skylit = {
		label = "Low vault with a skylight strip",
		curve = lowIn,
		colors = { LEAD, PLASTER },
		cuts = function()
			return { { fromWall, { 6 } } }
		end,
		rise = function(_, v)
			return low(v)
		end,
		glass = function(_, mid)
			return mid[3] > 6
		end,
	},
	flat = {
		label = "Flat",
		square = true,
		colors = { LEAD, { 0.42, 0.42, 0.45 } },
		glass = never,
		rise = function()
			return 0
		end,
	},
}
-- What each room may get; the seed picks.
local ROOF_OF: { [string]: { string } } = {
	Atrium = { "court" },
	HallOfLegends = { "dome" },
	Hatchery = { "dome" },
	Lobby = { "dome", "lantern" },
	Elevator = { "flat" },
	EgyptianHall = { "steps" },
	AssyrianRooms = { "steps" },
	GreekRooms = { "coffers", "lantern" },
	GreatHall = { "vault", "coffers" },
	EastAsianGallery = { "hip", "gable" },
	FlightHall = { "vault" },
	HallOfFossils = { "vault", "lantern" },
	ArmsArmour = { "gable", "coffers" },
	Greenhouse = { "glasshouse" },
	Theater = { "waves" },
	Planetarium = { "planetarium" },
	Library = { "dome", "coffers" },
	DiscoveryRoom = { "lantern", "sawtooth" },
	SculptureGarden = { "glasshouse", "lantern" },
	Cafeteria = { "sawtooth", "vault" },
	GiftShop = { "lantern", "gable" },
	Warehouse = { "sawtooth" },
	LoadingDock = { "sawtooth" },
	RestorationLab = { "sawtooth" },
	Offices = { "lantern", "sawtooth" },
}
local ANY_ROOM, ANY_CORRIDOR = { "hip", "lantern" }, { "hall", "hall", "skylit" }

-- Adds to `out` the part of a shape where value is under a level, and the part over it.
local function divide(shape: Shape, value: Value, level: number, out: { Shape })
	local count = #shape
	local over, first, last, turns = table.create(count, 0), 0, 0, 0
	for k, p in shape do
		local a = value(p) - level
		a = if math.abs(a) < 1e-6 then 0 else a
		over[k] = a
		if a ~= 0 then
			if last ~= 0 and a * last < 0 then
				turns += 1
			end
			first = if first == 0 then a else first
			last = a
		end
	end
	if first * last < 0 then
		turns += 1
	end
	-- Over and under by turns, round a pass between two hills: as two triangles.
	if count > 3 and turns > 2 then
		for k = 3, count do
			divide({ shape[1], shape[k - 1], shape[k] }, value, level, out)
		end
		return
	end
	local under: Shape, above: Shape = {}, {}
	for k, p in shape do
		local after = k % count + 1
		local q, a, b = shape[after], over[k], over[after]
		-- A point on the line belongs with those beside it; a stretch of the line, over it.
		local here = if a ~= 0 then a else over[if k == 1 then count else k - 1]
		local there = if a ~= 0 then a else b
		if here < 0 or there < 0 then
			table.insert(under, p)
		end
		if here > 0 or there > 0 or here == 0 or there == 0 then
			table.insert(above, p)
		end
		if a * b < 0 then
			-- Worked out the same way from either side, so neighbours meet exactly.
			local ahead = p[1] < q[1] or p[1] == q[1] and p[2] < q[2]
			local from, to, t =
				if ahead then p else q, if ahead then q else p, if ahead then a / (a - b) else b / (b - a)
			local cut = table.create(#from)
			for n, v in from do
				cut[n] = v + (to[n] - v) * t
			end
			table.insert(under, cut)
			table.insert(above, cut)
		end
	end
	for _, part in { under, above } do
		if #part > 2 then
			local area, p = 0, part[#part]
			for _, q in part do
				area += p[1] * q[2] - q[1] * p[2]
				p = q
			end
			if math.abs(area) > 1e-4 then
				table.insert(out, part)
			end
		end
	end
end

local function first(v: Point): number
	return v[1]
end
local function second(v: Point): number
	return v[2]
end
local STRIPS = { 0.08, 0.3, 0.65 } -- where a coarse roof's strips meet, by how far it curves
local LOW, SLOPE = 15, 0.45 -- one that rises less than this slopes up so far, and is flat from there
local function spot(x: number, z: number): number
	return round(x * 1000) * 10000000 + round(z * 1000)
end

-- One space's.
local function roofOf(L: any, space: any, grain: number): any
	local T, names, tiles = L.tile, { [space.name] = true }, table.clone(L.floors[space.name] or {})
	local host: any = nil
	for _, s in L.spaces do
		if s.inside == space.name then
			names[s.name] = true
			Lists.Add(tiles, L.floors[s.name] or {})
		end
		if s.name == space.inside then
			host = s
		end
	end
	if #tiles == 0 then
		return nil
	end
	-- The walls round it.
	local walls: { { number } } = {}
	local function wall(ax: number, az: number, bx: number, bz: number)
		local ux, uz = (bx - ax) * T, (bz - az) * T
		local long = math.sqrt(ux * ux + uz * uz)
		local nx, nz = -uz / long, ux / long -- its line: nx * x + nz * z = off
		table.insert(walls, { ax * T, az * T, ux, uz, long * long, nx, nz, nx * ax * T + nz * az * T })
	end
	for _, e in L.walls.edges do
		if names[e.p or ""] ~= names[e.q or ""] then
			local x = e.axis == "x"
			wall(e.i, e.j, if x then e.i + 1 else e.i, if x then e.j else e.j + 1)
		end
	end
	for _, s in L.walls.slants do
		if names[s.left or ""] ~= names[s.right or ""] then
			wall(s.a[1], s.a[2], s.b[1], s.b[2])
		end
	end
	local meeting: { [number]: { { number } } } = {} -- by where they end
	local function spotOf(w: { number }, far: boolean): number
		return spot(w[1] + (if far then w[3] else 0), w[2] + (if far then w[4] else 0))
	end
	for _, w in walls do
		for _, far in { false, true } do
			local s = spotOf(w, far)
			meeting[s] = meeting[s] or {}
			table.insert(meeting[s], w)
		end
	end
	local known: { [number]: Point } = {}
	local nearest: { [Point]: { number } } = {} -- the wall each point is nearest to
	local function point(x: number, z: number): Point
		local name = spot(x, z)
		local found = known[name]
		if found then
			return found
		end
		local least, near = math.huge, walls[1]
		for _, w in walls do
			local ax, az = x - w[1], z - w[2]
			local along = (ax * w[3] + az * w[4]) / w[5]
			local far
			if grain == 1 then
				-- A corner that sticks into the room is mitred, not round, as that is fewer pieces: past the
				-- ends of both its walls, how far the farther one's line is.
				far = math.abs(w[6] * x + w[7] * z - w[8])
				if along < 0 or along > 1 then
					local met = false
					local corner = spotOf(w, along > 1)
					for _, o in meeting[corner] do
						if o ~= w then
							local t = ((x - o[1]) * o[3] + (z - o[2]) * o[4]) / o[5]
							if
								(t < 0 or t > 1)
								and spotOf(o, t > 1) == corner
								and math.abs(o[6] * x + o[7] * z - o[8]) <= far
							then
								met = true
							end
						end
					end
					if not met then
						continue
					end
				end
				far *= far
			else
				local t = math.clamp(along, 0, 1)
				local dx, dz = ax - w[3] * t, az - w[4] * t
				far = dx * dx + dz * dz
			end
			if far < least then
				least, near = far, w
			end
		end
		found = { x, z, math.sqrt(least) }
		nearest[found] = near
		known[name] = found
		return found
	end
	local x0, x1, z0, z1 = space.box[1] * T, space.box[2] * T, space.box[3] * T, space.box[4] * T
	-- The seed's pick. A ridge needs a room that nearly fills its box; others get a roof that follows the walls.
	local hash = (if L.seed == 0 then 1 else L.seed) % 4294967296
	for n = 1, #space.name do
		hash = Rng.Times(bit32.bxor(hash, string.byte(space.name, n)), 16777619)
	end
	hash = bit32.bxor(hash, bit32.rshift(hash, 13))
	local list = if space.kind == "Corridor" then ANY_CORRIDOR else ROOF_OF[space.name] or ANY_ROOM
	local kind = list[hash % #list + 1]
	local ridge = KINDS[kind].axis
	if ridge and #tiles * T * T < 0.8 * (x1 - x0) * (z1 - z0) then
		kind = ridge
	end
	local roof = KINDS[kind]
	-- Pieces half a tile wide (or a whole one).
	local cells: { Shape } = {}
	-- Coarse: cut where one wall gets nearer than another, so that every piece is flat.
	local function fold(cell: Shape)
		local lines: { { number } } = {}
		for _, v in cell do
			local w = nearest[v]
			local met = false
			for _, l in lines do
				met = met
					or math.abs(l[6] * w[7] - l[7] * w[6]) < 1e-6
						and math.abs(l[8] * (l[6] * w[6] + l[7] * w[7]) - w[8]) < 1e-3
			end
			if not met then
				table.insert(lines, w)
			end
		end
		local parts: { Shape } = { cell }
		for n = 1, #lines do
			for m = n + 1, #lines do
				local a, b = lines[n], lines[m]
				local function nearer(v: Point): number
					return math.abs(a[6] * v[1] + a[7] * v[2] - a[8]) - math.abs(b[6] * v[1] + b[7] * v[2] - b[8])
				end
				local split: { Shape } = {}
				for _, part in parts do
					divide(part, nearer, 0, split)
				end
				parts = split
			end
		end
		for _, part in parts do
			table.insert(
				cells,
				Lists.Map(part, function(p)
					return point(round(p[1] * 1000) / 1000, round(p[2] * 1000) / 1000)
				end)
			)
		end
	end
	for n, tile in tiles do
		if n % 64 == 0 then
			Pace.Rest()
		end
		local i, j = tile.i, tile.j
		local whole: Shape = {}
		for _, p in tile.shape or { { i, j }, { i + 1, j }, { i + 1, j + 1 }, { i, j + 1 } } do
			table.insert(whole, { round(p[1] * T * 10000) / 10000, round(p[2] * T * 10000) / 10000 })
		end
		local parts: { Shape } = { whole }
		if grain == 2 then
			local halves: { Shape } = {}
			parts = {}
			divide(whole, first, (i + 0.5) * T, halves)
			for _, half in halves do
				divide(half, second, (j + 0.5) * T, parts)
			end
		end
		for _, part in parts do
			local cell = Lists.Map(part, function(p)
				return point(p[1], p[2])
			end)
			if grain == 1 and not roof.square then
				fold(cell)
			else
				table.insert(cells, cell)
			end
		end
	end
	local deep = 0
	for _, cell in cells do
		for _, v in cell do
			deep = math.max(deep, v[3])
		end
	end
	local R: Room = {
		headroom = if host then host.top - space.top - 2 else math.huge,
		deep = deep,
		mid = { (x0 + x1) / 2, (z0 + z1) / 2 },
		half = { (x1 - x0) / 2, (z1 - z0) / 2 },
		across = if x1 - x0 <= z1 - z0 then 1 else 2,
	}
	local rise, cuts = roof.rise, if roof.cuts then roof.cuts(R) else {}
	if grain == 1 and roof.curve then
		local value, span = roof.curve(R)
		local levels: { number }, heights: { number } = { 0 }, {}
		local function heightAt(level: number): number
			local v: Point = { R.mid[1], R.mid[2], level }
			v[R.across] += R.half[R.across] - level
			return roof.rise(R, v, v)
		end
		local levels: { number }, heights: { number } = { 0, SLOPE * span }, { heightAt(0), heightAt(span) }
		if heights[2] >= LOW then
			levels, heights = { 0 }, { heights[1] }
			for _, share in { STRIPS[1], STRIPS[2], STRIPS[3], 1 } do
				table.insert(levels, share * span)
				table.insert(heights, heightAt(share * span))
			end
		end
		table.insert(cuts, { value, levels })
		rise = function(_, v)
			local at = math.max(0, value(v))
			for n = 2, #levels do
				if at <= levels[n] then
					local t = (at - levels[n - 1]) / (levels[n] - levels[n - 1])
					return heights[n - 1] + (heights[n] - heights[n - 1]) * t
				end
			end
			return heights[#heights]
		end
	end
	for _, cut in cuts do
		local value: Value, levels: { number } = cut[1], cut[2]
		local after: { Shape } = {}
		for n, whole in cells do
			if n % 256 == 0 then
				Pace.Rest()
			end
			local parts: { Shape } = { whole }
			local least, most = math.huge, -math.huge
			for _, v in whole do
				local at = value(v)
				least, most = math.min(least, at), math.max(most, at)
			end
			for _, level in levels do
				if least >= level - 1e-6 or most <= level + 1e-6 then
					continue
				end
				local split: { Shape } = {}
				for _, part in parts do
					local lowest, highest = math.huge, -math.huge
					for _, v in part do
						local at = value(v)
						lowest, highest = math.min(lowest, at), math.max(highest, at)
					end
					if lowest < level - 1e-6 and highest > level + 1e-6 then
						divide(part, value, level, split)
					else
						table.insert(split, part)
					end
				end
				parts = split
			end
			table.move(parts, 1, #parts, #after + 1, after)
		end
		cells = after
	end

	if grain == 1 then
		-- Pieces cut at different points along a line they share get each other's corners.
		local function near(x: number, z: number): number
			return math.floor(x / T) * 100000 + math.floor(z / T)
		end
		local corners: { [number]: { Point } }, seen: { [number]: boolean } = {}, {}
		for _, cell in cells do
			for _, v in cell do
				local s = spot(v[1], v[2])
				if not seen[s] then
					seen[s] = true
					for _, x in if v[1] % T < 0.01 or v[1] % T > T - 0.01 then { v[1] - 0.1, v[1] + 0.1 } else { v[1] } do
						for _, z in
							if v[2] % T < 0.01 or v[2] % T > T - 0.01 then { v[2] - 0.1, v[2] + 0.1 } else { v[2] }
						do
							local tile = near(x, z)
							corners[tile] = corners[tile] or {}
							table.insert(corners[tile], v)
						end
					end
				end
			end
		end
		for n, cell in cells do
			if n % 128 == 0 then
				Pace.Rest()
			end
			local more: Shape = {}
			for k, p in cell do
				local q = cell[k % #cell + 1]
				table.insert(more, p)
				local dx, dz = q[1] - p[1], q[2] - p[2]
				local long = dx * dx + dz * dz
				local on: { { any } } = {}
				for _, v in corners[near((p[1] + q[1]) / 2, (p[2] + q[2]) / 2)] or {} do
					local t = ((v[1] - p[1]) * dx + (v[2] - p[2]) * dz) / long
					if t > 0.001 and t < 0.999 then
						local ox, oz = v[1] - p[1] - dx * t, v[2] - p[2] - dz * t
						if ox * ox + oz * oz < 1e-5 then
							table.insert(on, { t, v } :: { any })
						end
					end
				end
				table.sort(on, function(a, b)
					return a[1] < b[1]
				end)
				for _, found in on do
					table.insert(more, found[2])
				end
			end
			cells[n] = more
		end
	end

	local top, peak = space.top, 0
	local pieces, sides, bars, frame = {}, {}, {}, {}
	-- Where upright glass sides end: { x, z, low, high, ux, uz, corner, count }, in the order met.
	local ends: { any }, endAt: { [number]: any } = {}, {}
	local function meets(x: number, z: number, low: number, high: number, ux: number, uz: number)
		local id = spot(x, z)
		local at = endAt[id]
		if not at then
			at = { x, z, low, high, ux, uz, false, 0 }
			endAt[id] = at
			table.insert(ends, at)
		end
		at[3], at[4] = math.min(at[3], low), math.max(at[4], high)
		at[7] = at[7] or math.abs(at[5] * uz - at[6] * ux) > CORNER
		at[8] += 1
	end
	-- The lines between pieces, in order: { a, b, own (heights), and the same from the other side }.
	local edges: { any }, edgeAt: { [number]: { [number]: any } } = {}, {}
	for n, cell in cells do
		if n % 128 == 0 then
			Pace.Rest()
		end
		local mid = { 0, 0, 0 }
		for _, v in cell do
			for k = 1, 3 do
				mid[k] += v[k]
			end
		end
		for k = 1, 3 do
			mid[k] /= #cell
		end
		local glass = roof.glass(R, mid)
		local points = table.create(#cell)
		for k, v in cell do
			points[k] = { v[1], top + math.max(0, rise(R, v, mid)), v[2] }
			peak = math.max(peak, points[k][2] - top)
		end
		for k, p in points do
			local q = points[k % #points + 1]
			local a, b = spot(p[1], p[3]), spot(q[1], q[3])
			if a == b then
				continue
			end
			if a > b then
				a, b, p, q = b, a, q, p
			end
			local from = edgeAt[a]
			if not from then
				from = {}
				edgeAt[a] = from
			end
			local one = { a = p, b = q, glass = glass, mid = mid }
			local met = from[b]
			if not met then
				met = { one }
				from[b] = met
				table.insert(edges, met)
			else
				table.insert(met, one)
			end
		end
		-- Bars along the tiles, and across them for a lattice.
		if glass and roof.lattice and #points == 4 then
			local least, most = points[1], points[1]
			for _, p in points do
				if p[1] + p[3] < least[1] + least[3] then
					least = p
				end
				if p[1] + p[3] >= most[1] + most[3] then
					most = p
				end
			end
			table.insert(bars, { least, most })
		end
		table.insert(pieces, { points = points, glass = glass })
	end
	for n, met in edges do
		if n % 256 == 0 then
			Pace.Rest()
		end
		local one, two = met[1], met[2]
		local a, b = one.a, one.b
		local onTile = a[1] == b[1] and a[1] % T == 0 or a[3] == b[3] and a[3] % T == 0
		local other = two and two.glass
		if (one.glass or other) and (onTile or one.glass ~= other) then
			table.insert(bars, { a, b })
		end
		local otherA, otherB = if two then two.a[2] else top, if two then two.b[2] else top
		if math.abs(a[2] - otherA) + math.abs(b[2] - otherB) < 0.02 then
			continue
		end
		local side: any = {
			a = { a[1], a[3] },
			b = { b[1], b[3] },
			low = { math.min(a[2], otherA), math.min(b[2], otherB) },
			high = { math.max(a[2], otherA), math.max(b[2], otherB) },
			glass = two ~= nil and roof.sides == "glass",
			edge = two == nil,
		}
		if two == nil then -- which way is in
			local nx, nz = b[3] - a[3], a[1] - b[1]
			local long = math.sqrt(nx * nx + nz * nz)
			local way = math.sign((one.mid[1] - a[1]) * nx + (one.mid[2] - a[3]) * nz)
			side.into = { nx * way / long, nz * way / long }
		end
		if side.glass then -- faces out over the lower of the two
			local under = if a[2] + b[2] < otherA + otherB then one else two
			local nx, nz = b[3] - a[3], a[1] - b[1]
			local long = math.sqrt(nx * nx + nz * nz)
			local way = math.sign((under.mid[1] - a[1]) * nx + (under.mid[2] - a[3]) * nz)
			side.out = { nx * way / long, nz * way / long }
			table.insert(frame, { { a[1], side.low[1], a[3] }, { b[1], side.low[2], b[3] } })
			table.insert(frame, { { a[1], side.high[1], a[3] }, { b[1], side.high[2], b[3] } })
			local ux, uz = (b[1] - a[1]) / long, (b[3] - a[3]) / long
			meets(a[1], a[3], side.low[1], side.high[1], ux, uz)
			meets(b[1], b[3], side.low[2], side.high[2], ux, uz)
		end
		table.insert(sides, side)
	end
	for _, at in ends do
		local onLine = math.abs((at[1] + POSTS / 2) % POSTS - POSTS / 2) < 0.01
			or math.abs((at[2] + POSTS / 2) % POSTS - POSTS / 2) < 0.01
		if (at[7] or at[8] == 1 or onLine) and at[4] - at[3] > 0.05 then
			table.insert(frame, { { at[1], at[3], at[2] }, { at[1], at[4], at[2] } })
		end
	end
	return {
		space = space,
		kind = kind,
		label = roof.label,
		colors = roof.colors,
		peak = peak,
		pieces = pieces,
		sides = sides,
		bars = bars,
		frame = frame,
	}
end

local Roofs = {}

function Roofs.Of(L: any, grain: number?): { any }
	local found = {}
	for _, space in L.spaces do
		local roof = roofOf(L, space, grain or 2)
		if roof then
			table.insert(found, roof)
		end
	end
	return found
end

return Roofs
