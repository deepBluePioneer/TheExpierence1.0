--!strict
--[[
	Figure: where every part of a machine figure is, as plain data. A figure is
	one of the files beside this (DodoFigure, OwlFigure, MaestroFigure,
	SpiderFigure, EggFigure), made from its teardown model by
	tools/animatronic/export.mjs: bones that turn and slide by the machine's
	joints and valves, and plain parts on them (blocks, wedges, round bars, balls). The
	game makes Roblox parts of the list (each client, and the museum's Builder
	for what stands still) and the level viewer (tools/level-viewer) draws the
	same list, so both show the same figure.

	An input is what the machine says (Machine.Pose fills it): a joint's angle,
	in the figure's Joints' order; then a valve's cylinder, 0 to 1, in its
	Channels' order; then the root's height and its pitch.
	A place is 12 numbers: where the figure's own middle of the floor is, and
	the way its left, its up and its front point (Figure.Place makes one).

	  Inputs(def) -> number                    how many inputs it has
	  Place(x, y, z, face, out?) -> place      standing upright, its front along (cos face, 0, sin face)
	  Names(def) -> { string }                 its parts' names, in the order Parts gives them
	  Parts(def, input, place, scale, damage?, out?) -> { Part }
	      where each part is now, in the world. scale: studs to a metre of the model (1 / def.Stud as built);
	      damage: 0 whole, and each whole number more knocks off the parts of that stage; out: the list it
	      gave before, to fill again without making a new one
	  Contacts(def, angles, out)               what it stands on, for Machine: x, y, z of each point, in its own
	                                           frame (metres), from the joints' angles alone
	  Reach(def, scale) -> number, number      studs from its middle sideways, and up, that hold it at rest

	A Part: Name, Shape ("Ball": an ellipsoid as big as Size; "Block"; "Rod": a
	round bar along Up; "Wedge": as Roblox's, a block cut from its low front edge
	to its high back one, its back being +Z), Size, At, Right and Up (its X and Y axes; Z is
	Right x Up), Color, Mat ("Plastic", "Metal" or "Neon"), Stage (the damage
	that knocks it off, 0: never), Gone (knocked off now), Glow (0 to 1, for a
	part that lights; nil for the others), Shade (Shell's: another number each time
	its Color and Mat change).
]]

export type Part = {
	Name: string,
	Shape: string,
	Size: { number },
	At: { number },
	Right: { number },
	Up: { number },
	Color: { number },
	Mat: string,
	Stage: number,
	Gone: boolean,
	Scale: number, -- the one its Size was worked out for
	Glow: number?,
	Shade: number?, -- another number each time its Color or Mat has changed (Shell)
}

local SHAPES = { "Ball", "Block", "Rod", "Wedge" }
local MATS = { "Plastic", "Metal", "Neon" }

local Figure = {}

-- What is worked out anew each time, kept for each figure: its inputs for standing, and its bones.
local scratch: { [any]: { input: { number }, bones: { number } } } = {}

function Figure.Inputs(def: any): number
	return #def.Joints + #def.Channels + 2
end

local function kept(def: any)
	local s = scratch[def]
	if not s then
		s = { input = table.create(Figure.Inputs(def), 0), bones = { 0, 0, 0, 1, 0, 0, 0, 1, 0, 0, 0, 1 } }
		scratch[def] = s
	end
	return s
end

-- Bone b's place in the figure, from its parent's (worked out before it): 12 numbers from b * 12 + 1.
local function bone(def: any, b: number, input: { number }, out: { number })
	local B = def.Bones[b]
	local o = B[1] * 12
	local turn, slide = B[14], B[15]
	local a = 0
	for k = 1, #turn, 2 do
		a += turn[k + 1] * input[turn[k]]
	end
	local lx, ly, lz = B[2], B[3], B[4]
	for k = 1, #slide, 4 do
		local v = input[slide[k]]
		lx += slide[k + 1] * v
		ly += slide[k + 2] * v
		lz += slide[k + 3] * v
	end
	local rx, ry, rz, ux, uy, uz = B[5], B[6], B[7], B[8], B[9], B[10]
	if a ~= 0 then
		-- Its right and its up, turned by a about its axis.
		local ax, ay, az = B[11], B[12], B[13]
		local c, s = math.cos(a), math.sin(a)
		local d = (ax * rx + ay * ry + az * rz) * (1 - c)
		rx, ry, rz = rx * c + (ay * rz - az * ry) * s + ax * d, ry * c + (az * rx - ax * rz) * s + ay * d, rz * c + (ax * ry - ay * rx) * s + az * d
		d = (ax * ux + ay * uy + az * uz) * (1 - c)
		ux, uy, uz = ux * c + (ay * uz - az * uy) * s + ax * d, uy * c + (az * ux - ax * uz) * s + ay * d, uz * c + (ax * uy - ay * ux) * s + az * d
	end
	local xx, xy, xz = out[o + 4], out[o + 5], out[o + 6]
	local yx, yy, yz = out[o + 7], out[o + 8], out[o + 9]
	local zx, zy, zz = out[o + 10], out[o + 11], out[o + 12]
	local n = b * 12
	out[n + 1] = out[o + 1] + xx * lx + yx * ly + zx * lz
	out[n + 2] = out[o + 2] + xy * lx + yy * ly + zy * lz
	out[n + 3] = out[o + 3] + xz * lx + yz * ly + zz * lz
	local wrx, wry, wrz = xx * rx + yx * ry + zx * rz, xy * rx + yy * ry + zy * rz, xz * rx + yz * ry + zz * rz
	local wux, wuy, wuz = xx * ux + yx * uy + zx * uz, xy * ux + yy * uy + zy * uz, xz * ux + yz * uy + zz * uz
	out[n + 4], out[n + 5], out[n + 6] = wrx, wry, wrz
	out[n + 7], out[n + 8], out[n + 9] = wux, wuy, wuz
	out[n + 10], out[n + 11], out[n + 12] = wry * wuz - wrz * wuy, wrz * wux - wrx * wuz, wrx * wuy - wry * wux
end

function Figure.Place(x: number, y: number, z: number, face: number, out: { number }?): { number }
	local place = out or table.create(12, 0)
	local fx, fz = math.cos(face), math.sin(face)
	place[1], place[2], place[3] = x, y, z
	place[4], place[5], place[6] = fz, 0, -fx -- its left: up x front
	place[7], place[8], place[9] = 0, 1, 0
	place[10], place[11], place[12] = fx, 0, fz
	return place
end

function Figure.Names(def: any): { string }
	local names = {}
	for k = 1, #def.Parts do
		names[k] = "P" .. k
	end
	for k = 1, #def.Spans do
		names[#def.Parts + k] = "S" .. k
	end
	return names
end

function Figure.Contacts(def: any, angles: { number }, out: { number })
	local s = kept(def)
	local input, bones = s.input, s.bones
	for k = 1, #angles do
		input[k] = angles[k]
	end
	for _, b in def.ContactBones do
		bone(def, b, input, bones)
	end
	for k, c in def.Contacts do
		local o = c[1] * 12
		local x, y, z = c[2], c[3], c[4]
		out[3 * k - 2] = bones[o + 1] + bones[o + 4] * x + bones[o + 7] * y + bones[o + 10] * z
		out[3 * k - 1] = bones[o + 2] + bones[o + 5] * x + bones[o + 8] * y + bones[o + 11] * z
		out[3 * k] = bones[o + 3] + bones[o + 6] * x + bones[o + 9] * y + bones[o + 12] * z
	end
end

local function fresh(def: any, scale: number): { Part }
	local out: { Part } = {}
	for k, p in def.Parts do
		out[k] = {
			Name = "P" .. k,
			Shape = SHAPES[p[2]],
			Size = { p[3] * scale, p[4] * scale, p[5] * scale },
			At = { 0, 0, 0 },
			Right = { 1, 0, 0 },
			Up = { 0, 1, 0 },
			Color = { p[15], p[16], p[17] },
			Mat = MATS[p[18]],
			Stage = p[19],
			Gone = false,
			Scale = scale,
			Glow = if p[20] ~= 0 then 0 else nil,
		}
	end
	local n = #def.Parts
	for k, s in def.Spans do
		out[n + k] = {
			Name = "S" .. k,
			Shape = "Rod",
			Size = { 2 * s[9] * scale, s[11] * scale, 2 * s[9] * scale },
			At = { 0, 0, 0 },
			Right = { 1, 0, 0 },
			Up = { 0, 1, 0 },
			Color = { s[12], s[13], s[14] },
			Mat = MATS[s[15]],
			Stage = s[16],
			Gone = false,
			Scale = scale,
		}
	end
	return out
end

-- A list drawn at another scale before (a spider on your face is drawn larger).
local function resize(def: any, scale: number, list: { Part })
	for k, part in list do
		local p, s = def.Parts[k], def.Spans[k - #def.Parts]
		local size = part.Size
		if p then
			size[1], size[2], size[3] = p[3] * scale, p[4] * scale, p[5] * scale
		else
			size[1], size[2], size[3] = 2 * s[9] * scale, s[11] * scale, 2 * s[9] * scale
		end
		part.Scale = scale
	end
end

function Figure.Parts(def: any, input: { number }, place: { number }, scale: number, damage: number?, out: { Part }?): { Part }
	local bones = kept(def).bones
	for b = 1, #def.Bones do
		bone(def, b, input, bones)
	end
	local list = out or fresh(def, scale)
	if list[1].Scale ~= scale then
		resize(def, scale, list)
	end
	local hurt = damage or 0
	local px, py, pz = place[1], place[2], place[3]
	local ax, ay, az = place[4], place[5], place[6]
	local bx, by, bz = place[7], place[8], place[9]
	local cx, cy, cz = place[10], place[11], place[12]
	for k, p in def.Parts do
		local part = list[k]
		local o = p[1] * 12
		local xx, xy, xz = bones[o + 4], bones[o + 5], bones[o + 6]
		local yx, yy, yz = bones[o + 7], bones[o + 8], bones[o + 9]
		local zx, zy, zz = bones[o + 10], bones[o + 11], bones[o + 12]
		local x, y, z = p[6], p[7], p[8]
		local fx = (bones[o + 1] + xx * x + yx * y + zx * z) * scale
		local fy = (bones[o + 2] + xy * x + yy * y + zy * z) * scale
		local fz = (bones[o + 3] + xz * x + yz * y + zz * z) * scale
		local at, right, up = part.At, part.Right, part.Up
		at[1], at[2], at[3] = px + ax * fx + bx * fy + cx * fz, py + ay * fx + by * fy + cy * fz, pz + az * fx + bz * fy + cz * fz
		x, y, z = p[9], p[10], p[11]
		fx, fy, fz = xx * x + yx * y + zx * z, xy * x + yy * y + zy * z, xz * x + yz * y + zz * z
		right[1], right[2], right[3] = ax * fx + bx * fy + cx * fz, ay * fx + by * fy + cy * fz, az * fx + bz * fy + cz * fz
		x, y, z = p[12], p[13], p[14]
		fx, fy, fz = xx * x + yx * y + zx * z, xy * x + yy * y + zy * z, xz * x + yz * y + zz * z
		up[1], up[2], up[3] = ax * fx + bx * fy + cx * fz, ay * fx + by * fy + cy * fz, az * fx + bz * fy + cz * fz
		part.Gone = p[19] ~= 0 and hurt >= p[19]
		if p[20] ~= 0 then
			part.Glow = input[p[20]]
		end
	end
	local n = #def.Parts
	for k, s in def.Spans do
		local part = list[n + k]
		local o = s[1] * 12
		local x, y, z = s[2], s[3], s[4]
		local fx = bones[o + 1] + bones[o + 4] * x + bones[o + 7] * y + bones[o + 10] * z
		local fy = bones[o + 2] + bones[o + 5] * x + bones[o + 8] * y + bones[o + 11] * z
		local fz = bones[o + 3] + bones[o + 6] * x + bones[o + 9] * y + bones[o + 12] * z
		o = s[5] * 12
		x, y, z = s[6], s[7], s[8]
		local dx = bones[o + 1] + bones[o + 4] * x + bones[o + 7] * y + bones[o + 10] * z - fx
		local dy = bones[o + 2] + bones[o + 5] * x + bones[o + 8] * y + bones[o + 11] * z - fy
		local dz = bones[o + 3] + bones[o + 6] * x + bones[o + 9] * y + bones[o + 12] * z - fz
		local len = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 1e-9)
		dx, dy, dz = dx / len, dy / len, dz / len
		-- From end to end, or a body of its own length: at the first end, or in the middle.
		local kind, long = s[10], len
		local mid = len / 2
		if kind ~= 0 then
			long = s[11]
			if kind == 1 then
				mid = long / 2
			end
		end
		fx, fy, fz = (fx + dx * mid) * scale, (fy + dy * mid) * scale, (fz + dz * mid) * scale
		-- Across it: square to it and to the figure's up, or to its left where it stands upright.
		local rx, ry, rz
		if math.abs(dy) < 0.9 then
			rx, ry, rz = dz, 0, -dx
		else
			rx, ry, rz = 0, -dz, dy
		end
		local r = math.sqrt(rx * rx + ry * ry + rz * rz)
		rx, ry, rz = rx / r, ry / r, rz / r
		local at, right, up = part.At, part.Right, part.Up
		at[1], at[2], at[3] = px + ax * fx + bx * fy + cx * fz, py + ay * fx + by * fy + cy * fz, pz + az * fx + bz * fy + cz * fz
		right[1], right[2], right[3] = ax * rx + bx * ry + cx * rz, ay * rx + by * ry + cy * rz, az * rx + bz * ry + cz * rz
		up[1], up[2], up[3] = ax * dx + bx * dy + cx * dz, ay * dx + by * dy + cy * dz, az * dx + bz * dy + cz * dz
		part.Size[2] = long * scale
		part.Gone = s[16] ~= 0 and hurt >= s[16]
	end
	return list
end

-- How far its parts get from its middle sideways, and how high, as it stands at rest.
function Figure.Reach(def: any, scale: number): (number, number)
	local input = table.create(Figure.Inputs(def), 0)
	local reach, high = 0, 0
	for _, p in Figure.Parts(def, input, Figure.Place(0, 0, 0, 0), scale) do
		local r, u = p.Right, p.Up
		local b = { r[2] * u[3] - r[3] * u[2], r[3] * u[1] - r[1] * u[3], r[1] * u[2] - r[2] * u[1] }
		local wide, tall = 0, 0
		for n, axis in { r, u, b } do
			wide += (p.Size[n] / 2) ^ 2 * (axis[1] ^ 2 + axis[3] ^ 2)
			tall += (p.Size[n] / 2 * axis[2]) ^ 2
		end
		reach = math.max(reach, math.sqrt(p.At[1] ^ 2 + p.At[3] ^ 2) + math.sqrt(wide))
		high = math.max(high, p.At[2] + math.sqrt(tall))
	end
	return reach, high
end

return Figure
