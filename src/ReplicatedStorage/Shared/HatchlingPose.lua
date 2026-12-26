--!strict
--!native
--[[
	HatchlingPose: how a Hatchling looks while it does what SwarmMind says: which
	tape of its machine it plays, how it stands on a floor, a wall or a ceiling,
	and with how many parts. The game's clients (Components/Hatchling) and the
	level viewer (tools/level-viewer/hatchlings.mjs) both draw it by this.

	  Defs                                     the spider whole, and its two plainer bodies (Machines/SpiderFigure)
	  Tape(phase, since, moving, clock, id) -> tape, seconds
	      since: seconds in that phase; clock: seconds that go on for all of them; id: its own number, so that
	      no two step in time
	  Fill(phase, since, moving, clock, id, input)      that pose's inputs, for Parts (Inputs() of them)
	  Shared(phase, since, moving, clock, id) -> input  the same, worked out once for all that go in step at that
	      clock (STEPS of them do not): for drawing a crowd. Good until the next call
	  Place(x, y, z, nx, ny, nz, fx, fy, fz, out) -> place     Figure's place: at a point of a surface, n out of it, f ahead
	  Cover(x, y, z, lx, ly, lz, ux, uy, uz, since, settings, clock, id) -> x, y, z, nx, ny, nz, fx, fy, fz, grown     where one is
	      that is on the face you see through: x, y, z your eyes, l the way you look, u up on your screen; grown: times its size.
	      First it clings right before your eyes, its head leaning in to you (CoverLean), and writhes (CoverWrithe); after GRAB
	      seconds it crawls about over what you see (FaceGrow, FaceSide, FaceUp)
	  Round(x, y, z, lx, ly, lz, since, settings, clock, id) -> the same nine     where one is on somebody else's head: x, y, z its
	      middle, l the way it looks. It crawls about that the same way
	  Crawl(clock, id) -> x, y, fx, fy, pace, gone     that way: -1..1 to the side and up, where its head points, how fast
	      (about 1), and the seconds of walking so far
	  Parts(detail, input, place, size, damage?, out?) -> { Part }     detail: 1 whole to 3 plainest
	  Skin(detail, settings) -> { Detail } | nil     how fine its Skin is (Machines/Skin), if it has one; settings: HatchlingConfig
	  Scale(size) -> number                    studs to a metre of the model
	  Detail(rank, far, settings) -> detail    for the rank-th nearest (from 1), so many studs off
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Machines = ReplicatedStorage.Source.Shared.Machines
local Def = require(Machines.SpiderFigure)
local Figure = require(Machines.Figure)
local Machine = require(Machines.Machine)

local RATE = 1.6 -- times the scuttle tape's own speed: as fast as the eye still sees legs step
local STEP = 60 / 240 / 4 -- seconds a step of the leap's and the dead tape takes
local SPREAD, SHUT, HELD = 5 * STEP, 11 * STEP, 27 * STEP -- in the leap's tape: legs spread; they shut round a face; just before it lets go
local KICKS = 9 * STEP -- in the dead tape: past its stagger
local GRAB, LETS = 0.9, 0.7 -- seconds it clings to a face, and then takes to begin to crawl
local SHORT = 1.7 -- seconds from one stop to the next as it crawls there

local STEPS = 12 -- how many ways of being out of step there are

local HEIGHT = #Def.Joints + #Def.Channels + 1 -- the input that is its height; its pitch comes after

local Pose = {}

local function plainer(k: number): any
	local def: any = table.clone(Def :: any)
	local less = (Def :: any).Plainer[k]
	def.Bones, def.Parts, def.Spans = less.Bones, less.Parts, less.Spans
	def.Skin, def.SkinToo = less.Skin, less.SkinToo
	return def
end
Pose.Defs = { Def :: any, plainer(1), plainer(2) }

local machine = Machine.Of(Def)

function Pose.Inputs(): number
	return Figure.Inputs(Def)
end

function Pose.Crawl(clock: number, id: number): (number, number, number, number, number, number)
	local t = clock + id * 7.31
	local beat = 2 * math.pi / SHORT
	local gone = t - 0.85 * math.sin(beat * t) / beat -- a run, then it all but stands
	local pace = 1 - 0.85 * math.cos(beat * t)
	local a, b = 1.15 + id % 5 * 0.07, 1.73 + id % 3 * 0.11
	local fx, fy = a * math.cos(gone * a + id), b * math.cos(gone * b + id * 2.4)
	local long = math.max(1e-3, math.sqrt(fx * fx + fy * fy))
	return math.sin(gone * a + id), math.sin(gone * b + id * 2.4), fx / long, fy / long, pace, gone
end

-- 0 while it clings, 1 once it crawls.
local function loose(since: number): number
	local s = math.clamp((since - GRAB) / LETS, 0, 1)
	return s * s * (3 - 2 * s)
end

function Pose.Tape(phase: string, since: number, moving: boolean, clock: number, id: number): (string, number)
	if phase == "Dead" then
		return "dead", KICKS + since
	elseif phase == "Leap" or phase == "Drop" then
		return "attackIdle", math.min(SPREAD + since, SHUT)
	elseif phase == "Hold" and since > GRAB + LETS / 2 then
		local _, _, _, _, pace, gone = Pose.Crawl(clock, id)
		if pace > 0.3 then
			return "scuttle", gone * RATE
		end
		return "idle", clock + id % STEPS * 1.618
	elseif phase == "Hold" then
		return "attackIdle", math.min(SHUT + since, HELD)
	elseif moving then
		return "scuttle", clock * RATE + id % STEPS * 0.137
	end
	return "idle", clock + id % STEPS * 1.618
end

function Pose.Fill(phase: string, since: number, moving: boolean, clock: number, id: number, input: { number })
	local tape, t = Pose.Tape(phase, since, moving, clock, id)
	machine.Pose(tape, t, input)
	input[HEIGHT] = 0 -- where it is says that
	if phase ~= "Dead" then
		input[HEIGHT + 1] = 0 -- and which way it stands; only a dead one turns over on its own
	end
end

local own = table.create(Figure.Inputs(Def), 0)
local shared: { [number]: { At: number, Input: { number } } } = {}
function Pose.Shared(phase: string, since: number, moving: boolean, clock: number, id: number): { number }
	if phase == "Dead" or phase == "Leap" or phase == "Drop" or phase == "Hold" then
		Pose.Fill(phase, since, moving, clock, id, own)
		return own
	end
	local key = id % STEPS + (if moving then STEPS else 0)
	local kept = shared[key]
	if not kept then
		kept = { At = -1, Input = table.create(Figure.Inputs(Def), 0) }
		shared[key] = kept
	end
	if kept.At ~= clock then
		kept.At = clock
		Pose.Fill(phase, since, moving, clock, id, kept.Input)
	end
	return kept.Input
end

function Pose.Place(x: number, y: number, z: number, nx: number, ny: number, nz: number, fx: number, fy: number, fz: number, out: { number }): { number }
	local long = math.max(1e-6, math.sqrt(nx * nx + ny * ny + nz * nz))
	nx, ny, nz = nx / long, ny / long, nz / long
	local off = fx * nx + fy * ny + fz * nz
	fx, fy, fz = fx - nx * off, fy - ny * off, fz - nz * off
	long = math.sqrt(fx * fx + fy * fy + fz * fz)
	if long < 1e-3 then -- half way through turning right round: any way along the surface
		fx, fy, fz = ny, -nx, 0
		if math.abs(nz) > 0.9 then
			fx, fy, fz = nz, 0, -nx
		end
		long = math.max(1e-6, math.sqrt(fx * fx + fy * fy + fz * fz))
	end
	fx, fy, fz = fx / long, fy / long, fz / long
	out[1], out[2], out[3] = x, y, z
	out[4], out[5], out[6] = ny * fz - nz * fy, nz * fx - nx * fz, nx * fy - ny * fx -- its left: up x front
	out[7], out[8], out[9] = nx, ny, nz
	out[10], out[11], out[12] = fx, fy, fz
	return out
end

function Pose.Cover(x: number, y: number, z: number, lx: number, ly: number, lz: number, ux: number, uy: number, uz: number, since: number, settings: any, clock: number, id: number)
	local free = loose(since)
	local writhe = math.rad(settings.CoverWrithe) * (1 - free)
	local ahead = settings.Cover + 0.08 * (id % 3) * free -- each its own way off, so that two can pass
	local lean = math.rad(settings.CoverLean) * (1 - free) + writhe * math.sin(since * 23)
	local side, rise, fx, fy = Pose.Crawl(clock, id)
	side, rise = side * settings.FaceSide * free, rise * settings.FaceUp * free
	local roll = writhe * math.sin(since * 17 + 1) + math.atan2(fx, fy) * free
	-- What is to the side on your screen (l x u), and its up and its side turned by the roll.
	local sx, sy, sz = ly * uz - lz * uy, lz * ux - lx * uz, lx * uy - ly * ux
	local c, s = math.cos(roll), math.sin(roll)
	x, y, z = x + lx * ahead + sx * side + ux * rise, y + ly * ahead + sy * side + uy * rise, z + lz * ahead + sz * side + uz * rise
	ux, uy, uz = ux * c + sx * s, uy * c + sy * s, uz * c + sz * s
	c, s = math.cos(lean), math.sin(lean)
	return x,
		y,
		z,
		lx * c + ux * s,
		ly * c + uy * s,
		lz * c + uz * s,
		ux * c - lx * s,
		uy * c - ly * s,
		uz * c - lz * s,
		settings.CoverGrow + (settings.FaceGrow - settings.CoverGrow) * free
end

function Pose.Round(x: number, y: number, z: number, lx: number, ly: number, lz: number, since: number, settings: any, clock: number, id: number)
	local free, cling = loose(since), settings.Cling
	-- To its side, level, and up from there.
	local sx, sz = -lz, lx
	local long = math.max(1e-3, math.sqrt(sx * sx + sz * sz))
	sx, sz = sx / long, sz / long
	local ux, uy, uz = -sz * ly, sz * lx - sx * lz, sx * ly
	local side, rise, fx, fy = Pose.Crawl(clock, id)
	fx, fy = fx * free, fy * free + (1 - free)
	local a, b = side * 1.3 * free, rise * 0.7 * free
	local ca, sa, cb, sb = math.cos(a), math.sin(a), math.cos(b), math.sin(b)
	local ox, oy, oz = lx * ca + sx * sa, ly * ca, lz * ca + sz * sa -- out of the head there, level
	local nx, ny, nz = ox * cb + ux * sb, oy * cb + uy * sb, oz * cb + uz * sb
	return x + nx * cling,
		y + ny * cling,
		z + nz * cling,
		nx,
		ny,
		nz,
		(sx * ca - lx * sa) * fx + (ux * cb - ox * sb) * fy,
		-ly * sa * fx + (uy * cb - oy * sb) * fy,
		(sz * ca - lz * sa) * fx + (uz * cb - oz * sb) * fy
end

function Pose.Skin(detail: number, settings: any): { Detail: number }?
	if not Pose.Defs[detail].Skin then
		return nil
	end
	return { Detail = if detail == 1 then settings.Skin.Detail else settings.Skin.Simple }
end

function Pose.Scale(size: number): number
	return size / Def.Stud
end

function Pose.Parts(detail: number, input: { number }, place: { number }, size: number, damage: number?, out: { Figure.Part }?): { Figure.Part }
	return Figure.Parts(Pose.Defs[detail], input, place, size / Def.Stud, damage, out)
end

function Pose.Detail(rank: number, far: number, settings: any): number
	if rank <= settings.Near and far <= settings.NearRange then
		return 1
	end
	return if rank <= settings.Near + settings.Middle then 2 else 3
end

return Pose
