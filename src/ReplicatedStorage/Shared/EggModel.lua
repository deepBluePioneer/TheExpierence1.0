--!strict
--[[
	EggModel: the shape of a Hatchery egg, as plain data: a foot bolted to the
	floor, a body of eight staves with a lamp inside that shows through the
	seams, a deck on a lift, and four petals that open over the top. It is the
	teardown's egg (Shared/Machines/EggFigure) stood where the generator laid it.
	The game makes Parts of it (the museum's Builder, then Components/Egg on each
	client) and the level viewer (tools/level-viewer) draws the same list, so
	both show the same egg.

	  Def, Names, Inputs          its figure, its parts' names in the order Parts gives them, how many inputs it has
	  Machine()                   its machine (Shared/Machines/Machine), which plays its tapes
	  Rest() -> input             every valve shut: do not change it
	  Parts(egg, input?, damage?, out?) -> { Part }   where each part is now, in the world
	      egg: { x, y, z (the floor under its middle), size, turn, lean, leanTo } (Museum/Eggs)
	      input: what its machine says (EggFeel.Pose); none: shut. damage: 0 whole (Figure)
	  Place(egg) -> place         Figure's place, for its Skin (Machines/Skin): good until the next call of either
	  Scale(egg) -> number        studs to a metre of the model
	  Extent(egg) -> reach, high  studs from its middle to the furthest it gets sideways in any of its tapes,
	                              and from the floor to the highest
	  Reach(egg), High(egg)       each alone
	  Deck(egg, lift) -> number   how high the top of its deck is, the lift that far up (0 to 1): an egg that stands upright

	A Part is Figure's: Name, Shape ("Ball", "Block", "Rod" or "Wedge"), Size, At, Right,
	Up, Color, Mat, Stage, Gone, Glow.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local Def = require(ReplicatedStorage.Source.Shared.Machines.EggFigure)
local Figure = require(ReplicatedStorage.Source.Shared.Machines.Figure)
local Machine = require(ReplicatedStorage.Source.Shared.Machines.Machine)

export type Egg = { x: number, y: number, z: number, size: number, turn: number, lean: number, leanTo: number }
export type Part = Figure.Part

local SCALE = 1 / Def.Stud -- studs to a metre of the model
local IN = 0.0254
local WAYS = 32 -- ways round that are tried; between two of them it is under a two hundredth more
local EVERY = 1 / 60 -- seconds between the poses of a tape that are measured: as its machine keeps them
local TIPS = 8 -- ways an egg may lean that its height is measured for

local EggModel = {}

EggModel.Def = Def
EggModel.Names = Figure.Names(Def)
EggModel.Inputs = Figure.Inputs(Def)

local machine: Machine.Machine? = nil
function EggModel.Machine(): Machine.Machine
	local made = machine or Machine.Of(Def)
	machine = made
	return made
end

local rest: { number }? = nil
function EggModel.Rest(): { number }
	local input = rest
	if not input then
		input = table.create(EggModel.Inputs, 0)
		EggModel.Machine().Rest(input)
		rest = input
	end
	return input
end

local place = table.create(12, 0)

-- Where it stands: turned about its height, then leant about its foot, its top going leanTo.
local function stand(egg: Egg): { number }
	Figure.Place(egg.x, egg.y, egg.z, egg.turn, place)
	local lx, lz = egg.lean * math.cos(egg.leanTo), egg.lean * math.sin(egg.leanTo)
	local angle = math.sqrt(lx * lx + lz * lz)
	if angle > 1e-6 then
		local ax, az = lz / angle, -lx / angle
		local cosA, sinA = math.cos(angle), math.sin(angle)
		for n = 4, 10, 3 do
			local x, y, z = place[n], place[n + 1], place[n + 2]
			local along = (ax * x + az * z) * (1 - cosA)
			place[n] = x * cosA - az * y * sinA + ax * along
			place[n + 1] = y * cosA + (az * x - ax * z) * sinA
			place[n + 2] = z * cosA + ax * y * sinA + az * along
		end
	end
	return place
end

EggModel.Place = stand

function EggModel.Scale(egg: Egg): number
	return SCALE * egg.size
end

function EggModel.Parts(egg: Egg, input: { number }?, damage: number?, out: { Part }?): { Part }
	return Figure.Parts(Def, input or EggModel.Rest(), stand(egg), SCALE * egg.size, damage, out)
end

-- How far a part gets along a way (nx, ny, nz), from its middle.
local function along(p: Part, nx: number, ny: number, nz: number): number
	local r, u, s = p.Right, p.Up, p.Size
	local bx, by, bz = r[2] * u[3] - r[3] * u[2], r[3] * u[1] - r[1] * u[3], r[1] * u[2] - r[2] * u[1]
	local a = s[1] / 2 * (r[1] * nx + r[2] * ny + r[3] * nz)
	local b = s[2] / 2 * (u[1] * nx + u[2] * ny + u[3] * nz)
	local c = s[3] / 2 * (bx * nx + by * ny + bz * nz)
	if p.Shape == "Block" then
		return math.abs(a) + math.abs(b) + math.abs(c)
	elseif p.Shape == "Wedge" then -- its top is only at its back
		return math.abs(a) + math.max(math.abs(c) - b, b + c)
	elseif p.Shape == "Rod" then
		return math.abs(b) + math.sqrt(a * a + c * c)
	end
	return math.sqrt(a * a + b * b + c * c)
end

local function ends(parts: { Part }, egg: Egg): (number, number)
	local reach, high = 0, 0
	for _, p in parts do
		if p.Gone then
			continue
		end
		high = math.max(high, p.At[2] - egg.y + along(p, 0, 1, 0))
		local cx, cz = p.At[1] - egg.x, p.At[3] - egg.z
		for way = 1, WAYS do
			local nx, nz = math.cos(way / WAYS * 2 * math.pi), math.sin(way / WAYS * 2 * math.pi)
			reach = math.max(reach, cx * nx + cz * nz + along(p, nx, 0, nz))
		end
	end
	return reach, high
end

-- The poses of its tapes in which it reaches furthest each way round, and stands highest, found once on an
-- egg that stands upright: an egg that leans is widest in another of them than one that does not.
local extreme: { { number } }? = nil

local function extremes(): { { number } }
	if extreme then
		return extreme
	end
	local m = EggModel.Machine()
	local unit = { x = 0, y = 0, z = 0, size = 1, turn = 0, lean = 0, leanTo = 0 }
	local input = table.create(EggModel.Inputs, 0)
	local scratch: { Part }? = nil
	-- The ways it is measured along: round it, level; straight up; and up but tipped each way as far as an egg leans.
	local ways: { { number } } = {}
	for way = 1, WAYS do
		table.insert(ways, { math.cos(way / WAYS * 2 * math.pi), 0, math.sin(way / WAYS * 2 * math.pi) })
	end
	table.insert(ways, { 0, 1, 0 })
	local tip = math.rad(EggConfig.Tilt)
	for way = 1, TIPS do
		local round = way / TIPS * 2 * math.pi
		table.insert(ways, { math.sin(tip) * math.cos(round), math.cos(tip), math.sin(tip) * math.sin(round) })
	end
	local most: { number } = table.create(#ways, -1) -- the furthest yet each way
	local from: { number } = table.create(#ways, 0) -- which pose that was
	local poses: { { number } } = {}
	for _, c in Def.Clips do
		local clip = m.Clip(c.Id) :: Machine.Clip
		for n = 0, math.ceil(clip.Len / EVERY) do
			m.Pose(c.Id, math.min(clip.Len, n * EVERY), input)
			scratch = EggModel.Parts(unit, input, 0, scratch)
			local kept = false
			local function keep(k: number, far: number)
				if far > most[k] + 1e-4 then
					if not kept then
						kept = true
						table.insert(poses, table.clone(input))
					end
					most[k], from[k] = far, #poses
				end
			end
			for _, p in scratch :: { Part } do
				for k, way in ways do
					local nx, ny, nz = way[1], way[2], way[3]
					keep(k, p.At[1] * nx + p.At[2] * ny + p.At[3] * nz + along(p, nx, ny, nz))
				end
			end
		end
	end
	-- Only those that are still the furthest some way.
	local list: { { number } }, seen: { [number]: boolean } = {}, {}
	for k = 1, #ways do
		if not seen[from[k]] then
			seen[from[k]] = true
			table.insert(list, poses[from[k]])
		end
	end
	extreme = list
	return list
end

function EggModel.Extent(egg: Egg): (number, number)
	-- A list of its own: a list of parts is of one size of egg (Figure.Parts).
	local parts: { Part }? = nil
	local reach, high = 0, 0
	for _, pose in extremes() do
		parts = EggModel.Parts(egg, pose, 0, parts)
		local r, h = ends(parts :: { Part }, egg)
		reach, high = math.max(reach, r), math.max(high, h)
	end
	-- A hair more: between the poses that were measured it shakes on its stops.
	return reach * 1.01, high * 1.01
end

function EggModel.Reach(egg: Egg): number
	local reach = EggModel.Extent(egg)
	return reach
end

function EggModel.High(egg: Egg): number
	local _, high = EggModel.Extent(egg)
	return high
end

-- The deck's top over the floor, in the model: the lift down, and how far the lift takes it.
local liftStroke = 0
for _, ch in Def.Channels do
	if ch[1] == "lift" then
		liftStroke = ch[4] * IN
	end
end
EggModel.DeckLow = Def.Deck or 0 -- metres, set below from its parts when the figure does not say
EggModel.Lift = liftStroke

function EggModel.Deck(egg: Egg, lift: number): number
	return egg.y + egg.size * SCALE * (EggModel.DeckLow + liftStroke * math.clamp(lift, 0, 1))
end

return EggModel
