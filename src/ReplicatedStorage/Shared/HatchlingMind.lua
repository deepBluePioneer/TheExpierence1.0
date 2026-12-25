--!strict
--[[
	HatchlingMind: what a Hatchling does, as plain maths over HatchlingConfig's
	numbers: when it climbs out of its egg, and where its body goes after. The
	game's server runs it (HatchlingService) and so does the level viewer
	(tools/level-viewer), so both behave alike. Its legs are HatchlingBody.

	It waits in its egg. Once the egg is fully open and someone has stood within
	HatchRange for HatchWait seconds, and fewer than Most are out, it climbs out
	over HatchTime. Then it follows whoever is nearest at Follow studs and looks
	at them; come within Scare and it darts off among the eggs, waits Calm
	seconds, and follows again. It hurts no one.

	The rules it keeps, anywhere a museum puts a Hatchery:
	  - its middle stays WallKeep from every wall, doorway and cut floor tile of
	    its room (Inside), so it never leaves, and its feet (which stay nearer
	    than that: HatchlingBody) never stand in a wall;
	  - its body never enters an egg: within an egg's reach it rides over the
	    top of it, flaps open, by Clear (Height);
	  - two keep Apart from each other.

	  Den(tile, floor, eggs) -> Den        a Hatchery: tile: studs a tile; floor: the room's floor tiles
	                                       { i, j, y, shape } (the layout's floors); eggs: its eggs (Museum/Eggs)
	  Inside(settings, den, x, z) -> boolean   whether its middle may be there
	  Height(settings, den, floor, x, z, grow) -> number   how high its middle has to be there, at least (grow 0)
	  Pick(settings, den) -> { Egg }       the eggs that hold one: Share of them, Least at least, by each
	                                       egg's own number, and only where one may stand over its egg
	  New(den, egg) -> State               one, in its egg
	  Step(settings, eggSettings, den, state, people, dt) -> string?
	      people: { { x, y, z } }, the feet of everyone in the room. "Hatch" as it starts out of its egg,
	      "Out" as it stands free, "Dart" as it darts off
	  Out(den) -> number                   how many are out of their eggs
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)

export type Egg = { x: number, y: number, z: number, size: number, own: number, reach: number, high: number, solid: number }
export type State = {
	Phase: string, -- "Inside", "Hatching", "Follow", "Dart" or "Hide"
	X: number, -- its middle
	Y: number,
	Z: number,
	Face: number, -- radians: it looks along (cos, 0, sin)
	Floor: number, -- the floor it walks on
	Egg: Egg, -- its own
	Feel: any, -- its egg, as the server follows it (EggFeel)
	Stood: number, -- seconds someone has stood by its open egg
	Clock: number, -- seconds in this phase
	GoalX: number, -- where it darts to
	GoalZ: number,
	Stuck: number, -- seconds it has not got on
}
export type Den = {
	Tile: number,
	Whole: { [number]: boolean }, -- the room's whole floor tiles
	Eggs: { Egg },
	By: { [number]: { Egg } }, -- the eggs on each tile
	Minds: { State },
}

local TAU = 2 * math.pi
local GROW = 1.5 -- studs before an egg it starts to rise
local SPARE = 0.2 -- studs more than an open egg's reach it counts as over it

local Mind = {}

local function key(i: number, j: number): number
	return (i + 4096) * 8192 + (j + 4096)
end

local function smooth(v: number): number
	local t = math.clamp(v, 0, 1)
	return t * t * (3 - 2 * t)
end

function Mind.Den(tile: number, floor: { any }, eggs: { Egg }): Den
	local whole: { [number]: boolean } = {}
	for _, t in floor do
		if t.y ~= nil and not t.shape then
			whole[key(t.i, t.j)] = true
		end
	end
	local by: { [number]: { Egg } } = {}
	for _, egg in eggs do
		local k = key(math.floor(egg.x / tile), math.floor(egg.z / tile))
		local list = by[k]
		if not list then
			list = {}
			by[k] = list
		end
		table.insert(list, egg)
	end
	return { Tile = tile, Whole = whole, Eggs = eggs, By = by, Minds = {} }
end

-- Every tile within WallKeep of x, z is a whole floor tile of the room.
function Mind.Inside(settings: any, den: Den, x: number, z: number): boolean
	local T, whole, keep = den.Tile, den.Whole, settings.WallKeep
	for i = math.floor((x - keep) / T), math.floor((x + keep) / T) do
		for j = math.floor((z - keep) / T), math.floor((z + keep) / T) do
			if not whole[key(i, j)] then
				-- The nearest of that tile to x, z.
				local nx, nz = math.clamp(x, i * T, (i + 1) * T), math.clamp(z, j * T, (j + 1) * T)
				if (nx - x) ^ 2 + (nz - z) ^ 2 < keep * keep then
					return false
				end
			end
		end
	end
	return true
end

function Mind.Height(settings: any, den: Den, floor: number, x: number, z: number, grow: number): number
	local T, high = den.Tile, settings.Ride
	local i0, j0 = math.floor(x / T), math.floor(z / T)
	for i = i0 - 1, i0 + 1 do
		for j = j0 - 1, j0 + 1 do
			local list = den.By[key(i, j)]
			if list then
				for _, egg in list do
					local over = egg.reach + settings.Head / 2 + SPARE
					local far = math.sqrt((x - egg.x) ^ 2 + (z - egg.z) ^ 2)
					if far < over + grow then
						local top = egg.high + settings.Clear + settings.Head / 2
						if far > over then -- on its way up to it
							top = settings.Ride + (top - settings.Ride) * (over + grow - far) / grow
						end
						high = math.max(high, top)
					end
				end
			end
		end
	end
	return floor + high
end

function Mind.Pick(settings: any, den: Den): { Egg }
	local can: { Egg } = {}
	for _, egg in den.Eggs do
		if Mind.Inside(settings, den, egg.x, egg.z) then
			table.insert(can, egg)
		end
	end
	table.sort(can, function(a, b)
		local ka, kb = (a.own * 7919) % 1, (b.own * 7919) % 1
		if ka ~= kb then
			return ka < kb
		end
		return a.own < b.own
	end)
	local count = math.min(#can, math.max(settings.Least, math.floor(settings.Share * #den.Eggs + 0.5)))
	local picked: { Egg } = {}
	for n = 1, count do
		table.insert(picked, can[n])
	end
	return picked
end

function Mind.New(den: Den, egg: Egg): State
	local state: State = {
		Phase = "Inside",
		X = egg.x,
		Y = egg.y + egg.high * 0.5,
		Z = egg.z,
		Face = egg.own * TAU,
		Floor = egg.y,
		Egg = egg,
		Feel = EggFeel.New(),
		Stood = 0,
		Clock = 0,
		GoalX = egg.x,
		GoalZ = egg.z,
		Stuck = 0,
	}
	table.insert(den.Minds, state)
	return state
end

function Mind.Out(den: Den): number
	local out = 0
	for _, state in den.Minds do
		out += if state.Phase == "Inside" then 0 else 1
	end
	return out
end

-- Whoever is nearest x, y, z (flat: sideways only), and how far.
local function nearest(people: { any }, x: number, y: number, z: number, flat: boolean): (any, number)
	local best, least = nil, math.huge
	for _, p in people do
		local dy = if flat then 0 else p.y - y
		local far = math.sqrt((p.x - x) ^ 2 + dy * dy + (p.z - z) ^ 2)
		if far < least then
			best, least = p, far
		end
	end
	return best, least
end

local function turnTo(face: number, want: number, most: number): number
	local by = (want - face + math.pi) % TAU - math.pi
	return face + math.clamp(by, -most, most)
end

-- Whether its middle may go to x, z: inside the room, and not nearer another than it is.
local function free(settings: any, den: Den, state: State, x: number, z: number): boolean
	if not Mind.Inside(settings, den, x, z) then
		return false
	end
	for _, other in den.Minds do
		if other ~= state and other.Phase ~= "Inside" then
			local far = math.sqrt((other.X - x) ^ 2 + (other.Z - z) ^ 2)
			if far < settings.Apart and far < math.sqrt((other.X - state.X) ^ 2 + (other.Z - state.Z) ^ 2) then
				return false
			end
		end
	end
	return true
end

-- Towards gx, gz; along a wall when it is in the way. Gives how far it got.
local function walk(settings: any, den: Den, state: State, gx: number, gz: number, speed: number, dt: number): number
	local dx, dz = gx - state.X, gz - state.Z
	local far = math.sqrt(dx * dx + dz * dz)
	if far < 1e-4 then
		return 0
	end
	local step = math.min(far, speed * dt)
	local sx, sz = dx / far * step, dz / far * step
	if free(settings, den, state, state.X + sx, state.Z + sz) then
		state.X += sx
		state.Z += sz
		return step
	elseif math.abs(sx) > 1e-5 and free(settings, den, state, state.X + sx, state.Z) then
		state.X += sx
		return math.abs(sx)
	elseif math.abs(sz) > 1e-5 and free(settings, den, state, state.X, state.Z + sz) then
		state.Z += sz
		return math.abs(sz)
	end
	return 0
end

-- Off to stand over the egg that is furthest from them, the nearer and the less past them the better.
local function dart(settings: any, den: Den, state: State, who: any, far: number): boolean
	local best, most = nil, -math.huge
	local fromX, fromZ = (state.X - who.x) / math.max(far, 1e-3), (state.Z - who.z) / math.max(far, 1e-3)
	for _, egg in den.Eggs do
		local dx, dz = egg.x - state.X, egg.z - state.Z
		local trip = math.sqrt(dx * dx + dz * dz)
		if trip > 2 and free(settings, den, state, egg.x, egg.z) then
			local away = math.sqrt((egg.x - who.x) ^ 2 + (egg.z - who.z) ^ 2)
			local score = math.min(settings.DartFar, away) + 4 * (dx * fromX + dz * fromZ) / trip - 0.1 * trip
			if away > far + 1 and score > most then
				best, most = egg, score
			end
		end
	end
	if not best then
		return false
	end
	state.Phase, state.GoalX, state.GoalZ, state.Stuck, state.Clock = "Dart", best.x, best.z, 0, 0
	return true
end

function Mind.Step(settings: any, eggSettings: any, den: Den, state: State, people: { any }, dt: number): string?
	local egg, phase = state.Egg, state.Phase
	if phase == "Inside" then
		local _, near = nearest(people, egg.x, egg.y, egg.z, false)
		EggFeel.Step(eggSettings, state.Feel, egg.own, near, dt)
		if state.Feel.Open >= 1 and near <= settings.HatchRange then
			state.Stood += dt
		else
			state.Stood = math.max(0, state.Stood - dt)
		end
		if state.Stood >= settings.HatchWait and Mind.Out(den) < settings.Most then
			state.Phase, state.Clock, state.Stood = "Hatching", 0, 0
			return "Hatch"
		end
		return nil
	end

	local who, far = nearest(people, state.X, 0, state.Z, true)
	if phase == "Hatching" then
		-- It waits while its first legs hook the rim, then pulls itself up over its egg.
		state.Clock += dt
		local share = math.min(1, state.Clock / math.max(settings.HatchTime, 0.001))
		local low = egg.y + egg.high * 0.5
		local top = Mind.Height(settings, den, state.Floor, egg.x, egg.z, 0)
		state.Y = low + (top - low) * smooth((share - 0.15) / 0.7)
		if who then
			state.Face = turnTo(state.Face, math.atan2(who.z - state.Z, who.x - state.X), settings.Turn * dt)
		end
		if share >= 1 then
			state.Phase, state.Clock = "Follow", 0
			return "Out"
		end
		return nil
	end

	local event: string? = nil
	if phase == "Follow" then
		if who then
			if far < settings.Scare and dart(settings, den, state, who, far) then
				event = "Dart"
			else
				state.Face = turnTo(state.Face, math.atan2(who.z - state.Z, who.x - state.X), settings.Turn * dt)
				if far > settings.Follow + settings.Slack or far < settings.Follow - settings.Slack then
					-- To the spot Follow from them, on the line between us.
					local ux, uz = (state.X - who.x) / math.max(far, 1e-3), (state.Z - who.z) / math.max(far, 1e-3)
					walk(settings, den, state, who.x + ux * settings.Follow, who.z + uz * settings.Follow, settings.Speed, dt)
				end
			end
		end
	elseif phase == "Dart" then
		local dx, dz = state.GoalX - state.X, state.GoalZ - state.Z
		if dx * dx + dz * dz > 0.01 then
			state.Face = turnTo(state.Face, math.atan2(dz, dx), 3 * settings.Turn * dt)
		end
		-- Cut off on its way: somewhere else.
		state.Clock += dt
		if who and far < 0.6 * settings.Scare and state.Clock > 0.3 then
			state.Clock = 0
			dart(settings, den, state, who, far)
		end
		local got = walk(settings, den, state, state.GoalX, state.GoalZ, settings.DartSpeed, dt)
		state.Stuck = if got < 0.25 * settings.DartSpeed * dt then state.Stuck + dt else 0
		if (state.GoalX - state.X) ^ 2 + (state.GoalZ - state.Z) ^ 2 < 0.09 or state.Stuck > 0.3 then
			state.Phase, state.Clock = "Hide", 0
		end
	else -- hiding
		state.Clock += dt
		if who then
			state.Face = turnTo(state.Face, math.atan2(who.z - state.Z, who.x - state.X), settings.Turn * dt)
			if far < settings.Scare and state.Clock > 0.25 and dart(settings, den, state, who, far) then
				event = "Dart"
			end
		end
		if state.Phase == "Hide" and state.Clock >= settings.Calm then
			state.Phase, state.Clock = "Follow", 0
		end
	end

	-- Up over the eggs it crosses, and down again between them.
	local want = Mind.Height(settings, den, state.Floor, state.X, state.Z, GROW)
	state.Y += (want - state.Y) * (1 - math.exp(-settings.Rise * dt))
	state.Y = math.max(state.Y, Mind.Height(settings, den, state.Floor, state.X, state.Z, 0))
	return event
end

return Mind
