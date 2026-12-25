--!strict
--[[
	EggModel: the shape of a Hatchery egg, as plain data: a foot, a body, the glow
	inside and four flaps that close over the top. A stand-in of plain parts, to
	be swapped for a model. The game makes Parts of it (the museum's Builder, then
	Components/Egg on each client) and the level viewer (tools/level-viewer)
	draws the same list, so both show the same egg.

	  Names                       its parts' names, in the order Parts gives them
	  Parts(settings, egg, flaps?, swayX?, swayZ?, glow?) -> { Part }   where each part is now, in the world
	      egg: { x, y, z (the floor under its middle), size, turn, lean, leanTo } (Museum/Eggs)
	      flaps: 0 (shut) to 1 (open) for each; sway: radians it rocks; glow: how bright the inside is
	  Reach(settings, egg) -> number   studs from its middle to the furthest it gets sideways, open or shivering
	  High(settings, egg) -> number    studs from the floor to the highest it gets

	A Part: Name, Shape ("Ball": an ellipsoid as big as Size), Size, At, Right and
	Up (its X and Y axes; Z is Right x Up), Color, Glow (the inside only).
]]

export type Egg = { x: number, y: number, z: number, size: number, turn: number, lean: number, leanTo: number }
export type Part = {
	Name: string,
	Shape: string,
	Size: { number },
	At: { number },
	Right: { number },
	Up: { number },
	Color: { number },
	Glow: number?,
}

-- Studs, for an egg of size 1.
local FOOT = { 2.3, 0.7, 2.3 }
local BODY = { 2, 2.4, 2 }
local INSIDE = { 1.3, 0.8, 1.3 }
local INSIDE_HIGH = 2.2 -- its middle over the floor
local FLAP = { 1.45, 1.25, 0.34 } -- across, from hinge to tip, thick
local HINGE_OUT, HINGE_HIGH = 0.72, 2.1 -- where a flap turns: from the middle, over the floor
local HINGE_IN = 0.12 -- of a flap's length is behind its hinge

local SKIN = { 0.27, 0.3, 0.22 }
local ROOTS = { 0.17, 0.18, 0.14 }
local PETAL = { 0.34, 0.36, 0.25 }
local DARK = { 0.08, 0.07, 0.05 } -- the inside, unlit

local EggModel = {}

EggModel.Names = table.freeze({ "Foot", "Body", "Glow", "Flap1", "Flap2", "Flap3", "Flap4" })

function EggModel.Parts(settings: any, egg: Egg, flaps: { number }?, swayX: number?, swayZ: number?, glow: number?): { Part }
	local size = egg.size
	local c, s = math.cos(egg.turn), math.sin(egg.turn)
	-- It leans about its foot: its top goes this way by this much.
	local lx = egg.lean * math.cos(egg.leanTo) + (swayX or 0)
	local lz = egg.lean * math.sin(egg.leanTo) + (swayZ or 0)
	local angle = math.sqrt(lx * lx + lz * lz)
	local ax, az = 0, 0
	if angle > 1e-6 then
		ax, az = lz / angle, -lx / angle
	end
	local cosA, sinA = math.cos(angle), math.sin(angle)
	-- A direction of the egg's own, in the world: turned about its height, then leant.
	local function turned(x: number, y: number, z: number): (number, number, number)
		local wx, wz = x * c + z * s, -x * s + z * c
		local along = (ax * wx + az * wz) * (1 - cosA)
		return wx * cosA - az * y * sinA + ax * along, y * cosA + (az * wx - ax * wz) * sinA, wz * cosA + ax * y * sinA + az * along
	end
	local parts: { Part } = {}
	local function add(name: string, box: { number }, at: { number }, right: { number }, up: { number }, color: { number }, lit: number?)
		local x, y, z = turned(at[1] * size, at[2] * size, at[3] * size)
		table.insert(parts, {
			Name = name,
			Shape = "Ball",
			Size = { box[1] * size, box[2] * size, box[3] * size },
			At = { egg.x + x, egg.y + y, egg.z + z },
			Right = { turned(right[1], right[2], right[3]) },
			Up = { turned(up[1], up[2], up[3]) },
			Color = color,
			Glow = lit,
		})
	end
	local X, Y = { 1, 0, 0 }, { 0, 1, 0 }
	add("Foot", FOOT, { 0, FOOT[2] * 0.42, 0 }, X, Y, ROOTS)
	add("Body", BODY, { 0, BODY[2] / 2 + 0.05, 0 }, X, Y, SKIN)
	local lit = math.clamp(glow or 0, 0, 1)
	local bright = settings.GlowColor
	add("Glow", INSIDE, { 0, INSIDE_HIGH, 0 }, X, Y, {
		DARK[1] + (bright[1] - DARK[1]) * lit,
		DARK[2] + (bright[2] - DARK[2]) * lit,
		DARK[3] + (bright[3] - DARK[3]) * lit,
	}, glow or 0)
	local half = FLAP[2] / 2 - HINGE_IN
	for k = 1, 4 do
		local around = (k - 0.5) * math.pi / 2
		local ox, oz = math.cos(around), math.sin(around)
		local share = if flaps then flaps[k] else 0
		local out = math.rad(-settings.Closed + (settings.Closed + settings.Opened) * share) -- how far it leans out from upright
		local dx, dy, dz = ox * math.sin(out), math.cos(out), oz * math.sin(out)
		add(
			"Flap" .. k,
			FLAP,
			{ ox * HINGE_OUT + dx * half, HINGE_HIGH + dy * half, oz * HINGE_OUT + dz * half },
			{ -oz, 0, ox },
			{ dx, dy, dz },
			PETAL
		)
	end
	return parts
end

-- How far the parts get from the egg's middle sideways, and how high.
local WAYS = 32 -- ways round that are tried; between two of them it is under a two hundredth more
local function ends(parts: { Part }, egg: Egg): (number, number)
	local reach, high = 0, 0
	for _, p in parts do
		local r, u = p.Right, p.Up
		local back = { r[2] * u[3] - r[3] * u[2], r[3] * u[1] - r[1] * u[3], r[1] * u[2] - r[2] * u[1] }
		local axes = { r, u, back }
		local tall = 0
		for n, axis in axes do
			tall += (p.Size[n] / 2 * axis[2]) ^ 2
		end
		high = math.max(high, p.At[2] - egg.y + math.sqrt(tall))
		local cx, cz = p.At[1] - egg.x, p.At[3] - egg.z
		for way = 1, WAYS do
			local nx, nz = math.cos(way / WAYS * 2 * math.pi), math.sin(way / WAYS * 2 * math.pi)
			local wide = 0
			for n, axis in axes do
				wide += (p.Size[n] / 2 * (axis[1] * nx + axis[3] * nz)) ^ 2
			end
			reach = math.max(reach, cx * nx + cz * nz + math.sqrt(wide))
		end
	end
	return reach * 1.005, high
end

local OPEN = table.freeze({ 1, 1, 1, 1 })

local function most(settings: any, egg: Egg): (number, number)
	-- Fully open, and shut but rocked as far over as it shivers.
	local rock = math.rad(settings.Shiver)
	local reach, high = ends(EggModel.Parts(settings, egg, OPEN), egg)
	local shut, top = ends(EggModel.Parts(settings, egg, nil, rock * math.cos(egg.leanTo), rock * math.sin(egg.leanTo)), egg)
	return math.max(reach, shut), math.max(high, top)
end

function EggModel.Reach(settings: any, egg: Egg): number
	local reach = most(settings, egg)
	return reach
end

function EggModel.High(settings: any, egg: Egg): number
	local _, high = most(settings, egg)
	return high
end

return EggModel
