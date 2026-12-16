--!strict
--[[
	TentacleBall component (client, visual only).

	One per ball tagged Tags.TentacleBall. Covers the whole ball in jointed
	Verlet worms ("necklaces of beads") and renders them with pooled parts.
	Created and destroyed by TentacleBallController's tag handler, so it
	follows the ball streaming in and out.

	Per fixed step, for every worm:
	  integrate -> rest-pose pull -> squirm wave -> reach toward nearby player
	  -> twitch -> relax (lengths, joint bend, body sphere, floor)
	  -> world collision via the DistanceField -> push out of characters.
	Worm-vs-worm collision (SpatialHash) runs in the controller across all balls.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VerletChain = require(ReplicatedStorage.Source.Verlet.VerletChain)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)
local LimbLibrary = require(script.Parent.LimbLibrary)

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local TAU = math.pi * 2
local TELEPORT_DISTANCE = 12 -- the ball moved further than this in one frame = teleported
-- Body parts are long along +Y (shoulder/hip end up). This turns a lookAt frame
-- (-Z toward the tip) so the part's -Y points down the worm.
local LIMB_ALIGN = CFrame.Angles(math.pi / 2, 0, 0)

type PartCache = {
	GetPart: (self: PartCache) -> BasePart,
	ReturnPart: (self: PartCache, part: BasePart) -> (),
}

-- Which imgizmo groups to draw (shared with the Iris panel).
export type DebugDraw = {
	Enabled: boolean,
	Body: boolean,
	Velocity: boolean,
	Forward: boolean,
	Spin: boolean,
	Ground: boolean,
	Chains: boolean,
	Pushed: boolean,
	Label: boolean,
	Chunks: boolean,
	Grips: boolean,
	Brain: boolean?,
	Recovery: boolean?,
}

export type StepContext = {
	Time: number,
	Field: DistanceField.DistanceField,
	Characters: { Vector3 }, -- character root positions (pushers)
	ReachTarget: Vector3?, -- nearest player's root, if any
	GrabParams: RaycastParams, -- what grabbing hands may hold on to
}

type Limb = {
	Chain: VerletChain.VerletChain,
	LocalRoot: Vector3,
	LocalDirection: Vector3,
	LocalSideA: Vector3,
	LocalSideB: Vector3,
	Phase: number,
	SpeedScale: number, -- each worm squirms at its own pace
	NoiseSeed: number, -- drives its own bursts of squirming
	-- Life: each worm rests and moves on its own schedule (see _updateLife)
	Mode: string, -- "Idle" | "Wave" | "Curl" | "Shiver" | "Grope"
	ModeTimer: number, -- seconds left in the current mode
	Activity: number, -- 0..1 eased in/out so moves start and stop smoothly
	MaskFrom: number, -- first bead that moves in this move
	MaskTo: number, -- last bead that moves
	CurlDirection: Vector3, -- ball-local sideways direction for curls
	Neighbors: { number }, -- nearby worms on the ball (contagion)
	-- Grabbing: "None" | "Reach" (hand travelling to the grip, IK-driven) | "Hold" (tip pinned)
	GripState: string,
	Grip: Vector3,
	GripNormal: Vector3,
	ReachFrom: Vector3,
	ReachT: number,
	HoldTime: number,
	TotalLength: number,
	Rest: { number },
	Targets: { Vector3 },
	Bulb: BasePart,
	BulbIsHead: boolean,
	Segments: { BasePart },
	SegmentOffsets: { CFrame }, -- per-segment rotation after lookAt (limb parts only)
	Joints: { BasePart },
	Tip: BasePart?, -- hand, foot or head on the end (limb parts only)
	TipLength: number,
	TipIsHead: boolean,
	FromLibrary: boolean,
	-- Collision sizes measured from the rendered parts
	BeadRadii: { number }, -- per chain point
	SegmentRadii: { number }, -- per segment (for mid-segment probes)
	TipRadius: number,
}

local TentacleBall = {}
TentacleBall.__index = TentacleBall

type TentacleBallData = {
	Ball: BasePart,
	Radius: number,
	Limbs: { Limb },
	Chains: { VerletChain.VerletChain },
	Random: Random,
	StepCounter: number,
	FloorY: number,
	WiggleAmount: number, -- 0..1, fades out while rolling, returns when still
	Pushed: { Vector3 }, -- points the distance field pushed this frame (debug)
	_debugPushed: boolean, -- cached once per frame (attribute reads are slow)
	_lastCenter: Vector3?,
	_segmentCache: PartCache,
	_jointCache: PartCache,
	_library: LimbLibrary.LimbLibrary,
	_settings: { [string]: any },
	_debugDraw: DebugDraw,
	_originalColor: Color3,
}

export type TentacleBall = typeof(setmetatable({} :: TentacleBallData, TentacleBall))

-- Settings lookup: ball attribute override -> live Tuning (Iris panel) -> default.
-- Overrides are read once; anything not overridden reads Tuning live via __index.
local function readSettings(ball: BasePart, tuning: { [string]: any }): { [string]: any }
	local overrides = {}
	for key, value in tuning do
		local override = ball:GetAttribute(key)
		if override ~= nil and typeof(override) == typeof(value) then
			overrides[key] = override
		end
	end
	return setmetatable(overrides, { __index = tuning }) :: any
end

-- Evenly spread directions over a sphere (Fibonacci lattice).
local function fibonacciDirection(index: number, count: number): Vector3
	local y = 1 - (index - 0.5) / count * 2
	local ring = math.sqrt(math.max(0, 1 - y * y))
	local phi = index * GOLDEN_ANGLE
	return Vector3.new(math.cos(phi) * ring, y, math.sin(phi) * ring)
end

local function perpendicular(direction: Vector3): Vector3
	local helper = if math.abs(direction.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	return direction:Cross(helper).Unit
end

-- Enough worms that their root bulbs overlap over the whole surface.
-- Surface 4*pi*r^2 / bulb disc pi*(b/2)^2 = 16 r^2 / b^2, with b = ratio * r.
local function coverageLimbCount(s: { [string]: any }): number
	local needed = math.ceil(s.Coverage * 16 / (s.RootBulbRatio * s.RootBulbRatio))
	local count = if s.AutoLimbCount then math.max(s.LimbCount, needed) else s.LimbCount
	return math.min(count, s.MaxLimbs)
end

function TentacleBall.new(
	ball: BasePart,
	segmentCache: PartCache,
	jointCache: PartCache,
	library: LimbLibrary.LimbLibrary,
	tuning: { [string]: any },
	debugDraw: DebugDraw
): TentacleBall
	local settings = readSettings(ball, tuning)
	local radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2

	local self: TentacleBallData = {
		Ball = ball,
		Radius = radius,
		Limbs = {},
		Chains = {},
		Random = Random.new(settings.Seed),
		StepCounter = 0,
		FloorY = -math.huge,
		WiggleAmount = 1,
		Pushed = {},
		_debugPushed = false,
		_lastCenter = nil,
		_segmentCache = segmentCache,
		_jointCache = jointCache,
		_library = library,
		_settings = settings,
		_debugDraw = debugDraw,
		_originalColor = ball.Color,
	}
	local object = setmetatable(self, TentacleBall)
	if settings.TintBody then
		-- Local-only tint so any gaps read as more worm, not ball.
		ball.Color = settings.JointColor
	end
	object:_buildLimbs()
	return object
end

-- The few worms rooted closest to each worm (moves spread between them).
local function findNeighbors(limbs: { any }, howMany: number)
	for index, limb in limbs do
		local scored = {}
		for other, candidate in limbs do
			if other ~= index then
				table.insert(scored, { other, limb.LocalDirection:Dot(candidate.LocalDirection) })
			end
		end
		table.sort(scored, function(a, b)
			return a[2] > b[2]
		end)
		limb.Neighbors = {}
		for i = 1, math.min(howMany, #scored) do
			table.insert(limb.Neighbors, scored[i][1])
		end
	end
end

function TentacleBall._buildLimbs(self: TentacleBall)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local segmentCount: number = s.Segments
	local limbCount = coverageLimbCount(s)
	local bulbSize = s.RootBulbRatio * self.Radius
	local rootThickness = math.max(s.Thickness, bulbSize * 0.55)

	for index = 1, limbCount do
		local localDirection = fibonacciDirection(index, limbCount)
		local localRoot = localDirection * (self.Radius * 0.95)
		local sideA = perpendicular(localDirection)
		local sideB = localDirection:Cross(sideA)
		local total = self.Random:NextNumber(s.MinLength, s.MaxLength)

		local lengths = {}
		local rest = { 0 }
		for segment = 1, segmentCount do
			local jitter = 1 + self.Random:NextNumber(-s.LengthJitter, s.LengthJitter)
			lengths[segment] = total / segmentCount * jitter
			rest[segment + 1] = rest[segment] + lengths[segment]
		end

		local chain = VerletChain.new(
			ballCFrame:PointToWorldSpace(localRoot),
			ballCFrame:VectorToWorldSpace(localDirection),
			lengths,
			s.BendRatio
		)

		local limb: Limb
		if s.UseLimbParts and self._library:HasDonors() then
			limb = self:_dressWithBodyParts(lengths, bulbSize)
		else
			limb = self:_dressWithBlocks(lengths, bulbSize, rootThickness)
		end

		local data = {
			Chain = chain,
			LocalRoot = localRoot,
			LocalDirection = localDirection,
			LocalSideA = sideA,
			LocalSideB = sideB,
			Phase = self.Random:NextNumber(0, TAU),
			SpeedScale = self.Random:NextNumber(0.7, 1.3),
			NoiseSeed = self.Random:NextNumber(0, 1000),
			Mode = "Idle",
			ModeTimer = self.Random:NextNumber(0, s.IdleMaxTime), -- staggered start
			Activity = 0,
			MaskFrom = 2,
			MaskTo = segmentCount + 1,
			CurlDirection = sideA,
			Neighbors = {},
			GripState = "None",
			Grip = Vector3.zero,
			GripNormal = Vector3.yAxis,
			ReachFrom = Vector3.zero,
			ReachT = 0,
			HoldTime = 0,
			TotalLength = rest[#rest],
			Rest = rest,
			Targets = table.create(segmentCount + 1, Vector3.zero),
		}
		for key, value in data do
			(limb :: any)[key] = value
		end
		self:_measureCollision(limb)
		table.insert(self.Limbs, limb)
		table.insert(self.Chains, chain)
	end
	findNeighbors(self.Limbs, 4)
end

-- Plain look: block segments, ball joints, ball bulb at the root.
function TentacleBall._dressWithBlocks(self: TentacleBall, lengths: { number }, bulbSize: number, rootThickness: number): Limb
	local s = self._settings
	local count = #lengths
	local bulb = self._jointCache:GetPart()
	bulb.Size = Vector3.one * bulbSize
	bulb.Color = s.JointColor

	local segments, offsets, joints = {}, {}, {}
	for segment = 1, count do
		local t = (segment - 1) / math.max(1, count - 1)
		local thickness = rootThickness + (s.TipThickness - rootThickness) * t

		local part = self._segmentCache:GetPart()
		part.Size = Vector3.new(thickness, thickness, lengths[segment])
		part.Color = s.LimbColor
		segments[segment] = part
		offsets[segment] = CFrame.identity

		local joint = self._jointCache:GetPart()
		joint.Size = Vector3.one * (thickness * s.JointScale)
		joint.Color = s.JointColor
		joints[segment] = joint
	end

	return {
		Bulb = bulb,
		BulbIsHead = false,
		Segments = segments,
		SegmentOffsets = offsets,
		Joints = joints,
		Tip = nil,
		TipLength = 0,
		TipIsHead = false,
		FromLibrary = false,
	} :: any
end

-- Body-part look: a head at the root, then a real arm or leg (upper, lower,
-- upper, lower...) with its hand/foot, or sometimes another head, on the end.
function TentacleBall._dressWithBodyParts(self: TentacleBall, lengths: { number }, bulbSize: number): Limb
	local s = self._settings
	local library = self._library
	local rng = self.Random
	local donors = library.Donors

	local function pickDonor(): LimbLibrary.Donor
		return donors[rng:NextInteger(1, #donors)]
	end
	local function pickChain(donor: LimbLibrary.Donor, isLeg: boolean): LimbLibrary.LimbChain
		local list = if isLeg and #donor.Legs > 0 then donor.Legs else donor.Arms
		if #list == 0 then
			list = donor.Legs
		end
		return list[rng:NextInteger(1, #list)]
	end
	local function headOf(donor: LimbLibrary.Donor): BasePart?
		if donor.Head then
			return donor.Head
		end
		for _, other in donors do
			if other.Head then
				return other.Head
			end
		end
		return nil
	end

	local donor = pickDonor()
	local isLeg = rng:NextNumber() < s.LegChance
	local twist = CFrame.Angles(0, rng:NextNumber(0, TAU), 0)
	local count = #lengths

	-- Root bulb: a head facing out of the ball.
	local bulb: BasePart
	local bulbIsHead = false
	local rootHead = if s.HeadRoots then headOf(donor) else nil
	if rootHead then
		bulb = library:Acquire(rootHead, bulbSize * s.HeadScale / rootHead.Size.Y, 1)
		bulbIsHead = true
	else
		bulb = self._jointCache:GetPart()
		bulb.Size = Vector3.one * bulbSize
		bulb.Color = s.JointColor
	end

	-- Segments alternate upper/lower limb pieces, tapering toward the tip.
	local segments, offsets = {}, {}
	local lastScale = 1
	for segment = 1, count do
		local segmentDonor = if rng:NextNumber() < s.MixDonorChance then pickDonor() else donor
		local limbChain = pickChain(segmentDonor, isLeg)
		local template = if segment % 2 == 1 then limbChain[1] else limbChain[2]
		local scale = lengths[segment] * s.LimbOverlap / template.Size.Y
		local t = (segment - 1) / math.max(1, count - 1)
		local thickness = s.LimbThicknessScale * (1 + (s.LimbTipTaper - 1) * t)
		segments[segment] = library:Acquire(template, scale, thickness)
		offsets[segment] = LIMB_ALIGN * twist
		lastScale = scale * thickness
	end

	-- Tip: the hand/foot, or now and then another head.
	local tip: BasePart? = nil
	local tipIsHead = false
	local tipLength = 0
	local tipHead = if rng:NextNumber() < s.HeadTipChance then headOf(donor) else nil
	if tipHead then
		local scale = bulbSize * s.HeadScale * s.TipHeadScale / tipHead.Size.Y
		tip = library:Acquire(tipHead, scale, 1)
		tipIsHead = true
		tipLength = tipHead.Size.Y * scale
	else
		local hand = pickChain(donor, isLeg)[3]
		tip = library:Acquire(hand, lastScale, 1)
		tipLength = hand.Size.Y * lastScale
	end

	return {
		Bulb = bulb,
		BulbIsHead = bulbIsHead,
		Segments = segments,
		SegmentOffsets = offsets,
		Joints = {},
		Tip = tip,
		TipLength = tipLength,
		TipIsHead = tipIsHead,
		FromLibrary = true,
	} :: any
end

-- Girth of a piece: average of its two smallest dimensions, halved.
local function girthRadius(part: BasePart): number
	local size = part.Size
	local a, b, c = size.X, size.Y, size.Z
	local largest = math.max(a, b, c)
	return (a + b + c - largest) / 4
end

-- Collision radii that match what is drawn, so thick arms don't sink into walls.
function TentacleBall._measureCollision(self: TentacleBall, limb: Limb)
	local s = self._settings
	local scale: number = s.CollisionRadiusScale
	local minimum: number = s.PointRadius
	local count = #limb.Segments + 1

	local segmentRadii = {}
	for index, part in limb.Segments do
		segmentRadii[index] = math.max(girthRadius(part) * scale, minimum)
	end

	local beadRadii = { minimum }
	for i = 2, count do
		local before = segmentRadii[i - 1] or minimum
		local after = segmentRadii[i] or before
		beadRadii[i] = math.max(before, after)
	end

	limb.SegmentRadii = segmentRadii
	limb.BeadRadii = beadRadii
	limb.TipRadius = if limb.Tip then math.max(girthRadius(limb.Tip) * scale, minimum) else 0
end

function TentacleBall.SetFloor(self: TentacleBall, floorY: number)
	self.FloorY = floorY
end

function TentacleBall.BeginFrame(self: TentacleBall)
	table.clear(self.Pushed)
	self._debugPushed = self._debugDraw.Pushed and self:IsDebugOn()
end

-- Push one sampled point out of the world. Returns the push (or nil).
local function surfacePush(field: DistanceField.DistanceField, point: Vector3, radius: number, exact: boolean): Vector3?
	local distance, gradient
	if exact then
		distance, gradient = field:SampleExact(point, radius)
	else
		distance, gradient = field:Sample(point)
	end
	if distance and gradient and distance < radius then
		return gradient * (radius - distance)
	end
	return nil
end

-- World collision for one worm. Runs inside every relax iteration.
--  * every bead, sized to the body part around it
--  * probes along each segment, so a thick forearm can't straddle a ledge edge
--  * a probe at the hand/foot/head on the end
-- Character pushing and friction happen on the last iteration only.
function TentacleBall._collideWorld(self: TentacleBall, limb: Limb, ctx: StepContext, lastIteration: boolean)
	local s = self._settings
	local chain = limb.Chain
	local field = ctx.Field
	local exact: boolean = s.ExactCollision
	local keep = if lastIteration then 1 - s.CollisionFriction else 1
	local positions, previous = chain.Positions, chain.Previous
	local count = chain.Count
	local debugOn = lastIteration and self._debugPushed

	local function settle(i: number, push: Vector3)
		local p = positions[i] + push
		positions[i] = p
		-- Remove velocity into the surface; on the last pass also bleed some sliding.
		local normal = push.Unit
		local velocity = p - previous[i]
		local into = velocity:Dot(normal)
		if into < 0 then
			velocity -= normal * into
		end
		previous[i] = p - velocity * keep
		if debugOn then
			table.insert(self.Pushed, p)
		end
	end

	local pinned = chain.TipPin ~= nil
	local lastBead = if pinned then count - 1 else count

	-- Beads (a gripping tip is held, so it's skipped)
	for i = 2, lastBead do
		local push = surfacePush(field, positions[i], limb.BeadRadii[i], exact)
		if push then
			settle(i, push)
		end
	end

	-- Along segments (final pass only: the costliest checks, least needed early)
	local probes: number = s.SegmentProbes
	if probes > 0 and lastIteration then
		for segment = 1, count - 1 do
			local radius = limb.SegmentRadii[segment]
			for j = 1, probes do
				local t = j / (probes + 1)
				local a, b = positions[segment], positions[segment + 1]
				local push = surfacePush(field, a:Lerp(b, t), radius, exact)
				if push then
					if pinned and segment == count - 1 then
						settle(segment, push) -- far end is the held tip
					elseif segment == 1 then
						-- Root is pinned: the far end takes it (capped so it can't fling).
						settle(segment + 1, push * math.min(1 / t, 2))
					else
						-- Move the probe point by exactly `push`, split by leverage.
						local wa, wb = 1 - t, t
						local norm = wa * wa + wb * wb
						settle(segment, push * (wa / norm))
						settle(segment + 1, push * (wb / norm))
					end
				end
			end
		end
	end

	-- Hand / foot / head on the end
	if limb.Tip and count >= 2 and not pinned then
		local last, before = positions[count], positions[count - 1]
		local offset = last - before
		if offset.Magnitude > 1e-4 then
			local center = last + offset.Unit * (limb.TipLength * 0.5)
			local push = surfacePush(field, center, limb.TipRadius, exact)
			if push then
				settle(count, push)
			end
		end
	end

	if lastIteration then
		for i = 2, lastBead do
			local p = positions[i]
			for _, character in ctx.Characters do
				local offset = p - character
				local d = offset.Magnitude
				if d < s.CharacterPushRadius and d > 1e-4 then
					p = character + offset * (s.CharacterPushRadius / d)
				end
			end
			positions[i] = p
		end
	end
end

-- Start a move: pick its kind, how long it lasts and which beads join in.
function TentacleBall._startMove(self: TentacleBall, limb: Limb, agitated: boolean)
	local s = self._settings
	local rng = self.Random
	local beads = limb.Chain.Count

	local roll = rng:NextNumber()
	local mode = "Wave"
	if agitated and roll < s.GropeChance then
		mode = "Grope"
	elseif roll < s.GropeChance + s.CurlChance then
		mode = "Curl"
	elseif roll < s.GropeChance + s.CurlChance + s.ShiverChance then
		mode = "Shiver"
	end
	limb.Mode = mode
	limb.ModeTimer = rng:NextNumber(s.ActiveMinTime, s.ActiveMaxTime)

	-- Only part of the worm moves: usually from somewhere along it to the tip,
	-- sometimes just a stretch in the middle (an elbow working on its own).
	local from = rng:NextInteger(2, beads)
	local to = if rng:NextNumber() < 0.7 then beads else rng:NextInteger(from, beads)
	limb.MaskFrom, limb.MaskTo = from, to

	local angle = rng:NextNumber(0, TAU)
	limb.CurlDirection = limb.LocalSideA * math.cos(angle) + limb.LocalSideB * math.sin(angle)
end

-- Per-worm life: rest, then a move, then rest... Moves spread to neighbours,
-- and a nearby player makes everything twitchier.
function TentacleBall._updateLife(self: TentacleBall, dt: number, agitated: boolean)
	local s = self._settings
	local rng = self.Random
	local ramp = math.max(s.ActivityRampTime, 1e-3)
	local chance = if agitated then s.AgitatedMoveRate else s.MoveRate

	for _, limb in self.Limbs do
		limb.ModeTimer -= dt
		if limb.Mode == "Idle" then
			limb.Activity = math.max(0, limb.Activity - dt / ramp)
			-- After the minimum rest, start a move with some chance per second.
			if limb.ModeTimer <= 0 and rng:NextNumber() < chance * dt then
				self:_startMove(limb, agitated)
				for _, neighborIndex in limb.Neighbors do
					local neighbor = self.Limbs[neighborIndex]
					if neighbor.Mode == "Idle" and rng:NextNumber() < s.ContagionChance then
						-- Neighbours join a beat later, so motion ripples across the ball.
						neighbor.ModeTimer = math.min(neighbor.ModeTimer, rng:NextNumber(0, s.ContagionDelay))
					end
				end
			end
		else
			limb.Activity = math.min(1, limb.Activity + dt / ramp)
			if limb.ModeTimer <= 0 then
				limb.Mode = "Idle"
				limb.ModeTimer = rng:NextNumber(s.IdleMinTime, s.IdleMaxTime)
			end
		end
	end
end

function TentacleBall._countGrabbing(self: TentacleBall): number
	local grabbing = 0
	for _, limb in self.Limbs do
		if limb.GripState ~= "None" then
			grabbing += 1
		end
	end
	return grabbing
end

function TentacleBall._countMoving(self: TentacleBall): number
	local moving = 0
	for _, limb in self.Limbs do
		if limb.Mode ~= "Idle" then
			moving += 1
		end
	end
	return moving
end

local function release(limb: Limb, flick: number)
	local chain = limb.Chain
	limb.GripState = "None"
	chain.TipPin = nil
	local count = chain.Count
	local away = chain.Positions[count] - chain.Positions[1]
	if away.Magnitude > 1e-3 and flick > 0 then
		chain:Nudge(count, away.Unit * flick) -- snaps back a little as it lets go
	end
end

-- How grabbing changes with the server brain's behaviour (Ball attribute
-- "Behavior"). Bias picks where hands reach: Down = steps, Side = walls,
-- Up = climbing. Attempts/Max/Reach/Hold scale the base Grab settings.
type GrabProfile = {
	Attempts: number,
	Max: number,
	Reach: number,
	Hold: number,
	Down: number,
	Side: number,
	Up: number,
}
local DEFAULT_PROFILE: GrabProfile = { Attempts = 1, Max = 1, Reach = 1, Hold = 1, Down = 0, Side = 0, Up = 0 }
local GRAB_PROFILES: { [string]: GrabProfile } = {
	Stairs = { Attempts = 1, Max = 1, Reach = 1, Hold = 1, Down = 0.9, Side = 0, Up = 0 }, -- paw at the steps
	Corridor = { Attempts = 1.5, Max = 1.2, Reach = 1.2, Hold = 1, Down = 0, Side = 1.2, Up = 0 }, -- both walls
	Doorway = { Attempts = 1.5, Max = 1, Reach = 1.1, Hold = 0.7, Down = 0, Side = 1.5, Up = 0.3 }, -- the frame
	Lunge = { Attempts = 3, Max = 2, Reach = 1.4, Hold = 0.5, Down = 0, Side = 0, Up = 0 }, -- everything forward
	Drop = { Attempts = 0, Max = 0, Reach = 1, Hold = 1, Down = 0, Side = 0, Up = 0 }, -- let go
	Climb = { Attempts = 1.5, Max = 1.2, Reach = 1.2, Hold = 1, Down = 0, Side = 0, Up = 1.2 },
	Unstuck = { Attempts = 2.5, Max = 1.5, Reach = 1.3, Hold = 0.4, Down = 0, Side = 0.8, Up = 0.6 }, -- thrash
	Roll = { Attempts = 0, Max = 0, Reach = 1, Hold = 1, Down = 0, Side = 0, Up = 0 }, -- tumbling: let go, flop
	Pause = { Attempts = 0, Max = 1, Reach = 1, Hold = 3, Down = 0, Side = 0, Up = 0 }, -- frozen: hold on, still
}

local function grabProfile(ball: BasePart): GrabProfile
	local gait = ball:GetAttribute("Gait")
	local behaviorName = ball:GetAttribute("Behavior")
	if behaviorName == "Roll" then
		return GRAB_PROFILES.Roll
	elseif gait == "Burst" then
		return GRAB_PROFILES.Lunge -- darting: throw limbs forward
	elseif gait == "Pause" then
		return GRAB_PROFILES.Pause
	end
	if ball:GetAttribute("Climbing") == true then
		return GRAB_PROFILES.Climb
	end
	local behavior = ball:GetAttribute("Behavior")
	if typeof(behavior) ~= "string" then
		return DEFAULT_PROFILE
	end
	local base = string.match(behavior, "^[^:]+") or behavior -- "Unstuck:Side" -> "Unstuck"
	return GRAB_PROFILES[base] or DEFAULT_PROFILE
end

-- Grabbing: limbs facing the way the ball is going reach out, grab a surface
-- (wall, floor, ceiling, stairs) and hold on while the body moves past, then let
-- go once stretched too far or left behind. When the ball is still, a few limbs
-- idly grab around it; with a player close, they grab toward the player.
function TentacleBall._updateGrabs(self: TentacleBall, dt: number, ctx: StepContext, ballCFrame: CFrame)
	local s = self._settings
	local limbs = self.Limbs
	if not s.GrabEnabled then
		for _, limb in limbs do
			if limb.GripState ~= "None" then
				release(limb, 0)
			end
		end
		return
	end

	local center = ballCFrame.Position
	local profile = grabProfile(self.Ball)
	local grabMax = math.floor(s.GrabMax * profile.Max + 0.5)
	local velocity = self.Ball.AssemblyLinearVelocity
	local speed = velocity.Magnitude
	local moveDir: Vector3? = if speed > s.GrabMinSpeed then velocity / speed else nil
	if moveDir == nil and ctx.ReachTarget and (ctx.ReachTarget - center).Magnitude <= s.ReachDistance then
		moveDir = (ctx.ReachTarget - center).Unit
	end

	-- Advance existing grabs.
	local active = 0
	for _, limb in limbs do
		if limb.GripState == "Reach" then
			limb.ReachT += dt / math.max(s.GrabReachTime, 1e-3)
			if limb.ReachT >= 1 then
				limb.GripState = "Hold"
				limb.HoldTime = 0
				limb.Chain.TipPin = limb.Grip
			end
			active += 1
		elseif limb.GripState == "Hold" then
			limb.HoldTime += dt
			local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
			local stretch = (limb.Grip - root).Magnitude / math.max(limb.TotalLength, 1e-3)
			local behind = moveDir ~= nil and (limb.Grip - center):Dot(moveDir) < -self.Radius
			if stretch > s.GrabReleaseStretch or limb.HoldTime > s.GrabMaxHold * profile.Hold or behind or grabMax == 0 then
				release(limb, s.GrabReleaseFlick)
			else
				active += 1
			end
		end
	end

	-- Start new grabs.
	local rng = self.Random
	local attempts = if moveDir and speed > s.GrabMinSpeed
		then math.floor(s.GrabAttemptsPerStep * profile.Attempts + rng:NextNumber())
		elseif rng:NextNumber() < s.GrabIdleRate * dt then 1
		else 0
	local right = if moveDir then moveDir:Cross(Vector3.yAxis) else Vector3.zero
	if right.Magnitude > 1e-3 then
		right = right.Unit
	end
	for _ = 1, attempts do
		if active >= grabMax or #limbs == 0 then
			break
		end
		local limb = limbs[rng:NextInteger(1, #limbs)]
		if limb.GripState ~= "None" then
			continue
		end
		local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
		if moveDir and outward:Dot(moveDir) < s.GrabFacing then
			continue
		end
		local direction = if moveDir then outward + moveDir * s.GrabForwardBias else outward
		-- Behaviour bias: steps below, walls to the side (the side this limb is on), up when climbing.
		direction += Vector3.new(0, profile.Up - profile.Down, 0)
		if profile.Side > 0 and right.Magnitude > 0 then
			local sideSign = if outward:Dot(right) >= 0 then 1 else -1
			direction += right * (sideSign * profile.Side)
		end
		if direction.Magnitude < 1e-3 then
			continue
		end
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		local hit = workspace:Raycast(root, direction.Unit * (limb.TotalLength * s.GrabReachScale * profile.Reach), ctx.GrabParams)
		if hit then
			limb.Grip = hit.Position + hit.Normal * 0.15
			limb.GripNormal = hit.Normal
			limb.ReachFrom = limb.Chain.Positions[limb.Chain.Count]
			limb.ReachT = 0
			limb.GripState = "Reach"
			limb.Mode = "Idle"
			active += 1
		end
	end
end

-- One fixed physics step.
function TentacleBall.Step(self: TentacleBall, dt: number, ctx: StepContext)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local center = ballCFrame.Position
	local bodyRadius = self.Radius + s.BodyMargin
	local gravity = Vector3.new(0, -s.Gravity, 0)
	local dt2 = dt * dt

	-- The server teleported it (recovery): carry the limbs along instead of
	-- stretching them across the level, and let go of everything.
	local lastCenter = self._lastCenter
	self._lastCenter = center
	if lastCenter and (center - lastCenter).Magnitude > TELEPORT_DISTANCE then
		local shift = center - lastCenter
		for _, limb in self.Limbs do
			release(limb, 0)
			local chain = limb.Chain
			for i = 1, chain.Count do
				chain.Positions[i] += shift
				chain.Previous[i] += shift
			end
		end
	end

	-- Rolling worms just flop; squirming fades out with speed and creeps back when still.
	local speed = self.Ball.AssemblyLinearVelocity.Magnitude
	local span = math.max(s.WiggleFadeEnd - s.WiggleFadeStart, 1e-3)
	local still = 1 - math.clamp((speed - s.WiggleFadeStart) / span, 0, 1)
	still = still * still * (3 - 2 * still) -- smoothstep
	local tau = if still < self.WiggleAmount then s.WiggleFadeOutTime else s.WiggleFadeInTime
	self.WiggleAmount += (still - self.WiggleAmount) * (1 - math.exp(-dt / math.max(tau, 1e-3)))
	local wiggle = s.WiggleAmplitude * self.WiggleAmount
	local agitated = ctx.ReachTarget ~= nil and (ctx.ReachTarget - center).Magnitude <= s.ReachDistance
	self:_updateLife(dt, agitated)
	self:_updateGrabs(dt, ctx, ballCFrame)

	local reach: Vector3? = nil
	if ctx.ReachTarget and (ctx.ReachTarget - center).Magnitude <= s.ReachDistance then
		reach = ctx.ReachTarget
	end

	for _, limb in self.Limbs do
		local chain = limb.Chain
		local count = chain.Count
		local positions = chain.Positions
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		chain:Integrate(root, gravity, dt, s.Damping)

		-- Grabbing limbs are steered by IK (FABRIK) toward the grip; physics
		-- (gravity, collision, length constraints) still runs on top.
		local free = limb.GripState == "None"
		if not free then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local pole = root + outward * (limb.TotalLength * 0.5) + (limb.Grip - root) * 0.5
			if limb.GripState == "Reach" then
				local t = math.clamp(limb.ReachT, 0, 1)
				local eased = t * t * (3 - 2 * t)
				local target = limb.ReachFrom:Lerp(limb.Grip, eased) + limb.GripNormal * (s.GrabArc * math.sin(math.pi * t))
				chain:SolveIK(target, 6, pole, s.GrabIKBlend)
			else
				chain:SolveIK(limb.Grip, 4, pole, s.GrabHoldBlend)
			end
		end

		if free and s.Stiffness > 0 then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local targets = limb.Targets
			for i = 1, count do
				targets[i] = root + outward * limb.Rest[i]
			end
			chain:PullToward(targets, s.Stiffness)
		end

		-- Squirm: only while this worm is in a move, and only the beads in its mask.
		-- Resting worms keep a faint, slow breath so nothing is ever fully dead.
		if free and wiggle > 0.01 then
			local sideA = ballCFrame:VectorToWorldSpace(limb.LocalSideA)
			local sideB = ballCFrame:VectorToWorldSpace(limb.LocalSideB)
			local activity = limb.Activity
			activity = activity * activity * (3 - 2 * activity) -- ease in/out

			local burst = 1
			if s.WiggleBurstiness > 0 then
				local n = math.noise(limb.NoiseSeed, ctx.Time * s.WiggleBurstRate)
				burst = math.clamp(1 + n * 2 * s.WiggleBurstiness, 0, 1 + s.WiggleBurstiness)
			end
			local amplitude = wiggle * burst * activity
			local breath = wiggle * s.BreathAmount
			local base = ctx.Time * s.WiggleSpeed * limb.SpeedScale * TAU + limb.Phase
			local curl = ballCFrame:VectorToWorldSpace(limb.CurlDirection)
			local mode = limb.Mode

			for i = 2, count do
				local falloff = (i - 1) / (count - 1)
				local push = sideA * (math.sin(ctx.Time * 0.6 * limb.SpeedScale + limb.Phase + i * 0.4) * breath * falloff)

				if amplitude > 0.01 and i >= limb.MaskFrom and i <= limb.MaskTo then
					local phase = base - (i - 1) * s.WiggleWavelength
					if mode == "Wave" then
						push += (sideA * math.sin(phase) + sideB * math.cos(phase * 1.3)) * (amplitude * falloff)
					elseif mode == "Curl" then
						-- Slowly bend to one side like a finger closing.
						push += curl * (amplitude * s.CurlStrength * falloff)
					elseif mode == "Shiver" then
						local fast = ctx.Time * s.ShiverSpeed * TAU + i * 1.7 + limb.Phase
						push += (sideA * math.sin(fast) + sideB * math.cos(fast * 1.1)) * (amplitude * s.ShiverStrength)
					elseif mode == "Grope" then
						-- Probe forward and back along its own length, searching.
						local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
						push += (outward * math.sin(phase * 0.7) + sideA * math.cos(phase)) * (amplitude * falloff)
					end
				end

				if push.Magnitude > 1e-4 then
					chain:Nudge(i, push * dt2)
				end
			end
		end

		-- Reach: tips grope toward the nearest player.
		if free and reach then
			for i = math.max(2, count - 1), count do
				local toward = reach - positions[i]
				local distance = toward.Magnitude
				if distance > 1e-3 then
					local weight = if i == count then 1 else 0.5
					chain:Nudge(i, toward * (s.ReachStrength * weight * dt2 / distance))
				end
			end
		end

		if free and self.Random:NextNumber() < s.TwitchChance then
			chain:Nudge(count, self.Random:NextUnitVector() * s.TwitchStrength)
		end

		if s.CollideEveryIteration then
			-- Collide only on the last CollisionPasses relax iterations.
			local firstPass = s.Iterations - math.max(1, s.CollisionPasses) + 1
			chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction, function(last: boolean, iteration: number)
				if iteration >= firstPass then
					self:_collideWorld(limb, ctx, last)
				end
			end)
		else
			chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
			self:_collideWorld(limb, ctx, true)
		end
	end
end

-- Appends this ball's parts and CFrames to the shared BulkMoveTo batch.
function TentacleBall.Collect(self: TentacleBall, parts: { BasePart }, cframes: { CFrame })
	local ballCFrame = self.Ball.CFrame
	for _, limb in self.Limbs do
		local positions = limb.Chain.Positions
		local root = positions[1]

		table.insert(parts, limb.Bulb)
		if limb.BulbIsHead then
			-- Face points out of the ball.
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			table.insert(cframes, CFrame.lookAt(root, root + outward))
		else
			table.insert(cframes, CFrame.new(root))
		end

		local direction = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
		for segment, part in limb.Segments do
			local a, b = positions[segment], positions[segment + 1]
			local mid = (a + b) * 0.5
			local offset = b - a
			local cframe = CFrame.new(mid)
			if offset.Magnitude > 1e-4 then
				direction = offset.Unit
				cframe = CFrame.lookAt(mid, b) * limb.SegmentOffsets[segment]
			end
			table.insert(parts, part)
			table.insert(cframes, cframe)
			local joint = limb.Joints[segment]
			if joint then
				table.insert(parts, joint)
				table.insert(cframes, CFrame.new(b))
			end
		end

		local tip = limb.Tip
		if tip then
			local tipPosition = positions[limb.Chain.Count]
			local center = tipPosition + direction * (limb.TipLength * 0.5)
			table.insert(parts, tip)
			if limb.TipIsHead then
				table.insert(cframes, CFrame.lookAt(center, center + direction))
			else
				table.insert(cframes, CFrame.lookAt(center, center + direction) * limb.SegmentOffsets[1])
			end
		end
	end
end

function TentacleBall.IsDebugOn(self: TentacleBall): boolean
	return self._debugDraw.Enabled
		or self._settings.Debug == true
		or self.Ball:GetAttribute("TentacleBallDebug") == true
		or workspace:GetAttribute("TentacleBallDebug") == true
end

-- imgizmo debug drawing (immediate mode: call every frame you want it visible).
function TentacleBall.DrawDebug(self: TentacleBall, Ceive: any)
	local s = self._settings
	local ball = self.Ball
	local center = ball.Position
	local velocity = ball.AssemblyLinearVelocity
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = flat.Magnitude
	local forward = if speed > 0.1 then flat.Unit else ball.CFrame.LookVector

	local draw = self._debugDraw

	if draw.Body then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 80))
		Ceive.Sphere:Draw(ball.CFrame, self.Radius, 16, 360)
	end

	-- Movement vector
	if draw.Velocity and velocity.Magnitude > 0.1 then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
		Ceive.Arrow:Draw(center, center + velocity * s.DebugVelocityScale, 0.15, 0.8, 8)
	end

	-- Forward direction and forward location
	if draw.Forward then
		local ahead = center + forward * (self.Radius + s.DebugLookAhead)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
		Ceive.Arrow:Draw(center, center + forward * (self.Radius + 2), 0.1, 0.6, 8)
		Ceive.Sphere:Draw(CFrame.new(ahead), 0.5, 8, 360)
	end

	-- Spin axis
	local spin = ball.AssemblyAngularVelocity
	if draw.Spin and spin.Magnitude > 0.1 then
		Ceive.PushProperty("Color3", Color3.fromRGB(200, 120, 255))
		local axis = spin.Unit * (self.Radius + 1.5)
		Ceive.Ray:Draw(center - axis, center + axis)
	end

	-- Ground contact
	if draw.Ground and self.FloorY > -math.huge then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
		Ceive.Ray:Draw(center, Vector3.new(center.X, self.FloorY, center.Z))
	end

	-- Worm chains
	if draw.Chains then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 200, 255))
		for _, limb in self.Limbs do
			local positions = limb.Chain.Positions
			for i = 1, limb.Chain.Count - 1 do
				Ceive.Ray:Draw(positions[i], positions[i + 1])
			end
		end
	end

	-- Grips: where hands are holding (orange) or reaching to (yellow)
	if draw.Grips then
		for _, limb in self.Limbs do
			if limb.GripState ~= "None" then
				local holding = limb.GripState == "Hold"
				Ceive.PushProperty("Color3", if holding then Color3.fromRGB(255, 140, 30) else Color3.fromRGB(255, 230, 80))
				Ceive.Ray:Draw(limb.Chain.Positions[1], limb.Grip)
				Ceive.Sphere:Draw(CFrame.new(limb.Grip), 0.35, 8, 360)
			end
		end
	end

	-- Points the distance field pushed out this frame
	if draw.Pushed then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 40, 40))
		for _, point in self.Pushed do
			Ceive.Sphere:Draw(CFrame.new(point), 0.2, 6, 360)
		end
	end

	if draw.Label then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
		Ceive.Text:Draw(
			center + Vector3.new(0, self.Radius + 3, 0),
			string.format(
				"%s  %.1f studs/s  %d worms  %d moving  %d grabbing  wiggle %d%%",
				tostring(ball:GetAttribute("Behavior") or "-"),
				speed,
				#self.Limbs,
				self:_countMoving(),
				self:_countGrabbing(),
				self.WiggleAmount * 100
			),
			18
		)
	end
end

function TentacleBall.Destroy(self: TentacleBall)
	local library = self._library
	for _, limb in self.Limbs do
		if limb.BulbIsHead then
			library:Release(limb.Bulb)
		else
			self._jointCache:ReturnPart(limb.Bulb)
		end
		for _, part in limb.Segments do
			if limb.FromLibrary then
				library:Release(part)
			else
				self._segmentCache:ReturnPart(part)
			end
		end
		for _, joint in limb.Joints do
			self._jointCache:ReturnPart(joint)
		end
		if limb.Tip then
			library:Release(limb.Tip)
		end
	end
	table.clear(self.Limbs)
	table.clear(self.Chains)
	if self._settings.TintBody and self.Ball.Parent then
		self.Ball.Color = self._originalColor
	end
end

return TentacleBall
