--!strict
--[[
	HelmetShape: the helmet as meshes, seen from the eye (x right, y up, -z ahead),
	worked out for a screen's shape: a glass sphere, thick glass near its edge that
	bends what is behind it ("Lens": its points' normals lean outward, and their
	strength A grows from nothing), the metal rim and rubber seal of the frame it
	sits in, the padding behind that, and the neck ring below with its
	bolts and the cases of the instruments (HelmetReadout). The game makes MeshParts of them (Components/Helmet) and the
	level viewer three.js meshes (first_person.mjs).

	  Make(settings, tall, aspect) -> { Piece }     tall: the tangent of half the camera's height
	      Piece: { Name, Look = "Metal" | "Rubber" | "Cloth" | "Glass" | "Web" | "Lens", P, N, UV, F, A }: points, normals (three numbers
	      each), texture places (two) and triangles (three points each, from 1), counter-clockwise from inside
	  Half(settings, tall, aspect) -> wide, high     the opening's half sizes, one stud ahead
	  Edge(wide, high, t) -> x, y                    the opening's edge, t = 0..1 round it
  Pane(settings, tall, aspect) -> wide, high     how far the picture on the "Web" piece reaches, one stud ahead
  Ring(settings) -> y                            where the neck ring begins, one stud ahead
  Place(x, y, r) -> px, py, pz                   r studs from the eye, where x, y is seen one stud ahead
	  Cracks(seed, n) -> { { X0, Y0, X1, Y1, Thick, Alpha } }     the n-th crack in the glass, in screen heights from
	      its middle, y down (as WebVeil's threads)
	  GLASS                                          a place one stud ahead is x / GLASS / 2 + 0.5 across the glass's picture
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Readout = require(ReplicatedStorage.Source.Shared.HelmetReadout)

export type Piece = { Name: string, Look: string, P: { number }, N: { number }, UV: { number }, F: { number }, A: { number }? }
export type Crack = { X0: number, Y0: number, X1: number, Y1: number, Thick: number, Alpha: number }

local AROUND, TUBE = 72, 10
local WIDEST, NARROWEST = 2.1, 1.15 -- the screens it is made for; a wider or a narrower one has the nearest's

local Shape = {}
Shape.GLASS = 1.6

function Shape.Place(x: number, y: number, r: number): (number, number, number)
	local k = r / math.sqrt(x * x + y * y + 1)
	return x * k, y * k, -k
end
local place = Shape.Place

function Shape.Half(settings: any, tall: number, aspect: number): (number, number)
	return tall * math.clamp(aspect, NARROWEST, WIDEST) * settings.Wide, tall * settings.High
end

-- The opening's edge, t = 0..1 of the way round from its right side: straight, with the roundest corners it has room
-- for, so that a UICorner can cut the same shape on the screen (HeldView).
function Shape.Edge(wide: number, high: number, t: number): (number, number)
	local r = math.min(wide, high)
	local sides, arc = { high - r, 2 * (wide - r), 2 * (high - r), 2 * (wide - r), high - r }, r * math.pi / 2
	local left = (t % 1) * (4 * (wide + high - 2 * r) + 4 * arc)
	local x, y, dx, dy = wide, 0, 0, 1
	for side, long in sides do
		if left <= long or side == 5 then
			return x + dx * left, y + dy * left
		end
		left -= long
		x, y = x + dx * long, y + dy * long
		-- The corner after it turns to the left, about this:
		local cx, cy = x - dy * r, y + dx * r
		if left <= arc then
			local c, s = math.cos(left / r), math.sin(left / r)
			return cx + (dy * c + dx * s) * r, cy + (-dx * c + dy * s) * r
		end
		left -= arc
		x, y, dx, dy = cx + dx * r, cy + dy * r, -dy, dx
	end
	return wide, 0
end

-- The top edge of the neck ring as you see it to the right of its middle, one stud ahead (what you hold is cut off
-- there: HeldView).
function Shape.Ring(settings: any): number
	return (settings.CollarThick * 1.05 - settings.CollarDown) / (settings.CollarOut * math.cos(0.42))
end

-- How far the picture of the web and the cracks reaches to the side and up, one stud ahead.
function Shape.Pane(settings: any, tall: number, aspect: number): (number, number)
	local wide, high = Shape.Half(settings, tall, aspect)
	return wide, math.min(high, tall * 1.06)
end

local function new(name: string, look: string): Piece
	return { Name = name, Look = look, P = {}, N = {}, UV = {}, F = {} }
end

local function point(piece: Piece, x: number, y: number, z: number, nx: number, ny: number, nz: number, u: number, v: number)
	local k = math.max(1e-9, math.sqrt(nx * nx + ny * ny + nz * nz))
	table.insert(piece.P, x)
	table.insert(piece.P, y)
	table.insert(piece.P, z)
	table.insert(piece.N, nx / k)
	table.insert(piece.N, ny / k)
	table.insert(piece.N, nz / k)
	table.insert(piece.UV, u)
	table.insert(piece.UV, v)
end

-- Triangles between rows of `across + 1` points, from the point after `from` on.
local function weave(piece: Piece, from: number, rows: number, across: number, flip: boolean)
	for row = 0, rows - 1 do
		for k = 0, across - 1 do
			local a = from + row * (across + 1) + k + 1
			local b, c, d = a + 1, a + across + 1, a + across + 2
			for _, one in if flip then { a, c, b, b, c, d } else { a, b, c, b, d, c } do
				table.insert(piece.F, one)
			end
		end
	end
end

type Curve = (number) -> (number, number, number)

-- A tube along a curve (0..1). out(t): which way its cross-section's first side is. a, b: its half sizes that way and
-- across it. rows of u: how often the picture goes round it and along it.
local function tube(piece: Piece, curve: Curve, out: Curve, a: number, b: number, around: number, uAlong: number, uRound: number)
	local from = #piece.P // 3
	for k = 0, around do
		local t = k / around
		local x, y, z = curve(t)
		local x1, y1, z1 = curve(t + 1e-3)
		local x0, y0, z0 = curve(t - 1e-3)
		local tx, ty, tz = x1 - x0, y1 - y0, z1 - z0
		local long = math.sqrt(tx * tx + ty * ty + tz * tz)
		tx, ty, tz = tx / long, ty / long, tz / long
		local ox, oy, oz = out(t)
		local d = ox * tx + oy * ty + oz * tz
		ox, oy, oz = ox - tx * d, oy - ty * d, oz - tz * d
		long = math.sqrt(ox * ox + oy * oy + oz * oz)
		ox, oy, oz = ox / long, oy / long, oz / long
		local sx, sy, sz = ty * oz - tz * oy, tz * ox - tx * oz, tx * oy - ty * ox
		for n = 0, TUBE do
			local w = n / TUBE * 2 * math.pi
			local c, s = math.cos(w), math.sin(w)
			point(
				piece,
				x + ox * a * c + sx * b * s,
				y + oy * a * c + sy * b * s,
				z + oz * a * c + sz * b * s,
				ox * c / a + sx * s / b,
				oy * c / a + sy * s / b,
				oz * c / a + sz * s / b,
				t * uAlong,
				n / TUBE * uRound
			)
		end
	end
	weave(piece, from, around, TUBE, false)
end

function Shape.Make(settings: any, tall: number, aspect: number): { Piece }
	local R = settings.Radius
	local wide, high = Shape.Half(settings, tall, aspect)
	local function edge(t: number): (number, number)
		return Shape.Edge(wide, high, t)
	end
	-- The way from the eye t round the opening, turned `back` radians further out than its edge.
	local function toward(t: number, back: number, r: number): (number, number, number)
		local x, y = edge(t)
		local side = math.sqrt(x * x + y * y)
		local a = math.atan(side) + back
		return x / side * math.sin(a) * r, y / side * math.sin(a) * r, -math.cos(a) * r
	end
	local function outward(t: number): (number, number, number)
		return toward(t, 0, 1)
	end

	-- The bowl: whole, down behind the neck ring and into the rim.
	local glass = new("Glass", "Glass")
	local RINGS = 14
	for ring = 0, RINGS do
		for k = 0, AROUND do
			local x, y = edge(k / AROUND)
			local s = ring / RINGS
			local px, py, pz = place(x * s, y * s, R)
			point(glass, px, py, pz, -px, -py, -pz, 0.5 + x * s / Shape.GLASS / 2, 0.5 - y * s / Shape.GLASS / 2)
		end
	end
	weave(glass, 0, RINGS, AROUND, true)
	local lens = new("Lens", "Lens")
	lens.A = {}
	local BANDS = 24
	for ring = 0, BANDS do
		local s = ring / BANDS
		local share = settings.BendFrom + (1.03 - settings.BendFrom) * s
		local lean = settings.Bend * s ^ 2.2
		for k = 0, AROUND do
			local x, y = edge(k / AROUND)
			local side = math.sqrt(x * x + y * y)
			local a = math.atan(side) * share
			local ux, uy, c, si = x / side, y / side, math.cos(a), math.sin(a)
			-- (Roblox bends by how far a normal leans from straight at the camera: none where it begins, so that it
			-- begins without a seam.)
			local n, o = math.cos(lean), math.sin(lean)
			point(lens, ux * si * R * 1.02, uy * si * R * 1.02, -c * R * 1.02, -ux * o, -uy * o, n, k / AROUND, s)
			table.insert(lens.A :: { number }, math.min(1, s * 1.5))
		end
	end
	weave(lens, 0, BANDS, AROUND, true)
	-- The same again just outside it, its picture as large as the screen: for web and cracks (Shape.Pane).
	local web = new("Web", "Web")
	local paneWide, paneHigh = Shape.Pane(settings, tall, aspect)
	for k = 1, #glass.P, 3 do
		local x, y, z = glass.P[k], glass.P[k + 1], glass.P[k + 2]
		point(web, x * 1.008, y * 1.008, z * 1.008, x, y, z, 0.5 - x / z / paneWide / 2, 0.5 + y / z / paneHigh / 2)
	end
	web.F = table.clone(glass.F)

	local rim = new("Rim", "Metal")
	tube(rim, function(t)
		return toward(t, settings.Rim / R * 0.7, R * 0.985)
	end, outward, settings.Rim * 0.8, settings.Rim, AROUND, 12, 1)
	local seal = new("Seal", "Rubber")
	tube(seal, function(t)
		return toward(t, 0, R * 0.985)
	end, outward, settings.Rim * 0.5, settings.Rim * 0.42, AROUND, 16, 1)

	-- The shell, from the rim to beside your ears, with a roll of padding at its front. Quilted.
	local shell = new("Shell", "Cloth")
	local BACK = 12
	for row = 0, BACK do
		for k = 0, AROUND do
			local t = k / AROUND
			local back = row / BACK * 1.25
			local quilt = 0.012 * math.abs(math.sin(t * math.pi * 14)) * math.min(1, row / 2)
			local x, y, z = toward(t, back, R * (1.02 - quilt))
			local nx, ny, nz = toward(t, back, 1)
			point(shell, x, y, z, -nx, -ny, -nz, t * 10, back * 2.4)
		end
	end
	weave(shell, 0, BACK, AROUND, true)
	if settings.Pad > 0 then
		tube(shell, function(t)
			return toward(t, (settings.Rim * 1.6 + settings.Pad) / R, R * 0.97)
		end, outward, settings.Pad * 0.55, settings.Pad, AROUND, 14, 1.4)
	end

	-- The neck ring: a broad band, a lip on it, and bolts.
	local collar = new("Collar", "Metal")
	local out, down, thick = settings.CollarOut, settings.CollarDown, settings.CollarThick
	local function ring(share: number, lift: number): Curve
		return function(t)
			local w = (t - 0.5) * 4 -- 115 degrees to either side
			return math.sin(w) * out * share, -down + lift, -math.cos(w) * out * share
		end
	end
	local function level(t: number): (number, number, number)
		local w = (t - 0.5) * 4
		return math.sin(w), 0, -math.cos(w)
	end
	tube(collar, ring(1, 0), level, thick * 1.5, thick * 0.75, AROUND, 7, 1)
	tube(collar, ring(1.07, thick * 0.6), level, thick * 0.34, thick * 0.5, AROUND, 10, 0.5)
	for n = 1, settings.Bolts do
		local w = (n / (settings.Bolts + 1) - 0.5) * 3
		local cx, cy, cz = math.sin(w) * out * 0.95, -down + thick * 0.7, -math.cos(w) * out * 0.95
		local from = #collar.P // 3
		local r, up = thick * 0.3, thick * 0.2
		for row = 0, 2 do
			local size, rise = (if row == 2 then 0 elseif row == 1 then 0.75 else 1), row / 2
			for k = 0, 8 do
				local a = k / 8 * 2 * math.pi
				local c, s = math.cos(a), math.sin(a)
				point(collar, cx + c * r * size, cy + up * math.min(1, rise * 1.8), cz + s * r * size, c * (1 - rise), 0.35 + rise, s * (1 - rise), 0.1 + c * 0.04, 0.6 + s * 0.04)
			end
		end
		weave(collar, from, 2, 8, false)
	end
	-- The instruments' cases, facing the eye: a front edge round the screen, sides, and a foot down to the ring.
	local cases = new("Cases", "Metal")
	for name in Readout.Places do
		local at = Readout.Spot(name, aspect)
		local cx, cy, cz = place(at.X, at.Y, Readout.Out)
		local k = 1 / math.sqrt(cx * cx + cy * cy + cz * cz)
		local bx, by, bz = -cx * k, -cy * k, -cz * k -- to the eye
		local long = math.sqrt(bx * bx + bz * bz)
		local rx, rz = bz / long, -bx / long -- level, to the right
		local ux, uy, uz = by * rz, bz * rx - bx * rz, -by * rx
		local w, h = at.Wide * -cz / 2, at.High * -cz / 2
		local lamp = name == "Lamp"
		-- Rows from the screen's edge outward and back: how far out, how far to the eye, and which way they face.
		local rows = { { 0, -0.002, 0, 1 }, { 0.002, 0.004, 0, 1 }, { 0.009, 0.005, 0, 1 }, { 0.013, 0.001, 1, 1 }, { 0.014, -0.012, 1, 0 }, { 0.008, -0.05, 1, 0 } }
		local corners = if lamp then 24 else 4 * 6
		local from = #cases.P // 3
		for _, row in rows do
			for n = 0, corners do
				local x, y, ox, oy
				if lamp then
					local a = n / corners * 2 * math.pi
					ox, oy = math.cos(a), math.sin(a)
					x, y = ox * (w + row[1]), oy * (w + row[1])
				else -- a box with round corners
					local side = (n // 6) % 4
					local a = (side + (n % 6) / 5) * math.pi / 2
					local r = 0.006
					ox, oy = math.cos(a), math.sin(a)
					local sx, sy = if side == 0 or side == 3 then 1 else -1, if side < 2 then 1 else -1
					x, y = sx * (w - r) + ox * (r + row[1]), sy * (h - r) + oy * (r + row[1])
				end
				local nx, nz = row[3], row[4]
				point(
					cases,
					cx + rx * x + ux * y + bx * row[2],
					cy + uy * y + by * row[2],
					cz + rz * x + uz * y + bz * row[2],
					(rx * ox + ux * oy) * nx + bx * nz,
					uy * oy * nx + by * nz,
					(rz * ox + uz * oy) * nx + bz * nz,
					0.2 + (x + row[2]) * 11,
					0.3 + (y + row[2]) * 11
				)
			end
		end
		weave(cases, from, #rows - 1, corners, false)
	end
	local gasket = new("Gasket", "Rubber")
	tube(gasket, ring(0.9, thick * 0.55), level, thick * 0.22, thick * 0.3, AROUND, 16, 1)
	return { glass, lens, web, rim, seal, shell, collar, cases, gasket }
end

-- Where each blow has landed: off the middle, so that you can still see.
local HITS = table.freeze({ { 0.5, -0.27 }, { -0.47, 0.17 }, { -0.36, -0.33 }, { 0.42, 0.24 } })

function Shape.Cracks(seed: number, n: number): { Crack }
	local random = Random.new(seed * 31 + n)
	local at = HITS[(n - 1) % #HITS + 1]
	local x0, y0 = at[1], at[2]
	local list: { Crack } = {}
	local ways = 10 + random:NextInteger(0, 3)
	local spokes = {}
	for k = 1, ways do
		local way = (k + (random:NextNumber() - 0.5) * 0.7) * 2 * math.pi / ways
		local x, y = x0, y0
		local many = random:NextInteger(3, 9)
		spokes[k] = way
		for j = 1, many do
			way += (random:NextNumber() - 0.5) * 0.55
			local long = 0.014 + random:NextNumber() * 0.03
			local x1, y1 = x + math.cos(way) * long, y + math.sin(way) * long
			table.insert(list, { X0 = x, Y0 = y, X1 = x1, Y1 = y1, Thick = 0.0026 * (1 - 0.75 * j / many), Alpha = 0.85 - 0.45 * j / many })
			x, y = x1, y1
		end
	end
	for ring = 1, 3 do
		for k = 1, ways do
			if random:NextNumber() < 0.7 then
				local a, b = spokes[k], spokes[k % ways + 1]
				local r = 0.011 * ring ^ 1.4
				table.insert(list, { X0 = x0 + math.cos(a) * r, Y0 = y0 + math.sin(a) * r, X1 = x0 + math.cos(b) * r, Y1 = y0 + math.sin(b) * r, Thick = 0.0014, Alpha = 0.6 })
			end
		end
	end
	return list
end

return Shape
