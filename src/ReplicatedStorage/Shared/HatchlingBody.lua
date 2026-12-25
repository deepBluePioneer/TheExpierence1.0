--!strict
--[[
	HatchlingBody: the Hatchling's six legs and its parts, as plain maths over
	HatchlingConfig's numbers. Where its body is comes from HatchlingMind (the
	game's server); this plants its feet under it and bends its legs to them (IK),
	on each client and in the level viewer (tools/level-viewer), so both show
	the same creature. A stand-in of plain parts, to be swapped for a model.

	A foot stays where it stands until the body has moved Stride on from it, or
	its leg is at full stretch; then it steps, in StepTime, to where it should
	be Lead seconds from now. A leg never steps while the one across from it or
	the ones beside it do, unless it is at full stretch. Climbing out of its
	egg, its legs unfold a pair at a time: each hooks the egg's rim, then steps
	down to the floor.

	The rules a foot that stands keeps:
	  - on the floor (but on the rim of its own egg, while it climbs out);
	  - FootKeep clear of what stops a walker at every egg;
	  - nearer its body's middle than HatchlingMind keeps that from the walls, so never in a wall;
	  - within reach of its hip, so no leg is drawn stretched or cut short.

	  Names                                 its parts' names, in the order Parts gives them
	  New() -> Legs
	  Step(settings, legs, pose, eggs, dt) -> number   moves its feet on; gives how many landed
	      pose: { X, Y, Z (its middle), Face (radians), Phase, Floor, Egg = { x, y, z, size, high } (its own) }
	      eggs: { { x, z, solid } }, the eggs about
	  Parts(settings, legs, pose) -> { Part }   where each part is now (none while it is in its egg)
	      A Part: Name, Shape ("Ball": an ellipsoid as big as Size; "Rod": a round bar along Up),
	      Size, At, Right and Up (its X and Y axes; Z is Right x Up), Color, Glow (its eyes only)
	  Reach(settings) -> number             studs from a hip to as far as its foot gets
]]

export type Foot = {
	X: number,
	Y: number,
	Z: number,
	FromX: number,
	FromY: number,
	FromZ: number,
	ToX: number,
	ToY: number,
	ToZ: number,
	T: number, -- 0 to 1 through a step; -1 when it stands
	Time: number, -- seconds this step takes
	On: string, -- "tuck" (folded under it), "rim" (of its egg) or "floor"
	Grow: number, -- 0 folded to 1 full length
}
export type Legs = { Feet: { Foot }, Fresh: boolean, LastX: number, LastZ: number, VX: number, VZ: number }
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

local LEGS = 6
local ANGLES = { 35, 90, 145 } -- degrees from where it faces: front, middle and back pair
local HOOK = { 0, 0.15, 0.4 } -- how far up out of its egg it is as each pair hooks the rim
local DOWN = { 0.6, 0.8, 0.97 } -- and as each steps down to the floor
local HIP_OUT, HIP_LOW = 0.42, 0.12 -- of its head's width: where a leg starts
local RIM_OUT, RIM_HIGH = 0.8, 2.15 -- studs at egg size 1: where a foot hooks the rim
local FOLDED = 0.25 -- of its length a folded leg has
local CLIMB_TIME = 0.45 -- seconds a step takes while it climbs out
local STRETCH = 0.96 -- of its reach a step may use
local WALL = 0.3 -- studs a foot stays nearer its middle than WallKeep
local ABOUT = 8 -- studs round it the eggs that matter stand in
local LEAD_MOST = 2.4 -- studs ahead of where it would stand a foot steps to, at most

local Body = {}

local names = { "Head", "EyeL", "EyeR" }
for k = 1, LEGS do
	table.insert(names, "Upper" .. k)
end
for k = 1, LEGS do
	table.insert(names, "Lower" .. k)
end
Body.Names = table.freeze(names)

local function smooth(v: number): number
	local t = math.clamp(v, 0, 1)
	return t * t * (3 - 2 * t)
end

function Body.New(): Legs
	local feet: { Foot } = {}
	for _ = 1, LEGS do
		table.insert(feet, {
			X = 0,
			Y = 0,
			Z = 0,
			FromX = 0,
			FromY = 0,
			FromZ = 0,
			ToX = 0,
			ToY = 0,
			ToZ = 0,
			T = -1,
			Time = 0.1,
			On = "tuck",
			Grow = 0,
		})
	end
	return { Feet = feet, Fresh = true, LastX = 0, LastZ = 0, VX = 0, VZ = 0 }
end

function Body.Reach(settings: any): number
	return settings.Upper + settings.Lower
end

-- Which way leg k points, in the world: odd ones to its left, even ones to its right.
local function outOf(pose: any, k: number): (number, number)
	local pair = math.floor((k - 1) / 2)
	local a = pose.Face + (if k % 2 == 1 then 1 else -1) * math.rad(ANGLES[pair + 1])
	return math.cos(a), math.sin(a)
end

local function hipOf(settings: any, pose: any, k: number): (number, number, number)
	local ox, oz = outOf(pose, k)
	local out = settings.Head * HIP_OUT
	return pose.X + ox * out, pose.Y - settings.Head * HIP_LOW, pose.Z + oz * out
end

-- How far up out of its egg it is, 0 to 1 (HatchlingMind raises it).
local function risen(settings: any, pose: any): number
	local egg = pose.Egg
	local low = egg.y + egg.high * 0.5
	local top = egg.y + egg.high + settings.Clear + settings.Head / 2
	return math.clamp((pose.Y - low) / math.max(top - low, 0.01), 0, 1)
end

-- A place for a foot on the floor, at x, z or as near it as one is.
local function place(settings: any, about: { any }, pose: any, hx: number, hy: number, hz: number, x: number, z: number): (number?, number?)
	local keep, reach = settings.FootKeep, Body.Reach(settings) * STRETCH
	local wide = settings.WallKeep - WALL
	local function good(px: number, pz: number): boolean
		if (px - pose.X) ^ 2 + (pz - pose.Z) ^ 2 > wide * wide then
			return false
		end
		if (px - hx) ^ 2 + (pose.Floor - hy) ^ 2 + (pz - hz) ^ 2 > reach * reach then
			return false
		end
		for _, egg in about do
			local least = egg.solid + keep
			if (px - egg.x) ^ 2 + (pz - egg.z) ^ 2 < least * least then
				return false
			end
		end
		return true
	end
	if good(x, z) then
		return x, z
	end
	for ring = 1, 8 do
		for n = 1, 8 do
			local a = (n + ring * 0.5) * math.pi / 4
			local px, pz = x + ring * 0.4 * math.cos(a), z + ring * 0.4 * math.sin(a)
			if good(px, pz) then
				return px, pz
			end
		end
	end
	return nil, nil
end

function Body.Step(settings: any, legs: Legs, pose: any, eggs: { any }, dt: number): number
	if pose.Phase == "Inside" then
		legs.Fresh = true
		return 0
	end
	local feet = legs.Feet
	local hatching = pose.Phase == "Hatching"
	if legs.Fresh then
		legs.LastX, legs.LastZ, legs.VX, legs.VZ = pose.X, pose.Z, 0, 0
	elseif dt > 0 then
		local blend = 1 - math.exp(-12 * dt)
		legs.VX += ((pose.X - legs.LastX) / dt - legs.VX) * blend
		legs.VZ += ((pose.Z - legs.LastZ) / dt - legs.VZ) * blend
		legs.LastX, legs.LastZ = pose.X, pose.Z
	end
	local speed = math.sqrt(legs.VX * legs.VX + legs.VZ * legs.VZ)
	local rise = if hatching then risen(settings, pose) else 1
	local egg = pose.Egg

	-- The eggs near enough to matter, found once.
	local about: { any }? = nil
	local function near(): { any }
		if not about then
			local list = {}
			for _, e in eggs do
				if (e.x - pose.X) ^ 2 + (e.z - pose.Z) ^ 2 < ABOUT * ABOUT then
					table.insert(list, e)
				end
			end
			about = list
		end
		return about :: { any }
	end

	local reach = Body.Reach(settings)
	local stepTime = math.clamp(0.6 * settings.Stride / math.max(speed, 0.01), 0.05, settings.StepTime) -- quicker steps the faster it goes
	local landed = 0
	for k, foot in feet do
		local pair = math.floor((k - 1) / 2)
		local ox, oz = outOf(pose, k)
		local hx, hy, hz = hipOf(settings, pose, k)
		if legs.Fresh then -- folded under it, until the lines below say otherwise
			foot.X, foot.Y, foot.Z = hx + ox * 0.15, hy - 0.3, hz + oz * 0.15
			foot.T, foot.On, foot.Grow = -1, "tuck", 0
		end
		local want = "floor"
		if hatching and rise < HOOK[pair + 1] then
			want = "tuck"
		elseif hatching and rise < DOWN[pair + 1] then
			want = "rim"
		end

		if want == "tuck" then -- folded under it, in its egg
			foot.X, foot.Y, foot.Z = hx + ox * 0.15, hy - 0.3, hz + oz * 0.15
			foot.T, foot.On, foot.Grow = -1, "tuck", 0
			continue
		end
		if legs.Fresh and not hatching then -- first seen already out: on its feet
			local px, pz = place(settings, near(), pose, hx, hy, hz, pose.X + ox * settings.Spread, pose.Z + oz * settings.Spread)
			foot.X, foot.Y, foot.Z = px or pose.X + ox * settings.Spread, pose.Floor, pz or pose.Z + oz * settings.Spread
			foot.T, foot.On, foot.Grow = -1, "floor", 1
			continue
		end

		if foot.T >= 0 then -- in a step
			foot.T += dt / math.max(foot.Time, 0.01)
			local t = math.min(1, foot.T)
			local e = smooth(t)
			foot.X = foot.FromX + (foot.ToX - foot.FromX) * e
			foot.Y = foot.FromY + (foot.ToY - foot.FromY) * e + math.sin(math.pi * t) * settings.Lift
			foot.Z = foot.FromZ + (foot.ToZ - foot.FromZ) * e
			foot.Grow = math.max(foot.Grow, e)
			if t < 1 then
				continue
			end
			foot.X, foot.Y, foot.Z = foot.ToX, foot.ToY, foot.ToZ
			foot.T, foot.Grow = -1, 1
			landed += 1 -- and, when its body has run on meanwhile, straight into the next step (below)
		end

		-- It stands: does it have to step?
		local tx, ty, tz
		if want == "rim" then
			tx, ty, tz = egg.x + ox * RIM_OUT * egg.size, egg.y + RIM_HIGH * egg.size, egg.z + oz * RIM_OUT * egg.size
		else
			-- Where it should stand when it lands, and Lead on; never further out than a foot may stand.
			local ahead = math.min(LEAD_MOST, (stepTime + settings.Lead) * speed) / math.max(speed, 0.01)
			local wx, wz = ox * settings.Spread + legs.VX * ahead, oz * settings.Spread + legs.VZ * ahead
			local out = math.sqrt(wx * wx + wz * wz)
			local most = settings.WallKeep - WALL - 0.05
			if out > most then
				wx, wz = wx / out * most, wz / out * most
			end
			tx, ty, tz = pose.X + wx, pose.Floor, pose.Z + wz
		end
		local stretched = (foot.X - hx) ^ 2 + (foot.Y - hy) ^ 2 + (foot.Z - hz) ^ 2 > (reach * 0.985) ^ 2
		local turned = foot.On ~= want
		local off = math.sqrt((foot.X - tx) ^ 2 + (foot.Z - tz) ^ 2)
		if not (turned or stretched) then
			if off <= settings.Stride then
				continue
			end
			-- Not while the leg across or one beside it is in the air.
			local busy = false
			local across = if k % 2 == 1 then k + 1 else k - 1
			for _, other in { across, k - 2, k + 2 } do
				local beside = feet[other]
				if beside and beside.T >= 0 then
					busy = true
				end
			end
			if busy then
				continue
			end
		end
		if want == "floor" then
			local px, pz = place(settings, near(), pose, hx, hy, hz, tx, tz)
			if not px then
				continue
			end
			tx, tz = px :: number, pz :: number
			if not (turned or stretched) and (foot.X - tx) ^ 2 + (foot.Z - tz) ^ 2 < 0.04 then
				continue -- nowhere better than where it stands
			end
		end
		foot.FromX, foot.FromY, foot.FromZ = foot.X, foot.Y, foot.Z
		foot.ToX, foot.ToY, foot.ToZ = tx, ty, tz
		foot.T, foot.On = 0, want
		foot.Time = if hatching then CLIMB_TIME else stepTime
	end
	legs.Fresh = false
	return landed
end

function Body.Parts(settings: any, legs: Legs, pose: any): { Part }
	local parts: { Part } = {}
	if pose.Phase == "Inside" or legs.Fresh then
		return parts
	end
	local head = settings.Head
	local c, s = math.cos(pose.Face), math.sin(pose.Face)
	local right = { -s, 0, c } -- so that it looks along -Z, as Roblox parts do
	table.insert(parts, {
		Name = "Head",
		Shape = "Ball",
		Size = { head, head * 0.95, head },
		At = { pose.X, pose.Y, pose.Z },
		Right = right,
		Up = { 0, 1, 0 },
		Color = settings.Skin,
	})
	for n, side in { 1, -1 } do
		table.insert(parts, {
			Name = if n == 1 then "EyeL" else "EyeR",
			Shape = "Ball",
			Size = { head * 0.2, head * 0.2, head * 0.2 },
			At = { pose.X + c * head * 0.4 - s * side * head * 0.2, pose.Y + head * 0.08, pose.Z + s * head * 0.4 + c * side * head * 0.2 },
			Right = right,
			Up = { 0, 1, 0 },
			Color = settings.Eye,
			Glow = 1,
		})
	end

	local uppers: { Part }, lowers: { Part } = {}, {}
	local function rod(list: { Part }, name: string, ax: number, ay: number, az: number, bx: number, by: number, bz: number, thick: number)
		local dx, dy, dz = bx - ax, by - ay, bz - az
		local long = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 1e-4)
		dx, dy, dz = dx / long, dy / long, dz / long
		-- Any way across it.
		local rx, ry, rz = dz, 0, -dx
		local wide = math.sqrt(rx * rx + rz * rz)
		if wide < 1e-3 then
			rx, ry, rz, wide = 1, 0, 0, 1
		end
		table.insert(list, {
			Name = name,
			Shape = "Rod",
			Size = { thick, long, thick },
			At = { (ax + bx) / 2, (ay + by) / 2, (az + bz) / 2 },
			Right = { rx / wide, ry, rz / wide },
			Up = { dx, dy, dz },
			Color = settings.Limb,
		})
	end
	for k, foot in legs.Feet do
		local ox, oz = outOf(pose, k)
		local hx, hy, hz = hipOf(settings, pose, k)
		local grown = FOLDED + (1 - FOLDED) * foot.Grow
		local upper, lower = settings.Upper * grown, settings.Lower * grown
		local fx, fy, fz = foot.X - hx, foot.Y - hy, foot.Z - hz
		local far = math.sqrt(fx * fx + fy * fy + fz * fz)
		if far < 1e-4 then
			fx, fy, fz, far = 0, -1, 0, 1
		end
		fx, fy, fz = fx / far, fy / far, fz / far
		local span = math.clamp(far, math.abs(upper - lower) + 0.02, upper + lower - 0.001)
		-- The knee bends upwards; outwards when the leg hangs straight down.
		local bx, by, bz = -fy * fx, 1 - fy * fy, -fy * fz
		local bent = math.sqrt(bx * bx + by * by + bz * bz)
		if bent < 0.05 then
			bx, by, bz, bent = ox, 0, oz, 1
		end
		local along = (upper * upper - lower * lower + span * span) / (2 * span)
		local up = math.sqrt(math.max(0, upper * upper - along * along)) / bent
		local kx, ky, kz = hx + fx * along + bx * up, hy + fy * along + by * up, hz + fz * along + bz * up
		rod(uppers, "Upper" .. k, hx, hy, hz, kx, ky, kz, settings.Thick)
		rod(lowers, "Lower" .. k, kx, ky, kz, hx + fx * span, hy + fy * span, hz + fz * span, settings.Thick * 0.8)
	end
	for _, part in uppers do
		table.insert(parts, part)
	end
	for _, part in lowers do
		table.insert(parts, part)
	end
	return parts
end

return Body
