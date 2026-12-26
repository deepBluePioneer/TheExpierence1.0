--!strict
--!native
--[[
	CastMind: what the Theater's cast does, as plain maths over
	MascotConfig.Mind and a museum's WalkMap. The game's server runs it
	(CastService) and so does the level viewer (tools/level-viewer/cast.mjs), so
	both behave alike. It draws nothing: MascotController does.

	Each of them is always doing one of these:
	  Off      switched off on its mark: slumped, eyes shut
	  Show     on its mark, performing. Someone coming into its room switches it on
	  Patrol   it has left the stage and walks from room to room
	  Search   it stands and looks about, in a room it has come to or where it lost somebody
	  Hunt     it has seen somebody and runs at them
	  Attack   one of its attacks, once: it hurts whoever is still before it as it lands
	  Stunned  it has just caught fire; then it goes on. Fire never ends it
	  Return   back to its mark

	The rules it keeps:
	  - it walks only where its body gets through (WalkMap), or up and down the front of its own stage, and through no
	    shut door;
	  - it sees only what stands before it with nothing solid between, or right beside it. Someone hidden is not seen,
	    and lost if it was after them;
	  - it runs slower than a player does, and its attack takes a moment to land: both can be got away from;
	  - left alone (Auto) at most Roaming of them are off the stage at once, none before Grace seconds of the night
	    have gone and nobody has ever switched them on, and there are Rest seconds between one coming back and the
	    next setting off.

	  Cast.New(ways, walks, map, walk, members, seed) -> Cast
	      ways: the CrawlMap module; walks: the WalkMap module; map, walk: this museum's; members: L.cast
	  Cast.Step(cast, settings, people, dt, night)
	      people { id, x, y, z (their feet), hx, hy, hz (their head), hidden }: only those alive. night: whether they may
	      set off by themselves now. cast.Closed[k]: opening k is shut. member.Alight: it is on fire (whoever runs it sets
	      both). cast.Events: what happened since the last Step: { "Saw" | "Struck" | "Missed" | a state, member, person id? }
	  Cast.Order(cast, member?, state?)     that one, or all, do this until told otherwise; nil: by themselves again
]]

local HOP = 1 -- studs before and after the edge of the stage in which it steps down or up
local CHEST = 5 -- studs over its feet that it sees from in the dark of a doorway: under the lintel
local HIGH = 9 -- studs: someone further up or down than this is on another floor
local NEXT = 0.35 -- seconds between two looks for the way
local AHEAD = 6 -- patches it looks on along its way for a straighter one
local COSTS = { 1, 1, 1 }
local FAR = 1e5
local ASIDE = 6 -- studs it keeps from another that walks before it

export type Member = {
	Name: string,
	Home: { X: number, Y: number, Z: number, Face: number, Edge: number, Room: string, Node: number? },
	X: number,
	Y: number,
	Z: number,
	Face: number, -- its front is along (cos, 0, sin)
	State: string,
	Since: number, -- seconds in that state
	Tape: string, -- what its machine plays; "": switched off
	Moving: boolean,
	Alight: boolean,
	Order: string?, -- what it was told to do. "Patrol" and "Search": whoever is there
	On: boolean, -- on its mark on the stage
	Who: number?, -- whom it is after
	Seen: { number }?, -- where it last saw them
	SeenAt: number,
	Out: number, -- seconds since it left the stage
	Goal: number?, -- the patch it makes for
	Field: { [number]: number },
	FieldFor: number?,
	FieldAt: number,
	At: number?, -- the patch it is on
	Past: { number }, -- those it goes straight over on its way to To
	To: { number }?, -- the point it goes to now
	Been: { [string]: number },
	Struck: boolean,
	Ready: number, -- cast time before which it does not attack
	Alone: number, -- seconds with nobody in its room
	Lit: boolean, -- it was on fire at the last look
	Edge: string?, -- "Down" or "Up": it goes down off the stage, or up on to it
}
export type Cast = {
	Members: { Member },
	Closed: { [number]: boolean },
	Events: { { any } },
	Clock: number,
	Night: number, -- seconds of the night so far
	Woken: boolean,
	NextOut: number,
	Ways: any,
	Walks: any,
	Map: any,
	Walk: any,
	_random: Random,
	_shut: number,
}

local Cast = {}
Cast.States = table.freeze({ "Off", "Show", "Patrol", "Search", "Hunt", "Attack", "Stunned", "Return" })

local TAPES = { Off = "", Show = "show", Patrol = "roam", Search = "search", Hunt = "run", Stunned = "stunned", Return = "roam" }

local function turnTo(cast: Cast, m: Member, state: string)
	if m.State ~= state then
		m.State, m.Since = state, 0
		table.insert(cast.Events, { state, m })
	end
	if state ~= "Attack" then
		m.Tape = TAPES[state]
	end
	m.Goal, m.To, m.FieldFor = nil, nil, nil
	m.Moving = false
end

-- The patch of floor it can walk from nearest to a point, that nothing solid is before.
local function nodeAt(cast: Cast, x: number, y: number, z: number, piece: number?): number?
	local walk = cast.Walk
	local best: number?, least = nil, math.huge
	for k = 1, walk.Count do
		if walk.Walks[k] and (not piece or walk.Piece[k] == piece) then
			local far = (walk.X[k] - x) ^ 2 + 4 * (walk.Y[k] - y) ^ 2 + (walk.Z[k] - z) ^ 2
			if far < least and (far < 9 or cast.Ways.Clear(cast.Map, cast.Closed, x, y + 2.5, z, walk.X[k], walk.Y[k] + 2.5, walk.Z[k], 0.1)) then
				best, least = k, far
			end
		end
	end
	return best
end

function Cast.New(ways: any, walks: any, map: any, walk: any, members: { any }, seed: number): Cast
	local cast: Cast = {
		Members = {}, Closed = {}, Events = {}, Clock = 0, Night = 0, Woken = false, NextOut = 0,
		Ways = ways, Walks = walks, Map = map, Walk = walk, _random = Random.new(seed * 7919 + 17), _shut = 0,
	} -- stylua: ignore
	for _, c in members do
		-- Where it comes down: the floor before the stage, nearest to straight ahead of it.
		local best: number?, least = nil, math.huge
		for k = 1, walk.Count do
			if walk.Walks[k] and walk.Room[k] == c.room then
				local dx, dz = walk.X[k] - c.x, walk.Z[k] - c.z
				local ahead, side = dx * c.fx + dz * c.fz, math.abs(dx * c.fz - dz * c.fx)
				if ahead > c.edge + HOP + 0.5 and ahead + side * 2 < least then
					best, least = k, ahead + side * 2
				end
			end
		end
		table.insert(cast.Members, {
			Name = c.figure,
			Home = { X = c.x, Y = c.y, Z = c.z, Face = c.face, Edge = c.edge, Room = c.room, Node = best },
			X = c.x, Y = c.y, Z = c.z, Face = c.face,
			State = "Off", Since = 0, Tape = "", Moving = false, Alight = false, Order = nil, On = true,
			Who = nil, Seen = nil, SeenAt = -math.huge, Out = 0, Goal = nil, Field = {}, FieldFor = nil, FieldAt = 0,
			At = nil, Past = {}, To = nil, Been = {}, Struck = false, Ready = 0, Alone = 0, Lit = false, Edge = nil,
		} :: Member) -- stylua: ignore
	end
	return cast
end

-- ---------------------------------------------------------------- Moving
local function turn(m: Member, dx: number, dz: number, by: number): number
	if math.abs(dx) + math.abs(dz) < 1e-6 then
		return 0
	end
	local off = (math.atan2(dz, dx) - m.Face + math.pi) % (2 * math.pi) - math.pi
	m.Face = (m.Face + math.clamp(off, -by, by) + math.pi) % (2 * math.pi) - math.pi
	return math.abs(off)
end

-- Towards a point, in a straight line. True once it is there.
local function go(cast: Cast, settings: any, m: Member, x: number, y: number, z: number, speed: number, dt: number): boolean
	local dx, dz = x - m.X, z - m.Z
	local far = math.sqrt(dx * dx + dz * dz)
	if far < 0.05 then
		m.X, m.Y, m.Z = x, y, z
		return true
	end
	local off = turn(m, dx, dz, settings.Turn * dt)
	-- It comes round before it steps out.
	local step = math.min(far, speed * dt * math.clamp(1.4 - off, 0, 1))
	for _, other in cast.Members do
		if other ~= m and not other.On then
			local ox, oz = other.X - m.X, other.Z - m.Z
			if ox * ox + oz * oz < ASIDE * ASIDE and ox * dx + oz * dz > 0 and (other.Moving or other.State == "Attack") and other.Name < m.Name then
				step = 0
			end
		end
	end
	m.Moving = step > 0
	m.X += dx / far * step
	m.Z += dz / far * step
	m.Y += (y - m.Y) * step / far
	return far - step < 0.05
end

-- Down off the stage, or up on to it, in a straight line between its mark and the floor before it. True once done.
local function overEdge(cast: Cast, settings: any, m: Member, dt: number): boolean
	local home, node = m.Home, m.Home.Node :: number
	local walk = cast.Walk
	local down = m.Edge == "Down"
	local x, z = if down then walk.X[node] else home.X, if down then walk.Z[node] else home.Z
	local y = m.Y
	local there = go(cast, settings, m, x, y, z, settings.Walk, dt)
	local ahead = (m.X - home.X) * math.cos(home.Face) + (m.Z - home.Z) * math.sin(home.Face)
	local share = math.clamp((ahead - home.Edge + HOP) / (2 * HOP), 0, 1)
	share = share * share * (3 - 2 * share)
	m.Y = home.Y + (walk.Y[node] - home.Y) * share
	if there then
		m.Y = if down then walk.Y[node] else home.Y
		m.Edge = nil
		m.At = node
	end
	return there
end

-- How high the floor is under it, between two patches that lie beside each other.
local function footing(cast: Cast, m: Member, a: number, b: number): number
	local walk = cast.Walk
	local function out(k: number): number
		return math.max(math.abs(m.X - walk.X[k]), math.abs(m.Z - walk.Z[k]))
	end
	local k = if out(a) <= out(b) then a else b
	return walk.Y[k] + walk.Up[k][1] * (m.X - walk.X[k]) + walk.Up[k][2] * (m.Z - walk.Z[k])
end

-- By the shortest way to a patch. True once there; nil if there is no way.
local function walkTo(cast: Cast, settings: any, m: Member, goal: number, speed: number, dt: number): boolean?
	local walk = cast.Walk
	if m.FieldFor ~= goal or cast.Clock - m.FieldAt > 2 then
		cast.Ways.Field(walk, m.Field, goal, cast.Closed, COSTS, FAR)
		m.FieldFor, m.FieldAt = goal, cast.Clock
		m.To = nil
	end
	local field = m.Field
	local at = m.At
	if not at or not field[at] then
		at = nodeAt(cast, m.X, m.Y, m.Z)
		m.At = at
		if not at or not field[at] then
			return nil
		end
	end
	local to = m.To
	if not to then
		-- Down the field, and straight on past every patch that needn't be stepped on.
		local best, steps = at :: number, at :: number
		local flat = walk.Up[best][1] == 0 and walk.Up[best][2] == 0
		m.Past = {}
		for n = 1, AHEAD do
			local next: number?, least = nil, field[steps]
			for s = walk.First[steps], walk.First[steps + 1] - 1 do
				local door = walk.Door[s]
				local f = field[walk.To[s]]
				if f and f < least and not (door ~= 0 and cast.Closed[door]) then
					next, least = walk.To[s], f
				end
			end
			if not next then
				break
			end
			steps = next
			if n == 1 then
				best = next
			elseif flat and math.abs(walk.Y[next] - m.Y) < 0.05 and walk.Up[next][1] == 0 and walk.Up[next][2] == 0 and cast.Walks.Free(cast.Ways, cast.Map, cast.Closed, m.X, m.Y, m.Z, walk.X[next], walk.Y[next], walk.Z[next]) then
				table.insert(m.Past, best)
				best = next
			else
				break
			end
		end
		if best == at and ((walk.X[best] - m.X) ^ 2 + (walk.Z[best] - m.Z) ^ 2) < 0.01 then
			return true
		end
		to = { walk.X[best], walk.Y[best], walk.Z[best], best }
		m.To = to
	end
	local target = to :: { number }
	local arrived = go(cast, settings, m, target[1], target[2], target[3], speed, dt)
	local under = m.At :: number
	while m.Past[1] and (walk.X[m.Past[1]] - m.X) ^ 2 + (walk.Z[m.Past[1]] - m.Z) ^ 2 < (walk.X[under] - m.X) ^ 2 + (walk.Z[under] - m.Z) ^ 2 do
		under = table.remove(m.Past, 1) :: number
	end
	m.At = under
	m.Y = footing(cast, m, under, target[4])
	if arrived then
		m.At, m.To = target[4], nil
		if target[4] == goal then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------- Seeing
local function sees(cast: Cast, settings: any, m: Member, p: any): (boolean, number)
	local dx, dz = p.x - m.X, p.z - m.Z
	local far = math.sqrt(dx * dx + dz * dz)
	if p.hidden or far > settings.See or math.abs(p.y - m.Y) > HIGH then
		return false, far
	end
	if far > settings.Near and dx * math.cos(m.Face) + dz * math.sin(m.Face) < far * math.cos(math.rad(settings.Wide)) then
		return false, far
	end
	return cast.Ways.Clear(cast.Map, cast.Closed, m.X, m.Y + CHEST, m.Z, p.hx, p.hy, p.hz, 0.05), far
end

local function look(cast: Cast, settings: any, m: Member, people: { any }): (any, number)
	local best, least = nil, math.huge
	for _, p in people do
		local seen, far = sees(cast, settings, m, p)
		-- Whom it is after already counts as nearer.
		if seen and far * (if p.id == m.Who then 0.6 else 1) < least then
			best, least = p, far * (if p.id == m.Who then 0.6 else 1)
		end
	end
	if best then
		local dx, dz = best.x - m.X, best.z - m.Z
		return best, math.sqrt(dx * dx + dz * dz)
	end
	return nil, math.huge
end

-- ---------------------------------------------------------------- Deciding
local function setOff(cast: Cast, m: Member)
	m.On, m.Out, m.Edge = false, 0, "Down"
	table.clear(m.Been)
	m.Been[m.Home.Room] = cast.Clock
	turnTo(cast, m, "Patrol")
end

-- The next room: one it can get to, of the nearest it has been away from longest.
local function choose(cast: Cast, m: Member): number?
	local at = m.At or nodeAt(cast, m.X, m.Y, m.Z)
	if not at then
		return nil
	end
	cast.Ways.Field(cast.Walk, m.Field, at, cast.Closed, COSTS, FAR)
	m.FieldFor = nil
	local open = {}
	for _, room in cast.Walk.Rooms do
		local far = m.Field[room.Node]
		if far and room.Name ~= cast.Walk.Room[at] then
			table.insert(open, { room, far + math.max(0, 200 - (cast.Clock - (m.Been[room.Name] or -1e3))) * 1.5 })
		end
	end
	table.sort(open, function(a: any, b: any)
		return if a[2] == b[2] then a[1].Name < b[1].Name else a[2] < b[2]
	end)
	local pick = open[cast._random:NextInteger(1, math.max(1, math.min(3, #open)))]
	return if pick then pick[1].Node else nil
end

local ATTACKS = { "attackRun", "attackRoam" }

local function attack(cast: Cast, m: Member, who: number)
	turnTo(cast, m, "Attack")
	m.Tape = ATTACKS[cast._random:NextInteger(1, #ATTACKS)]
	m.Who, m.Struck = who, false
end

local function lostThem(cast: Cast, m: Member)
	m.Who = nil
	turnTo(cast, m, "Search")
end

local function stepOut(cast: Cast, settings: any, m: Member, people: { any }, dt: number)
	m.Out += dt
	if m.Edge then
		if m.Edge == "Up" and m.State ~= "Return" then -- (told to do something else half way)
			m.Edge = "Down"
		end
		if overEdge(cast, settings, m, dt) and m.State == "Return" then
			m.Moving = true -- on its mark: it only has to turn round
			m.On = true
		end
		return
	end
	if m.Alight and not m.Lit then
		turnTo(cast, m, "Stunned")
	end
	local state = m.State
	if state == "Stunned" then
		if m.Since >= settings.Stagger then
			turnTo(cast, m, "Hunt")
			m.SeenAt = cast.Clock
		end
		return
	elseif state == "Attack" then
		local lands = settings.Lands[m.Name][m.Tape]
		local person: any
		for _, p in people do
			if p.id == m.Who then
				person = p
			end
		end
		if person and m.Since < lands[1] then
			turn(m, person.x - m.X, person.z - m.Z, settings.Turn * 0.5 * dt)
		end
		if not m.Struck and m.Since >= lands[1] then
			m.Struck = true
			local any = false
			for _, p in people do
				local dx, dz = p.x - m.X, p.z - m.Z
				local far = math.sqrt(dx * dx + dz * dz)
				if not p.hidden and far <= settings.Strike and math.abs(p.y - m.Y) < HIGH and (far < 2 or dx * math.cos(m.Face) + dz * math.sin(m.Face) > far * 0.5) then
					table.insert(cast.Events, { "Struck", m, p.id })
					any = true
				end
			end
			if not any then
				table.insert(cast.Events, { "Missed", m })
			end
		end
		if m.Since >= lands[2] then
			m.Ready = cast.Clock + settings.Pause
			turnTo(cast, m, "Hunt")
			m.SeenAt = cast.Clock
		end
		return
	end

	local person, far = look(cast, settings, m, people)
	if person and state ~= "Return" and m.Order ~= "Patrol" and m.Order ~= "Search" then
		if state ~= "Hunt" then
			table.insert(cast.Events, { "Saw", m, person.id })
			turnTo(cast, m, "Hunt")
		end
		m.Who, m.SeenAt = person.id, cast.Clock
		m.Seen = { person.x, person.y, person.z }
		if far <= settings.Reach then
			if cast.Clock >= m.Ready then
				attack(cast, m, person.id)
			else
				m.Moving = false
				turn(m, person.x - m.X, person.z - m.Z, settings.Turn * dt)
			end
			return
		end
	end
	state = m.State

	if state == "Hunt" then
		local seen = m.Seen
		if person and math.abs(person.y - m.Y) < 0.6 and cast.Walks.Free(cast.Ways, cast.Map, cast.Closed, m.X, m.Y, m.Z, person.x, m.Y, person.z) then
			go(cast, settings, m, person.x, m.Y, person.z, settings.Run, dt)
			m.At, m.To, m.FieldFor = nil, nil, nil
			return
		end
		if not seen then
			lostThem(cast, m)
			return
		end
		if not m.Goal or cast.Clock - m.FieldAt > NEXT and person then
			local goal = nodeAt(cast, seen[1], seen[2], seen[3])
			if goal ~= m.Goal then
				m.Goal, m.To = goal, nil
			end
			m.FieldAt = cast.Clock
		end
		local there = if m.Goal then walkTo(cast, settings, m, m.Goal, settings.Run, dt) else nil
		if there ~= false and not person or cast.Clock - m.SeenAt > settings.Lose then
			m.Seen = nil
			lostThem(cast, m)
		elseif there then
			m.Moving = false
		end
	elseif state == "Patrol" then
		if not m.Order and m.Out > settings.PatrolFor then
			turnTo(cast, m, "Return")
			return
		end
		m.Goal = m.Goal or choose(cast, m)
		local there = if m.Goal then walkTo(cast, settings, m, m.Goal, settings.Walk, dt) else nil
		if there then
			m.Been[cast.Walk.Room[m.Goal :: number]] = cast.Clock
			turnTo(cast, m, "Search")
		elseif there == nil then
			turnTo(cast, m, "Search") -- shut in: it looks about, and tries again
		end
	elseif state == "Search" then
		if m.Since >= settings.Look and m.Order ~= "Search" then
			turnTo(cast, m, "Patrol")
		end
	elseif state == "Return" then
		local there = if m.Home.Node then walkTo(cast, settings, m, m.Home.Node, settings.Walk, dt) else nil
		if there then
			m.Edge = "Up"
		elseif there == nil and m.Since > 1 then
			m.Out = settings.PatrolFor - 20 -- a door shuts it off from home: it tries again in a while
			turnTo(cast, m, "Patrol")
		end
	end
end

local function stepOn(cast: Cast, settings: any, m: Member, dt: number, near: boolean)
	-- It faces out over the seats.
	if turn(m, math.cos(m.Home.Face), math.sin(m.Home.Face), settings.Turn * dt) > 0.01 then
		return
	end
	m.Moving = false
	m.Alone = if near then 0 else m.Alone + dt
	if m.State == "Return" then
		m.Who, m.Seen = nil, nil
		cast.NextOut = cast.Clock + settings.Rest
		turnTo(cast, m, if near then "Show" else "Off")
	elseif m.Order == "Off" or m.Order == "Show" then
		if m.State ~= m.Order then
			turnTo(cast, m, m.Order :: string)
		end
	elseif near and m.State == "Off" then
		cast.Woken = true
		turnTo(cast, m, "Show")
	elseif not near and m.State == "Show" and m.Alone > settings.OffAfter then
		turnTo(cast, m, "Off")
	end
end

function Cast.Step(cast: Cast, settings: any, people: { any }, dt: number, night: boolean)
	table.clear(cast.Events)
	cast.Clock += dt
	if night then
		cast.Night += dt
	end
	-- A door that opened or shut since: they look for their way again.
	local shut = 0
	for k in cast.Closed do
		shut += k * k + 1
	end
	if shut ~= cast._shut then
		cast._shut = shut
		for _, m in cast.Members do
			m.To, m.FieldFor = nil, nil
		end
	end
	local out = 0
	for _, m in cast.Members do
		m.Since += dt
		m.Moving = false
		out += if m.On then 0 else 1
	end
	for _, m in cast.Members do
		local order = m.Order
		if order and m.On and order ~= "Off" and order ~= "Show" and order ~= "Return" and m.State ~= "Return" and m.Home.Node then
			setOff(cast, m)
		end
		if m.On then
			local near = false
			for _, p in people do
				local dx, dz = p.x - m.Home.X, p.z - m.Home.Z
				near = near or dx * dx + dz * dz < settings.Wakes ^ 2 and math.abs(p.y - m.Home.Y) < HIGH
			end
			stepOn(cast, settings, m, dt, near)
		else
			if (order == "Off" or order == "Show" or order == "Return") and m.State ~= "Return" and not (m.State == "Stunned" or m.State == "Attack") then
				turnTo(cast, m, "Return")
			end
			stepOut(cast, settings, m, people, dt)
		end
		m.Lit = m.Alight
	end
	-- One sets off by itself.
	if night and settings.Auto and cast.Woken and cast.Night > settings.Grace and out < settings.Roaming and cast.Clock >= cast.NextOut then
		local ready = {}
		for _, m in cast.Members do
			if m.On and not m.Order and m.Home.Node and m.State ~= "Return" and (m.State == "Off" or m.Since > settings.ShowFor) then
				table.insert(ready, m)
			end
		end
		if #ready > 0 then
			cast.NextOut = cast.Clock + settings.Apart
			setOff(cast, ready[cast._random:NextInteger(1, #ready)])
		end
	end
end

function Cast.Order(cast: Cast, member: Member?, state: string?)
	for _, m in cast.Members do
		if not member or m == member then
			m.Order = state
			if state == "Hunt" or state == "Patrol" then
				m.Ready = 0
			end
		end
	end
end

return Cast
