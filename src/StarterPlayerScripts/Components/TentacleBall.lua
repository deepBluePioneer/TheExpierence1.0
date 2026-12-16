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

	Grapple: when the server's CrawlerGrapple fires (ball attribute Grapple =
	"Shoot"), a random number of the limbs facing the anchor best (GrappleLimbsMin..Max) shoot out: each tip flies to the
	anchor and the chain grows extra segments behind it (one every
	GrappleSegmentLength). While the ball is pulled ("Pull") the tip stays
	pinned there and segments are taken away as the gap closes; when the
	server lets go it reels the rest back in (GrappleRetractSpeed).

	Strike (server CrawlerStrike, ball attribute Strike): during "Telegraph"
	the limbs facing the player rear back and shake. Each announced shot
	(StrikeShot) picks the free limb facing the player best, which winds up
	(coils back and shivers harder until it fires), then, once StrikeAim
	arrives, flies there growing segments like a grapple and holds; when the
	strike ends they all reel in.

	Probe (server CrawlerProbe, ball attribute Probe): one limb lifts ("Rise"),
	then its points are laid along the server's route (ProbeRoute child) behind
	a tip that travels it ("Snake"), hovers ("Hold") and slides back
	("Retract"), slithering side to side, so it goes round corners instead of
	through walls. Segments grow and shrink with how far out the tip is.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VerletChain = require(ReplicatedStorage.Source.Verlet.VerletChain)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)
local LimbLibrary = require(script.Parent.LimbLibrary)
local ProbeRoute = require(ReplicatedStorage.Source.Shared.ProbeRoute)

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
	Grapple: boolean?,
	Strike: boolean?,
	Probe: boolean?,
}

-- A limb stretched out to grapple: the extra segments it grew.
type Grapple = {
	State: string, -- "Windup" (strike) | "Probe" | "Shoot" | "Pull" | "Drop" (missed: limp) | "Retract"
	ProbePath: { Vector3 }?, -- probing: the route, starting at this limb's root
	ProbeCumulative: { number }?,
	ProbeDistance: number, -- how far along the route the tip is
	Sticks: boolean, -- the tip holds on where it lands (false: it hit nothing, so it falls)
	DropUntil: number, -- server time a dropped limb starts reeling in
	Anchor: Vector3,
	Start: number, -- server time the shot left
	Delay: number, -- this limb leaves a little after the first (stagger)
	ShootTime: number,
	From: Vector3, -- where the tip was when it fired
	BaseCount: number, -- chain points before it grew
	BaseLength: number,
	ExtraLength: number, -- length added past the limb's own
	Parts: { BasePart },
	JointParts: { BasePart },
	Thickness: number,
	Color: Color3,
	JointColor: Color3,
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
	Grapple: Grapple?,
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
	_grappleLimbs: { Limb }, -- the limbs on the server's current shot
	_grappleShot: number?, -- that shot's GrappleStart
	_strikeLimbs: { [number]: Limb }, -- strike shot number -> its limb
	_strikeShot: number, -- newest strike shot handled
	_strikeRear: Vector3?, -- telegraphing: where the player is
	_probeLimb: Limb?, -- the limb feeling around
	_probeId: number?, -- that probe's ProbeStart
	_probeRoute: { Vector3 }, -- its route (from the server)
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
		_grappleLimbs = {},
		_grappleShot = nil,
		_strikeLimbs = {},
		_strikeShot = 0,
		_strikeRear = nil,
		_probeLimb = nil,
		_probeId = nil,
		_probeRoute = {},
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
	if ball:GetAttribute("Grapple") == "Pull" then
		return GRAB_PROFILES.Drop -- being hauled: the other limbs let go and trail
	end
	local strike = ball:GetAttribute("Strike")
	local probe = ball:GetAttribute("Probe")
	if strike == "Telegraph" or strike == "Volley" or (typeof(probe) == "string" and probe ~= "") then
		return GRAB_PROFILES.Pause -- braced: hold on, no new grabs
	end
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
			if limb.GripState ~= "None" and limb.GripState ~= "Grapple" then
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

---------------------------------------------------------------------------
-- Grapple (the limb that shoots out and grows)
---------------------------------------------------------------------------

-- Adds one segment (and its joint) between the old tip and the hand.
function TentacleBall._addGrappleSegment(self: TentacleBall, limb: Limb, grapple: Grapple, length: number)
	local s = self._settings
	local chain = limb.Chain
	chain:Append(chain.Positions[chain.Count], length)

	local thickness = grapple.Thickness
	local part = self._segmentCache:GetPart()
	part.Size = Vector3.new(thickness, thickness, length)
	part.Color = grapple.Color
	table.insert(limb.Segments, part)
	table.insert(limb.SegmentOffsets, CFrame.identity)
	table.insert(grapple.Parts, part)

	local joint = self._jointCache:GetPart()
	joint.Size = Vector3.one * (thickness * (if limb.FromLibrary then 1.05 else s.JointScale))
	joint.Color = grapple.JointColor
	limb.Joints[#limb.Segments] = joint
	table.insert(grapple.JointParts, joint)

	local radius = math.max(thickness * 0.5 * s.CollisionRadiusScale, s.PointRadius)
	table.insert(limb.SegmentRadii, radius)
	table.insert(limb.BeadRadii, radius)
end

-- Takes away the newest segment (the point just before the hand).
function TentacleBall._removeGrappleSegment(self: TentacleBall, limb: Limb, grapple: Grapple)
	local chain = limb.Chain
	chain:RemovePoint(chain.Count - 1)
	local index = #limb.Segments
	table.remove(limb.Segments)
	table.remove(limb.SegmentOffsets)
	limb.Joints[index] = nil
	table.remove(limb.SegmentRadii)
	table.remove(limb.BeadRadii, chain.Count)
	self._segmentCache:ReturnPart(table.remove(grapple.Parts) :: BasePart)
	self._jointCache:ReturnPart(table.remove(grapple.JointParts) :: BasePart)
end

-- Grows or shrinks to `extra` studs past the limb's own length.
function TentacleBall._growTo(self: TentacleBall, limb: Limb, grapple: Grapple, extra: number)
	local s = self._settings
	local segmentLength = math.max(s.GrappleSegmentLength, 0.25)
	local want = if extra > 1e-3 then math.clamp(math.ceil(extra / segmentLength), 1, math.max(1, if grapple.ProbePath then s.ProbeMaxSegments else s.GrappleMaxSegments)) else 0
	local each = if want > 0 then extra / want else segmentLength
	while #grapple.Parts < want do
		self:_addGrappleSegment(limb, grapple, each)
	end
	while #grapple.Parts > want do
		self:_removeGrappleSegment(limb, grapple)
	end
	if want == 0 then
		return
	end
	local chain = limb.Chain
	local lengths = chain.Lengths
	for i = grapple.BaseCount, chain.Count - 1 do
		lengths[i] = each
	end
	chain:RecomputeBend(grapple.BaseCount - 2)
	for _, part in grapple.Parts do
		if math.abs(part.Size.Z - each) > 0.1 then
			part.Size = Vector3.new(grapple.Thickness, grapple.Thickness, each)
		end
	end
end

-- Back to a normal limb at once (teleports, the component going away).
function TentacleBall._finishGrapple(self: TentacleBall, limb: Limb)
	local grapple = limb.Grapple
	if grapple == nil then
		return
	end
	while #grapple.Parts > 0 do
		self:_removeGrappleSegment(limb, grapple)
	end
	limb.Grapple = nil
	limb.Chain.TipPin = nil
	limb.GripState = "None"
	local index = table.find(self._grappleLimbs, limb)
	if index then
		table.remove(self._grappleLimbs, index)
	end
	for shot, strikeLimb in self._strikeLimbs do
		if strikeLimb == limb then
			self._strikeLimbs[shot] = nil
		end
	end
	if self._probeLimb == limb then
		self._probeLimb = nil
	end
end

-- Limbs not already shooting, the ones facing `direction` best first
-- (holding a grip counts against them a little).
function TentacleBall._limbsFacing(self: TentacleBall, ballCFrame: CFrame, direction: Vector3): { { Limb: Limb, Score: number } }
	local candidates = {}
	for _, limb in self.Limbs do
		if limb.Grapple == nil then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local score = outward:Dot(direction) - (if limb.GripState ~= "None" then 0.3 else 0)
			table.insert(candidates, { Limb = limb, Score = score })
		end
	end
	table.sort(candidates, function(a, b)
		return a.Score > b.Score
	end)
	return candidates
end

-- Turns one limb into a grappling limb aimed at `anchor`.
function TentacleBall._grappleWith(self: TentacleBall, limb: Limb, anchor: Vector3, start: number, delay: number, shootTime: number)
	local s = self._settings
	if limb.GripState ~= "None" then
		release(limb, 0)
	end
	local chain = limb.Chain
	local last = limb.Segments[#limb.Segments]
	local color = if last then last.Color else s.LimbColor
	limb.GripState = "Grapple"
	limb.Grip = anchor
	limb.Mode = "Idle"
	limb.Grapple = {
		State = "Shoot",
		Anchor = anchor,
		Start = start,
		Delay = delay,
		ShootTime = math.max(shootTime, 0.05),
		From = chain.Positions[chain.Count],
		BaseCount = chain.Count,
		BaseLength = limb.TotalLength,
		ExtraLength = 0,
		Sticks = true,
		DropUntil = 0,
		ProbePath = nil,
		ProbeCumulative = nil,
		ProbeDistance = 0,
		Parts = {},
		JointParts = {},
		Thickness = math.max(if last then girthRadius(last) * 2 else s.TipThickness, s.TipThickness),
		Color = color,
		JointColor = if limb.FromLibrary then color else s.JointColor,
	}
end

-- A random number of limbs (GrappleLimbsMin..Max), the ones facing the anchor
-- best, shoot out together. The first takes the server's anchor; the others
-- land on the surface around it (GrappleAnchorSpread) and leave a little later
-- (GrappleStagger). Seeded by the shot's start time, so every client agrees.
function TentacleBall._beginGrapple(self: TentacleBall, ballCFrame: CFrame, anchor: Vector3, start: number, shootTime: number, grabParams: RaycastParams)
	local s = self._settings
	local center = ballCFrame.Position
	local toAnchor = anchor - center
	local distance = toAnchor.Magnitude
	if distance < 1e-3 then
		return
	end
	toAnchor /= distance

	local rng = Random.new(math.floor(start * 1000) % 2147483647)
	local low = math.max(1, math.floor(s.GrappleLimbsMin))
	local high = math.max(low, math.floor(s.GrappleLimbsMax))
	local wanted = rng:NextInteger(low, high)

	local candidates = self:_limbsFacing(ballCFrame, toAnchor)

	-- The surface the shot hit, so the extra limbs land on it around the anchor.
	local surface = workspace:Raycast(center, toAnchor * (distance + 1), grabParams)
	local normal = if surface then surface.Normal else -toAnchor
	local side = normal:Cross(Vector3.yAxis)
	if side.Magnitude < 1e-3 then
		side = normal:Cross(Vector3.xAxis)
	end
	side = side.Unit
	local along = normal:Cross(side).Unit

	for index = 1, math.min(wanted, #candidates) do
		local limb = candidates[index].Limb
		local target = anchor
		local delay = 0
		if index > 1 then
			delay = (index - 1) * s.GrappleStagger * rng:NextNumber(0.6, 1.4)
			local angle = rng:NextNumber(0, math.pi * 2)
			local offset = (side * math.cos(angle) + along * math.sin(angle)) * (s.GrappleAnchorSpread * rng:NextNumber(0.4, 1))
			-- Drop onto the surface from just off it (catches steps and corners too).
			local hit = workspace:Raycast(anchor + offset + normal * 2, -normal * 4, grabParams)
			if hit then
				target = hit.Position + hit.Normal * 0.15
			end
		end
		self:_grappleWith(limb, target, start, delay, shootTime)
		table.insert(self._grappleLimbs, limb)
	end
end

-- Follows the server's shot (ball attributes), once per step.
function TentacleBall._updateGrapple(self: TentacleBall, ballCFrame: CFrame, grabParams: RaycastParams)
	local ball = self.Ball
	local state = ball:GetAttribute("Grapple")
	local limbs = self._grappleLimbs
	local function retractAll()
		for _, limb in limbs do
			local grapple = limb.Grapple
			if grapple then
				grapple.State = "Retract"
			end
		end
		table.clear(limbs) -- they reel in on their own
		self._grappleShot = nil
	end

	if state == "Shoot" or state == "Pull" then
		local anchor = ball:GetAttribute("GrappleAnchor")
		local start = ball:GetAttribute("GrappleStart")
		if typeof(anchor) ~= "Vector3" or typeof(start) ~= "number" then
			return
		end
		if self._grappleShot ~= start then
			retractAll()
			self._grappleShot = start
			local shootTime = tonumber(ball:GetAttribute("GrappleShootTime")) or 0.3
			self:_beginGrapple(ballCFrame, anchor, start, shootTime, grabParams)
		end
		for _, limb in limbs do
			local grapple = limb.Grapple
			if grapple then
				grapple.State = state
			end
		end
	elseif self._grappleShot ~= nil then
		retractAll()
	end
end

-- Follows the server's strike (ball attributes), once per step.
function TentacleBall._updateStrike(self: TentacleBall, ballCFrame: CFrame, serverNow: number)
	local ball = self.Ball
	local phase = ball:GetAttribute("Strike")
	local limbs = self._strikeLimbs
	if phase ~= "Telegraph" and phase ~= "Volley" then
		self._strikeRear = nil
		if next(limbs) ~= nil or self._strikeShot ~= 0 then
			for _, limb in limbs do
				local grapple = limb.Grapple
				if grapple then
					grapple.State = "Retract" -- they reel in on their own
				end
			end
			table.clear(limbs)
			self._strikeShot = 0
		end
		return
	end

	local look = ball:GetAttribute("StrikeLook")
	if typeof(look) ~= "Vector3" then
		return
	end
	self._strikeRear = if phase == "Telegraph" then look else nil

	-- A new limb winds up.
	local shot = tonumber(ball:GetAttribute("StrikeShot")) or 0
	if shot < self._strikeShot then
		self._strikeShot = shot -- a new strike started
	end
	if shot > self._strikeShot then
		self._strikeShot = shot
		local toward = look - ballCFrame.Position
		local candidates = if toward.Magnitude > 1e-3 then self:_limbsFacing(ballCFrame, toward.Unit) else {}
		local first = candidates[1]
		if first then
			local start = tonumber(ball:GetAttribute("StrikeShotStart")) or serverNow
			self:_grappleWith(first.Limb, look, start, 0, 1)
			local grapple = first.Limb.Grapple :: Grapple
			grapple.State = "Windup"
			limbs[shot] = first.Limb
		end
	end

	-- The server fired it: fly to where it stops.
	local aimShot = tonumber(ball:GetAttribute("StrikeAimShot")) or 0
	local limb = limbs[aimShot]
	local grapple = if limb then limb.Grapple else nil
	local aim = ball:GetAttribute("StrikeAim")
	-- (Not before its fire time: an aim left over from an earlier strike can't skip the wind-up.)
	if limb and grapple and grapple.State == "Windup" and typeof(aim) == "Vector3" and serverNow >= grapple.Start - 0.1 then
		local chain = limb.Chain
		grapple.State = "Shoot"
		grapple.Anchor = aim
		limb.Grip = aim
		grapple.From = chain.Positions[chain.Count]
		grapple.Start = math.min(grapple.Start, serverNow)
		grapple.ShootTime = math.max(tonumber(ball:GetAttribute("StrikeShotTime")) or 0.2, 0.05)
		grapple.Sticks = ball:GetAttribute("StrikeAimHit") == true
	end
end

-- Winding up a strike: the limb coils back from the player and shivers,
-- harder as the moment it fires gets closer.
function TentacleBall._windUp(self: TentacleBall, limb: Limb, grapple: Grapple, root: Vector3, dt: number, serverNow: number)
	local s = self._settings
	local chain = limb.Chain
	chain.TipPin = nil
	local toward = grapple.Anchor - root
	if toward.Magnitude < 1e-3 then
		return
	end
	toward = toward.Unit
	local side = toward:Cross(Vector3.yAxis)
	side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
	local remaining = grapple.Start - serverNow
	local build = math.clamp(1 - remaining / math.max(s.StrikeWindupTime, 1e-3), 0, 1)
	local back = (Vector3.yAxis * 0.7 - toward) * s.StrikeCoil
	local count = chain.Count
	local dt2 = dt * dt
	for i = 2, count do
		local weight = (i - 1) / math.max(count - 1, 1)
		local shake = math.sin(serverNow * s.StrikeShiverSpeed * TAU + i * 1.3 + limb.Phase)
		local push = back * weight + side * (shake * s.StrikeShiver * weight * (0.35 + 0.65 * build))
		chain:Nudge(i, push * dt2)
	end
end

-- Follows the server's probe (ball attributes + the ProbeRoute child), once per step.
function TentacleBall._updateProbe(self: TentacleBall, ballCFrame: CFrame)
	local ball = self.Ball
	local phase = ball:GetAttribute("Probe")
	local limb = self._probeLimb
	if phase ~= "Rise" and phase ~= "Snake" and phase ~= "Hold" and phase ~= "Retract" then
		if limb and limb.Grapple then
			limb.Grapple.State = "Retract" -- whatever is still out reels in
		end
		self._probeLimb = nil
		self._probeId = nil
		return
	end
	local start = ball:GetAttribute("ProbeStart")
	if typeof(start) ~= "number" or self._probeId == start then
		return
	end
	-- A new probe: wait until its route has arrived too.
	local holder = ball:FindFirstChild("ProbeRoute")
	if holder == nil or holder:GetAttribute("RouteId") ~= start then
		return
	end
	local route = {}
	for i = 1, tonumber(holder:GetAttribute("Count")) or 0 do
		local point = holder:GetAttribute("Point" .. i)
		if typeof(point) == "Vector3" then
			table.insert(route, point)
		end
	end
	if #route < 2 then
		return
	end
	if limb and limb.Grapple then
		limb.Grapple.State = "Retract"
	end
	self._probeId = start
	self._probeRoute = route
	local candidates = self:_limbsFacing(ballCFrame, (route[2] - route[1]).Unit)
	local first = candidates[1]
	if first == nil then
		self._probeLimb = nil
		return
	end
	self:_grappleWith(first.Limb, route[#route], start, 0, 1)
	local grapple = first.Limb.Grapple :: Grapple
	grapple.State = "Probe"
	self._probeLimb = first.Limb
end

local function probeTiming(ball: BasePart): ProbeRoute.Timing
	return {
		Phase = tostring(ball:GetAttribute("Probe") or ""),
		Start = tonumber(ball:GetAttribute("ProbeStart")) or 0,
		Speed = tonumber(ball:GetAttribute("ProbeSpeed")) or 1,
		Length = tonumber(ball:GetAttribute("ProbeLength")) or 0,
		RetractStart = tonumber(ball:GetAttribute("ProbeRetractStart")) or 0,
		RetractFrom = tonumber(ball:GetAttribute("ProbeRetractFrom")) or 0,
		RetractSpeed = tonumber(ball:GetAttribute("ProbeRetractSpeed")) or 1,
	}
end

-- Probing, before relaxing: how far out the tip is, so the limb is that long.
-- While it's still rising, the limb lifts and sways toward the way it'll go.
function TentacleBall._stepProbe(self: TentacleBall, limb: Limb, grapple: Grapple, root: Vector3, dt: number, serverNow: number)
	local s = self._settings
	local chain = limb.Chain
	chain.TipPin = nil
	local route = self._probeRoute
	local path = { root }
	for i = 2, #route do
		path[i] = route[i]
	end
	local cumulative = ProbeRoute.Measure(path)
	grapple.ProbePath = path
	grapple.ProbeCumulative = cumulative

	local timing = probeTiming(self.Ball)
	local distance = ProbeRoute.TipDistance(timing, serverNow)
	grapple.ProbeDistance = distance
	grapple.ExtraLength = math.max(0, distance - grapple.BaseLength)
	self:_growTo(limb, grapple, grapple.ExtraLength)

	if timing.Phase == "Rise" then
		local _, way = ProbeRoute.PointAt(path, cumulative, 0)
		local side = way:Cross(Vector3.yAxis)
		side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
		local count = chain.Count
		local dt2 = dt * dt
		for i = 2, count do
			local weight = (i - 1) / math.max(count - 1, 1)
			local sway = math.sin(serverNow * s.ProbeWiggleSpeed * TAU + i * 0.8)
			chain:Nudge(i, ((Vector3.yAxis + way * 0.6) * s.ProbeRise + side * (sway * s.ProbeRise * 0.6)) * (weight * dt2))
		end
	end
end

-- Probing, after relaxing: every point the tip has led out lies on the route
-- behind it, slithering side to side; points still "behind the root" hang free.
function TentacleBall._layProbe(self: TentacleBall, limb: Limb, grapple: Grapple, serverNow: number)
	local s = self._settings
	local path, cumulative = grapple.ProbePath, grapple.ProbeCumulative
	local distance = grapple.ProbeDistance
	if path == nil or cumulative == nil or distance <= 0 then
		return
	end
	local chain = limb.Chain
	local positions, previous, lengths = chain.Positions, chain.Previous, chain.Lengths
	local count = chain.Count
	local total = 0
	for i = 1, count - 1 do
		total += lengths[i]
	end
	local fromRoot = 0
	for i = 2, count do
		fromRoot += lengths[i - 1]
		local along = distance - (total - fromRoot)
		if along > 0 then
			local point, way = ProbeRoute.PointAt(path, cumulative, along)
			local side = way:Cross(Vector3.yAxis)
			side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
			local phase = (serverNow * s.ProbeWiggleSpeed - along * s.ProbeWiggleWavelength) * TAU
			local fade = math.min(1, along / 3) -- no slither right at the root
			local offset = side * (math.sin(phase) * s.ProbeWiggle * fade) + Vector3.yAxis * (math.cos(phase * 0.7) * s.ProbeWiggle * 0.4 * fade)
			local position = point + offset
			previous[i] = position - (position - positions[i]) * 0.2 -- keep a little motion for when it lets go
			positions[i] = position
		end
	end
end

-- Moves the tip and sets how long the limb is this step.
function TentacleBall._stepGrapple(self: TentacleBall, limb: Limb, grapple: Grapple, root: Vector3, dt: number, serverNow: number)
	local s = self._settings
	local chain = limb.Chain
	if grapple.State == "Windup" then
		self:_windUp(limb, grapple, root, dt, serverNow)
		return
	end
	if grapple.State == "Probe" then
		self:_stepProbe(limb, grapple, root, dt, serverNow)
		return
	end
	if grapple.State == "Drop" then
		-- Missed: limp, falling at full length, then it reels in.
		chain.TipPin = nil
		if serverNow >= grapple.DropUntil then
			grapple.State = "Retract"
		end
		return
	end
	if grapple.State == "Retract" then
		chain.TipPin = nil
		grapple.ExtraLength = math.max(0, grapple.ExtraLength - s.GrappleRetractSpeed * dt)
		if grapple.ExtraLength <= 0 then
			self:_finishGrapple(limb)
			return
		end
		self:_growTo(limb, grapple, grapple.ExtraLength)
		return
	end

	local target = grapple.Anchor
	if grapple.State == "Shoot" then
		local progress = math.clamp((serverNow - grapple.Start - grapple.Delay) / grapple.ShootTime, 0, 1)
		local eased = 1 - (1 - progress) * (1 - progress) -- fast out, slowing as it lands
		target = grapple.From:Lerp(grapple.Anchor, eased)
		if progress >= 1 and not grapple.Sticks then
			-- Hit nothing: full length out there, then let go of the tip so it falls.
			local needed = (grapple.Anchor - root).Magnitude * s.GrappleSlack
			grapple.ExtraLength = math.max(0, needed - grapple.BaseLength)
			self:_growTo(limb, grapple, grapple.ExtraLength)
			local count = chain.Count
			chain.Positions[count] = grapple.Anchor
			chain.Previous[count] = grapple.Anchor
			chain.TipPin = nil
			grapple.State = "Drop"
			grapple.DropUntil = serverNow + s.StrikeDropTime
			return
		end
	end
	local needed = (target - root).Magnitude * s.GrappleSlack
	grapple.ExtraLength = math.max(0, needed - grapple.BaseLength)
	self:_growTo(limb, grapple, grapple.ExtraLength)
	chain.TipPin = target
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
			self:_finishGrapple(limb)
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
	self:_updateGrapple(ballCFrame, ctx.GrabParams)
	local serverNow = workspace:GetServerTimeNow()
	self:_updateStrike(ballCFrame, serverNow)
	self:_updateProbe(ballCFrame)
	local rear = self._strikeRear
	local rearDirection = if rear and (rear - center).Magnitude > 1e-3 then (rear - center).Unit else nil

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

		-- Grapple: the tip flies to / holds the anchor while the limb grows.
		-- Out and taut, it skips world collision (it would snag on corners).
		local grapple = limb.Grapple
		local collideWorld = true
		if grapple then
			self:_stepGrapple(limb, grapple, root, dt, serverNow)
			collideWorld = limb.Grapple == nil or grapple.State == "Retract" or grapple.State == "Windup" or grapple.State == "Drop"
			count = chain.Count
		end

		-- Grabbing limbs are steered by IK (FABRIK) toward the grip; physics
		-- (gravity, collision, length constraints) still runs on top.
		local free = limb.GripState == "None"
		if not free and limb.GripState ~= "Grapple" then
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

		-- Strike telegraph: the limbs facing the player rear back and shake.
		if free and rearDirection then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local facing = outward:Dot(rearDirection)
			if facing > 0.2 then
				local back = (Vector3.yAxis * 0.6 - rearDirection) * (s.StrikeRear * facing)
				local shake = self.Random:NextUnitVector() * (s.StrikeRear * 0.5)
				for i = 2, count do
					local weight = (i - 1) / math.max(count - 1, 1)
					chain:Nudge(i, (back + shake) * (weight * dt2))
				end
			end
		end

		if free and self.Random:NextNumber() < s.TwitchChance then
			chain:Nudge(count, self.Random:NextUnitVector() * s.TwitchStrength)
		end

		if not collideWorld then
			chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
			local probing = limb.Grapple
			if probing and probing.State == "Probe" then
				self:_layProbe(limb, probing, serverNow)
			end
		elseif s.CollideEveryIteration then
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
			if limb.GripState == "Reach" or limb.GripState == "Hold" then
				local holding = limb.GripState == "Hold"
				Ceive.PushProperty("Color3", if holding then Color3.fromRGB(255, 140, 30) else Color3.fromRGB(255, 230, 80))
				Ceive.Ray:Draw(limb.Chain.Positions[1], limb.Grip)
				Ceive.Sphere:Draw(CFrame.new(limb.Grip), 0.35, 8, 360)
			end
		end
	end

	-- Strike: where it's looking (the player), the phase and hits; its last shot's stop point.
	if draw.Strike then
		local phase = ball:GetAttribute("Strike")
		local look = ball:GetAttribute("StrikeLook")
		if (phase == "Telegraph" or phase == "Volley") and typeof(look) == "Vector3" then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 40, 40))
			Ceive.Sphere:Draw(CFrame.new(look), s.StrikeHitRadius, 12, 360)
			Ceive.Text:Draw(center + Vector3.new(0, self.Radius + 4, 0), string.format("Strike %s shot %s hits %s", phase, tostring(ball:GetAttribute("StrikeShot")), tostring(ball:GetAttribute("StrikeHits") or 0)), 16)
			local aim = ball:GetAttribute("StrikeAim")
			if typeof(aim) == "Vector3" then
				Ceive.Ray:Draw(center, aim)
				Ceive.Sphere:Draw(CFrame.new(aim), 0.5, 8, 360)
			end
		end
	end

	-- Probe: the route (green), the tip and its sense radius.
	if draw.Probe then
		local limb = self._probeLimb
		local grapple = if limb then limb.Grapple else nil
		local path = if grapple then grapple.ProbePath else nil
		if grapple and path then
			Ceive.PushProperty("Color3", Color3.fromRGB(60, 255, 140))
			for i = 2, #path do
				Ceive.Ray:Draw(path[i - 1], path[i])
			end
			local tip = ProbeRoute.PointAt(path, grapple.ProbeCumulative or ProbeRoute.Measure(path), grapple.ProbeDistance)
			Ceive.Sphere:Draw(CFrame.new(tip), s.ProbeSenseRadius, 12, 360)
			Ceive.Text:Draw(tip + Vector3.new(0, 2, 0), string.format("Probe %s %.0f/%.0f", tostring(ball:GetAttribute("Probe")), grapple.ProbeDistance, tonumber(ball:GetAttribute("ProbeLength")) or 0), 14)
		end
	end

	-- Grapple: the line to the anchor, the anchor, extra segments; the server's last aim.
	if draw.Grapple then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 60, 220))
		for _, limb in self.Limbs do
			local grapple = limb.Grapple
			if grapple then
				local root = limb.Chain.Positions[1]
				if grapple.State ~= "Retract" and grapple.State ~= "Drop" then
					Ceive.Ray:Draw(root, grapple.Anchor)
					Ceive.Sphere:Draw(CFrame.new(grapple.Anchor), 0.6, 10, 360)
				end
				Ceive.Text:Draw(root + Vector3.new(0, 2, 0), string.format("%s +%d", grapple.State, #grapple.Parts), 14)
			end
		end
		local info = ball:FindFirstChild("BrainDebug")
		local aim = if info then info:GetAttribute("GrappleAim") else nil
		if typeof(aim) == "Vector3" then
			Ceive.Sphere:Draw(CFrame.new(aim), 0.3, 6, 360)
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
		self:_finishGrapple(limb) -- its extra segments go back to the caches first
	end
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
