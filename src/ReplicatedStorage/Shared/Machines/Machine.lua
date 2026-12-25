--!strict
--[[
	Machine: the pneumatic machine every figure runs on, as plain maths, in
	metres, seconds and radians. The same machine as the teardown page's
	(tools/animatronic/machine.js), so the game moves as that page does. The
	game's clients and server and the level viewer (tools/level-viewer) all run
	this file; tools/level-viewer/check_machines.mjs holds it against the page.

	One input, time on a tape, drives everything:
	  time -> the tape's bits (a row a valve) -> each cylinder's extension (a
	  constant speed out and back) -> each joint's angle (the cylinder pushes a
	  crank: an exact triangle) -> the frame's shake on its stops -> where its
	  feet are -> how far the planted ones have carried it
	A behaviour is a tape (a figure's Clips). An attack is a tape played once
	that starts from what its behaviour was doing (From) and goes back to it.
	A figure on two legs gives Leg; one on many feet gives Contacts (Figure);
	one with neither stays where it is. One with Fly leaps: a ram kicks it off
	the floor, and from there it is a thrown thing that holds on with its legs.

	A tape's table is worked out once, the first time it is asked for, at 240
	steps a second, and kept at 60: a loop after one run through, so it closes;
	a tape that plays once, from rest (or from the end of the tape it comes After).

	  Of(def) -> Machine                      a figure's machine (def: its file beside this), made once
	  machine.Clip(id) -> Clip                a tape's table and numbers; nil if it has no such tape
	  machine.Pose(id, t, input) -> x, z, yaw, air
	      the figure t seconds into a tape: fills input (Figure's inputs: joints, cylinders, then the root's
	      height and pitch), and gives how far it has gone to its left and forward and turned since the tape
	      began (metres, radians), and whether it is on the floor (0), in the air (1) or holding on (2).
	      A loop goes round, carrying on from where the last lap left it; a tape that plays once holds its end
	  machine.Rest(input)                     every valve shut
	  machine.Behaviours, machine.AttackOf    its tapes that are not attacks; the attack of each ({ roam = "attackRoam" })

	A Clip: Id, Def, Len (seconds), Loop, Next, Steps, StepS, Stride and Side
	(metres forward and to its left in one run), Turn (radians), Pace (metres a
	second), High (metres it leaves the floor), and for a leap the seconds at
	which it leaves the floor, takes hold, lets go and lands (Launch, Catch,
	Release, Land: nil when it doesn't).
]]

local Figure = require(script.Parent.Figure)

export type Clip = {
	Id: string,
	Def: any,
	Len: number,
	Loop: boolean,
	Next: string?,
	Steps: number,
	StepS: number,
	Count: number,
	Table: buffer,
	Stride: number,
	Side: number,
	Turn: number,
	Pace: number,
	High: number,
	Launch: number?,
	Catch: number?,
	Release: number?,
	Land: number?,
}
export type Machine = {
	Def: any,
	Inputs: number,
	Behaviours: { string },
	AttackOf: { [string]: string },
	Clip: (id: string) -> Clip?,
	Pose: (id: string, t: number, input: { number }) -> (number, number, number, number),
	Rest: (input: { number }) -> (),
}

local IN = 0.0254
local SUPPLY = 6.2e5 -- Pa above the air outside: 6.2 bar, shop air
local G = 9.81
local HZ = 240 -- steps a second the machine is worked out at
local KEEP = 4 -- every this many is kept
local SUB = 4
local DT = 1 / HZ
local NEAR = 0.0008 -- metres: a foot this near the lowest one is on the floor too
local GROUND, AIR, HELD = 0, 1, 2
local X_BYTE = string.byte("x")

local Machine = {}
local made: { [any]: Machine } = {}

local function longest(rows: { [string]: string }): number
	local steps = 0
	for _, row in rows do
		steps = math.max(steps, #row)
	end
	return steps
end

local function build(def: any): Machine
	local channels, joints = {}, {}
	local row: { [string]: number } = {}
	for k, c in def.Channels do
		local area = math.pi * (c[3] * IN / 2) ^ 2
		channels[k] = { Id = c[1], S = c[4] * IN, Out = c[5], Back = c[6], Force = SUPPLY * area }
		row[c[1]] = k
	end
	local nC = #channels
	local dead = def.Dead or 0.06
	local jointAt: { [string]: number } = {}
	for k, j in def.Joints do
		local rows = {}
		for n, id in j[3] do
			rows[n] = row[id]
		end
		local pair = #rows == 2
		local s = channels[rows[1]].S
		local S = if pair then 2 * s else s
		local L0 = if pair then 2 * (s + dead - 0.01) else s + dead
		local arm = j[4]
		local theta = 2 * math.asin(S / (2 * arm))
		local ux, uy = (arm * math.cos(theta) - arm) / S, arm * math.sin(theta) / S
		local ax, ay = arm - ux * L0, -uy * L0
		local d = math.sqrt(ax * ax + ay * ay)
		local beta = math.atan2(ay, ax)
		local joint = { Id = j[1], Rows = rows, Pair = pair, Arm = arm, S = s, L0 = L0, Theta = theta, D = d, Beta = beta, PhiS = 0, W = 2 * math.pi * j[5], Zeta = j[6] }
		joint.PhiS = beta + math.acos(math.clamp((arm * arm + d * d - (L0 + s) ^ 2) / (2 * arm * d), -1, 1))
		joints[k] = joint
		jointAt[j[1]] = k
	end
	local nJ = #joints
	local W = nJ + nC + 6 -- numbers kept at each step: joints, cylinders, then forward, height, left, yaw, pitch, mode
	local leg = def.Leg
	local hip = if leg then leg.Thigh + leg.Shank + leg.Ankle else 0
	local many = def.Contacts ~= nil
	local points = if many then #def.Contacts else 0
	local hipL, kneeL, hipR, kneeR = jointAt.hipL, jointAt.kneeL, jointAt.hipR, jointAt.kneeR

	local fly = def.Fly
	local flyRow, flyOpen, flySpeed = 0, {}, 0
	if fly then
		flyRow = row[fly.Kick]
		for n, id in fly.Grip do
			flyOpen[n] = jointAt[id]
		end
		flySpeed = math.sqrt(2 * fly.Eff * channels[flyRow].Force * channels[flyRow].S / fly.Mass)
	end

	local defs: { [string]: any } = {}
	local order: { string } = {}
	for _, c in def.Clips do
		defs[c.Id] = c
		table.insert(order, c.Id)
	end
	local function nextOf(c: any): string?
		return c.From or c.Next
	end

	-- ------------------------------------------------------------ the state, and one step of it
	local function fresh()
		return {
			xs = table.create(nC, 0), th = table.create(nJ, 0), om = table.create(nJ, 0),
			x = 0, z = 0, yaw = 0, y = 0, floor = 0, pitch = 0, mode = GROUND,
			vy = 0, vz = 0, t = 0, top = 0, goal = 0, spin = 0, catches = false, kicked = 0, openFor = 0,
			leap = nil :: any, planted = 0, footZ = 0,
			feet = table.create(points * 3, 0), last = table.create(points * 3, 0), has = false,
			down = table.create(points, false), stood = table.create(points, false),
		}
	end -- stylua: ignore

	local function openness(s: any): number
		local sum = 0
		for _, k in flyOpen do
			sum += s.th[k] / joints[k].Theta
		end
		return sum / #flyOpen
	end

	local function toward(v: number, goal: number, by: number): number
		return v + math.clamp(goal - v, -by, by)
	end

	local function launch(s: any)
		local L = s.leap
		local vy, vz
		if L and L.Hop then
			vy, vz = math.sqrt(2 * G * L.Hop), L.Along or 0
		else
			vy = math.sqrt(2 * G * math.max(0.02, fly.Leap.To[2] - fly.Centre - s.y))
			vz = fly.Leap.To[1] / (vy / G)
		end
		local k = math.min(1, flySpeed / math.sqrt(vy * vy + vz * vz)) -- it has only so much: a leap too far falls short
		local tumble = L and L.Tumble
		s.floor, s.mode, s.vy, s.vz, s.t, s.top = 0, AIR, vy * k, vz * k, 0, vy * k / G
		s.goal = tumble or (if L and L.Hop then 0 else fly.Leap.Pitch)
		s.catches = not (L and L.Hop) and fly.Leap.Catch and k == 1
		s.spin = math.abs(s.goal) / (if tumble then 2 * s.top else s.top)
	end

	-- The feet that were down and still are carry the body: it moves and turns as one piece so that they stay
	-- where they were on the floor, as nearly as they all can at once (least squares).
	local function carry(s: any, dt: number)
		local f, last, down, stood = s.feet, s.last, s.down, s.stood
		Figure.Contacts(def, s.th, f)
		local pitch = s.pitch
		if pitch ~= 0 then
			-- Its nose pitched up, about its middle.
			local c, sn, mid = math.cos(pitch), math.sin(pitch), fly.Centre
			for k = 1, points do
				local y, z = f[3 * k - 1] - mid, f[3 * k]
				f[3 * k - 1], f[3 * k] = mid + y * c + z * sn, -y * sn + z * c
			end
		end
		local low = math.huge
		for k = 1, points do
			low = math.min(low, f[3 * k - 1])
		end
		for k = 1, points do
			down[k] = f[3 * k - 1] <= low + NEAR
		end
		if fly and dt > 0 then
			local k = s.xs[flyRow]
			if s.mode == GROUND and k >= 1 and s.kicked < 1 and math.abs(s.pitch) < 0.3 then
				launch(s)
			end
			s.kicked = k
			if s.mode == HELD and openness(s) > 0.6 then
				-- It lets go: it drops, and comes round to land on its feet.
				s.mode, s.vy, s.vz, s.goal, s.catches, s.t = AIR, 0, 0, 0, false, s.top + 1
				s.spin = math.abs(s.pitch) / math.sqrt(2 * math.max(0.02, s.y - s.floor + low) / G)
			end
			if s.mode == AIR then
				s.t += dt
				s.vy -= G * dt
				s.y += s.vy * dt
				s.x += s.vz * dt * math.sin(s.yaw)
				s.z += s.vz * dt * math.cos(s.yaw)
				s.pitch = toward(s.pitch, s.goal, s.spin * dt)
				if s.catches and s.t >= s.top then
					if openness(s) < 0.45 then
						s.mode, s.vy, s.vz = HELD, 0, 0
					elseif s.t > s.top + 0.1 then
						-- Nothing to hold: it comes down.
						s.catches, s.goal, s.spin = false, 0, math.abs(s.pitch) / math.max(0.05, s.top - 0.1)
					end
				end
				if s.mode == AIR and s.vy < 0 and s.y <= s.floor - low then
					s.mode = GROUND
					s.pitch = if math.abs(s.pitch - math.pi) < 0.7 then math.pi elseif math.abs(s.pitch) < 0.7 then 0 else s.pitch
				end
			end
			if s.mode ~= GROUND then
				s.has = false
				for k = 1, points do
					stood[k] = false
				end
				return
			end
			-- On the floor on its back or its nose, it rights itself once its legs have been open a quarter of a second.
			s.openFor = if openness(s) > 0.6 then s.openFor + dt else 0
			if s.pitch ~= 0 and s.openFor > 0.25 then
				s.pitch = toward(s.pitch, 0, 9 * dt)
			end
		end
		if s.has then
			local n, ax, az, bx, bz = 0, 0, 0, 0, 0
			for k = 1, points do
				if down[k] and stood[k] then
					n += 1
					ax += last[3 * k - 2]
					az += last[3 * k]
					bx += f[3 * k - 2]
					bz += f[3 * k]
				end
			end
			if n > 0 then
				ax, az, bx, bz = ax / n, az / n, bx / n, bz / n
				local sin, cos = 0, 0
				if n > 1 then
					for k = 1, points do
						if down[k] and stood[k] then
							local px, pz, qx, qz = last[3 * k - 2] - ax, last[3 * k] - az, f[3 * k - 2] - bx, f[3 * k] - bz
							sin += px * qz - pz * qx
							cos += px * qx + pz * qz
						end
					end
				end
				local d = if n > 1 then math.atan2(sin, cos) else 0
				local cd, sd = math.cos(d), math.sin(d)
				local cx, cz = ax - (bx * cd + bz * sd), az - (-bx * sd + bz * cd)
				local cy, sy = math.cos(s.yaw), math.sin(s.yaw)
				s.x += cx * cy + cz * sy
				s.z += -cx * sy + cz * cy
				s.yaw += d
			end
		end
		for k = 1, points * 3 do
			last[k] = f[k]
		end
		for k = 1, points do
			stood[k] = down[k]
		end
		s.has = true
		s.y = s.floor - low
	end

	-- Where a leg's foot is from its hip, seen from the side: forward, and how far down.
	local function foot(h: number, k: number): (number, number)
		return leg.Thigh * math.sin(h) + leg.Shank * math.sin(h - k), leg.Thigh * math.cos(h) + leg.Shank * math.cos(h - k) + leg.Ankle
	end

	-- Moves s on by dt with these valves open (on[k]: whether valve k is).
	local function tick(s: any, on: { boolean }, dt: number)
		local xs, th, om = s.xs, s.th, s.om
		for k, c in channels do
			xs[k] = math.clamp(xs[k] + (if on[k] then dt / c.Out else -dt / c.Back), 0, 1)
		end
		local h = dt / SUB
		for k, j in joints do
			local rows = j.Rows
			local e = if j.Pair then j.S * (1 - xs[rows[1]]) + j.S * xs[rows[2]] else j.S * xs[rows[1]]
			local arm, d = j.Arm, j.D
			local phi = j.Beta + math.acos(math.clamp((arm * arm + d * d - (j.L0 + e) ^ 2) / (2 * arm * d), -1, 1))
			local want = if j.Pair then j.PhiS - phi else phi
			local w, zeta = j.W, j.Zeta
			local a, o = th[k], om[k]
			for _ = 1, SUB do
				o += (w * w * (want - a) - 2 * zeta * w * o) * h
				a += o * h
			end
			th[k], om[k] = a, o
		end
		if many then
			-- Holding on, its legs close only as far as what they hold lets them.
			if fly and fly.Hold and s.mode == HELD then
				for _, k in flyOpen do
					if th[k] < fly.Hold * joints[k].Theta then
						th[k], om[k] = fly.Hold * joints[k].Theta, 0
					end
				end
			end
			carry(s, dt)
			return
		end
		if not leg then
			return
		end
		local lz, lr = foot(th[hipL], th[kneeL])
		local rz, rr = foot(th[hipR], th[kneeR])
		if s.planted == 0 and rr > lr + 1e-5 then
			s.planted, s.footZ = 1, rz -- the weight goes over: this foot is the one on the floor now
		elseif s.planted == 1 and lr > rr + 1e-5 then
			s.planted, s.footZ = 0, lz
		end
		local z, reach = lz, lr
		if s.planted == 1 then
			z, reach = rz, rr
		end
		s.z -= z - s.footZ -- the planted foot stays; the hip moves over it
		s.footZ = z
		s.y = reach - hip
	end

	-- A tape's rows as whether each valve is open at each step: bits[step][valve].
	local function bitsOf(c: any, steps: number): { { boolean } }
		local bits = table.create(steps)
		for st = 1, steps do
			bits[st] = table.create(nC, false)
		end
		for k, ch in channels do
			local text = c.Rows[ch.Id]
			if text then
				for st = 1, math.min(steps, #text) do
					bits[st][k] = string.byte(text, st) == X_BYTE
				end
			end
		end
		return bits
	end

	-- ------------------------------------------------------------ a tape played: its table
	local function play(id: string): Clip
		local c = defs[id]
		local steps = longest(c.Rows)
		local stepS = 60 / c.Bpm / 4
		local len = steps * stepS
		local count = math.max(1, math.round(len * HZ / KEEP))
		local N = count * KEEP
		local dt = len / N
		local bits = bitsOf(c, steps)
		local s = fresh()
		if many then
			carry(s, 0)
		end
		local before = c.After or (if many then c.From else nil)
		if before then
			-- An attack is worked out from where its behaviour leaves the figure, and so is a tape that says which
			-- one it comes after: that tape run through once.
			local b = defs[before]
			local n = longest(b.Rows)
			local per = 60 / b.Bpm / 4
			local was = bitsOf(b, n)
			for i = 0, math.round(n * per * HZ) - 1 do
				tick(s, was[math.min(n, math.floor(i * DT / per + 1e-9) + 1)], DT)
			end
		end
		s.leap = c.Leap
		local perch = c.Perch or 0
		if many and perch > 0 then
			s.floor = perch
			carry(s, 0)
		end
		local data = buffer.create((count + 1) * W * 4)
		local high = 0
		local fromX, fromZ, fromYaw = 0, 0, 0
		local launchAt: number?, catchAt: number?, releaseAt: number?, landAt: number?
		for pass = if c.Loop then 0 else 2, 2 do
			fromX, fromZ, fromYaw = s.x, s.z, s.yaw
			launchAt, catchAt, releaseAt, landAt = nil, nil, nil, nil
			local was = s.mode
			for i = 0, N do
				if s.mode ~= was then
					local t = i * dt
					if s.mode == AIR and was == GROUND then
						launchAt = launchAt or t
					elseif s.mode == HELD then
						catchAt = catchAt or t
					elseif s.mode == AIR and was == HELD then
						releaseAt = releaseAt or t
					elseif s.mode == GROUND then
						landAt = t
					end
					was = s.mode
				end
				if i % KEEP == 0 then
					local o = i // KEEP * W * 4
					for k = 1, nJ do
						buffer.writef32(data, o + (k - 1) * 4, s.th[k])
					end
					for k = 1, nC do
						buffer.writef32(data, o + (nJ + k - 1) * 4, s.xs[k])
					end
					o += (nJ + nC) * 4
					-- From where it stood and the way it faced when this run of the tape began.
					local dx, dz = s.x - fromX, s.z - fromZ
					local cy, sy = math.cos(fromYaw), math.sin(fromYaw)
					buffer.writef32(data, o, -(dx * -sy) + dz * cy)
					buffer.writef32(data, o + 4, s.y)
					buffer.writef32(data, o + 8, dx * cy - dz * sy)
					buffer.writef32(data, o + 12, s.yaw - fromYaw)
					buffer.writef32(data, o + 16, s.pitch)
					buffer.writef32(data, o + 20, s.mode)
				end
				high = math.max(high, s.y - perch)
				if i < N then
					tick(s, bits[math.min(steps, math.floor(i * dt / stepS + 1e-9) + 1)], dt)
				end
			end
		end
		local last = count * W * 4
		local function at(n: number): number
			return buffer.readf32(data, last + (nJ + nC + n) * 4)
		end
		local stride, side, turn = at(0), at(2), at(3)
		if c.Loop then
			-- A loop closes: its last step is its first (it has gone round twice already, so they are a hair apart).
			for k = 0, nJ + nC - 1 do
				buffer.writef32(data, last + k * 4, buffer.readf32(data, k * 4))
			end
			buffer.writef32(data, last + (nJ + nC + 1) * 4, buffer.readf32(data, (nJ + nC + 1) * 4))
			buffer.writef32(data, last + (nJ + nC + 4) * 4, buffer.readf32(data, (nJ + nC + 4) * 4))
		end
		return {
			Id = id, Def = c, Len = len, Loop = c.Loop == true, Next = nextOf(c), Steps = steps, StepS = stepS,
			Count = count, Table = data, Stride = stride, Side = side, Turn = turn, Pace = stride / len,
			High = if many then high else 0, Launch = launchAt, Catch = catchAt, Release = releaseAt, Land = landAt,
		} -- stylua: ignore
	end

	local clips: { [string]: Clip } = {}
	local function clip(id: string): Clip?
		local got = clips[id]
		if not got and defs[id] then
			got = play(id)
			clips[id] = got
		end
		return got
	end

	local function pose(id: string, t: number, input: { number }): (number, number, number, number)
		local C = clip(id) :: Clip
		local laps, tau = 0, math.clamp(t, 0, C.Len)
		if C.Loop then
			laps = math.floor(t / C.Len)
			tau = t - laps * C.Len
		end
		local u = math.min(C.Count, tau / C.Len * C.Count)
		local i = math.min(C.Count - 1, math.floor(u))
		local f = u - i
		local data = C.Table
		local o, step = i * W * 4, W * 4
		for k = 1, nJ + nC do
			local a = buffer.readf32(data, o)
			input[k] = a + (buffer.readf32(data, o + step) - a) * f
			o += 4
		end
		local function read(n: number): number
			local a = buffer.readf32(data, o + n * 4)
			return a + (buffer.readf32(data, o + step + n * 4) - a) * f
		end
		local z, x, yaw = read(0), read(2), read(3)
		input[nJ + nC + 1] = read(1)
		input[nJ + nC + 2] = read(4)
		local mode = buffer.readf32(data, math.min(C.Count, math.round(u)) * step + (nJ + nC + 5) * 4)
		if laps == 0 then
			return x, z, yaw, mode
		end
		if not many then
			return 0, laps * C.Stride + z, 0, mode
		end
		-- Every lap moves and turns it as the one before did, from where that one left it.
		local px, pz = laps * C.Side, laps * C.Stride
		if math.abs(C.Turn) > 1e-9 then
			-- The sum of the loop's step turned 0, 1, 2 ... times.
			local nr, ni, dr, di = 1 - math.cos(laps * C.Turn), math.sin(laps * C.Turn), 1 - math.cos(C.Turn), math.sin(C.Turn)
			local den = dr * dr + di * di
			local qr, qi = (nr * dr + ni * di) / den, (ni * dr - nr * di) / den
			px, pz = C.Side * qr - C.Stride * qi, C.Side * qi + C.Stride * qr
		end
		local a = laps * C.Turn
		return px + x * math.cos(a) + z * math.sin(a), pz - x * math.sin(a) + z * math.cos(a), a + yaw, mode
	end

	local rested = fresh()
	if many then
		carry(rested, 0)
	end
	local function rest(input: { number })
		for k = 1, nJ + nC do
			input[k] = 0
		end
		input[nJ + nC + 1] = rested.y
		input[nJ + nC + 2] = 0
	end

	local behaviours, attackOf = {}, {}
	for _, id in order do
		local from = defs[id].From
		if from then
			attackOf[from] = id
		else
			table.insert(behaviours, id)
		end
	end
	return { Def = def, Inputs = nJ + nC + 2, Behaviours = behaviours, AttackOf = attackOf, Clip = clip, Pose = pose, Rest = rest }
end

function Machine.Of(def: any): Machine
	local got = made[def]
	if not got then
		got = build(def)
		made[def] = got
	end
	return got
end

return Machine
