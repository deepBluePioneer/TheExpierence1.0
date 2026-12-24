--!strict
--[[
	LooseWay (server): makes a walking way less perfect. Pathfinding gives the
	shortest one: straight lines, tight round every corner. Nothing alive walks
	like that, and it is easy to foresee.

	  Bend(points, stray, room, floorAt)   the same way, drifting to either side and
	                                       swinging wide round corners

	stray = { Off, Length, Wobble, Corner, Seed, Straight }: studs it drifts at most, over about how many
	studs, how many it wobbles on top of that, three times as quickly, how far to the outside of a right-angled corner, and which of the endless
	drifts it is. That comes from where it is (math.noise) and not from chance, so a way
	asked for again on the go goes on as before; another Seed is another way.
	Straight: studs at the end that it leaves as they are.
	Only level floor is bent, never climbs or stairs, and only as far as the body has
	room and floor all the way. Both ends stay where they are.
	A room is CeilingWay's: { Offset, Radius, Params }.
]]

local Workspace = game:GetService("Workspace")

local CeilingWay = require(script.Parent.CeilingWay)

local UP = Vector3.yAxis
local STEP = 4 -- studs between two points of a bent way
local ENDS = 10 -- studs over which it comes off its start and back to its goal
local BEND = 3 -- points to either side that make up a corner
local LEVEL = 0.6 -- studs: more up or down than this is no level floor
local SPARE = 0.3 -- studs its body keeps clear of everything
local ROUNDS = 5 -- times it takes back what doesn't fit

type Point = { Position: Vector3, Normal: Vector3 }
export type Stray = { Off: number, Length: number, Wobble: number, Corner: number, Seed: number, Straight: number? }

local LooseWay = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

-- Points STEP apart along a way, its last one too; and its length.
local function spread(way: { Vector3 }): ({ Vector3 }, number)
	local points, length, due = { way[1] }, 0, STEP
	for i = 2, #way do
		local from, leg = way[i - 1], way[i] - way[i - 1]
		local long = leg.Magnitude
		while length + long >= due do
			table.insert(points, from + leg * ((due - length) / math.max(long, 1e-3)))
			due += STEP
		end
		length += long
	end
	if (points[#points] - way[#way]).Magnitude > STEP / 2 or #points == 1 then
		table.insert(points, way[#way])
	else
		points[#points] = way[#way]
	end
	return points, length
end

local function bent(way: { Vector3 }, stray: Stray, room: CeilingWay.Room, floorAt: (Vector3) -> Vector3?): { Vector3 }
	local points, length = spread(way)
	local count = #points
	if count < 5 then
		return way
	end
	local most = stray.Off + stray.Wobble + stray.Corner
	local sides, offs, left, right = {}, {}, {}, {}
	for i, point in points do
		local ahead = flat(points[math.min(i + 1, count)] - points[math.max(i - 1, 1)])
		local side = if ahead.Magnitude > 1e-3 then UP:Cross(ahead.Unit) else Vector3.zero
		sides[i], offs[i], left[i], right[i] = side, 0, 0, 0
		if i == 1 or i == count or side.Magnitude < 0.5 then
			continue
		end
		if math.max(math.abs(points[i + 1].Y - point.Y), math.abs(points[i - 1].Y - point.Y)) > 0.2 then
			continue -- stairs
		end
		-- How much room there is on either side.
		local middle = point + UP * room.Offset
		for sign = -1, 1, 2 do
			local hit = Workspace:Raycast(middle, side * sign * (most + room.Radius), room.Params)
			local free = if hit then math.max((hit.Position - middle).Magnitude - room.Radius - SPARE, 0) else most
			if sign > 0 then
				left[i] = free
			else
				right[i] = free
			end
		end
		local drift = math.clamp(math.noise(point.X / stray.Length, point.Z / stray.Length, stray.Seed) * 2.2, -1, 1)
		local quick = stray.Length / 3
		local wobble = math.clamp(math.noise(point.Z / quick, point.X / quick, stray.Seed + 50) * 2.2, -1, 1)
		local off = drift * stray.Off + wobble * stray.Wobble
		-- A corner: out from it, now more and now less.
		local before = flat(point - points[math.max(i - BEND, 1)])
		local after = flat(points[math.min(i + BEND, count)] - point)
		if before.Magnitude > 1 and after.Magnitude > 1 then
			local turn = math.atan2(before:Cross(after).Y, before:Dot(after)) -- to the left: more than 0
			local wide = 0.7 + 0.3 * math.clamp(math.noise(point.Z / 60, stray.Seed, point.X / 60) * 2.2, -1, 1)
			off -= math.clamp(turn / (math.pi / 2), -1, 1) * wide * stray.Corner
		end
		local s = (i - 1) * STEP
		offs[i] = off * math.clamp(math.min(s, length - s - (stray.Straight or 0)) / ENDS, 0, 1)
	end
	-- Evened out, within the room there is.
	for _ = 1, 2 do
		local last = 0
		for i = 2, count - 1 do
			local own = offs[i]
			offs[i] = math.clamp((last + own * 2 + offs[i + 1]) / 4, -right[i], left[i])
			last = own
		end
	end

	-- Does its body fit there, and halfway to the next? Where it doesn't, less.
	local function fits(at: Vector3, height: number): boolean
		local floor = floorAt(at + UP * 3)
		return floor ~= nil
			and math.abs(floor.Y - height) < LEVEL
			and CeilingWay.Clear(floor + UP * (room.Offset + 0.2), {
				Offset = room.Offset,
				Radius = room.Radius + SPARE,
				Params = room.Params,
			})
	end
	local again = table.create(count, true)
	for round = 1, ROUNDS do
		local bad = {}
		for i = 1, count - 1 do
			if not again[i] or offs[i] == 0 and offs[i + 1] == 0 then
				continue
			end
			local a, b = points[i] + sides[i] * offs[i], points[i + 1] + sides[i + 1] * offs[i + 1]
			if offs[i] ~= 0 and not fits(a, points[i].Y) then
				bad[i] = true
			end
			if not fits((a + b) / 2, (points[i].Y + points[i + 1].Y) / 2) then
				bad[i], bad[i + 1] = true, true
			end
		end
		again = table.create(count, false)
		if next(bad) == nil then
			for i, point in points do
				points[i] = point + sides[i] * offs[i]
			end
			return points
		end
		for i in bad do
			offs[i] = if round >= ROUNDS - 1 or math.abs(offs[i]) < 1 then 0 else offs[i] / 2
			again[i] = true
			if i > 1 then
				again[i - 1] = true
			end
		end
	end
	return way
end

function LooseWay.Bend(points: { Point }, stray: Stray, room: CeilingWay.Room, floorAt: (Vector3) -> Vector3?): { Point }
	local all: { Point } = {}
	local run: { Vector3 } = {}
	local function done()
		if #run > 0 then
			for _, position in if #run > 1 then bent(run, stray, room, floorAt) else run do
				table.insert(all, { Position = position, Normal = UP })
			end
			run = {}
		end
	end
	for _, point in points do
		if point.Normal.Y > 0.999 then
			table.insert(run, point.Position)
		else
			done()
			table.insert(all, point)
		end
	end
	done()
	return all
end

return LooseWay
