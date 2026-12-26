--!strict
--!native
--[[
	SwarmMind: what the Hatchlings do, as plain maths over HatchlingConfig's
	numbers and a museum's CrawlMap. The game's server runs it
	(HatchlingService) and so does the level viewer (tools/level-viewer), so both
	behave alike. It draws nothing: clients do (Components/Hatchling).

	Every egg holds a brood. Someone comes near, it bursts (EggFeel), and its
	spiders pour over the rim, down its side and out between the eggs. From then
	on each crawls the CrawlMap from patch to patch, over floors, walls and
	ceilings, in quick runs with split seconds of dead stillness:

	  Burst    out of its egg
	  Hunt     down the shortest way to whoever is nearest by way, but not quite: each likes floors, walls or
	           ceilings best, keeps a lane of its own, strays a little and avoids the crowd, so they come from
	           all sides
	  Circle   round someone it has reached, over whatever is round them
	  Leap     at their face; Grips at once at most
	  Hold     on it, crawling about and spinning a web over it, until it is shaken off or they are wrapped (WebStruggle)
	  Drop     off a ceiling or a wall beside them, or off a face, to the floor
	  Flee     from fire
	  Mill     about a shut door with somebody behind it, or where someone has hidden
	  Wander   with nobody to hunt
	  Dead     burnt: it falls, lies there a few seconds and is gone

	The rules it keeps, anywhere a museum puts eggs:
	  - it is always on a patch of the CrawlMap or on a link between two, which keep off all that hangs and stands,
	    or in the air on a way that CrawlMap.Clear found clear;
	  - no two settle on the same spot; Crowd at most make for the same patch;
	  - it goes through no shut door: the links through one are cut;
	  - never more than Most are alive. An egg that would pass that takes away those furthest from everybody and out
	    of their rooms; where there are too few of those, fewer come out of it.

	Players share one route map each (CrawlMap.Field), one for each liking, refreshed in turns, so two hundred
	spiders cost little more than twenty. It goes in steps of TICK, whatever time it is given at once, with
	numbers of its own: the same at any frame rate.

	  Swarm.New(ways, map, eggs, seed) -> Swarm        ways: the CrawlMap module; eggs: L.eggs
	  Swarm.Step(swarm, settings, eggSettings, people, dt)
	      people { id, x, y, z (their feet), hx, hy, hz (the middle of their head), lx, ly, lz? (which way they look), hidden, fire { x, y, z (nozzle),
	      dx, dy, dz (its way), reach } }: only those alive. swarm.Closed[k]: opening k is shut (whoever runs it
	      sets that). swarm.Events: what happened since the last Step, { what ("Burst", "Out", "Leap", "Hold",
	      "Burn"), x, y, z, id }, and { "Off", "Wrapped" or "Loose", x, y, z, the person's id }: one was shaken off, they are
	      stuck in web, it comes off again
	  Swarm.Web(swarm, id) -> WebStruggle.State?     how it is with somebody's face; nil: nobody hunts them
	  Swarm.Shake(swarm, settings, id, ask) -> boolean     they shook their head as that ask wants; whether it counts
	  Swarm.Look(swarm, spider) -> x, y, z, nx, ny, nz, fx, fy, fz   where it is now: on the surface, out of it, ahead
	  Swarm.Burst(swarm, nest), Swarm.Kill(swarm, settings, spider), Swarm.Clear(swarm)     for the debug window
	  Swarm.Phases    their names, in the order of the numbers they are sent as
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local WebStruggle = require(ReplicatedStorage.Source.Shared.WebStruggle)

local TICK = 1 / 20 -- seconds
local CROWD = 5 -- spiders that make for the same patch at once; for a small one, FEW
local FEW = 2
local GRAVITY = 90 -- studs a second, each second: they drop fast
local ROLL = 0.7 -- studs before and after a corner over which it turns on to the next surface
local LIFT = 0.35 -- studs from a surface at which it is in the open air
local SPARE = 0.3 -- studs its way through the air keeps from everything
local TURNS = 7 -- steps in which everyone's route maps are made anew, if they have moved
local OVER = 1.2 -- studs higher it leaps from right behind somebody, to come down over their head
local HEAD = 5 -- studs: about how high a player's head is, to tell a drop from a step

-- What a stud of floor, wall and ceiling counts for one that likes each best.
local LIKES = table.freeze({ { 1, 1.7, 2.3 }, { 2.4, 1, 1.35 }, { 3, 1.2, 1 } })
local REACHES = table.freeze({ 1.2, 2, 2.4 }) -- times Reach: a way with much it does not like in it counts for more
local EVEN = table.freeze({ 1, 1, 1 })

-- A point of a way: the bare surface, which way its mouldings push out, the normal, and the wall they are on.
type Point = { x: number, y: number, z: number, mx: number, my: number, mz: number, nx: number, ny: number, nz: number, face: number, bend: boolean }
type Flight = { x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, n0: { number }, n1: { number }, long: number, hop: number, fall: boolean, land: number? }
export type Spider = {
	Id: number, -- from 1; not given again while another could be mistaken for it
	Phase: string,
	Since: number, -- seconds in that phase
	X: number,
	Y: number,
	Z: number,
	NX: number, -- out of what it stands on
	NY: number,
	NZ: number,
	FX: number, -- ahead
	FY: number,
	FZ: number,
	Was: { number }, -- the same nine, a tick ago
	Size: number,
	Pace: number,
	Like: number, -- 1 floors, 2 walls, 3 ceilings
	Own: number, -- the same, by nature: one that has come down on somebody goes on by the floor until they are far off
	LaneA: number,
	LaneB: number,
	At: number, -- the patch it is on, or was last
	To: number, -- the one it makes for
	Who: number?, -- the person it hunts
	Haste: number, -- times its pace, as it hunts: more the further behind it is
	Way: { Point },
	Leg: number, -- which stretch of its way it is on
	Along: number, -- studs into it
	Long: number,
	Last: Point,
	Fly: Flight?,
	Run: number, -- seconds until it stands still
	Rest: number, -- seconds it still stands
	LeapAt: number, -- not before
	FleeTo: number, -- until
	Moving: boolean,
}
type Track = {
	id: number,
	person: any,
	seen: boolean,
	node: number,
	made: { number }, -- which patch each route map was made for
	doors: number, -- and at which count of doors
	fields: { { [number]: number } },
	ghost: { [number]: number }, -- as if every door were open
	ghostFor: number,
	hiddenFor: number,
	leapAt: number,
	grips: number, -- on the face, and on their way there
	web: WebStruggle.State,
	x: number,
	z: number,
	vx: number,
	vz: number,
}
export type Nest = { Egg: any, Index: number, Feel: EggFeel.State, Out: number, Brood: number }
export type Swarm = {
	Ways: any,
	Map: any,
	Nests: { Nest },
	Spiders: { Spider },
	Closed: { [number]: boolean },
	Events: { { any } },
	Clock: number,
	Left: number,
	Alive: number,
	_random: Random,
	_tracks: { Track },
	_going: { [number]: { Spider } }, -- patch -> who makes for it
	_doors: number, -- goes up by one as any door changes
	_doorsKey: string,
	_next: number,
	_turn: number,
	_shaken: { { any } }, -- events since the last Step
}

local Swarm = {}

Swarm.Tick = TICK
Swarm.Phases = table.freeze({ "Burst", "Hunt", "Circle", "Leap", "Hold", "Drop", "Flee", "Mill", "Wander", "Dead" })

function Swarm.New(ways: any, map: any, eggs: { any }, seed: number): Swarm
	local swarm: Swarm = {
		Ways = ways,
		Map = map,
		Nests = {},
		Spiders = {},
		Closed = {},
		Events = {},
		Clock = 0,
		Left = 0,
		Alive = 0,
		_random = Random.new(seed),
		_tracks = {},
		_going = {},
		_doors = 0,
		_doorsKey = "",
		_next = 1,
		_turn = 0,
		_shaken = {},
	}
	for n, egg in eggs do
		table.insert(swarm.Nests, { Egg = egg, Index = n, Feel = EggFeel.New(), Out = 0, Brood = 0 })
	end
	return swarm
end

local function unit(x: number, y: number, z: number): (number, number, number)
	local long = math.sqrt(x * x + y * y + z * z)
	if long < 1e-6 then
		return 0, 1, 0
	end
	return x / long, y / long, z / long
end

local function turnTo(spider: Spider, phase: string)
	if spider.Phase ~= phase then
		spider.Phase, spider.Since = phase, 0
	end
end

-- ---------------------------------------------------------------- Ways
-- Where a point of a way is, off its mouldings.
local function placed(swarm: Swarm, p: Point): (number, number, number)
	local out = if p.face ~= 0 then swarm.Ways.Out(swarm.Map, p.face, p.y) else 0
	return p.x + p.mx * out, p.y + p.my * out, p.z + p.mz * out
end

local function count(swarm: Swarm, node: number): number
	local list = swarm._going[node]
	return if list then #list else 0
end

local function leave(swarm: Swarm, spider: Spider)
	local list = swarm._going[spider.To]
	local n = if list then table.find(list, spider) else nil
	if list and n then
		list[n] = list[#list]
		list[#list] = nil
	end
end

local function claim(swarm: Swarm, spider: Spider, node: number)
	leave(swarm, spider)
	local list = swarm._going[node]
	if not list then
		list = {}
		swarm._going[node] = list
	end
	table.insert(list, spider)
	spider.To = node
end

-- Where on a patch it goes: about its own lane, and away from the others that make for it.
local function spot(swarm: Swarm, spider: Spider, node: number): Point
	local map, random = swarm.Map, swarm._random
	local a0, a1, b0, b1 = map.A0[node], map.A1[node], map.B0[node], map.B1[node]
	local x, y, z, a, b = map.X[node], map.Y[node], map.Z[node], map.A[node], map.B[node]
	local others = swarm._going[node]
	local bx, by, bz, best = x, y, z, -1
	for try = 1, 6 do
		local loose = if try == 1 then 0.25 else 0.4 * try
		local u = math.clamp(spider.LaneA + (random:NextNumber() * 2 - 1) * loose, -1, 1)
		local v = math.clamp(spider.LaneB + (random:NextNumber() * 2 - 1) * loose, -1, 1)
		local s = if u < 0 then -u * a0 else u * a1
		local t = if v < 0 then -v * b0 else v * b1
		local px, py, pz = x + a[1] * s + b[1] * t, y + a[2] * s + b[2] * t, z + a[3] * s + b[3] * t
		local near = math.huge
		if others then
			for _, other in others do
				if other ~= spider then
					local q = other.Last
					near = math.min(near, (q.x - px) ^ 2 + (q.y - py) ^ 2 + (q.z - pz) ^ 2)
				end
			end
		end
		if near > best then
			bx, by, bz, best = px, py, pz, near
		end
		if near > 0.8 then
			break
		end
	end
	local n = map.N[node]
	local wall = map.Kind[node] == 2
	if map.Kind[node] == 3 then
		by = swarm.Ways.Sky(map, map.Room[node], bx, bz) or by
	end
	return {
		x = bx,
		y = by,
		z = bz,
		mx = if wall then n[1] else 0,
		my = 0,
		mz = if wall then n[3] else 0,
		nx = n[1],
		ny = n[2],
		nz = n[3],
		face = map.Face[node],
		bend = false,
	}
end

local function legLong(swarm: Swarm, spider: Spider)
	local x0, y0, z0 = placed(swarm, spider.Way[spider.Leg])
	local x1, y1, z1 = placed(swarm, spider.Way[spider.Leg + 1])
	spider.Long = math.max(0.05, math.sqrt((x1 - x0) ^ 2 + (y1 - y0) ^ 2 + (z1 - z0) ^ 2))
end

-- Off along link s of the patch it is on.
local function go(swarm: Swarm, spider: Spider, s: number)
	local map = swarm.Map
	local node = map.To[s]
	local from = spider.Last
	claim(swarm, spider, node)
	local to = spot(swarm, spider, node)
	local way: { Point } = { from }
	local turn = map.Turn[s]
	if turn ~= 0 then
		local bends = map.Bends[math.abs(turn)]
		for k = 1, #bends do
			local bend = bends[if turn > 0 then k else #bends + 1 - k]
			local at, e, out, n = bend.at, bend.along, bend.out, bend.normal
			-- Along the corner, half way between where it comes from and where it goes.
			local shift = ((from.x + to.x) / 2 - at[1]) * e[1]
				+ ((from.y + to.y) / 2 - at[2]) * e[2]
				+ ((from.z + to.z) / 2 - at[3]) * e[3]
			if e[2] == 0 and map.Kind[spider.At] ~= map.Kind[node] then -- up a wall, or off it: no further than the wall is free
				local wall = if map.Kind[node] == 2 then node else spider.At
				shift = math.clamp(shift, map.A0[wall], map.A1[wall])
			else
				shift = math.clamp(shift, -1.9, 1.9)
			end
			table.insert(way, {
				x = at[1] + e[1] * shift,
				y = at[2] + e[2] * shift,
				z = at[3] + e[3] * shift,
				mx = out[1],
				my = out[2],
				mz = out[3],
				nx = n[1],
				ny = n[2],
				nz = n[3],
				face = bend.face,
				bend = true,
			})
		end
	end
	table.insert(way, to)
	spider.Way, spider.Leg, spider.Along, spider.Last = way, 1, 0, to
	legLong(swarm, spider)
end

-- Puts it where it is on its way, turned to its surface.
local function stand(swarm: Swarm, spider: Spider)
	local p, q = spider.Way[spider.Leg], spider.Way[spider.Leg + 1]
	if not q then
		p, q = spider.Last, spider.Last
	end
	local t = math.clamp(spider.Along / spider.Long, 0, 1)
	local x, y, z = p.x + (q.x - p.x) * t, p.y + (q.y - p.y) * t, p.z + (q.z - p.z) * t
	local map = swarm.Map
	local face = if p.face ~= 0 then p.face else q.face
	if face ~= 0 then
		local out = swarm.Ways.Out(map, face, y)
		x += (p.mx + (q.mx - p.mx) * t) * out
		y += (p.my + (q.my - p.my) * t) * out
		z += (p.mz + (q.mz - p.mz) * t) * out
	elseif p.ny < -0.05 and q.ny < -0.05 and not p.bend and not q.bend then -- under a roof, which may be round
		y = swarm.Ways.Sky(map, map.Room[spider.To], x, z) or swarm.Ways.Sky(map, map.Room[spider.At], x, z) or y
	end
	-- The surface of this stretch, and near a corner the corner's.
	local nx, ny, nz
	if p.bend and q.bend then
		nx, ny, nz = p.nx + q.nx, p.ny + q.ny, p.nz + q.nz
	elseif p.bend then
		nx, ny, nz = q.nx, q.ny, q.nz
	elseif q.bend then
		nx, ny, nz = p.nx, p.ny, p.nz
	else
		nx, ny, nz = p.nx + (q.nx - p.nx) * t, p.ny + (q.ny - p.ny) * t, p.nz + (q.nz - p.nz) * t
	end
	nx, ny, nz = unit(nx, ny, nz)
	local roll = math.min(ROLL, spider.Long / 2)
	if p.bend and spider.Along < roll then
		local w = 1 - spider.Along / roll
		nx, ny, nz = nx + (p.nx - nx) * w, ny + (p.ny - ny) * w, nz + (p.nz - nz) * w
	elseif q.bend and spider.Long - spider.Along < roll then
		local w = 1 - (spider.Long - spider.Along) / roll
		nx, ny, nz = nx + (q.nx - nx) * w, ny + (q.ny - ny) * w, nz + (q.nz - nz) * w
	end
	spider.X, spider.Y, spider.Z = x, y, z
	spider.NX, spider.NY, spider.NZ = unit(nx, ny, nz)
end

-- Turns it toward a way, along the surface it is on.
local function face(spider: Spider, dx: number, dy: number, dz: number, by: number)
	local off = dx * spider.NX + dy * spider.NY + dz * spider.NZ
	dx, dy, dz = dx - spider.NX * off, dy - spider.NY * off, dz - spider.NZ * off
	local long = math.sqrt(dx * dx + dy * dy + dz * dz)
	local fx, fy, fz = spider.FX, spider.FY, spider.FZ
	if long > 1e-4 then
		fx, fy, fz = fx + (dx / long - fx) * by, fy + (dy / long - fy) * by, fz + (dz / long - fz) * by
	end
	off = fx * spider.NX + fy * spider.NY + fz * spider.NZ
	fx, fy, fz = fx - spider.NX * off, fy - spider.NY * off, fz - spider.NZ * off
	long = math.sqrt(fx * fx + fy * fy + fz * fz)
	if long < 0.05 then -- straight out of the surface: any way along it
		fx, fy, fz = spider.NY, -spider.NX, 0
		if math.abs(spider.NZ) > 0.9 then
			fx, fy, fz = spider.NZ, 0, -spider.NX
		end
		long = math.max(1e-4, math.sqrt(fx * fx + fy * fy + fz * fz))
	end
	spider.FX, spider.FY, spider.FZ = fx / long, fy / long, fz / long
end

-- ---------------------------------------------------------------- Through the air
local function fly(spider: Spider, x: number, y: number, z: number, n1: { number }, long: number, hop: number, fall: boolean, land: number?)
	spider.Fly = {
		x0 = spider.X,
		y0 = spider.Y,
		z0 = spider.Z,
		x1 = x,
		y1 = y,
		z1 = z,
		n0 = { spider.NX, spider.NY, spider.NZ },
		n1 = n1,
		long = math.max(long, TICK),
		hop = hop,
		fall = fall,
		land = land,
	}
	spider.Since = 0
end

local UP = { 0, 1, 0 }

-- A floor patch under or beside a point that it can drop to through clear air, and its place there. x, y, z: from where.
local function landing(swarm: Swarm, spider: Spider, x: number, y: number, z: number): (number?, Point?)
	local map = swarm.Map
	local first = swarm.Ways.At(map, x, y - HEAD, z)
	if not first then
		return nil, nil
	end
	local function try(node: number): Point?
		if map.Kind[node] ~= 1 or map.Y[node] > y + 0.1 or count(swarm, node) >= CROWD * 2 then
			return nil
		end
		local p = spot(swarm, spider, node)
		return if swarm.Ways.Clear(map, swarm.Closed, x, y, z, p.x, p.y + LIFT, p.z, SPARE) then p else nil
	end
	local p = try(first)
	if p then
		return first, p
	end
	for s = map.First[first], map.First[first + 1] - 1 do
		if map.Door[s] == 0 then
			p = try(map.To[s])
			if p then
				return map.To[s], p
			end
		end
	end
	return nil, nil
end

-- Lets go of what it is on. false: there is nowhere to land.
local function drop(swarm: Swarm, spider: Spider): boolean
	local x, y, z = spider.X + spider.NX * LIFT, spider.Y + spider.NY * LIFT, spider.Z + spider.NZ * LIFT
	if spider.Phase == "Hold" or spider.Fly then
		x, y, z = spider.X, spider.Y, spider.Z
	end
	local node, p = landing(swarm, spider, x, y, z)
	if not node or not p then
		return false
	end
	claim(swarm, spider, node)
	spider.Last = p
	fly(spider, p.x, p.y, p.z, UP, math.sqrt(2 * math.max(0.2, y - p.y) / GRAVITY), 0, true, node)
	return true
end

-- ---------------------------------------------------------------- What it does next
local function trackOf(swarm: Swarm, id: number?): Track?
	for _, track in swarm._tracks do
		if track.id == id then
			return track
		end
	end
	return nil
end

-- Whoever is nearest by way, how far, and the route map to go by: its own liking's, or, further off than that goes, the floors'.
local function prey(swarm: Swarm, spider: Spider): (Track?, number, { [number]: number })
	local best: Track?, least, by = nil, math.huge, nil
	for try = 1, 2 do
		for _, track in swarm._tracks do
			local field = track.fields[if try == 1 then spider.Like else 1]
			local far = field[spider.At]
			if far and far < least then
				best, least, by = track, far, field
			end
		end
		if best then
			return best, least, by :: any
		end
	end
	for _, track in swarm._tracks do -- nobody it can get to: someone behind a shut door
		local far = track.ghost[spider.At]
		if far and far < least then
			best, least = track, far
		end
	end
	return best, if best then -1 else math.huge, {}
end

-- The patch it goes to next, by `worth` (lower is better; nil: not there).
local function choose(swarm: Swarm, spider: Spider, worth: (number, number) -> number?): number?
	local map = swarm.Map
	local best: number?, least = nil, math.huge
	for s = map.First[spider.At], map.First[spider.At + 1] - 1 do
		local door = map.Door[s]
		if door ~= 0 and swarm.Closed[door] then
			continue
		end
		local to = map.To[s]
		local crowd = count(swarm, to)
		if crowd >= (if map.A1[to] - map.A0[to] < 1.5 then FEW else CROWD) then
			continue
		end
		local w = worth(to, s)
		if w then
			w += crowd * 1.2
			if w < least then
				best, least = s, w
			end
		end
	end
	return best
end

local function decide(swarm: Swarm, settings: any, spider: Spider)
	local map, random = swarm.Map, swarm._random
	if spider.Like ~= spider.Own then
		local track = trackOf(swarm, spider.Who)
		if not track or (track.x - spider.X) ^ 2 + (track.z - spider.Z) ^ 2 > settings.SpareFar ^ 2 then
			spider.Like = spider.Own
		end
	end
	local track, far, field = prey(swarm, spider)
	spider.Who = if track then track.id else nil
	local before = spider.Way[1]
	local function back(to: number): number -- the way it came from is the last it takes
		return if before
			then 6 / (1 + (map.X[to] - before.x) ^ 2 + (map.Y[to] - before.y) ^ 2 + (map.Z[to] - before.z) ^ 2)
			else 0
	end
	local found: number? = nil
	if track and spider.FleeTo > swarm.Clock then
		turnTo(spider, "Flee")
		found = choose(swarm, spider, function(to: number): number?
			local f = field[to] or track.ghost[to]
			return if f then -f + random:NextNumber() * 4 else nil
		end)
	elseif track and far < 0 then -- to the door that is shut, and about it
		turnTo(spider, "Mill")
		local ghost = track.ghost
		local here = ghost[spider.At] or math.huge
		found = choose(swarm, spider, function(to: number): number?
			local f = ghost[to]
			return if f and f < here then f + random:NextNumber() * settings.Stray else nil
		end)
		if not found or random:NextNumber() < 0.2 then
			found = choose(swarm, spider, function(to: number): number?
				local f = ghost[to]
				return if f and f < here + 8 then random:NextNumber() * 8 + back(to) else nil
			end) or found
		end
	elseif track then
		local hides = track.hiddenFor > 0
		if far > settings.Ring then
			turnTo(spider, "Hunt")
			local behind = math.clamp((far - settings.Ring) / settings.CatchFar, 0, 1)
			spider.Haste = 1 + (settings.CatchUp - 1) * behind
			local stray = settings.Stray * (1 - 0.7 * behind)
			local cost = LIKES[spider.Like][map.Kind[spider.At]]
			found = choose(swarm, spider, function(to: number, s: number): number?
				local f = field[to]
				return if f and f < far - 0.01 then f + map.Long[s] * cost + random:NextNumber() * stray else nil
			end)
		end
		if not found then
			turnTo(spider, if hides then "Mill" else "Circle")
			local ring = settings.Ring
			found = choose(swarm, spider, function(to: number): number?
				local f = field[to]
				if not f or f > math.max(ring, far) then
					return nil
				end
				return random:NextNumber() * 6 + back(to) + (if f < 2.5 then 5 else 0) -- not on their very feet
			end)
		end
	end
	if not found then
		if not track then
			turnTo(spider, "Wander")
			if random:NextNumber() < 0.35 then -- it stays a moment, on a spot that is still its own
				spider.Way, spider.Leg, spider.Along, spider.Long = { spider.Last }, 1, 0, 1
				spider.Rest = 0.3 + random:NextNumber() * 1.6
				return
			end
		end
		found = choose(swarm, spider, function(to: number): number?
			return random:NextNumber() * 6 + back(to) * 2
		end)
	end
	if found then
		go(swarm, spider, found)
	else -- hemmed in: it stays a moment
		spider.Way, spider.Leg, spider.Along, spider.Long = { spider.Last }, 1, 0, 1
		spider.Rest = 0.15
	end
end

-- Through the air at somebody's face, or off the ceiling beside them. true: it is on its way.
-- Which way somebody's face is turned (lx, ly, lz: a unit way), or towards x, y, z if nobody says.
local function facing(person: any, x: number, y: number, z: number): (number, number, number)
	if person.lx then
		return person.lx, person.ly, person.lz
	end
	return unit(x - person.hx, y - person.hy, z - person.hz)
end

local function strike(swarm: Swarm, settings: any, spider: Spider): boolean
	local track = trackOf(swarm, spider.Who)
	if not track or track.hiddenFor > 0 or (spider.NY > -0.8 and spider.NY < 0.9 and math.abs(spider.NY) > 0.1) then -- or it is going round a corner
		return false
	end
	local person, random = track.person, swarm._random
	local x, y, z = spider.X + spider.NX * LIFT, spider.Y + spider.NY * LIFT, spider.Z + spider.NZ * LIFT
	local flat = math.sqrt((person.x - x) ^ 2 + (person.z - z) ^ 2)
	if swarm.Clock >= spider.LeapAt and swarm.Clock >= track.leapAt and WebStruggle.Room(track.web, settings, track.grips) and random:NextNumber() < 0.25 then
		local far = math.sqrt((person.hx - x) ^ 2 + (person.hy - y) ^ 2 + (person.hz - z) ^ 2)
		if far >= settings.LeapLeast and far <= settings.LeapMost then
			-- At where the face will be, onto the front of it; from behind, over their head.
			local long = far / settings.LeapPace
			local hx, hz = person.hx + track.vx * long, person.hz + track.vz * long
			local dx, dy, dz = facing(person, x, y, z)
			local ux, uy, uz = unit(x - hx, y - person.hy, z - hz)
			local behind = math.max(0, -(dx * ux + dy * uy + dz * uz))
			local cling = settings.Cling
			local ex, ey, ez = hx + dx * cling, person.hy + dy * cling, hz + dz * cling
			local hop = (if y > person.hy then 0.2 else 0.3 + far * 0.1) + behind * OVER
			local mx, my, mz = (x + ex) / 2, (y + ey) / 2 + hop, (z + ez) / 2
			local ways, map, closed = swarm.Ways, swarm.Map, swarm.Closed
			if ways.Clear(map, closed, x, y, z, mx, my, mz, SPARE) and ways.Clear(map, closed, mx, my, mz, ex, ey, ez, SPARE) then
				leave(swarm, spider)
				track.grips += 1
				track.leapAt = swarm.Clock + settings.LeapEvery
				spider.LeapAt = swarm.Clock + settings.LeapRest
				turnTo(spider, "Leap")
				fly(spider, ex, ey, ez, { dx, dy, dz }, long, hop, false, nil)
				table.insert(swarm.Events, { "Leap", x, y, z, spider.Id })
				return true
			end
		end
	end
	if flat < settings.DropNear and spider.NY < 0.3 and y > person.y + HEAD + 1 and random:NextNumber() < 0.06 then
		if drop(swarm, spider) then
			turnTo(spider, "Drop")
			return true
		end
	end
	return false
end

-- Off a face, or past it: down to the floor beside them.
local function letGo(swarm: Swarm, settings: any, spider: Spider)
	local track = trackOf(swarm, spider.Who)
	if track then
		track.grips = math.max(0, track.grips - 1)
		if spider.Phase == "Hold" then
			WebStruggle.Leave(track.web, settings)
		end
	end
	if drop(swarm, spider) then
		turnTo(spider, "Drop")
	else
		spider.Since = math.huge -- nowhere to go: it is gone (Swarm.Step)
		spider.Phase = "Dead"
	end
end

local function step(swarm: Swarm, settings: any, spider: Spider)
	spider.Since += TICK
	spider.Moving = false
	local flight = spider.Fly
	if flight then
		local t = math.min(1, spider.Since / flight.long)
		local x, y, z = spider.X, spider.Y, spider.Z
		local down = if flight.fall then t * t else t
		spider.X = flight.x0 + (flight.x1 - flight.x0) * t
		spider.Y = flight.y0 + (flight.y1 - flight.y0) * down + 4 * flight.hop * t * (1 - t)
		spider.Z = flight.z0 + (flight.z1 - flight.z0) * t
		-- It turns over early in the air.
		local w = math.min(1, t * 2)
		local n0, n1 = flight.n0, flight.n1
		local nx, ny, nz = n0[1] + (n1[1] - n0[1]) * w, n0[2] + (n1[2] - n0[2]) * w, n0[3] + (n1[3] - n0[3]) * w
		if nx * nx + ny * ny + nz * nz < 0.02 then -- upside down to upright: over its side
			nx, nz = nx + spider.FZ, nz - spider.FX
		end
		spider.NX, spider.NY, spider.NZ = unit(nx, ny, nz)
		face(spider, spider.X - x, spider.Y - y, spider.Z - z, 0.4)
		if t < 1 then
			return
		end
		spider.Fly = nil
		if spider.Phase == "Leap" then
			local track = trackOf(swarm, spider.Who)
			local person = track and track.person
			local off = if track and track.hiddenFor == 0
				then math.sqrt((person.hx - spider.X) ^ 2 + (person.hy - spider.Y) ^ 2 + (person.hz - spider.Z) ^ 2)
				else math.huge
			if off <= settings.Catch + settings.Cling then
				turnTo(spider, "Hold")
				WebStruggle.Land((track :: Track).web)
				table.insert(swarm.Events, { "Hold", spider.X, spider.Y, spider.Z, spider.Id })
			else
				letGo(swarm, settings, spider)
			end
			return
		end
		if flight.land then
			spider.At = flight.land
			spider.Like = 1
			spider.Way, spider.Leg, spider.Along, spider.Long = { spider.Last }, 1, 0, 1
		end
		if spider.Phase ~= "Dead" then
			spider.Rest = 0.06
			decide(swarm, settings, spider)
		end
		return
	end
	if spider.Phase == "Dead" then
		return
	end
	if spider.Phase == "Hold" then
		local track = trackOf(swarm, spider.Who)
		if not track or track.hiddenFor > 0 or track.web.Phase == "Wrapped" then
			letGo(swarm, settings, spider)
			return
		end
		local person, cling = track.person, settings.Cling
		-- Flat on the front of the face, whichever way that turns, its head up.
		local lx, ly, lz = facing(person, spider.X, spider.Y, spider.Z)
		spider.NX, spider.NY, spider.NZ = lx, ly, lz
		face(spider, 0, 1, 0, 1)
		spider.X = person.hx + spider.NX * cling
		spider.Y = person.hy + spider.NY * cling
		spider.Z = person.hz + spider.NZ * cling
		return
	end

	if (spider.Phase == "Circle" or spider.Phase == "Hunt") and strike(swarm, settings, spider) then
		return
	end
	-- Runs, and split seconds of standing dead still.
	if spider.Rest > 0 then
		spider.Rest -= TICK
		return
	end
	local random = swarm._random
	local pace = spider.Pace
	if spider.Phase ~= "Burst" then
		spider.Run -= TICK
		if spider.Run <= 0 then
			local run = settings.RunLeast + (settings.RunMost - settings.RunLeast) * random:NextNumber()
			spider.Run = run
			spider.Rest = settings.Still * (0.5 + random:NextNumber())
			return
		end
		-- What it loses standing it makes up for.
		pace *= 1 + settings.Still / math.max(0.1, (settings.RunLeast + settings.RunMost) / 2)
	end
	if spider.Phase == "Wander" then
		pace = settings.WanderPace
	elseif spider.Phase == "Hunt" then
		-- Not up the steep of a roof, where it already goes further than its way along it.
		local steep = spider.NY < -0.05 and spider.NY > -0.8
		pace *= if steep then math.min(spider.Haste, 1.2) else spider.Haste
	elseif spider.Phase == "Mill" or spider.Phase == "Circle" then
		pace *= 0.75
	elseif spider.Phase == "Flee" then
		pace *= 1.2
	elseif spider.Phase == "Burst" then
		pace *= 0.7
	end
	spider.Moving = true
	local x, y, z = spider.X, spider.Y, spider.Z
	spider.Along += pace * TICK
	while true do
		if not spider.Way[spider.Leg + 1] then
			spider.At = spider.To
			decide(swarm, settings, spider)
			break
		elseif spider.Along < spider.Long then
			break
		end
		local over = spider.Along - spider.Long
		if spider.Way[spider.Leg + 2] then
			spider.Leg += 1
			legLong(swarm, spider)
		else
			spider.At = spider.To
			decide(swarm, settings, spider)
			if not spider.Way[2] then
				break
			end
		end
		spider.Along = math.min(over, spider.Long)
		if over <= spider.Long then
			break
		end
	end
	stand(swarm, spider)
	face(spider, spider.X - x, spider.Y - y, spider.Z - z, math.min(1, settings.Turn * TICK))
end

-- ---------------------------------------------------------------- Dying
local function gone(swarm: Swarm, spider: Spider)
	leave(swarm, spider)
	local n = table.find(swarm.Spiders, spider)
	if n then
		table.remove(swarm.Spiders, n)
	end
end

function Swarm.Kill(swarm: Swarm, settings: any, spider: Spider)
	if spider.Phase == "Dead" then
		return
	end
	if spider.Phase == "Hold" or spider.Phase == "Leap" then
		local track = trackOf(swarm, spider.Who)
		if track then
			track.grips = math.max(0, track.grips - 1)
			if spider.Phase == "Hold" then
				WebStruggle.Leave(track.web, settings)
			end
		end
	end
	swarm.Alive -= 1
	spider.Moving = false
	table.insert(swarm.Events, { "Burn", spider.X, spider.Y, spider.Z, spider.Id })
	-- Off a wall, a ceiling or a face it falls; with nothing clear under it, it stays where it hangs.
	if spider.Fly or spider.Phase == "Hold" or spider.NY < 0.6 then
		local flight = spider.Fly
		if not (flight and flight.fall) and not drop(swarm, spider) and (flight or spider.Phase == "Hold") then
			gone(swarm, spider)
		end
	end
	turnTo(spider, "Dead")
end

function Swarm.Clear(swarm: Swarm)
	table.clear(swarm.Spiders)
	table.clear(swarm._going)
	swarm.Alive = 0
	for _, track in swarm._tracks do
		track.grips = 0
		track.web = WebStruggle.New(track.web.Ask)
	end
end

-- ---------------------------------------------------------------- Shaking them off
function Swarm.Web(swarm: Swarm, id: number): WebStruggle.State?
	local track = trackOf(swarm, id)
	return if track then track.web else nil
end

function Swarm.Shake(swarm: Swarm, settings: any, id: number, ask: number): boolean
	local track = trackOf(swarm, id)
	local how = if track then WebStruggle.Hit(track.web, settings, ask) else nil
	if track and how == "Off" then
		local first: Spider? = nil -- the one that has been there longest
		for _, spider in swarm.Spiders do
			if spider.Phase == "Hold" and spider.Who == id and (not first or spider.Since > first.Since) then
				first = spider
			end
		end
		if first then
			first.LeapAt = swarm.Clock + settings.LeapRest
			table.insert(swarm._shaken, { "Off", first.X, first.Y, first.Z, id })
			letGo(swarm, settings, first)
		end
	end
	return how ~= nil
end

-- Those in a flame die; those near it run.
local function burn(swarm: Swarm, settings: any, fire: { number })
	local x, y, z, dx, dy, dz, reach = fire[1], fire[2], fire[3], fire[4], fire[5], fire[6], fire[7]
	for n = #swarm.Spiders, 1, -1 do
		local spider = swarm.Spiders[n]
		if spider.Phase == "Dead" then
			continue
		end
		local px, py, pz = spider.X + spider.NX * 0.2 - x, spider.Y + spider.NY * 0.2 - y, spider.Z + spider.NZ * 0.2 - z
		local along = px * dx + py * dy + pz * dz
		local on = math.clamp(along, 0, reach)
		local off = math.sqrt((px - dx * on) ^ 2 + (py - dy * on) ^ 2 + (pz - dz * on) ^ 2)
		local wide = 0.7 + on * 0.13 -- a stream that widens
		if off > wide + settings.Fear then
			continue
		end
		if off <= wide and swarm.Ways.Clear(swarm.Map, swarm.Closed, x, y, z, x + px * 0.96, y + py * 0.96, z + pz * 0.96, 0) then
			Swarm.Kill(swarm, settings, spider)
		else
			spider.FleeTo = swarm.Clock + settings.FleeFor
		end
	end
end

-- ---------------------------------------------------------------- Out of the eggs
local function newSpider(swarm: Swarm, settings: any, nest: Nest, k: number)
	local map, random, egg = swarm.Map, swarm._random, nest.Egg
	-- Between two of its petals, which hinge at its quarters; the nearest crossing of the tiles' lines after that.
	local corners = map.Corners[egg.tile]
	if not corners or #corners == 0 then
		return
	end
	local way = egg.turn + math.pi / 4 + (k - 1) * math.pi / 2 + (random:NextNumber() - 0.5) * 0.3
	local dx, dz, size = math.cos(way), math.sin(way), egg.size
	local node, least = corners[1], math.huge
	for _, c in corners do
		local ox, oz = map.X[c] - egg.x, map.Z[c] - egg.z
		local turned = -(ox * dx + oz * dz) / math.sqrt(ox * ox + oz * oz) + count(swarm, c) * 0.1
		if turned < least then
			node, least = c, turned
		end
	end
	local spider: Spider = {
		Id = swarm._next,
		Phase = "Burst",
		Since = 0,
		X = 0,
		Y = 0,
		Z = 0,
		NX = 0,
		NY = 1,
		NZ = 0,
		FX = dx,
		FY = 0,
		FZ = dz,
		Was = {},
		Size = settings.SizeLeast + (settings.SizeMost - settings.SizeLeast) * random:NextNumber(),
		Pace = settings.PaceLeast + (settings.PaceMost - settings.PaceLeast) * random:NextNumber(),
		Like = 1,
		Own = random:NextInteger(1, 3),
		LaneA = random:NextNumber() * 2 - 1,
		LaneB = random:NextNumber() * 2 - 1,
		At = node,
		To = 0,
		Who = nil,
		Haste = 1,
		Way = {},
		Leg = 1,
		Along = 0,
		Long = 1,
		Last = nil :: any,
		Fly = nil,
		Run = random:NextNumber(),
		Rest = 0,
		LeapAt = swarm.Clock + 0.6 + random:NextNumber(),
		FleeTo = 0,
		Moving = true,
	}
	spider.Like = spider.Own
	swarm._next = swarm._next % 60000 + 1
	local slope = math.sqrt(0.5)
	local lx, lz = egg.lean * math.cos(egg.leanTo), egg.lean * math.sin(egg.leanTo) -- its top is that way
	local function on(out: number, high: number, nx: number, ny: number): Point
		return {
			x = egg.x + dx * out + lx * high,
			y = egg.y + high,
			z = egg.z + dz * out + lz * high,
			mx = 0,
			my = 0,
			mz = 0,
			nx = dx * nx,
			ny = ny,
			nz = dz * nx,
			face = 0,
			bend = false,
		}
	end
	claim(swarm, spider, node)
	spider.Last = spot(swarm, spider, node)
	-- Up off its lift, over the rim, down the staves and the foot (the egg's own measures: egg-kin.js), and off.
	spider.Way = {
		on(0.35 * size, 2.29 * size, 0, 1),
		on(1.03 * size, 2.24 * size, slope, slope),
		on(1.08 * size, 1.8 * size, 1, 0),
		on(1.2 * size, 0.66 * size, slope, slope),
		on(1.18 * size + 0.35, 0, 0, 1),
		spider.Last,
	}
	legLong(swarm, spider)
	stand(swarm, spider)
	spider.Was = { spider.X, spider.Y, spider.Z, spider.NX, spider.NY, spider.NZ, spider.FX, spider.FY, spider.FZ }
	table.insert(swarm.Spiders, spider)
	swarm.Alive += 1
	table.insert(swarm.Events, { "Out", spider.X, spider.Y, spider.Z, spider.Id })
end

-- Place for so many more: takes away those nobody can see. -> how many there is place for.
local function makePlace(swarm: Swarm, settings: any, many: number): number
	local over = swarm.Alive + many - settings.Most
	if over <= 0 then
		return many
	end
	local map = swarm.Map
	local spare: { { any } } = {}
	for _, spider in swarm.Spiders do
		if spider.Phase == "Dead" then
			continue
		end
		local least, room = math.huge, map.Room[spider.At]
		for _, track in swarm._tracks do
			local p = track.person
			least = math.min(least, if map.Room[track.node] == room then 0 else math.sqrt((p.x - spider.X) ^ 2 + (p.y - spider.Y) ^ 2 + (p.z - spider.Z) ^ 2))
		end
		if least > settings.SpareFar then
			table.insert(spare, { spider, least })
		end
	end
	table.sort(spare, function(p, q)
		return if p[2] ~= q[2] then p[2] > q[2] else p[1].Id < q[1].Id
	end)
	for n = 1, math.min(over, #spare) do
		gone(swarm, spare[n][1])
		swarm.Alive -= 1
		over -= 1
		if over <= 0 then
			break
		end
	end
	return math.max(0, math.min(many, settings.Most - swarm.Alive))
end

function Swarm.Burst(swarm: Swarm, nest: Nest)
	if EggFeel.Asleep(nest.Feel) then
		EggFeel.Hatched(nest.Feel, 0)
		nest.Out, nest.Brood = 0, -1 -- how many come is settled at the next step
		table.insert(swarm.Events, { "Burst", nest.Egg.x, nest.Egg.y, nest.Egg.z, nest.Index })
	end
end

local function hatch(swarm: Swarm, settings: any, eggSettings: any)
	local map = swarm.Map
	for _, nest in swarm.Nests do
		local egg, feel = nest.Egg, nest.Feel
		if EggFeel.Asleep(feel) then
			local far = math.huge
			for _, track in swarm._tracks do
				local p = track.person
				if track.hiddenFor == 0 and map.Room[track.node] == egg.room then
					far = math.min(far, math.sqrt((p.x - egg.x) ^ 2 + (p.y - egg.y) ^ 2 + (p.z - egg.z) ^ 2))
				end
			end
			if far == math.huge and feel.Phase == "Asleep" then
				continue
			end
			if EggFeel.Step(eggSettings, feel, egg.own, far, TICK) then
				nest.Out, nest.Brood = 0, -1
				table.insert(swarm.Events, { "Burst", egg.x, egg.y, egg.z, nest.Index })
			end
		elseif feel.Phase == "Bursting" then
			EggFeel.Step(eggSettings, feel, egg.own, 0, TICK)
			if nest.Brood < 0 and feel.Clock >= EggFeel.Wakes(1) then
				nest.Brood = makePlace(swarm, settings, math.floor(settings.Brood))
			end
			while nest.Out < nest.Brood and nest.Out < 6 and feel.Clock >= EggFeel.Wakes(nest.Out + 1) do
				nest.Out += 1
				if swarm.Alive < settings.Most then
					newSpider(swarm, settings, nest, nest.Out)
				end
			end
		else
			feel.Clock += TICK
		end
	end
end

-- ---------------------------------------------------------------- Who they hunt
local function follow(swarm: Swarm, settings: any, people: { any })
	local map, ways = swarm.Map, swarm.Ways
	for _, track in swarm._tracks do
		track.seen = false
	end
	for _, person in people do
		local track = trackOf(swarm, person.id)
		if not track then
			local node = ways.At(map, person.x, person.y, person.z)
			if not node or person.hidden then
				continue
			end
			track = {
				id = person.id,
				person = person,
				seen = true,
				node = node,
				made = { 0, 0, 0 },
				doors = -1,
				fields = { {}, {}, {} },
				ghost = {},
				ghostFor = 0,
				hiddenFor = 0,
				leapAt = 0,
				grips = 0,
				web = WebStruggle.New(swarm._next),
				x = person.x,
				z = person.z,
				vx = 0,
				vz = 0,
			}
			table.insert(swarm._tracks, track :: Track)
		end
		local t = track :: Track
		t.seen, t.person = true, person
		t.hiddenFor = if person.hidden then t.hiddenFor + TICK else 0
		-- How fast they go; being put somewhere else is not going.
		local vx, vz = (person.x - t.x) / TICK, (person.z - t.z) / TICK
		if vx * vx + vz * vz > 2500 then
			vx, vz = 0, 0
		end
		t.vx, t.vz = t.vx + (vx - t.vx) * 0.3, t.vz + (vz - t.vz) * 0.3
		t.x, t.z = person.x, person.z
		if not person.hidden then
			t.node = ways.At(map, person.x, person.y, person.z) or t.node
		end
	end
	for n = #swarm._tracks, 1, -1 do -- who has left, or has hidden long enough
		local track = swarm._tracks[n]
		if not track.seen or track.hiddenFor > settings.MillFor then
			table.remove(swarm._tracks, n)
			for _, spider in swarm.Spiders do
				if spider.Who == track.id and spider.Phase == "Leap" then
					spider.Who = nil
				end
			end
		end
	end
	-- Any door shut or opened since?
	local shut = {}
	for k, is in swarm.Closed do
		if is then
			table.insert(shut, k)
		end
	end
	table.sort(shut)
	local doorsKey = table.concat(shut, " ")
	if doorsKey ~= swarm._doorsKey then
		swarm._doorsKey = doorsKey
		swarm._doors += 1
	end
	-- Route maps, a share of them each step.
	if #swarm.Spiders == 0 then
		return
	end
	local all = #swarm._tracks * 3
	for _ = 1, math.ceil(all / TURNS) do
		swarm._turn = (swarm._turn + 1) % math.max(1, all)
		local track = swarm._tracks[swarm._turn // 3 + 1]
		if not track then
			break
		end
		local like = swarm._turn % 3 + 1
		local stamp = track.node + swarm._doors * 1048576
		if track.made[like] ~= stamp then
			track.made[like] = stamp
			-- Those that like walls or ceilings best make for the ones beside and over them, not for their feet:
			-- up the walls, across the ceiling, and down on them from there.
			local over, beside = ways.About(map, track.node)
			local near = if like == 3 and over then { over } elseif like == 2 and #beside > 0 then beside else { track.node }
			ways.Field(map, track.fields[like], near[1], swarm.Closed, LIKES[like], settings.Reach * REACHES[like], near)
			if like == 1 then
				if #shut > 0 then
					ways.Field(map, track.ghost, track.node, {}, EVEN, settings.Reach)
				else
					table.clear(track.ghost)
				end
			end
		end
	end
end

function Swarm.Step(swarm: Swarm, settings: any, eggSettings: any, people: { any }, dt: number)
	table.clear(swarm.Events)
	table.move(swarm._shaken, 1, #swarm._shaken, 1, swarm.Events)
	table.clear(swarm._shaken)
	swarm.Left += dt
	while swarm.Left >= TICK - 1e-9 do
		swarm.Left -= TICK
		swarm.Clock += TICK
		follow(swarm, settings, people)
		for _, track in swarm._tracks do
			local what = WebStruggle.Step(track.web, settings, TICK)
			if what then
				local person = track.person
				table.insert(swarm.Events, { what, person.hx, person.hy, person.hz, track.id })
			end
		end
		hatch(swarm, settings, eggSettings)
		for _, spider in swarm.Spiders do
			local was = spider.Was
			was[1], was[2], was[3] = spider.X, spider.Y, spider.Z
			was[4], was[5], was[6] = spider.NX, spider.NY, spider.NZ
			was[7], was[8], was[9] = spider.FX, spider.FY, spider.FZ
			step(swarm, settings, spider)
		end
		for _, person in people do
			if person.fire and not person.hidden then
				burn(swarm, settings, person.fire)
			end
		end
		for n = #swarm.Spiders, 1, -1 do
			local spider = swarm.Spiders[n]
			if spider.Phase == "Dead" and spider.Since > settings.DeadFor then
				if spider.Since == math.huge then
					swarm.Alive -= 1
				end
				leave(swarm, spider)
				table.remove(swarm.Spiders, n)
			end
		end
	end
	swarm.Left = math.max(0, swarm.Left)
end

function Swarm.Look(swarm: Swarm, spider: Spider): (number, number, number, number, number, number, number, number, number)
	local w, by = spider.Was, math.clamp(swarm.Left / TICK, 0, 1)
	return w[1] + (spider.X - w[1]) * by,
		w[2] + (spider.Y - w[2]) * by,
		w[3] + (spider.Z - w[3]) * by,
		w[4] + (spider.NX - w[4]) * by,
		w[5] + (spider.NY - w[5]) * by,
		w[6] + (spider.NZ - w[6]) * by,
		w[7] + (spider.FX - w[7]) * by,
		w[8] + (spider.FY - w[8]) * by,
		w[9] + (spider.FZ - w[9]) * by
end

return Swarm
