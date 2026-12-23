--!strict
--[[
	CeilingWay (server): ways along ceilings, made from ways on the floor. There
	is no navigation mesh up there, but whoever can walk somewhere can mostly also
	go along over it: a floor way is lifted up to what is above it.

	  Over(floor, across, room)      the ceiling over a spot, if it can hold on there
	  Way(floors, room)              surface points (as ClimbRoutes') along the ceiling over
	                                 a floor way, and whether they go all the way

	Where the ceiling steps down (over a doorway) the way goes down the wall, under
	the head of the door and up again. What hangs from the ceiling (lamps, cords,
	models: whatever is under something tagged Hanging) is no obstacle: the ball
	passes through it. The way ends where there is no ceiling, or only glass.
	A room is { Offset, Radius, Params }: how far the ball's middle is from what it is
	on, its radius, and what rays leave out.
]]

local Workspace = game:GetService("Workspace")

local UP = Vector3.yAxis
local DOWN = -Vector3.yAxis
local HEAD = 3 -- studs over the floor from which it looks up
local HIGHEST = 60
local BESIDE = 1.5 -- studs to both sides where the ceiling must be as high: a lamp is no ceiling
local STEP = 2 -- studs: ceilings this much apart in height from one stud to the next have a wall between them
local LONGEST = 100 -- studs of a way at once
local LOWER = 3 -- studs it hangs lower at most by a wall, where the ceiling comes down towards it
local SMALL = 6 -- studs of the way that a gap in the ceiling may take up

export type Room = { Offset: number, Radius: number, Params: RaycastParams }
type Point = { Position: Vector3, Normal: Vector3 }
type Sample = { Floor: Vector3, Along: Vector3, Across: Vector3, Height: number? }

local CeilingWay = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function at(v: Vector3, height: number): Vector3
	return Vector3.new(v.X, height, v.Z)
end

-- Room for the ball with its middle here?
function CeilingWay.Clear(middle: Vector3, room: Room): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = room.Params.FilterDescendantsInstances
	for _, part in Workspace:GetPartBoundsInRadius(middle, room.Radius, params) do
		if part.CanCollide then
			return false
		end
	end
	return true
end

function CeilingWay.Over(floor: Vector3, across: Vector3?, room: Room): Vector3?
	local from = floor + UP * HEAD
	local hit = Workspace:Raycast(from, UP * HIGHEST, room.Params)
	if hit == nil or hit.Normal.Y > -0.6 or hit.Instance.Material == Enum.Material.Glass then
		return nil
	end
	if hit.Position.Y - floor.Y < room.Offset * 2 then
		return nil
	end
	if across then
		for _, side in { BESIDE, -BESIDE } do
			local other = Workspace:Raycast(from + across * side, UP * HIGHEST, room.Params)
			if other == nil or math.abs(other.Position.Y - hit.Position.Y) > STEP then
				return nil
			end
		end
	end
	return hit.Position
end

-- A stud apart along the floor way.
local function sampled(floors: { Vector3 }): ({ Sample }, boolean)
	local samples: { Sample } = {}
	local left, whole = 0, true
	for i = 1, #floors - 1 do
		local a, b = floors[i], floors[i + 1]
		local way = flat(b - a)
		local long = way.Magnitude
		if long < 1e-3 then
			continue
		end
		local along = way / long
		local s = left
		while s < long do
			if #samples >= LONGEST then
				return samples, false
			end
			table.insert(samples, {
				Floor = a:Lerp(b, s / long),
				Along = along,
				Across = along:Cross(UP),
				Height = nil,
			})
			s += 1
		end
		left = s - long
	end
	return samples, whole
end

function CeilingWay.Way(floors: { Vector3 }, room: Room): ({ Point }, boolean)
	local samples, whole = sampled(floors)
	local offset = room.Offset
	local reach = math.ceil(offset) + 1

	for _, sample in samples do
		local over = CeilingWay.Over(sample.Floor, sample.Across, room)
		sample.Height = if over then over.Y else nil
	end
	-- A small gap (a pane of glass, an edge): straight on over it, if the ceiling goes on behind it.
	local held = 0 -- the last sample with a ceiling
	for k, sample in samples do
		if sample.Height then
			local before = if held > 0 then samples[held].Height else nil
			if before and k - held > 1 and k - held <= SMALL and math.abs(before - sample.Height) <= STEP then
				for n = held + 1, k - 1 do
					local over = CeilingWay.Over(samples[n].Floor, nil, room)
					local across = before + (sample.Height - before) * (n - held) / (k - held)
					samples[n].Height = if over and across - over.Y > STEP then over.Y else across -- a header, met at a slant
				end
			end
			held = k
		end
	end
	local function steps(k: number): boolean -- is there a wall between k - 1 and k?
		local a, b = samples[k - 1], samples[k]
		return a ~= nil and b ~= nil and a.Height ~= nil and b.Height ~= nil and math.abs(b.Height - a.Height) > STEP
	end
	-- A high stretch between two low ones, too short to go up into: straight on under it.
	local first = nil
	for k = 2, #samples do
		if not steps(k) then
			continue
		end
		local before, now = samples[k - 1].Height :: number, samples[k].Height :: number
		if now > before then
			first = k
		elseif first and k - first < offset * 2 + 2 then
			local under = math.min(samples[first - 1].Height :: number, now)
			for n = first, k - 1 do
				samples[n].Height = under
			end
			first = nil
		end
	end

	-- Nor onto a ledge between two steps the same way, if it is too narrow: both as one step, over the outer wall.
	local changed = true
	while changed do
		changed = false
		local before = nil
		for k = 2, #samples do
			if not steps(k) then
				continue
			end
			local down = (samples[k].Height :: number) < (samples[k - 1].Height :: number)
			if before and k - before.At < offset + 1 and before.Down == down then
				local low = if down then samples[k].Height else samples[before.At - 1].Height
				for n = before.At, k - 1 do
					samples[n].Height = low
				end
				changed = true
				break
			end
			before = { At = k, Down = down }
		end
	end

	-- By a step it goes over the wall there. It does not end half way over one.
	local nearStep: { [number]: boolean } = {}
	for k = 2, #samples do
		if steps(k) then
			for n = k - reach, k + reach do
				nearStep[n] = true
			end
		end
	end
	local last = 0
	while last < #samples and samples[last + 1].Height do
		last += 1
	end
	whole = whole and last == #samples
	while last > 0 and nearStep[last] and not whole do
		last -= 1
	end
	-- Nor right beside one: it has to have room where it stops.
	local spare = reach
	while last > 1 and spare > 0 do
		local sample = samples[last]
		if CeilingWay.Clear(at(sample.Floor, (sample.Height :: number) - offset), room) then
			break
		end
		last -= 1
		spare -= 1
	end

	local points: { Point } = {}
	local function add(position: Vector3, normal: Vector3)
		table.insert(points, { Position = position, Normal = normal })
	end
	-- The wall of each step, wherever it is met at a slant too: a spot on it, and the way out from it. On the
	-- high side it leaves the ceiling (or is back on it) as far from that wall as the ball is big.
	local faces: { [number]: { Spot: Vector3, Out: Vector3 } } = {}
	local corner: { [number]: boolean } = {}
	for n = 2, last do
		if not steps(n) then
			continue
		end
		local before, now = samples[n - 1].Height :: number, samples[n].Height :: number
		local down = now < before
		local high = if down then samples[n - 1] else samples[n]
		local out = if down then -high.Along else high.Along
		local along, start = out, high.Floor + out * offset
		local spot = samples[n - 1].Floor:Lerp(samples[n].Floor, 0.5)
		local least = math.huge
		-- Low and high on it: whichever stands out further.
		local low, tall = math.min(before, now), math.abs(now - before)
		local function look(from: Vector3, way: Vector3)
			for _, height in { low + math.min(1, tall / 2), low + math.max(tall - 1, tall / 2) } do
				local hit = Workspace:Raycast(at(from, height), way * (offset + 2.5), room.Params)
				-- (Turned towards it: not the end of a step in the ceiling.)
				if hit and math.abs(hit.Normal.Y) < 0.3 and hit.Normal:Dot(way) < -0.5 and hit.Distance < least then
					spot, out, least = hit.Position, flat(hit.Normal).Unit, hit.Distance
				end
			end
		end
		look(start, -along)
		if least == math.huge then
			-- Met almost along it: it is to one side.
			look(high.Floor, high.Across)
			look(high.Floor, -high.Across)
		end
		faces[n] = { Spot = spot, Out = out }
		local nearest = if down then n - 1 else n
		for back = 0, reach * 3 do
			local m = if down then nearest - back else nearest + back
			local sample = samples[m]
			if sample == nil or flat(sample.Floor - spot):Dot(out) >= offset then
				break
			end
			corner[m] = true
		end
	end
	-- How much lower than its top the ball is, this far to one side of that.
	local function under(aside: number): number
		return offset - math.sqrt(math.max(offset * offset - aside * aside, 0))
	end
	-- As high as it goes at a sample, under what is before, behind and beside it: on a slope, a bit lower.
	local function fits(n: number): number
		local sample = samples[n]
		local height = sample.Height :: number
		for _, way in { -1, 1 } do
			for m = n + way, n + way * reach, way do
				if m < 1 or m > last or steps(math.max(m, m - way)) then
					break -- a wall, no slope
				end
				height = math.min(height, (samples[m].Height :: number) + under(m - n))
			end
		end
		for _, side in { -3, 3 } do
			local over = CeilingWay.Over(sample.Floor + sample.Across * side, nil, room)
			if over and (sample.Height :: number) - over.Y <= STEP * math.abs(side) then
				height = math.min(height, over.Y + under(side))
			end
		end
		return height
	end
	local sinceLast = math.huge
	for n = 1, last do
		local sample = samples[n]
		if steps(n) then
			local before, now = samples[n - 1].Height :: number, sample.Height :: number
			local down = now < before
			local high, low = math.max(before, now), math.min(before, now)
			-- On the high side, only as high as it fits once it is clear of the wall.
			local clear = if down then n - 1 else n
			while corner[clear] and clear > 1 and clear < last do
				clear += if down then -1 else 1
			end
			high = math.max(math.min(high, fits(clear)), low)
			local face, out = faces[n].Spot, faces[n].Out
			for lower = 0, math.min(LOWER, high - low), 0.5 do
				if CeilingWay.Clear(at(face + out * offset, high - lower - offset), room) then
					high -= lower
					break
				end
			end
			local wall = {}
			local y = high - offset
			while y > low + 0.5 do
				table.insert(wall, y)
				y -= 2.4
			end
			table.insert(wall, low)
			if down then
				add(at(face + out * offset, high), DOWN)
				for _, height in wall do
					add(at(face, height), out)
				end
				add(at(face, low), DOWN)
			else
				add(at(face, low), DOWN)
				for m = #wall, 1, -1 do
					add(at(face, wall[m]), out)
				end
				add(at(face + out * offset, high), DOWN)
			end
			sinceLast = 0
		end
		sinceLast += 1
		if not corner[n] and (sinceLast >= 3 or n == last or n == 1) then
			add(at(sample.Floor, fits(n)), DOWN)
			sinceLast = 0
		end
	end
	return points, whole
end

return CeilingWay
