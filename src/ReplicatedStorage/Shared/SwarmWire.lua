--!strict
--!native
--[[
	SwarmWire: how the Hatchlings' swarm gets from the server to the clients: a
	few packets of a kilobyte at most, ten times a second, over an unreliable
	remote (a lost one is put right by the next). No instance is made for a
	spider. check_wire.mjs (the level viewer's) holds what comes out against what went in.

	Server
	  Pack(clock, spiders) -> { buffer }   SwarmMind's spiders, each packet no bigger than an unreliable remote
	                                 takes. clock: the swarm's, in seconds
	  For(clock, spiders, x, y, z, range, beat) -> { buffer }   what somebody there is sent at one beat (Beat seconds
	                                 apart, counted by beat): the nearest every time, the others within range by turns
	Client
	  New() -> Mirror                what this client knows of the swarm
	  Take(mirror, packet, now)      a packet that came in; now: seconds, any clock that runs on
	  Step(mirror, now)              puts every one where it was a moment ago (as long as its packets are apart, and a
	                                 little more, so that the next is always there already)
	  mirror.Seen[id]                each one: X, Y, Z, NX, NY, NZ, FX, FY, FZ (on its surface, out of it, ahead),
	                                 Phase, Since, Moving, Size, Id
	  mirror.Clock                   the swarm's clock as it is shown

	Between two packets one goes along a curve that leaves and arrives the way it faces, so it goes round a corner
	and not through it. One that nothing is heard of for GONE seconds is no longer there.

	A spider is 14 bytes: its number (2), what it does and whether it moves (1), its size (1), seconds in that phase
	(1), where (6, to a 20th of a stud), out of its surface (2) and ahead (1).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SwarmMind = require(ReplicatedStorage.Source.Shared.SwarmMind)

local BYTES = 14
local HEAD = 4 -- bytes before the first: the clock
local MOST = 68 -- spiders in a packet: 956 bytes (an unreliable remote drops what is over 1000)
local FINE = 20 -- steps to a stud
local SPARE = 0.05 -- seconds shown later than its packets are apart
local LEAST, LONGEST = 0.12, 0.6 -- seconds shown late, at least and at most
local DRIFT = 0.25 -- seconds that may change by, each second
local GONE = 0.9 -- seconds
local JUMP = 14 -- studs between two packets: it was put there, it did not go
local TAU = 2 * math.pi
local AIR = table.freeze({ Leap = true, Drop = true, Hold = true, Dead = true })

type Sample = { T: number, X: number, Y: number, Z: number, NX: number, NY: number, NZ: number, FX: number, FY: number, FZ: number, Phase: string, Since: number, Moving: boolean }
export type Seen = {
	Id: number,
	X: number,
	Y: number,
	Z: number,
	NX: number,
	NY: number,
	NZ: number,
	FX: number,
	FY: number,
	FZ: number,
	Phase: string,
	Since: number,
	Moving: boolean,
	Size: number,
	Grown: number?, -- drawn so many times as large: only one on your own eyes (HatchlingController)
	_samples: { Sample },
	_late: number, -- seconds it is shown late
	_apart: number, -- seconds between its packets
}
export type Mirror = { Seen: { [number]: Seen }, Count: number, Clock: number, _ahead: number?, _now: number }

local numberOf: { [string]: number } = {}
for n, phase in SwarmMind.Phases do
	numberOf[phase] = n
end

local Wire = {}
Wire.Beat = 0.1 -- seconds between two packets

-- Two ways along a surface, from its normal alone, so both ends mean the same by an angle.
local function along(nx: number, ny: number, nz: number): (number, number, number, number, number, number)
	local ax, ay, az = 1, 0, 0
	if math.abs(nx) > 0.7 then
		ax, ay, az = 0, 1, 0
	end
	local off = ax * nx + ay * ny + az * nz
	ax, ay, az = ax - nx * off, ay - ny * off, az - nz * off
	local long = math.sqrt(ax * ax + ay * ay + az * az)
	ax, ay, az = ax / long, ay / long, az / long
	return ax, ay, az, ny * az - nz * ay, nz * ax - nx * az, nx * ay - ny * ax
end

-- A direction in two bytes (folded on to a square: an octahedron laid flat).
local function sign(v: number): number
	return if v < 0 then -1 else 1
end
local function fold(x: number, y: number, z: number): (number, number)
	local all = math.abs(x) + math.abs(y) + math.abs(z)
	if all < 1e-6 then
		return 127, 127
	end
	local u, v = x / all, z / all
	if y < 0 then
		u, v = (1 - math.abs(v)) * sign(u), (1 - math.abs(u)) * sign(v)
	end
	return math.floor(127.5 + u * 127), math.floor(127.5 + v * 127)
end
local function unfold(a: number, b: number): (number, number, number)
	local u, v = (a - 127) / 127, (b - 127) / 127
	local y = 1 - math.abs(u) - math.abs(v)
	if y < 0 then
		u, v = (1 - math.abs(v)) * sign(u), (1 - math.abs(u)) * sign(v)
	end
	local long = math.max(1e-6, math.sqrt(u * u + y * y + v * v))
	return u / long, y / long, v / long
end

local function step(v: number): number
	return math.clamp(math.floor(v * FINE + 0.5), -32768, 32767)
end

function Wire.Pack(clock: number, spiders: { any }): { buffer }
	local first, last = 1, #spiders
	local packets = {}
	while first <= last do
		local many = math.min(MOST, last - first + 1)
		local packet = buffer.create(HEAD + many * BYTES)
		buffer.writef32(packet, 0, clock)
		for n = 0, many - 1 do
			local s, at = spiders[first + n], HEAD + n * BYTES
			buffer.writeu16(packet, at, s.Id)
			buffer.writeu8(packet, at + 2, numberOf[s.Phase] + (if s.Moving then 16 else 0))
			buffer.writeu8(packet, at + 3, math.clamp(math.floor(s.Size * 100 + 0.5), 0, 255))
			buffer.writeu8(packet, at + 4, math.floor(math.clamp(s.Since, 0, 12.7) * FINE + 0.5))
			buffer.writei16(packet, at + 5, step(s.X))
			buffer.writei16(packet, at + 7, step(s.Y))
			buffer.writei16(packet, at + 9, step(s.Z))
			local a, b = fold(s.NX, s.NY, s.NZ)
			buffer.writeu8(packet, at + 11, a)
			buffer.writeu8(packet, at + 12, b)
			local ax, ay, az, bx, by, bz = along(unfold(a, b))
			local turn = math.atan2(s.FX * bx + s.FY * by + s.FZ * bz, s.FX * ax + s.FY * ay + s.FZ * az)
			buffer.writeu8(packet, at + 13, math.floor(turn / TAU * 256 + 0.5) % 256)
		end
		table.insert(packets, packet)
		first += many
	end
	return packets
end

local near: { { any } } = {} -- used again each time
function Wire.For(clock: number, spiders: { any }, x: number, y: number, z: number, range: number, beat: number): { buffer }
	table.clear(near)
	for _, s in spiders do
		local far = (s.X - x) ^ 2 + (s.Y - y) ^ 2 + (s.Z - z) ^ 2
		if far <= range * range then
			table.insert(near, { s, far })
		end
	end
	if #near > MOST then
		table.sort(near, function(a, b)
			return if a[2] ~= b[2] then a[2] < b[2] else a[1].Id < b[1].Id
		end)
	end
	local list = {}
	for n, e in near do
		if n <= MOST or (e[1].Id + beat) % 2 == 0 then
			table.insert(list, e[1])
		end
	end
	return Wire.Pack(clock, list)
end

function Wire.New(): Mirror
	return { Seen = {}, Count = 0, Clock = 0, _ahead = nil, _now = 0 }
end

function Wire.Take(mirror: Mirror, packet: buffer, now: number)
	local many = (buffer.len(packet) - HEAD) // BYTES
	local clock = buffer.readf32(packet, 0)
	-- How far the swarm's clock is ahead of this one: by the packet that came quickest, let go of slowly.
	local ahead = clock - now
	local was = mirror._ahead
	mirror._ahead = if was and math.abs(ahead - was) < 2 then math.max(ahead, was - 0.0005) else ahead
	for n = 0, many - 1 do
		local at = HEAD + n * BYTES
		local id, what = buffer.readu16(packet, at), buffer.readu8(packet, at + 2)
		local phase = SwarmMind.Phases[what % 16]
		if not phase then
			continue
		end
		local nx, ny, nz = unfold(buffer.readu8(packet, at + 11), buffer.readu8(packet, at + 12))
		local ax, ay, az, bx, by, bz = along(nx, ny, nz)
		local turn = buffer.readu8(packet, at + 13) / 256 * TAU
		local c, s = math.cos(turn), math.sin(turn)
		local sample: Sample = {
			T = clock,
			X = buffer.readi16(packet, at + 5) / FINE,
			Y = buffer.readi16(packet, at + 7) / FINE,
			Z = buffer.readi16(packet, at + 9) / FINE,
			NX = nx,
			NY = ny,
			NZ = nz,
			FX = ax * c + bx * s,
			FY = ay * c + by * s,
			FZ = az * c + bz * s,
			Phase = phase,
			Since = buffer.readu8(packet, at + 4) / FINE,
			Moving = what >= 16,
		}
		local seen = mirror.Seen[id]
		if not seen then
			seen = {
				Id = id,
				X = sample.X,
				Y = sample.Y,
				Z = sample.Z,
				NX = nx,
				NY = ny,
				NZ = nz,
				FX = sample.FX,
				FY = sample.FY,
				FZ = sample.FZ,
				Phase = phase,
				Since = sample.Since,
				Moving = sample.Moving,
				Size = buffer.readu8(packet, at + 3) / 100,
				_samples = {},
				_late = LEAST,
				_apart = 0.1,
			}
			mirror.Seen[id] = seen
			mirror.Count += 1
		end
		local samples = seen._samples
		local last = samples[#samples]
		if last and clock <= last.T then -- overtaken on its way: what is known is newer
			continue
		end
		if last then
			-- As far apart as they come, at once when further, slowly when nearer; one lost is not further.
			local apart = clock - last.T
			seen._apart = if apart > seen._apart then math.min(apart, seen._apart * 2.1) else seen._apart + (apart - seen._apart) * 0.15
		end
		table.insert(samples, sample)
	end
end

local function put(seen: Seen, s: Sample, late: number)
	seen.X, seen.Y, seen.Z = s.X, s.Y, s.Z
	seen.NX, seen.NY, seen.NZ = s.NX, s.NY, s.NZ
	seen.FX, seen.FY, seen.FZ = s.FX, s.FY, s.FZ
	seen.Phase, seen.Moving, seen.Since = s.Phase, s.Moving, s.Since + late
end

function Wire.Step(mirror: Mirror, now: number)
	local ahead = mirror._ahead
	if not ahead then
		return
	end
	local dt = math.clamp(now - mirror._now, 0, 0.25)
	mirror._now = now
	mirror.Clock = now + ahead
	for id, seen in mirror.Seen do
		local samples = seen._samples
		if now + ahead - samples[#samples].T > GONE then
			mirror.Seen[id] = nil
			mirror.Count -= 1
			continue
		end
		local want = math.clamp(seen._apart + SPARE, LEAST, LONGEST)
		seen._late += math.clamp(want - seen._late, -DRIFT * dt, DRIFT * dt)
		local t = now + ahead - seen._late
		while #samples > 1 and samples[2].T <= t do
			table.remove(samples, 1)
		end
		local a, b = samples[1], samples[2]
		if not b or t <= a.T then
			put(seen, a, math.max(0, t - a.T))
			continue
		end
		local w = (t - a.T) / (b.T - a.T)
		local dx, dy, dz = b.X - a.X, b.Y - a.Y, b.Z - a.Z
		local far = math.sqrt(dx * dx + dy * dy + dz * dz)
		if far > JUMP then
			put(seen, a, t - a.T)
			continue
		end
		put(seen, a, t - a.T)
		seen.X, seen.Y, seen.Z = a.X + dx * w, a.Y + dy * w, a.Z + dz * w
		if far > 0.05 and not (AIR[a.Phase] or AIR[b.Phase]) then
			-- It leaves and arrives the way it faces.
			local u, v = w * (1 - w) * (1 - w) * far, -w * w * (1 - w) * far
			local bend = w * w * (3 - 2 * w)
			seen.X = a.X + dx * bend + a.FX * u + b.FX * v
			seen.Y = a.Y + dy * bend + a.FY * u + b.FY * v
			seen.Z = a.Z + dz * bend + a.FZ * u + b.FZ * v
		end
		local nx, ny, nz = a.NX + (b.NX - a.NX) * w, a.NY + (b.NY - a.NY) * w, a.NZ + (b.NZ - a.NZ) * w
		if nx * nx + ny * ny + nz * nz < 0.02 then -- right over: by its side
			nx, nz = nx + a.FZ, nz - a.FX
		end
		seen.NX, seen.NY, seen.NZ = nx, ny, nz
		seen.FX, seen.FY, seen.FZ = a.FX + (b.FX - a.FX) * w, a.FY + (b.FY - a.FY) * w, a.FZ + (b.FZ - a.FZ) * w
		seen.Moving = a.Moving or b.Moving
	end
end

return Wire
