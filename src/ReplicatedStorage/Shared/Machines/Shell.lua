--!strict
--[[
	Shell: how a machine figure's shell burns away, a scale at a time, and how
	its eyes glow. As plain data, like Figure: the game (Mascot)
	and the level viewer (tools/level-viewer/mascot_view.mjs) both draw it.

	A figure's shell is smooth meshes (Skin) wherever they can be made. Where they
	can't, it is a few big balls and rods, and a part can't have a hole
	in it. So one that burns is shown with scales instead: small flat discs that
	overlap all over each big piece, in its colours. Every scale has the burn (0
	to 1) at which it is gone. They go in patches, from a few places outwards
	(Field), and as much of the shell is gone as has burnt. Before it goes a
	scale turns to char, then glows at the edge of the hole, and shrinks away.

	  Of(def, settings) -> Shell        settings: MascotConfig.Burn. Made once for a figure, then kept
	      .Skin     the scales, as a figure of their own (Figure.Parts places them): draw it instead of the parts
	                with a stage, which Figure.Parts leaves out at damage HIDES
	      .Goes     for each scale the burn at which it is gone
	      .Lamps    its eyes, as a figure of its own; .Lit: the same parts, by their place in def.Parts
	  Wear(shell, settings, list, burn, hot)     the scales as they are at that burn. list: Figure.Parts of Skin;
	                                             hot: 0 to 1, how much of a fire there is on it
	  Field(x, y, z) -> number                   which burns first: the lowest. metres, in the figure at rest
	  Shine() -> Shine                           dark
	  Ease(settings, shine, state, dt) -> boolean     goes over to the glow of that state (MascotConfig.Glow):
	                                             whether it changed
	  Light(shine, part, row, much)              a part with that much of the glow. row: its own, of def.Parts
	A part's Shade: one that Wear or Light gave another colour has another number there
]]

local Figure = require(script.Parent.Figure)

export type Shell = { Skin: any, Goes: { number }, Own: { { number } }, Lamps: any, Lit: { number } }
export type Shine = { R: number, G: number, B: number, Much: number }

local BALL, ROD = 1, 3
local PLASTIC, METAL = 1, 2
local TURN = math.pi * (3 - math.sqrt(5)) -- from one scale to the next round a ball
local FEW = 8 -- a piece of fewer scales than this goes whole
local THIN = 0.1 -- metres: and so does a flatter one
local INSIDE = 0.88 -- a scale this deep in another piece is not made
local WHITE = { 0.957, 0.941, 0.902 } -- an eyeball (tools/animatronic/rig.js)

local Shell = { HIDES = 99 }

local kept: { [any]: Shell } = {}

-- Which burns first, all over the figure: clouds about half a metre across.
local function field(x: number, y: number, z: number): number
	local a = math.sin(x * 9.1 + 1.3 * math.sin(y * 5.3 + 0.7)) + math.sin(y * 7.7 + 1.6 * math.sin(z * 6.1 + 2.1)) + math.sin(z * 8.3 + 1.1 * math.sin(x * 4.9 + 4.2))
	return a + 0.35 * math.sin(x * 23 + y * 17 + 1.9) * math.sin(z * 21 - y * 13)
end

-- Row p's third way: its right x its up.
local function third(p: { number }): (number, number, number)
	return p[10] * p[14] - p[11] * p[13], p[11] * p[12] - p[9] * p[14], p[9] * p[13] - p[10] * p[12]
end

local function areaOf(p: { number }): number
	local a, b, c = p[3], p[4], p[5]
	if p[2] == BALL then
		return math.pi * (((a * b) ^ 1.6 + (a * c) ^ 1.6 + (b * c) ^ 1.6) / 3) ^ (1 / 1.6)
	elseif p[2] == ROD then
		return math.pi * (a + c) / 2 * b
	end
	return 2 * (a * b + a * c + b * c)
end

-- A disc on piece p: its middle, and the two ways it lies with how far it gets each way, all along p's own axes.
local function scale(p: { number }, thick: number, x: number, y: number, z: number, a: { number }, b: { number }): { number }
	local tx, ty, tz = third(p)
	local function out(c: { number }): (number, number, number)
		return p[9] * c[1] + p[12] * c[2] + tx * c[3], p[10] * c[1] + p[13] * c[2] + ty * c[3], p[11] * c[1] + p[14] * c[2] + tz * c[3]
	end
	local ra, rb = math.sqrt(a[1] ^ 2 + a[2] ^ 2 + a[3] ^ 2), math.sqrt(b[1] ^ 2 + b[2] ^ 2 + b[3] ^ 2)
	local ax, ay, az = a[1] / ra, a[2] / ra, a[3] / ra
	-- Which way it faces, then its other way square to both.
	local nx, ny, nz = ay * b[3] - az * b[2], az * b[1] - ax * b[3], ax * b[2] - ay * b[1]
	local n = math.sqrt(nx * nx + ny * ny + nz * nz)
	nx, ny, nz = nx / n, ny / n, nz / n
	if nx * x + ny * y + nz * z < 0 then
		nx, ny, nz = -nx, -ny, -nz
	end
	local ux, uy, uz = ny * az - nz * ay, nz * ax - nx * az, nx * ay - ny * ax
	local deep = thick / 2
	local mx, my, mz = out({ x - nx * deep, y - ny * deep, z - nz * deep })
	local rx, ry, rz = out({ ax, ay, az })
	local vx, vy, vz = out({ ux, uy, uz })
	return { p[1], BALL, 2 * ra, 2 * rb, thick, p[6] + mx, p[7] + my, p[8] + mz, rx, ry, rz, vx, vy, vz, p[15], p[16], p[17], PLASTIC, 0, 0 }
end

-- Piece p as scales, or as it is if it is small.
local function cut(p: { number }, settings: any, out: { { number } })
	local count = math.floor(areaOf(p) / (settings.Scale ^ 2 * 0.87) + 0.5)
	if p[2] ~= BALL and p[2] ~= ROD or count < FEW or math.min(p[3], p[4], p[5]) < THIN then
		local whole = table.clone(p)
		whole[19] = 0
		table.insert(out, whole)
		return
	end
	local a, b, c = p[3] / 2, p[4] / 2, p[5] / 2
	local wide = settings.Overlap
	if p[2] == BALL then
		local r = wide * math.sqrt(4 * math.pi / count * 1.15)
		for k = 1, count do
			local y = 1 - (2 * k - 1) / count
			local ring, turn = math.sqrt(1 - y * y), k * TURN
			local cos, sin = math.cos(turn), math.sin(turn)
			table.insert(out, scale(p, settings.Thick, a * ring * cos, b * y, c * ring * sin, { -a * sin * r, 0, c * cos * r }, { a * y * cos * r, -b * ring * r, c * y * sin * r }))
		end
		return
	end
	local rows = math.max(1, math.floor(p[4] / settings.Scale + 0.5))
	local round = math.max(5, math.floor(math.pi * (a + c) / settings.Scale + 0.5))
	for row = 1, rows do
		for k = 1, round do
			local turn = (k + row % 2 / 2) / round * 2 * math.pi
			local cos, sin = math.cos(turn), math.sin(turn)
			local r = wide * 2 * math.pi / round
			table.insert(out, scale(p, settings.Thick, a * cos, p[4] * ((row - 0.5) / rows - 0.5), c * sin, { -a * sin * r, 0, c * cos * r }, { 0, wide * p[4] / rows, 0 }))
		end
	end
end

-- Whether a scale is hidden deep inside another big ball of the same bone.
local function inside(s: { number }, pieces: { { number } }): boolean
	for _, p in pieces do
		if p[2] == BALL and p[1] == s[1] then
			local x, y, z = s[6] - p[6], s[7] - p[7], s[8] - p[8]
			local tx, ty, tz = third(p)
			local u = (x * p[9] + y * p[10] + z * p[11]) / p[3]
			local v = (x * p[12] + y * p[13] + z * p[14]) / p[4]
			local w = (x * tx + y * ty + z * tz) / p[5]
			if 2 * math.sqrt(u * u + v * v + w * w) < INSIDE then
				return true
			end
		end
	end
	return false
end

local function same(p: { number }, q: { number }): boolean
	for k = 1, 8 do
		if math.abs(p[k] - q[k]) > 1e-4 then
			return false
		end
	end
	return true
end

local function alone(def: any, parts: { { number } }): any
	local own = table.clone(def)
	own.Parts, own.Spans = parts, {}
	return own
end

function Shell.Of(def: any, settings: any): Shell
	local old = kept[def]
	if old then
		return old
	end
	-- Its pieces: a ball that is made of a front and a back half is there twice.
	local pieces: { { number } } = {}
	for _, p in def.Parts do
		local twice = false
		if p[19] > 0 then
			for _, q in pieces do
				twice = twice or same(p, q)
			end
			if not twice then
				table.insert(pieces, p)
			end
		end
	end
	local all: { { number } } = {}
	for _, p in pieces do
		cut(p, settings, all)
	end
	local skin: { { number } } = {}
	for _, s in all do
		if s[5] ~= settings.Thick or not inside(s, pieces) then
			table.insert(skin, s)
		end
	end

	-- When each goes: by the field where it is as the figure stands at rest, so that what is gone grows evenly.
	local made = alone(def, skin)
	local rest = Figure.Parts(made, table.create(Figure.Inputs(def), 0), Figure.Place(0, 0, 0, 0), 1)
	local order: { { K: number, V: number, A: number } } = {}
	local total = 0
	for k, p in rest do
		local a = areaOf(skin[k])
		order[k] = { K = k, V = field(p.At[1], p.At[2], p.At[3]), A = a }
		total += a
	end
	table.sort(order, function(a, b)
		return if a.V == b.V then a.K < b.K else a.V < b.V
	end)
	local goes, own, sum = table.create(#skin, 0), table.create(#skin), 0
	for _, o in order do
		sum += o.A
		goes[o.K] = settings.First + (1 - settings.First) * math.min(1, sum / total)
	end
	for k, s in skin do
		own[k] = { s[15], s[16], s[17] }
	end

	-- Its eyes: the iris, where it is big enough to be there.
	local lit = {}
	for k, p in def.Parts do
		if p[2] == BALL and p[19] == 0 and math.abs(p[15] - WHITE[1]) + math.abs(p[16] - WHITE[2]) + math.abs(p[17] - WHITE[3]) < 0.01 then
			local eye = k
			for n, q in def.Parts do
				if q[1] == p[1] and q[18] == PLASTIC and n ~= k and q[15] > 0.3 then
					eye = n
				end
			end
			table.insert(lit, eye)
		end
	end
	local lamps = {}
	for n, k in lit do
		lamps[n] = def.Parts[k]
	end

	local shell = { Skin = made, Goes = goes, Own = own, Lamps = alone(def, lamps), Lit = lit }
	kept[def] = shell
	return shell
end

local function paint(part: any, own: { number }, to: { number }, share: number)
	local c = part.Color
	for k = 1, 3 do
		c[k] = own[k] + (to[k] - own[k]) * share
	end
end

function Shell.Wear(shell: Shell, settings: any, list: { any }, burn: number, hot: number)
	local own, char, ember = shell.Own, settings.Char, settings.Ember
	local size = shell.Skin.Parts
	for k, part in list do
		local left = shell.Goes[k] - burn
		part.Gone = left <= 1e-6
		if part.Gone then
			continue
		end
		local share = math.sqrt(math.min(1, left / math.max(settings.Shrinks, 1e-3)))
		part.Size[1], part.Size[2] = size[k][3] * part.Scale * share, size[k][4] * part.Scale * share
		local black = math.floor(math.clamp(1 - left / math.max(settings.Chars, 1e-3), 0, 1) * 30 + 0.5)
		local glow = math.floor(math.clamp(1 - left / math.max(settings.Embers, 1e-3), 0, 1) * hot * 20 + 0.5)
		local shade = black * 32 + glow
		if part.Shade ~= shade then
			part.Shade = shade
			paint(part, own[k], char, black / 30)
			if glow > 0 then
				paint(part, part.Color, ember, glow / 20)
			end
			part.Mat = if glow > 5 then "Neon" else "Plastic"
		end
	end
end

function Shell.Shine(): Shine
	return { R = 0, G = 0, B = 0, Much = 0 }
end

function Shell.Ease(settings: any, shine: Shine, state: string, dt: number): boolean
	local to = settings[settings.States[state] or ""]
	local step = dt / math.max(settings.Fade, 0.01)
	local was = shine.Much
	if not to then
		shine.Much = math.max(0, was - step)
		return shine.Much ~= was
	end
	if was <= 0 then
		shine.R, shine.G, shine.B = to[1], to[2], to[3]
	end
	shine.Much = math.min(1, was + step)
	local r, g, b = to[1] - shine.R, to[2] - shine.G, to[3] - shine.B
	local far = math.max(math.abs(r), math.abs(g), math.abs(b))
	if far > 0 then
		local share = math.min(1, step / far)
		shine.R, shine.G, shine.B = shine.R + r * share, shine.G + g * share, shine.B + b * share
	end
	return far > 0 or shine.Much ~= was
end

function Shell.Light(shine: Shine, part: any, row: { number }, much: number)
	local share = math.clamp(shine.Much * much, 0, 1)
	local c = part.Color
	c[1], c[2], c[3] = row[15] + (shine.R - row[15]) * share, row[16] + (shine.G - row[16]) * share, row[17] + (shine.B - row[17]) * share
	part.Mat = if share > 0.25 then "Neon" elseif row[18] == METAL then "Metal" else "Plastic"
	part.Shade = math.floor(share * 30 + 0.5) + 32 * math.floor(shine.R * 30 + 0.5) + 1024 * math.floor(shine.G * 30 + 0.5)
end

Shell.Field = field

return table.freeze(Shell)
