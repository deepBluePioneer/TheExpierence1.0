--!strict
--!native
--[[
	HelmetPaint: the helmet's surfaces as pictures worked out in code, so nothing is
	loaded or uploaded: ivory paint worn through to the metal, ribbed rubber, woven
	padding, glass with its scratches, smears, dust and damp, and your breath on it. Four bytes a pixel (red,
	green, blue, alpha), rows from the top, as EditableImage:WritePixelsBuffer
	takes them. The game and the level viewer draw the same ones.

	  New(look, size, seed) -> Paint      look: "Metal" | "Rubber" | "Cloth" | "Glass" | "Fog"
	  Rows(paint, count) -> boolean       works out so many rows more -> whether it is done
	    paint.Color

	(One picture each: a game that runs can't give a mesh others, for its relief
	and its shine. So the light on dents and chips is in the colour.)

	All but those two repeat without a seam. Those are one picture of the bowl, as
	HelmetShape lays it on (GLASS).
]]

export type Paint = { Look: string, Size: number, Row: number, Color: buffer, _grid: { { number } }, _marks: buffer? }

local GRIDS = 5 -- layers of noise

local Paint = {}

local function pack(r: number, g: number, b: number, a: number): number
	return math.floor(math.clamp(r, 0, 255)) + math.floor(math.clamp(g, 0, 255)) * 256 + math.floor(math.clamp(b, 0, 255)) * 65536 + math.floor(math.clamp(a, 0, 255)) * 16777216
end

-- Noise that repeats: a grid of n by n numbers, smoothed. u, v: 0..1 over the picture.
local function noise(grid: { number }, n: number, u: number, v: number): number
	local x, y = u * n, v * n
	local i, j = math.floor(x), math.floor(y)
	local fx, fy = x - i, y - j
	fx, fy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
	local i0, j0 = i % n, j % n
	local i1, j1 = (i0 + 1) % n, (j0 + 1) % n
	local a, b = grid[j0 * n + i0 + 1], grid[j0 * n + i1 + 1]
	local c, d = grid[j1 * n + i0 + 1], grid[j1 * n + i1 + 1]
	return (a + (b - a) * fx) * (1 - fy) + (c + (d - c) * fx) * fy
end

-- Layers of it, from `first` on, each twice as fine and half as strong: 0..1.
local function layers(paint: Paint, u: number, v: number, first: number): number
	local sum, much, all = 0, 1, 0
	for k = first, GRIDS do
		sum += noise(paint._grid[k], 4 * 2 ^ k, u, v) * much
		all += much
		much *= 0.5
	end
	return sum / all
end

local function smooth(from: number, to: number, x: number): number
	local t = math.clamp((x - from) / (to - from), 0, 1)
	return t * t * (3 - 2 * t)
end

-- A mark in the glass: a line of light, softened over the pixels it crosses.
local function mark(marks: buffer, size: number, x0: number, y0: number, x1: number, y1: number, much: number)
	local steps = math.max(1, math.ceil(math.max(math.abs(x1 - x0), math.abs(y1 - y0))))
	for k = 0, steps do
		local t = k / steps
		local x, y = x0 + (x1 - x0) * t, y0 + (y1 - y0) * t
		local i, j = math.floor(x), math.floor(y)
		if i >= 0 and j >= 0 and i < size - 1 and j < size - 1 then
			local fx, fy = x - i, y - j
			for n = 0, 3 do
				local ox, oy = n % 2, n // 2
				local share = (if ox == 1 then fx else 1 - fx) * (if oy == 1 then fy else 1 - fy) * much
				local at = ((j + oy) * size + i + ox) * 4
				buffer.writef32(marks, at, math.max(buffer.readf32(marks, at), share))
			end
		end
	end
end

-- What years of cleaning rags, gloves and falls leave on a bowl.
local function wear(size: number, random: Random): buffer
	local marks = buffer.create(size * size * 4)
	local function any(low: number, high: number): number
		return low + (high - low) * random:NextNumber()
	end
	local middle = size / 2
	for _ = 1, 520 do -- hair scratches, most of them round the bowl
		local way, out = any(0, 2 * math.pi), math.sqrt(random:NextNumber()) * middle
		local x, y = middle + math.cos(way) * out, middle + math.sin(way) * out
		local turn = way + math.pi / 2 + (if random:NextNumber() < 0.6 then any(-0.3, 0.3) else any(-1.6, 1.6))
		local long, much, bend = any(4, 60) * size / 1024, any(0.05, 0.3), any(-0.03, 0.03)
		for _ = 1, 5 do
			local x1, y1 = x + math.cos(turn) * long / 5, y + math.sin(turn) * long / 5
			mark(marks, size, x, y, x1, y1, much)
			x, y, turn = x1, y1, turn + bend
		end
	end
	for _ = 1, 7 do -- deep ones
		local x, y, turn = any(0.12, 0.88) * size, any(0.2, 0.8) * size, any(0, 6.3)
		for _ = 1, 14 do
			local x1, y1 = x + math.cos(turn) * size / 130, y + math.sin(turn) * size / 130
			mark(marks, size, x, y, x1, y1, 0.55)
			mark(marks, size, x + 1, y + 1, x1 + 1, y1 + 1, 0.3)
			x, y, turn = x1, y1, turn + any(-0.09, 0.09)
		end
	end
	for _ = 1, 700 do -- dust
		local x, y = any(0, size), any(0, size)
		mark(marks, size, x, y, x + any(0, 1.4), y + any(0, 1.4), any(0.08, 0.5))
	end
	for n = 1, 5 do -- finger marks
		local cx, cy = size * (0.23 + 0.022 * n), size * (0.42 - 0.012 * n)
		for ring = 1, 6 do
			for k = 0, 23 do
				if random:NextNumber() < 0.75 then
					local a, b = k / 24 * 2 * math.pi, (k + 0.8) / 24 * 2 * math.pi
					local rx, ry = ring * size / 760, ring * size / 520
					mark(marks, size, cx + math.cos(a) * rx, cy + math.sin(a) * ry, cx + math.cos(b) * rx, cy + math.sin(b) * ry, 0.13)
				end
			end
		end
	end
	for _ = 1, 260 do -- damp, low on the glass
		local x, y = any(0.12, 0.88) * size, size * (0.76 - 0.13 * random:NextNumber() ^ 2)
		local r = any(0.7, 1) * size / 420 * random:NextNumber()
		for k = 0, 7 do
			local a, b = k / 8 * 2 * math.pi, (k + 1) / 8 * 2 * math.pi
			local lit = 0.14 + 0.5 * math.max(0, -math.sin(a + 0.8)) -- the light is over it
			mark(marks, size, x + math.cos(a) * r, y + math.sin(a) * r, x + math.cos(b) * r, y + math.sin(b) * r, lit)
		end
	end
	return marks
end

function Paint.New(look: string, size: number, seed: number): Paint
	local random = Random.new(seed)
	local grids = {}
	for k = 1, GRIDS do
		local n = 4 * 2 ^ k
		local grid = table.create(n * n, 0)
		for at = 1, n * n do
			grid[at] = random:NextNumber()
		end
		grids[k] = grid
	end
	return {
		Look = look,
		Size = size,
		Row = 0,
		Color = buffer.create(size * size * 4),
		_grid = grids,
		_marks = if look == "Glass" then wear(size, random) else nil,
	}
end

-- One point of a surface: how high it is, and its colour.
local function surface(paint: Paint, u: number, v: number): (number, number, number, number)
	local look = paint.Look
	if look == "Metal" then
		local rough, fine = layers(paint, u, v, 1), layers(paint, v, u, 4)
		local chipped = smooth(0.56, 0.6, rough * 0.8 + fine * 0.2) -- the paint is gone
		local rust = smooth(0.5, 0.72, layers(paint, u + 0.37, v + 0.11, 2)) * chipped
		local brushed = noise(paint._grid[5], 128, u * 0.12, v) -- along it
		local dirt = 0.72 + 0.4 * layers(paint, u + 0.5, v + 0.2, 1)
		local r = (128 * dirt) * (1 - chipped) + (96 + 60 * brushed) * chipped
		local g = (125 * dirt) * (1 - chipped) + (94 + 58 * brushed) * chipped
		local b = (116 * dirt) * (1 - chipped) + (92 + 54 * brushed) * chipped
		r, g, b = r + (104 - r) * rust * 0.75, g + (58 - g) * rust * 0.75, b + (30 - b) * rust * 0.75
		return (1 - chipped) * 0.5 + fine * 0.1 - rust * 0.15 * fine, r, g, b
	elseif look == "Rubber" then
		local rib = 0.5 + 0.5 * math.sin(u * 2 * math.pi * 8)
		local fine = layers(paint, u, v, 3)
		local shade = 20 + 16 * fine + 8 * rib
		return rib * 0.7 + fine * 0.3, shade, shade, shade * 1.04
	end
	-- Cloth: threads over and under each other, seams, and stains.
	local THREADS = 44
	local x, y = u * THREADS, v * THREADS
	local over = (math.floor(x) + math.floor(y)) % 2 == 0
	local across = math.sin((x % 1) * math.pi) * math.sin((y % 1) * math.pi)
	local along = if over then math.sin((y % 1) * math.pi) else math.sin((x % 1) * math.pi)
	local seam = math.min(math.abs(u - 0.5), 0.5)
	local stitched = 1 - smooth(0.004, 0.016, seam)
	local stain = 0.6 + 0.65 * layers(paint, u, v, 1)
	local shade = (34 + 30 * across + 12 * along) * stain * (1 - 0.6 * stitched)
	return across * 0.6 + along * 0.4 - stitched, shade * 1.08, shade * 1.02, shade * 0.92
end

local function glassRow(paint: Paint, row: number)
	local size, marks = paint.Size, paint._marks :: buffer
	local v = (row + 0.5) / size
	for k = 0, size - 1 do
		local u = (k + 0.5) / size
		local lit = buffer.readf32(marks, (row * size + k) * 4)
		-- Wiped with a dirty rag: long smears round the bowl, and grime toward its edge.
		local x, y = u - 0.5, v - 0.5
		local out = math.sqrt(x * x * 1.5 + y * y * 2.6) * 2
		local far = math.max(1e-6, math.sqrt(x * x + y * y))
		local smear = noise(paint._grid[4], 64, out * 0.6 + 0.02 * y / far, 0.5 + 0.04 * x / far)
		local haze = smooth(0.42, 0.95, layers(paint, u, v, 1) * 0.7 + smear * 0.3) * (0.08 + 0.26 * smooth(0.35, 1, out))
		-- The room's light lies on it in two long curves, as on any bowl.
		local round = math.sqrt(x * x / 0.13 + y * y / 0.042)
		local turn = math.atan2(-y, x)
		local shine = smooth(0.045, 0, math.abs(round - 1)) * smooth(0.55, 0.1, math.abs(turn - 2.45)) * 0.2
			+ smooth(0.02, 0, math.abs(round - 0.93)) * smooth(0.35, 0, math.abs(turn - 2.4)) * 0.14
			+ smooth(0.02, 0, math.abs(round - 0.98)) * smooth(0.5, 0, math.abs(turn + 0.7)) * 0.12
		haze = 1 - (1 - haze) * (1 - shine)
		local dark = 0.35 * smooth(0.6, 1, out)
		lit = math.max(lit, haze)
		local alpha = 1 - (1 - lit) * (1 - dark)
		local bright = if alpha > 0 then lit / alpha else 0
		buffer.writeu32(paint.Color, (row * size + k) * 4, pack(16 + 214 * bright, 20 + 214 * bright, 24 + 212 * bright, alpha * 255))
	end
end

-- Breath: from the bottom up, in clouds, with drops run through it.
local function fogRow(paint: Paint, row: number)
	local size = paint.Size
	local v = (row + 0.5) / size
	for k = 0, size - 1 do
		local u = (k + 0.5) / size
		local cloud = layers(paint, u, v, 1)
		local x = (u - 0.5) * 2.2
		local low = smooth(0.545 + 0.06 * x * x, 0.74, v + (cloud - 0.5) * 0.16)
		local run = noise(paint._grid[5], 128, u, v * 0.03)
		local alpha = low * (0.55 + 0.45 * cloud) * (1 - 0.6 * smooth(0.72, 0.86, run))
		buffer.writeu32(paint.Color, (row * size + k) * 4, pack(214, 224, 228, alpha * 255))
	end
end

function Paint.Rows(paint: Paint, count: number): boolean
	local size = paint.Size
	for _ = 1, count do
		local row = paint.Row
		if row >= size then
			break
		end
		paint.Row = row + 1
		if paint.Look == "Glass" then
			glassRow(paint, row)
			continue
		elseif paint.Look == "Fog" then
			fogRow(paint, row)
			continue
		end
		local v, d = (row + 0.5) / size, 1 / size
		local steep = size / 256 * 2.2
		for k = 0, size - 1 do
			local u = (k + 0.5) / size
			local h, r, g, b = surface(paint, u, v)
			local slope = (h - surface(paint, u - d, v)) + (h - surface(paint, u, v - d)) -- lit from the upper left
			local light = math.clamp(1 + slope * steep, 0.35, 1.7)
			buffer.writeu32(paint.Color, (row * size + k) * 4, pack(r * light, g * light, b * light, 255))
		end
	end
	return paint.Row >= size
end

return Paint
