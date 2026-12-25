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
	The grab attack (server NavGrapple) drives the same strike limbs and adds,
	per shot, GrabHit<shot>: the name of the hand / foot of the ArmTargetId
	player it caught (the tip then stays on that part), "" for a miss (it goes
	limp) or "#wall" (it stays stuck where it hit). GrabRip<shot> says when
	that arm reels in: the name of the torn-off part's copy in
	ball's collection (the arm carries it home on its tip) or "" (it just
	lets go). The server staggers them.
	Collection: ReplicatedStorage.LiveMonster.Captured.<CapturedId> holds every
	part the ball has torn off. Each captured head grows a new limb on the ball
	(_addTrophy) with that head as its end piece and the usual meat pieces as
	its segments (the arm that tore it off carries it home, puts its own tip
	back and hands it over), up to MaxTrophyLimbs, so later victims never
	replace earlier ones. Other captured parts are carried home and gone. Every client does the same from the collection
	(_wearCollection), so a player who joins later, or sees the ball stream
	back in, sees the same trophies.

	Probe (server CrawlerProbe, ball attribute Probe): one limb lifts ("Rise"),
	then its points are laid along the server's route (ProbeRoute child) behind
	a tip that travels it ("Snake"), hovers ("Hold") and slides back
	("Retract"), slithering side to side, so it goes round corners instead of
	through walls. Segments grow and shrink with how far out the tip is.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VerletChain = require(ReplicatedStorage.Source.Verlet.VerletChain)
local DangleTips = require(ReplicatedStorage.Source.Shared.DangleTips)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)
local LimbLibrary = require(script.Parent.LimbLibrary)
local ProbeRoute = require(ReplicatedStorage.Source.Shared.ProbeRoute)
local ArmTiming = require(ReplicatedStorage.Source.Shared.ArmTiming)
local HuntConfig = require(ReplicatedStorage.Source.Shared.HuntConfig)
local RouteHolder = require(ReplicatedStorage.Source.Shared.RouteHolder)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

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
	FromCenter: boolean?, -- grows out of the ball's centre, not the limb's root (ball attribute ArmFromCenter)
	Slither: number?, -- 0..1 how much it slithers now (eases out while retracting)
	LimbPieces: boolean?, -- grows out of avatar limb pieces (LimbLibrary) instead of plain blocks
	Twist: CFrame?, -- one turn about the limb's length for all its pieces (they line up)
	Added: number?, -- pieces made so far (upper / lower alternate)
	Push: number?, -- 0..1 how much it's pushing out (swells run along it)
	PieceScale: { [BasePart]: number }?, -- each piece's length scale (the swell only changes girth)
	PieceSwell: { [BasePart]: number }?, -- the swell last applied to each piece
	PieceThrob: { [BasePart]: number }?, -- 0..1 per piece: under ArmThrobShare it throbs (also its pace)
	Look: Vector3?, -- where the head looks (eased)
	Laid: { [number]: Vector3 }?, -- smoothed spot of each arm point, by its place back from the head (0 = head)
	Rear: number?, -- 0..1 how far it has reared up like a cobra (hunting)
	Backing: number?, -- 0..1 how much it's backing down its trail (the head turns round)
	SavedTip: { Part: BasePart?, Length: number, IsHead: boolean }?, -- the limb's own tip, while a head leads
	Sticks: boolean, -- the tip holds on where it lands (false: it hit nothing, so it falls)
	FollowPart: BasePart?, -- grab attack: the player's hand / foot it caught (the tip stays on it)
	GrabResult: boolean?, -- grab attack: the server has said caught / missed for this arm
	Aim: Vector3?, -- strike: what it was shot at; the way there from the ball's middle is clear (see _keepOut)
	Dangle: number?, -- hanging from a ceiling: which of them it is (DangleTips)
	Detour: number?, -- strike: length it needs beyond the straight way, to go over a step or round a corner
	Ripped: boolean?, -- grab attack: it has torn its part off (or let go) and is reeling in
	Captured: BasePart?, -- grab attack: the collection copy it carries home (then a new limb wears it)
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
	Material: Enum.Material, -- grown blocks wear the limb's own material (the meat skin)...
	Variant: string, -- ...and MaterialVariant
}

export type StepContext = {
	Time: number,
	Field: DistanceField.DistanceField,
	Characters: { Vector3 }, -- character root positions (pushers)
	ReachTarget: Vector3?, -- nearest player's root, if any
	GrabParams: RaycastParams, -- what grabbing hands may hold on to
}

-- A limb walking as a spider leg (see _updateLegs).
type LegState = {
	Angle: number, -- round the body in the surface plane (neighbours never step together)
	Foot: Vector3, -- where the foot is (world)
	Stepping: boolean,
	From: Vector3,
	To: Vector3,
	T: number,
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
	ReachTime: number?, -- seconds to reach the grip (nil: GrabReachTime)
	StrokeId: number?, -- the stroke (StrokeStart) this hand was planted for
	Leg: LegState?, -- set while it walks as a spider leg (GripState "Leg")
	TipLook: Vector3?, -- the head's facing, when something steers it (the centre arm)
	TipUp: Vector3?, -- ...and its up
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
	_worn: { [string]: Limb }, -- grab attack: captured head copy name -> the limb it ends
	_tipExtras: { [BasePart]: { { Part: BasePart, Offset: CFrame } } }, -- a captured tip's attached parts (accessories)
	_carrying: { [string]: boolean }, -- captured copies an arm is reeling in right now
	_victimCount: number, -- limbs grown for captured heads
	_trophy: { [Limb]: boolean }, -- limbs made of captured parts (never used as arms)
	_isCaptured: { [BasePart]: boolean }, -- drawn copies of captured parts
	_wearCheckAt: number, -- next look through the ball's collection
	_bornAt: number, -- server time this component was made
	_probeId: number?, -- that probe's ProbeStart
	_probeRoute: { Vector3 }, -- its route (from the server)
	_probeNormals: { Vector3 }?, -- surface normals along it (NavArm routes), else nil: free in the air
	_probeTimes: { number }?, -- when the tip reaches each point (NavArm routes: ArmTiming)
	_probeRouteId: number?, -- the route read (a hunting arm re-paths under the same ProbeStart)
	_armExit: { Dir: Vector3, Until: number }?, -- limbs round here part as an arm comes out
	_armLookAt: Vector3?, -- nearest player to the arm's head, if close
	_strokeId: number?, -- the newest stroke planted (its StrokeStart)
	_legs: { Limb }, -- limbs walking as spider legs right now
	_surface: Vector3, -- the normal of what it walks on
	_rowClock: number, -- radians: where its rowing is
	_dangling: { Limb }, -- limbs hanging down
	_dangleStart: any, -- the server time they shot down
	_turn: number, -- steps so far: whose turn it is among the rowing limbs
	_segmentCache: PartCache,
	_jointCache: PartCache,
	_library: LimbLibrary.LimbLibrary,
	_settings: { [string]: any },
	_debugDraw: DebugDraw,
	_originalColor: Color3,
	_originalMaterial: Enum.Material,
	_originalVariant: string,
	_ballSkin: any, -- the library skin the ball wears now (false: none yet)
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
		_worn = {},
		_tipExtras = {},
		_carrying = {},
		_victimCount = 0,
		_trophy = {},
		_isCaptured = {},
		_wearCheckAt = 0,
		_bornAt = workspace:GetServerTimeNow(),
		_probeId = nil,
		_probeRoute = {},
		_strokeId = nil,
		_legs = {},
		_surface = Vector3.yAxis,
		_rowClock = 0,
		_turn = 0,
		_dangling = {},
		_dangleStart = nil,
		_segmentCache = segmentCache,
		_jointCache = jointCache,
		_library = library,
		_settings = settings,
		_debugDraw = debugDraw,
		_originalColor = ball.Color,
		_originalMaterial = ball.Material,
		_originalVariant = ball.MaterialVariant,
		_ballSkin = false,
	}
	local object = setmetatable(self, TentacleBall)
	if settings.TintBody then
		-- Local-only tint so any gaps read as more worm, not ball.
		ball.Color = settings.JointColor
	end
	object:_skinBall()
	object:_buildLimbs()
	return object
end

-- A plain root bulb (no head) wears the skin too, so it melts into the ball.
function TentacleBall._skinBulb(self: TentacleBall, bulb: BasePart, skin: LimbLibrary.Skin?)
	if skin then
		bulb.Material = skin.Material
		bulb.MaterialVariant = skin.Variant
		bulb.Color = skin.Color
	else
		bulb.Material = Enum.Material.SmoothPlastic
		bulb.MaterialVariant = ""
		bulb.Color = self._settings.JointColor
	end
end

-- The ball wears the limbs' skin too (the meat, where the place has it), on
-- this client only; with no skin it keeps its own look (and TintBody).
function TentacleBall._skinBall(self: TentacleBall)
	local skin = self._library:GetSkin()
	if skin == self._ballSkin then
		return
	end
	self._ballSkin = skin
	for _, limb in self.Limbs do
		if not limb.BulbIsHead and limb.FromLibrary then
			self:_skinBulb(limb.Bulb, skin)
		end
	end
	local ball = self.Ball
	if skin then
		ball.Material = skin.Material
		ball.MaterialVariant = skin.Variant
		ball.Color = skin.Color
	else
		ball.Material = self._originalMaterial
		ball.MaterialVariant = self._originalVariant
		ball.Color = if self._settings.TintBody then self._settings.JointColor else self._originalColor
	end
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
	local limbCount = coverageLimbCount(self._settings)
	for index = 1, limbCount do
		self:_newLimb(fibonacciDirection(index, limbCount))
	end
	findNeighbors(self.Limbs, 4)
end

-- One more worm, rooted on the ball where `localDirection` (ball space) points.
function TentacleBall._newLimb(self: TentacleBall, localDirection: Vector3): Limb
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local segmentCount: number = s.Segments
	local bulbSize = s.RootBulbRatio * self.Radius
	local rootThickness = math.max(s.Thickness, bulbSize * 0.55)
	do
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
		return limb
	end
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
		self:_skinBulb(bulb, library:GetSkin())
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

	local grapple = limb.Grapple
	if lastIteration and not (grapple and grapple.State == "Shoot") then -- (one that grabs a player isn't pushed off them)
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
	limb.StrokeId = nil
	limb.ReachTime = nil
	limb.Leg = nil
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
-- A steered ball (LegPace) moves with everything it has: its legs walk, the limbs in front grab what is
-- ahead and haul it along, and all the others row, in waves that run over it from front to back.
local DANGLE_SHOOT = HuntConfig.Base.DangleShoot -- seconds hanging limbs take down (the server's own number, NavCeiling)
local DANGLE_SLACK = 1.5 -- studs they are longer than straight, so they wave
local DANGLE_WAVE = 0.012 -- how strongly

local HAUL_PROFILE: GrabProfile = { Attempts = 3, Max = 1.4, Reach = 1.3, Hold = 0.5, Down = 0, Side = 0, Up = 0 }
local HAUL_DOWN = 0.9 -- how far toward the surface it is on the hauling limbs reach
local ROW_FULL = 6 -- studs/s from which they row as wide as they do
local ROW_SWING = 1.1 -- how far they swing, forward and back
local ROW_LIFT = 0.7 -- raised on the way forward, pressed down on the way back
local ROW_RATE = 1.2 -- strokes a second, walking; rushing it is more
local ROW_WAVE = 1.6 -- radians between the limbs at its front and its middle
local ROW_STIFFNESS = 0.3 -- how firmly they are swung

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
	if BallState.Get(ball, "Grapple") == "Pull" then
		return GRAB_PROFILES.Drop -- being hauled: the other limbs let go and trail
	end
	local strike = BallState.Get(ball, "Strike")
	local probe = BallState.Get(ball, "Probe")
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
	if ball:GetAttribute("LegPace") ~= nil then
		return HAUL_PROFILE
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
			if limb.GripState ~= "None" and limb.GripState ~= "Grapple" and limb.GripState ~= "Leg" then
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

	-- Stroke gait: a new stroke plants hands on the track ahead.
	local stroking = self.Ball:GetAttribute("Stroking") == true
	local strokeStart = self.Ball:GetAttribute("StrokeStart")
	if stroking and typeof(strokeStart) == "number" and strokeStart ~= self._strokeId then
		self._strokeId = strokeStart
		self:_plantStroke(ballCFrame, ctx, strokeStart)
	end

	-- Advance existing grabs.
	local active = 0
	for _, limb in limbs do
		if limb.GripState == "Reach" then
			limb.ReachT += dt / math.max(limb.ReachTime or s.GrabReachTime, 1e-3)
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
			if limb.StrokeId ~= nil then
				-- A stroke hand holds through its pull and lets go when the next stroke begins.
				local over = not stroking or limb.StrokeId ~= self._strokeId
				behind = over or (moveDir ~= nil and (limb.Grip - center):Dot(moveDir) < -self.Radius * 2.5)
			end
			if stretch > s.GrabReleaseStretch or (limb.StrokeId == nil and limb.HoldTime > s.GrabMaxHold * profile.Hold) or behind or grabMax == 0 then
				release(limb, s.GrabReleaseFlick)
			else
				active += 1
			end
		end
	end

	-- Hauling: quicker the faster it goes, and reaching for where the body will be by then.
	local hauling = profile == HAUL_PROFILE and moveDir ~= nil
	local reachTime = s.GrabReachTime
	if hauling then
		reachTime /= math.max(tonumber(self.Ball:GetAttribute("LegPace")) or 1, 1)
	end

	-- Start new grabs (none of the random ones while stroking: the stroke plants them).
	local rng = self.Random
	local attempts = if stroking then 0
		elseif moveDir and speed > s.GrabMinSpeed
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
		if hauling then
			direction -= self._surface * HAUL_DOWN
		end
		if direction.Magnitude < 1e-3 then
			continue
		end
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		if hauling then
			root += velocity * reachTime
		end
		local hit = workspace:Raycast(root, direction.Unit * (limb.TotalLength * s.GrabReachScale * profile.Reach), ctx.GrabParams)
		if hit then
			limb.Grip = hit.Position + hit.Normal * 0.15
			limb.GripNormal = hit.Normal
			limb.ReachFrom = limb.Chain.Positions[limb.Chain.Count]
			limb.ReachT = 0
			limb.ReachTime = if hauling then reachTime else nil
			limb.GripState = "Reach"
			limb.Mode = "Idle"
			active += 1
		end
	end
end

-- One stroke of the stroke gait: the server's PlantAt is the surface point on
-- its track ahead. The limbs whose roots face it best reach there (spread
-- across the way it goes), landing as the reach phase ends, so the pull that
-- follows looks like them hauling the body in. On a sharp turn (StrokeTurn)
-- one or two more hook round the inside, beside the body: the pivot it swings on.
function TentacleBall._plantStroke(self: TentacleBall, ballCFrame: CFrame, ctx: StepContext, strokeId: number)
	local s = self._settings
	local ball = self.Ball
	local plantAt = ball:GetAttribute("PlantAt")
	local plantNormal = ball:GetAttribute("PlantNormal")
	local reach = ball:GetAttribute("StrokeReach")
	if typeof(plantAt) ~= "Vector3" or typeof(plantNormal) ~= "Vector3" or typeof(reach) ~= "number" then
		return
	end
	local center = ballCFrame.Position
	local toPlant = plantAt - center
	if toPlant.Magnitude < 1e-3 then
		return
	end

	-- Across the way it's going, on the plant surface.
	local along = toPlant - plantNormal * toPlant:Dot(plantNormal)
	local across = if along.Magnitude > 1e-3 then plantNormal:Cross(along.Unit) else ballCFrame.RightVector
	across = if across.Magnitude > 1e-3 then across.Unit else ballCFrame.RightVector

	-- Best-placed limbs first: roots facing the plant point, then nearest it.
	local ranked = {}
	for _, limb in self.Limbs do
		if limb.GripState == "Grapple" or limb.StrokeId == strokeId then
			continue
		end
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
		local facing = outward:Dot(toPlant.Unit)
		if facing > -0.3 then -- forward and sideways limbs (hooks reach out to the side)
			table.insert(ranked, { Limb = limb, Score = facing * 2 - (plantAt - root).Magnitude / math.max(limb.TotalLength, 1e-3) })
		end
	end
	table.sort(ranked, function(a, b)
		return a.Score > b.Score
	end)

	-- Where hands go: a row across the plant point, plus, on a sharp turn, one or
	-- two hooked round the inside of the turn (StrokeTurn + = left = across).
	local rng = self.Random
	local targets: { Vector3 } = {}
	local count = math.min(s.StrokeLimbs, #ranked)
	local turn = ball:GetAttribute("StrokeTurn")
	local hooks = 0
	if typeof(turn) == "number" and math.abs(turn) > s.StrokeHookTurn then
		hooks = if math.abs(turn) > s.StrokeHookExtra then 2 else 1
	end
	local inside = across * (if typeof(turn) == "number" and turn < 0 then -1 else 1)
	local shift = if hooks > 0 then inside * (s.StrokePlantSpread * 0.5) else Vector3.zero
	for slot = 1, count do
		local offset = (slot - 1) - (count - 1) / 2
		table.insert(targets, plantAt + shift + across * (offset * s.StrokePlantSpread) + along.Unit * rng:NextNumber(-0.4, 0.4))
	end
	local alongUnit = if along.Magnitude > 1e-3 then along.Unit else ballCFrame.LookVector
	for h = 1, hooks do
		-- Beside the body on the inside, a little ahead: the hand it pivots round.
		local out = self.Radius + s.StrokeHookOut * (0.8 + 0.4 * (h - 1))
		local hook = center + inside * out + alongUnit * (h - 1) * 1.5
		-- Down onto the plant surface.
		hook -= plantNormal * (hook - plantAt):Dot(plantNormal)
		table.insert(targets, hook)
	end

	local used: { [Limb]: boolean } = {}
	for _, target in targets do
		-- The free-est, best-facing limb for this target.
		local best: Limb? = nil
		local bestScore = -math.huge
		for _, entry in ranked do
			local limb = entry.Limb
			if used[limb] then
				continue
			end
			local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local to = target - root
			local distance = to.Magnitude
			if distance > limb.TotalLength * s.GrabReleaseStretch then
				continue
			end
			local score = (if distance > 1e-3 then outward:Dot(to / distance) else 1) * 2 - distance / math.max(limb.TotalLength, 1e-3)
			if score > bestScore then
				bestScore = score
				best = limb
			end
		end
		if not best then
			continue
		end
		local limb = best :: Limb
		used[limb] = true
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		-- Aim just above the surface point and find the real surface there.
		local aim = target + plantNormal * 0.5 - root
		local hit = if aim.Magnitude > 1e-3 then workspace:Raycast(root, aim.Unit * (aim.Magnitude + 1.5), ctx.GrabParams) else nil
		local grip: Vector3, normal: Vector3
		if hit then
			grip, normal = hit.Position + hit.Normal * 0.15, hit.Normal
		else
			grip, normal = target + plantNormal * 0.15, plantNormal
		end
		if limb.GripState == "Hold" or limb.GripState == "Reach" then
			release(limb, 0)
		end
		limb.Grip = grip
		limb.GripNormal = normal
		limb.ReachFrom = limb.Chain.Positions[limb.Chain.Count]
		limb.ReachT = 0
		limb.ReachTime = reach * s.StrokeReachShare
		limb.StrokeId = strokeId
		limb.GripState = "Reach"
		limb.Mode = "Idle"
	end
end

---------------------------------------------------------------------------
-- Spider legs (NavCrawler's spider gait, ball attributes SpiderLegs, SurfaceNormal, LegPace)
---------------------------------------------------------------------------

-- The ball keeps its own orientation (it is never turned upright), so legs are
-- whichever limbs face the surface right now. Each frame:
--   - a leg that has turned away (LegKeepDown) or can't reach lets go and
--     goes back to squirming;
--   - the surface plane round the body is cut into LegCount sectors, and each
--     sector without a leg takes the limb there that faces the surface
--     (LegMinDown) and reaches furthest. It reaches down and plants at once.
-- Coming off a wall, the wall's legs turn away and the limbs now facing the
-- floor take over; the slow roll keeps swapping them on flat ground too.

type LegFit = { Reach: number, Angle: number, Down: number, RootHeight: number }

-- How a limb sits as a leg on the surface below `body` (nil: can't stand on it).
local function legFit(limb: Limb, body: CFrame, normal: Vector3, height: number, e1: Vector3, e2: Vector3, stance: number): LegFit?
	local outward = body:VectorToWorldSpace(limb.LocalDirection)
	local flat = outward - normal * outward:Dot(normal)
	if flat.Magnitude < 0.05 then
		return nil -- straight at the surface: nowhere to reach out to
	end
	local root = body:PointToWorldSpace(limb.LocalRoot)
	local rootHeight = height + (root - body.Position):Dot(normal)
	local length = limb.TotalLength * stance
	if length < rootHeight + 0.3 then
		return nil
	end
	return {
		Reach = math.sqrt(length * length - rootHeight * rootHeight),
		Angle = math.atan2(flat:Dot(e2), flat:Dot(e1)),
		Down = -outward:Dot(normal),
		RootHeight = rootHeight,
	}
end

-- Where a leg's foot should stand with the body at `body`: its spot out from
-- the root on the surface plane, then on whatever surface is really there
-- (as SpiderBody._foothold: down, out to a wall, under an edge).
function TentacleBall._legFoothold(self: TentacleBall, limb: Limb, body: CFrame, normal: Vector3, height: number, params: RaycastParams): Vector3
	local s = self._settings
	local center = body.Position
	local root = body:PointToWorldSpace(limb.LocalRoot)
	local outward = body:VectorToWorldSpace(limb.LocalDirection)
	local flat = outward - normal * outward:Dot(normal)
	flat = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.zero
	local rootOffset = root - center
	local rootOut = (rootOffset - normal * rootOffset:Dot(normal)).Magnitude
	local rootHeight = math.max(height + rootOffset:Dot(normal), 0)
	local length = limb.TotalLength * s.LegStance
	local reach = math.sqrt(math.max(length * length - rootHeight * rootHeight, 0))
	local spot = center + flat * (rootOut + reach) - normal * height

	local hit = workspace:Raycast(spot + normal * height, -normal * height * 2, params)
	if hit then
		return hit.Position + hit.Normal * 0.15
	end
	hit = workspace:Raycast(root, (spot - root) * 1.3, params)
	if hit then
		return hit.Position + hit.Normal * 0.15
	end
	local under = spot - normal * height
	hit = workspace:Raycast(under, (center - normal * height - under) * 1.2, params)
	if hit then
		return hit.Position + hit.Normal * 0.15
	end
	return spot
end

local function dropLeg(limb: Limb)
	if limb.GripState == "Leg" then
		release(limb, 0.3)
	end
	limb.Leg = nil
end

function TentacleBall._updateLegs(self: TentacleBall, dt: number, ctx: StepContext, ballCFrame: CFrame)
	local s = self._settings
	local ball = self.Ball
	local legs = self._legs
	if ball:GetAttribute("SpiderLegs") ~= true then
		if #legs > 0 then
			for _, limb in legs do
				dropLeg(limb)
			end
			table.clear(legs)
		end
		return
	end

	local normalAttr = ball:GetAttribute("SurfaceNormal")
	local normal = if typeof(normalAttr) == "Vector3" and normalAttr.Magnitude > 1e-3 then normalAttr.Unit else Vector3.yAxis
	local lift = ball:GetAttribute("SpiderLift")
	local height = self.Radius + (if typeof(lift) == "number" then lift else 0)
	-- A basis in the surface plane, fixed to the world (sectors don't spin with the roll).
	local ref = if math.abs(normal.X) < 0.9 then Vector3.xAxis else Vector3.zAxis
	local e1 = (ref - normal * ref:Dot(normal)).Unit
	local e2 = normal:Cross(e1)
	self._surface = normal
	-- How many: the ball may say, at any time (Hunt does).
	local sectors = math.max(math.floor(tonumber(ball:GetAttribute("LegCount")) or s.LegCount), 1)
	local function sectorOf(angle: number): number
		return math.clamp(math.floor((angle + math.pi) / (2 * math.pi) * sectors) + 1, 1, sectors)
	end

	-- Keep the legs that still face the surface; let the others go.
	local taken: { [number]: boolean } = {}
	for i = #legs, 1, -1 do
		local limb = legs[i]
		local leg = limb.Leg
		local fit = if leg and limb.GripState == "Leg" then legFit(limb, ballCFrame, normal, height, e1, e2, 1) else nil
		if leg == nil or fit == nil or fit.Down < s.LegKeepDown then
			dropLeg(limb)
			table.remove(legs, i)
		else
			leg.Angle = fit.Angle
			taken[sectorOf(fit.Angle)] = true
		end
	end

	-- Empty sectors take the best limb facing the surface there.
	if #legs < sectors then
		local best: { [number]: { Limb: Limb, Fit: LegFit } } = {}
		for _, limb in self.Limbs do
			if limb.GripState ~= "None" then
				continue
			end
			local fit = legFit(limb, ballCFrame, normal, height, e1, e2, s.LegStance)
			if fit == nil or fit.Down < s.LegMinDown then
				continue
			end
			local sector = sectorOf(fit.Angle)
			if taken[sector] then
				continue
			end
			local current = best[sector]
			if current == nil or fit.Reach > current.Fit.Reach then
				best[sector] = { Limb = limb, Fit = fit }
			end
		end
		for _, entry in best do
			local limb = entry.Limb
			local foot = limb.Chain.Positions[limb.Chain.Count]
			limb.Leg = {
				Angle = entry.Fit.Angle,
				Foot = foot,
				Stepping = true, -- reach down and plant straight away
				From = foot,
				To = self:_legFoothold(limb, ballCFrame, normal, height, ctx.GrabParams),
				T = 0,
			}
			limb.GripState = "Leg"
			limb.Mode = "Idle"
			table.insert(legs, limb)
		end
	end

	-- Order round the body for the neighbour rule.
	table.sort(legs, function(a, b)
		return (a.Leg :: LegState).Angle < (b.Leg :: LegState).Angle
	end)

	local count = #legs
	local velocity = ball.AssemblyLinearVelocity
	-- A hunting ball goes several times faster than it walks (LegPace): steps as long, but that much quicker.
	local quick = math.max(tonumber(ball:GetAttribute("LegPace")) or 1, 1)
	local ahead = ballCFrame + velocity * (s.LegLeadTime / quick)
	for index, limb in legs do
		local leg = limb.Leg :: LegState
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		if leg.Stepping then
			leg.T += dt / math.max(s.LegStepTime / quick, 0.02)
			if leg.T >= 1 then
				leg.Stepping = false
				leg.Foot = leg.To
			else
				local t = leg.T
				local eased = t * t * (3 - 2 * t)
				leg.Foot = leg.From:Lerp(leg.To, eased) + normal * (math.sin(math.pi * t) * s.LegStepHeight)
			end
		else
			local target = self:_legFoothold(limb, ballCFrame, normal, height, ctx.GrabParams)
			local drift = (leg.Foot - target).Magnitude
			local outOfReach = (leg.Foot - root).Magnitude > limb.TotalLength * 1.02
			if drift > s.LegStepDistance or outOfReach then
				local neighbourStepping = false
				if count >= 3 then
					local before = legs[(index - 2) % count + 1].Leg
					local after = legs[index % count + 1].Leg
					neighbourStepping = (before ~= nil and before.Stepping) or (after ~= nil and after.Stepping)
				end
				if outOfReach or drift > s.LegStepDistance * 2 or not neighbourStepping then
					leg.Stepping = true
					leg.T = 0
					leg.From = leg.Foot
					leg.To = self:_legFoothold(limb, ahead, normal, height, ctx.GrabParams)
				end
			end
		end
		limb.Grip = leg.Foot
		limb.GripNormal = normal
		limb.Chain.TipPin = leg.Foot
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
	if grapple.LimbPieces then
		-- An avatar arm or leg piece (upper and lower in turn, any donor).
		local library = self._library
		local rng = self.Random
		local donor = library.Donors[rng:NextInteger(1, #library.Donors)]
		local list = if #donor.Arms > 0 and (rng:NextNumber() < 0.6 or #donor.Legs == 0) then donor.Arms else donor.Legs
		local chainParts = list[rng:NextInteger(1, #list)]
		local added = (grapple.Added or 0) + 1
		grapple.Added = added
		local template = if added % 2 == 1 then chainParts[1] else chainParts[2]
		local scale = length * s.LimbOverlap / math.max(template.Size.Y, 1e-3)
		local part = library:Acquire(template, scale, s.ArmLimbThickness)
		grapple.PieceScale = grapple.PieceScale or {}
		grapple.PieceSwell = grapple.PieceSwell or {}
		;(grapple.PieceScale :: any)[part] = scale
		;(grapple.PieceSwell :: any)[part] = 0
		-- Born at the centre end: the new piece goes in first, so the older
		-- pieces (and the head) are pushed out along the route. All pieces are
		-- the same length, so which chain segment a part sits on is free.
		local at = grapple.BaseCount
		table.insert(limb.Segments, at, part)
		table.insert(limb.SegmentOffsets, at, LIMB_ALIGN * (grapple.Twist or CFrame.identity))
		table.insert(grapple.Parts, 1, part)
		local radius = math.max(girthRadius(part) * 0.9, s.PointRadius)
		table.insert(limb.SegmentRadii, at, radius)
		table.insert(limb.BeadRadii, radius)
		return
	end
	local part = self._segmentCache:GetPart()
	part.Size = Vector3.new(thickness, thickness, length)
	part.Color = grapple.Color
	part.Material = grapple.Material
	part.MaterialVariant = grapple.Variant
	table.insert(limb.Segments, part)
	table.insert(limb.SegmentOffsets, CFrame.identity)
	table.insert(grapple.Parts, part)

	local joint = self._jointCache:GetPart()
	joint.Size = Vector3.one * (thickness * (if limb.FromLibrary then 1.05 else s.JointScale))
	joint.Color = grapple.JointColor
	joint.Material = grapple.Material
	joint.MaterialVariant = if limb.FromLibrary then grapple.Variant else ""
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
	if grapple.LimbPieces then
		-- Swallowed back at the centre end: the newest (innermost) piece goes first.
		local at = grapple.BaseCount
		table.remove(limb.Segments, at)
		table.remove(limb.SegmentOffsets, at)
		table.remove(limb.SegmentRadii, at)
		table.remove(limb.BeadRadii, chain.Count)
		local part = table.remove(grapple.Parts, 1) :: BasePart
		local scales, swells = grapple.PieceScale, grapple.PieceSwell
		if scales and swells then
			if (swells[part] or 0) ~= 0 then
				self._library:Rescale(part, scales[part] or 1, self._settings.ArmLimbThickness)
			end
			scales[part] = nil
			swells[part] = nil
		end
		if grapple.PieceThrob then
			grapple.PieceThrob[part] = nil
		end
		self._library:Release(part)
		return
	end
	local index = #limb.Segments
	table.remove(limb.Segments)
	table.remove(limb.SegmentOffsets)
	limb.Joints[index] = nil
	table.remove(limb.SegmentRadii)
	table.remove(limb.BeadRadii, chain.Count)
	-- Pooled blocks go back plain (other limbs share the pool).
	local part = table.remove(grapple.Parts) :: BasePart
	part.Material = Enum.Material.SmoothPlastic
	part.MaterialVariant = ""
	self._segmentCache:ReturnPart(part)
	local joint = table.remove(grapple.JointParts) :: BasePart
	joint.Material = Enum.Material.SmoothPlastic
	joint.MaterialVariant = ""
	self._jointCache:ReturnPart(joint)
end

-- Grows or shrinks to `extra` studs past the limb's own length.
function TentacleBall._growTo(self: TentacleBall, limb: Limb, grapple: Grapple, extra: number)
	local s = self._settings
	local segmentLength = math.max(s.GrappleSegmentLength, 0.25)
	local cap = if grapple.FromCenter then math.huge elseif grapple.ProbePath then s.ProbeMaxSegments else s.GrappleMaxSegments
	local want = if extra > 1e-3 then math.clamp(math.ceil(extra / segmentLength), 1, math.max(1, cap)) else 0
	if grapple.LimbPieces then
		-- Fixed-length pieces: as the tip goes out, new ones are born at the
		-- centre and push the rest along (no stretching).
		while #grapple.Parts < want do
			self:_addGrappleSegment(limb, grapple, segmentLength)
		end
		while #grapple.Parts > want do
			self:_removeGrappleSegment(limb, grapple)
		end
		if want > 0 then
			local lengths = limb.Chain.Lengths
			for i = grapple.BaseCount, limb.Chain.Count - 1 do
				lengths[i] = segmentLength
			end
			limb.Chain:RecomputeBend(grapple.BaseCount - 2)
		end
		return
	end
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
	local saved = grapple.SavedTip
	local captured = grapple.Captured
	if saved then
		-- Put the limb's own hand / foot / head back.
		if limb.Tip then
			self:_releaseTip(limb.Tip)
		end
		limb.Tip = saved.Part
		limb.TipLength = saved.Length
		limb.TipIsHead = saved.IsHead
	end
	limb.TipLook = nil
	limb.TipUp = nil
	limb.Grapple = nil
	if captured then
		-- Home with a torn-off part: it goes on a new limb of its own.
		self._carrying[captured.Name] = nil
		if captured.Parent then
			self:_addTrophy(captured)
		end
	end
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
		if limb.Grapple == nil and not self._trophy[limb] then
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
-- The centre arm grows out of avatar limb pieces, led by a head with its face.
function TentacleBall._dressArm(self: TentacleBall, limb: Limb, grapple: Grapple)
	local s = self._settings
	local library = self._library
	if not library:HasDonors() then
		return
	end
	grapple.LimbPieces = true
	grapple.Twist = CFrame.Angles(0, self.Random:NextNumber(0, TAU), 0)
	local heads = {}
	for _, donor in library.Donors do
		if donor.Head then
			table.insert(heads, donor.Head)
		end
	end
	if #heads == 0 then
		return
	end
	local template = heads[self.Random:NextInteger(1, #heads)]
	local scale = s.ArmHeadSize / math.max(template.Size.Y, 1e-3)
	grapple.SavedTip = { Part = limb.Tip, Length = limb.TipLength, IsHead = limb.TipIsHead }
	if limb.Tip then
		self:_parkTip(limb.Tip) -- out of sight until it comes back
	end
	limb.Tip = library:Acquire(template, scale, 1)
	limb.TipLength = template.Size.Y * scale
	limb.TipIsHead = true
end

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
		Material = if last then last.Material else Enum.Material.SmoothPlastic,
		Variant = if last then last.MaterialVariant else "",
	}
end

-- A random number of limbs (GrappleLimbsMin..Max), the ones facing the anchor
-- best, shoot out together. The first takes the server's anchor; the others
-- land on the surface around it (GrappleAnchorSpread) and leave a little later
-- (GrappleStagger). Seeded by the shot's start time, so every client agrees.
function TentacleBall._beginGrapple(self: TentacleBall, ballCFrame: CFrame, anchor: Vector3, start: number, shootTime: number, grabParams: RaycastParams, keepOut: boolean?)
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
		if keepOut and limb.Grapple then
			limb.Grapple.Aim = target -- see _keepOut
		end
		table.insert(self._grappleLimbs, limb)
	end
end

-- Follows the server's shot (ball attributes), once per step.
function TentacleBall._updateGrapple(self: TentacleBall, ballCFrame: CFrame, grabParams: RaycastParams)
	local ball = self.Ball
	local state = BallState.Get(ball, "Grapple")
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
		local anchor = BallState.Get(ball, "GrappleAnchor")
		local start = BallState.Get(ball, "GrappleStart")
		if typeof(anchor) ~= "Vector3" or typeof(start) ~= "number" then
			return
		end
		if self._grappleShot ~= start then
			retractAll()
			self._grappleShot = start
			local shootTime = tonumber(BallState.Get(ball, "GrappleShootTime")) or 0.3
			-- NavHaul's: a second spot, on the other wall.
			local second = BallState.Get(ball, "GrappleAnchor2")
			local hauls = ball:GetAttribute("Hunt") ~= nil
			self:_beginGrapple(ballCFrame, anchor, start, shootTime, grabParams, hauls)
			if typeof(second) == "Vector3" then
				self:_beginGrapple(ballCFrame, second, start, shootTime, grabParams, hauls)
			end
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

-- Lets limbs hang from a ceiling, like a jellyfish's (ball attributes Dangle..., from NavCeiling).
function TentacleBall._updateDangle(self: TentacleBall, ballCFrame: CFrame, serverNow: number, params: RaycastParams)
	local ball = self.Ball
	local start = BallState.Get(ball, "DangleStart")
	local floorY = tonumber(BallState.Get(ball, "DangleFloor"))
	local count = tonumber(BallState.Get(ball, "DangleLimbs")) or 0
	local limbs = self._dangling
	if self._dangleStart ~= start then
		for _, limb in limbs do
			if limb.Grapple then
				limb.Grapple.State = "Retract"
			end
		end
		table.clear(limbs)
		self._dangleStart = start
		if typeof(start) == "number" and floorY then
			for index, candidate in self:_limbsFacing(ballCFrame, -Vector3.yAxis) do
				if index > count then
					break
				end
				local limb = candidate.Limb
				self:_grappleWith(limb, limb.Chain.Positions[limb.Chain.Count], start, 0, DANGLE_SHOOT)
				local grapple = limb.Grapple :: Grapple
				grapple.Dangle = index
				grapple.Detour = DANGLE_SLACK
				limbs[index] = limb
			end
		end
	end
	if typeof(start) ~= "number" or floorY == nil then
		return
	end
	local since = serverNow - start
	for index, limb in limbs do
		local grapple = limb.Grapple
		if grapple == nil then
			continue
		end
		grapple.Anchor = DangleTips.At(ballCFrame.Position, floorY, index, count, since, params)
		limb.Grip = grapple.Anchor
		-- A slow wave runs down each.
		local chain = limb.Chain
		for i = 2, chain.Count - 1 do
			local phase = since * 2.2 - i * 0.7 + index * 1.9
			chain:Nudge(i, Vector3.new(math.sin(phase), 0, math.cos(phase * 0.8)) * DANGLE_WAVE)
		end
	end
end

-- Follows the server's strike (ball attributes), once per step.
function TentacleBall._updateStrike(self: TentacleBall, ballCFrame: CFrame, serverNow: number)
	local ball = self.Ball
	local phase = BallState.Get(ball, "Strike")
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

	local look = BallState.Get(ball, "StrikeLook")
	if typeof(look) ~= "Vector3" then
		return
	end
	self._strikeRear = if phase == "Telegraph" then look else nil

	-- A new limb winds up.
	local shot = tonumber(BallState.Get(ball, "StrikeShot")) or 0
	if shot < self._strikeShot then
		self._strikeShot = shot -- a new strike started
	end
	if shot > self._strikeShot then
		self._strikeShot = shot
		local toward = look - ballCFrame.Position
		local candidates = if toward.Magnitude > 1e-3 then self:_limbsFacing(ballCFrame, toward.Unit) else {}
		local first = candidates[1]
		if first then
			local start = tonumber(BallState.Get(ball, "StrikeShotStart")) or serverNow
			self:_grappleWith(first.Limb, look, start, 0, 1)
			local grapple = first.Limb.Grapple :: Grapple
			grapple.State = "Windup"
			limbs[shot] = first.Limb
		end
	end

	-- The server fired it: fly to where it stops.
	local aimShot = tonumber(BallState.Get(ball, "StrikeAimShot")) or 0
	local limb = limbs[aimShot]
	local grapple = if limb then limb.Grapple else nil
	local aim = BallState.Get(ball, "StrikeAim")
	-- (Not before its fire time: an aim left over from an earlier strike can't skip the wind-up.)
	if limb and grapple and grapple.State == "Windup" and typeof(aim) == "Vector3" and serverNow >= grapple.Start - 0.1 then
		local chain = limb.Chain
		grapple.State = "Shoot"
		grapple.Anchor = aim
		grapple.Aim = aim
		limb.Grip = aim
		grapple.From = chain.Positions[chain.Count]
		grapple.Start = math.min(grapple.Start, serverNow)
		grapple.ShootTime = math.max(tonumber(BallState.Get(ball, "StrikeShotTime")) or 0.2, 0.05)
		grapple.Sticks = BallState.Get(ball, "StrikeAimHit") == true
	end

	-- Grab attack: the server says which arms caught a hand / foot.
	local targetId = tonumber(BallState.Get(ball, "ArmTargetId")) or 0
	if targetId ~= 0 then
		for number, shotLimb in limbs do
			local shotGrapple = shotLimb.Grapple
			if shotGrapple == nil or shotGrapple.GrabResult or shotGrapple.State ~= "Shoot" then
				continue
			end
			local result = BallState.Get(ball, "GrabHit" .. number)
			if typeof(result) ~= "string" then
				continue
			end
			shotGrapple.GrabResult = true
			if result == "" then
				shotGrapple.Sticks = false -- missed: it goes limp
			elseif result ~= "#wall" then
				local player = Players:GetPlayerByUserId(targetId)
				local character = if player then player.Character else nil
				local part = if character then character:FindFirstChild(result) else nil
				if part and part:IsA("BasePart") then
					shotGrapple.FollowPart = part
				end
			end
		end
	end

	-- Grab attack: arms tearing their part off and reeling in, one after another.
	for number, shotLimb in limbs do
		local shotGrapple = shotLimb.Grapple
		if shotGrapple == nil or shotGrapple.Ripped or shotGrapple.State == "Retract" then
			continue
		end
		local rip = BallState.Get(ball, "GrabRip" .. number)
		if typeof(rip) ~= "string" then
			continue
		end
		if rip ~= "" then
			local folder = self:_collection()
			local template = if folder then folder:FindFirstChild(rip) else nil
			if not (template and template:IsA("BasePart")) then
				continue -- its copy hasn't arrived yet
			end
			self:_wearCaptured(shotLimb, shotGrapple, template)
		end
		shotGrapple.Ripped = true
		shotGrapple.FollowPart = nil
		shotGrapple.State = "Retract"
	end
end

local PARKED_TIP = CFrame.new(0, -10000, 0)
local CAPTURED_MAX_SCALE = 4

-- A copy of a captured part to wear as a tip, grown to about the size of `like`
-- (the piece it replaces: the monster's pieces are bigger than a player's), with
-- the parts attached to it (its "Attached" children: accessories) split out to
-- be drawn at their Offset from it.
function TentacleBall._makeCaptured(self: TentacleBall, template: BasePart, like: BasePart?, folder: Instance): BasePart
	local part = template:Clone()
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	local scale = 1
	if like and part.Size.Magnitude > 1e-3 then
		scale = math.clamp(like.Size.Magnitude / part.Size.Magnitude, 1, CAPTURED_MAX_SCALE)
	end
	local function grow(piece: BasePart)
		piece.Size *= scale
		local mesh = piece:FindFirstChildOfClass("SpecialMesh")
		if mesh and mesh.MeshType == Enum.MeshType.FileMesh then
			mesh.Scale *= scale -- file meshes don't follow the part's size
		end
	end
	grow(part)
	local extras = {}
	for _, child in part:GetChildren() do
		if child:IsA("BasePart") and child.Name == "Attached" then
			local offset = child:GetAttribute("Offset")
			local at = if typeof(offset) == "CFrame" then offset else CFrame.identity
			grow(child)
			child.Parent = folder
			table.insert(extras, { Part = child, Offset = at.Rotation + at.Position * scale })
		end
	end
	part.Parent = folder
	if #extras > 0 then
		self._tipExtras[part] = extras
	end
	self._isCaptured[part] = true
	return part
end

-- Out of sight, attached parts too (a tip waiting to come back).
function TentacleBall._parkTip(self: TentacleBall, part: BasePart)
	part.CFrame = PARKED_TIP
	for _, extra in self._tipExtras[part] or {} do
		extra.Part.CFrame = PARKED_TIP
	end
end

-- Gives a tip back (pooled pieces) or destroys it (captured copies), attached parts too.
function TentacleBall._releaseTip(self: TentacleBall, part: BasePart)
	local extras = self._tipExtras[part]
	if extras then
		self._tipExtras[part] = nil
		for _, extra in extras do
			extra.Part:Destroy()
		end
	end
	if self._isCaptured[part] then
		self._isCaptured[part] = nil
		part:Destroy()
		return
	end
	self._library:Release(part)
end

-- The arm's tip becomes a copy of the part it tore off (it keeps it once back).
function TentacleBall._wearCaptured(self: TentacleBall, limb: Limb, grapple: Grapple, template: BasePart)
	local like = if grapple.SavedTip then grapple.SavedTip.Part else limb.Tip
	local part = self:_makeCaptured(template, like, limb.Bulb.Parent :: Instance)
	if grapple.SavedTip == nil then
		grapple.SavedTip = { Part = limb.Tip, Length = limb.TipLength, IsHead = limb.TipIsHead }
		if limb.Tip then
			self:_parkTip(limb.Tip) -- out of sight
		end
	elseif limb.Tip then
		self:_releaseTip(limb.Tip) -- a head that led a centre arm
	end
	local name = template:GetAttribute("PartName")
	limb.Tip = part
	limb.TipLength = part.Size.Y
	limb.TipIsHead = name == "Head"
	grapple.Captured = template
	self._carrying[template.Name] = true
end

-- Each captured head grows a new limb on the ball with that head as its end
-- piece; its segments are the usual pieces (meat skin). Earlier trophies are
-- never replaced. Other captured parts (hands, feet, chests) are carried home
-- and gone. Rooted where the head's Order puts it on TROPHY_LATTICE, so every
-- client and every rebuild makes the same limbs. MaxTrophyLimbs at most.
local TROPHY_LATTICE = 97 -- a different spiral from the ball's own limbs, so they don't land on each other
function TentacleBall._addTrophy(self: TentacleBall, copy: BasePart)
	if self._worn[copy.Name] or copy:GetAttribute("PartName") ~= "Head" then
		return
	end
	if self._victimCount >= self._settings.MaxTrophyLimbs then
		return
	end
	local order = tonumber(copy:GetAttribute("Order")) or 1
	local limb = self:_newLimb(fibonacciDirection((order - 1) % TROPHY_LATTICE + 1, TROPHY_LATTICE))
	self._victimCount += 1
	self._trophy[limb] = true
	self._worn[copy.Name] = limb
	local part = self:_makeCaptured(copy, limb.Tip, limb.Bulb.Parent :: Instance)
	if limb.Tip then
		self:_releaseTip(limb.Tip)
	end
	limb.Tip = part
	limb.TipLength = part.Size.Y
	limb.TipIsHead = true
	self:_measureCollision(limb)
	findNeighbors(self.Limbs, 4)
end

-- The ball's collection of torn-off parts (nil until it has one).
function TentacleBall._collection(self: TentacleBall): Instance?
	local id = BallState.Get(self.Ball, "CapturedId")
	local live = ReplicatedStorage:FindFirstChild("LiveMonster")
	local root = if live then live:FindFirstChild("Captured") else nil
	return if root and typeof(id) == "string" then root:FindFirstChild(id) else nil
end

-- Wears every part in the ball's collection that no limb wears yet, one per
-- limb, on a limb picked from its Order (the same limbs every time this ball is
-- built). Parts taken while this client watched are left a moment for the arm
-- that tore them off (WEAR_GRACE).
local WEAR_GRACE = 2
local WEAR_CHECK = 0.5
function TentacleBall._wearCollection(self: TentacleBall, serverNow: number)
	if serverNow < self._wearCheckAt then
		return
	end
	self._wearCheckAt = serverNow + WEAR_CHECK
	local folder = self:_collection()
	if folder == nil then
		return
	end
	for _, copy in folder:GetChildren() do
		if not copy:IsA("BasePart") or self._worn[copy.Name] or self._carrying[copy.Name] then
			continue
		end
		local at = tonumber(copy:GetAttribute("At")) or 0
		if at > self._bornAt and serverNow - at < WEAR_GRACE then
			continue
		end
		self:_addTrophy(copy)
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

local DETOUR_RATE = 0.3 -- how much of what it is short of an arm grows by each step
local DETOUR_MAX = 8 -- studs

-- Keeps a strike's arm out of steps, ledges and corners when the player is higher
-- or lower. The way from the ball's middle to the player is clear (the server only
-- fires then), so each point is looked for from that line: whatever stands between
-- them is what the arm would cut through, and the point stops short of it. (Pushing
-- it out of the nearest face isn't enough: in a stair that leads into the next step.)
function TentacleBall._keepOut(self: TentacleBall, limb: Limb, grapple: Grapple, ctx: StepContext, center: Vector3)
	local way = (grapple.Aim :: Vector3) - center
	local length = way.Magnitude
	if length < 1e-3 then
		return
	end
	way = way.Unit
	local positions, previous = limb.Chain.Positions, limb.Chain.Previous
	local count = limb.Chain.Count

	-- How far, and which way, a point must move to be clear.
	local function clear(point: Vector3): (number, Vector3)
		local distance = ctx.Field:Sample(point)
		if distance and distance > ctx.Field.CellSize then
			return 0, Vector3.zero
		end
		local from = center + way * math.clamp((point - center):Dot(way), 0, length)
		local offset = point - from
		local far = offset.Magnitude
		if far < 1e-3 then
			return 0, Vector3.zero
		end
		local direction = offset / far
		local hit = workspace:Raycast(from, offset, ctx.GrabParams)
		if hit == nil then
			return 0, Vector3.zero
		end
		return far - hit.Distance, -direction
	end

	-- Each point moves as far as the pieces on either side of it need.
	local tip = if grapple.FollowPart then count - 1 else count -- (one holding on stays on the hand / foot)
	local needs, ways = {}, {}
	for i = 2, tip do
		needs[i], ways[i] = clear(positions[i])
	end
	for i = 1, count - 1 do
		for step = 1, 3 do
			local need, toward = clear(positions[i]:Lerp(positions[i + 1], step / 4))
			for k = math.max(i, 2), math.min(i + 1, tip) do
				if need > needs[k] then
					needs[k], ways[k] = need, toward
				end
			end
		end
	end
	for i = 2, tip do
		if needs[i] > 0 then
			positions[i] += ways[i] * needs[i]
			previous[i] = positions[i] -- it rests there, or it would keep falling back in and shake
		end
	end
	self:_collideWorld(limb, ctx, true) -- now that it's outside, room for its thickness

	-- The way round is longer: it grows by what its pieces are short of (and takes it back).
	local short = 0
	for i = 1, count - 1 do
		short += (positions[i + 1] - positions[i]).Magnitude - limb.Chain.Lengths[i]
	end
	grapple.Detour = math.clamp((grapple.Detour or 0) + short * DETOUR_RATE, 0, DETOUR_MAX)
end

-- Follows the server's probe (ball attributes + the ProbeRoute child), once per step.
-- Reads the route on the ball's ProbeRoute holder into _probeRoute / _probeNormals / _probeTimes.
function TentacleBall._readProbeRoute(self: TentacleBall, holder: Instance): boolean
	local route, normals, times = RouteHolder.Read(holder)
	if route == nil then
		return false -- too short, or not all of it has arrived: asked again next step
	end
	self._probeRoute = route
	self._probeNormals = normals
	self._probeTimes = times
	self._probeRouteId = tonumber(holder:GetAttribute("RouteId"))
	return true
end

local PROBE_PHASES = { Rise = true, Snake = true, Hold = true, Follow = true, Rear = true, Retract = true }

function TentacleBall._updateProbe(self: TentacleBall, ballCFrame: CFrame)
	local ball = self.Ball
	local phase = BallState.Get(ball, "Probe")
	local limb = self._probeLimb
	if not PROBE_PHASES[phase] then
		if limb and limb.Grapple then
			limb.Grapple.State = "Retract" -- whatever is still out reels in
		end
		self._probeLimb = nil
		self._probeId = nil
		return
	end
	local start = BallState.Get(ball, "ProbeStart")
	local holder = ball:FindFirstChild("ProbeRoute")
	if typeof(start) ~= "number" or holder == nil then
		return
	end
	if self._probeId == start then
		-- The same arm on a new route (a hunting arm re-pathing to the player).
		local routeId = holder:GetAttribute("RouteId")
		if typeof(routeId) == "number" and routeId ~= self._probeRouteId and self:_readProbeRoute(holder) then
			-- Carry the head across onto the new route, from where it is drawn.
			local grapple = limb and limb.Grapple
			if limb and grapple and grapple.FromCenter then
				local route = table.clone(self._probeRoute)
				route[1] = ballCFrame.Position
				local head = limb.Chain.Positions[limb.Chain.Count]
				grapple.ProbeDistance = ProbeRoute.Nearest(route, ProbeRoute.Measure(route), head)
			end
		end
		return
	end
	-- A new probe: wait until its route has arrived too.
	if holder:GetAttribute("RouteId") ~= start or not self:_readProbeRoute(holder) then
		return
	end
	local route = self._probeRoute
	if limb and limb.Grapple then
		limb.Grapple.State = "Retract"
	end
	self._probeId = start
	local candidates = self:_limbsFacing(ballCFrame, (route[2] - route[1]).Unit)
	local first = candidates[1]
	if first == nil then
		self._probeLimb = nil
		return
	end
	self:_grappleWith(first.Limb, route[#route], start, 0, 1)
	local grapple = first.Limb.Grapple :: Grapple
	grapple.State = "Probe"
	grapple.FromCenter = BallState.Get(ball, "ArmFromCenter") == true
	if grapple.FromCenter then
		self:_dressArm(first.Limb, grapple)
		self._armExit = { Dir = (route[2] - route[1]).Unit, Until = start + self._settings.ArmRecoilTime }
	end
	self._probeLimb = first.Limb
end

local function probeTiming(ball: BasePart): ProbeRoute.Timing
	return {
		Phase = tostring(BallState.Get(ball, "Probe") or ""),
		Start = tonumber(BallState.Get(ball, "ProbeStart")) or 0,
		Speed = tonumber(BallState.Get(ball, "ProbeSpeed")) or 1,
		Length = tonumber(BallState.Get(ball, "ProbeLength")) or 0,
		RetractStart = tonumber(BallState.Get(ball, "ProbeRetractStart")) or 0,
		RetractFrom = tonumber(BallState.Get(ball, "ProbeRetractFrom")) or 0,
		RetractSpeed = tonumber(BallState.Get(ball, "ProbeRetractSpeed")) or 1,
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
	local times = self._probeTimes
	if grapple.FromCenter and times then
		-- Varied speed out, eased and catching on the way back (ArmTiming).
		if timing.Phase == "Snake" or timing.Phase == "Hold" then
			distance = ArmTiming.TipOut(times, cumulative, serverNow - timing.Start)
		elseif timing.Phase == "Follow" or timing.Phase == "Rear" then
			-- Hunting: the server moves the head (ArmTip); ease to it.
			local wanted = tonumber(BallState.Get(self.Ball, "ArmTip")) or 0
			local shown = grapple.ProbeDistance
			distance = shown + (wanted - shown) * (1 - math.exp(-s.ArmTipEase * dt))
		elseif timing.Phase == "Retract" then
			local duration = tonumber(BallState.Get(self.Ball, "ArmRetractTime")) or 1
			distance = ArmTiming.TipBack(timing.RetractFrom, duration, serverNow - timing.RetractStart, timing.RetractStart)
		else
			distance = 0
		end
		local push = grapple.Push or 0
		local pushing = if timing.Phase == "Snake" or (timing.Phase == "Follow" and distance > grapple.ProbeDistance + 1e-3) then 1 else 0
		grapple.Push = push + (pushing - push) * (1 - math.exp(-4 * dt))
		local backing = grapple.Backing or 0
		local goingBack = if timing.Phase == "Follow" and distance < grapple.ProbeDistance - 1e-3 then 1 else 0
		grapple.Backing = backing + (goingBack - backing) * (1 - math.exp(-3 * dt))
		local rear = grapple.Rear or 0
		local rearing = if timing.Phase == "Rear" then 1 else 0
		grapple.Rear = rear + (rearing - rear) * (1 - math.exp(-s.ArmRearRate * dt))
	end
	grapple.ProbeDistance = distance
	-- Slithers on the way out and while it holds; slides straight back.
	local slither = grapple.Slither or 0
	local wanted = if timing.Phase == "Retract" then 0 elseif timing.Phase == "Rear" then 0.25 else 1
	grapple.Slither = slither + (wanted - slither) * (1 - math.exp(-s.ArmWiggleFade * dt))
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
-- The surface normal `distance` along a route (normals[i] belongs to route point i).
local function normalAt(normals: { Vector3 }, cumulative: { number }, distance: number): Vector3
	local count = #normals
	for i = 2, count do
		if cumulative[i] >= distance then
			local a, b = cumulative[i - 1], cumulative[i]
			local t = if b > a then math.clamp((distance - a) / (b - a), 0, 1) else 0
			local normal = normals[i - 1]:Lerp(normals[i], t)
			return if normal.Magnitude > 1e-3 then normal.Unit else Vector3.yAxis
		end
	end
	return normals[count] or Vector3.yAxis
end

function TentacleBall._layProbe(self: TentacleBall, limb: Limb, grapple: Grapple, serverNow: number, dt: number)
	local s = self._settings
	local normals = self._probeNormals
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
	-- The centre arm lies wholly on its route (what isn't out yet waits at the
	-- centre, hidden in the ball); it slithers in long smooth bends.
	local fromCenter = grapple.FromCenter == true
	local amplitude = if fromCenter then s.ArmWiggle * (grapple.Slither or 0) else s.ProbeWiggle
	local speed = if fromCenter then s.ArmWiggleSpeed else s.ProbeWiggleSpeed
	local wavelength = if fromCenter then s.ArmWiggleWavelength else s.ProbeWiggleWavelength
	-- Follow-through: centre-arm points ease toward their spot (they lag a
	-- little behind the head, which keeps up tightly). Plain easing with no
	-- momentum, so nothing shakes. Points are tracked by their place back from
	-- the head, which doesn't change as pieces are born at the centre.
	local laid = grapple.Laid
	if fromCenter and laid == nil then
		laid = {}
		grapple.Laid = laid
	end
	local follow = 1 - math.exp(-s.ArmFollow * dt)
	local tipFollow = 1 - math.exp(-s.ArmTipFollow * dt)
	local seed = grapple.Start % 97
	local fromRoot = 0
	for i = 2, count do
		fromRoot += lengths[i - 1]
		local along = distance - (total - fromRoot)
		if fromCenter and along <= 0 then
			positions[i] = path[1]
			previous[i] = path[1]
			if laid then
				laid[count - i] = path[1]
			end
		elseif along > 0 then
			local point, way = ProbeRoute.PointAt(path, cumulative, along)
			-- Slither across the surface it lies on (NavArm routes carry normals),
			-- else side to side with a little bob in the air.
			local normal = if normals then normalAt(normals, cumulative, along) else nil
			local side = way:Cross(normal or Vector3.yAxis)
			side = if side.Magnitude > 1e-3 then side.Unit else Vector3.xAxis
			local phase = (serverNow * speed - along * wavelength) * TAU
			local fade = math.min(1, along / 3) * math.min(1, (distance - along) / 2 + 0.3) -- calm at the root and the tip
			local sway = math.sin(phase)
			if fromCenter then
				-- Natural, not uniform: bends swell and shrink along the arm and over
				-- time, drift out of step, and a smaller second wave rides on top.
				local seed = grapple.Start % 97
				local swell = 0.45 + 1.1 * math.clamp(math.noise(along * s.ArmSwellScale, serverNow * 0.35, seed) + 0.5, 0, 1)
				local drift = s.ArmPhaseDrift * math.noise(along * 0.05 + serverNow * 0.25, seed, 3.7)
				sway = (math.sin(phase + drift) + 0.3 * math.sin(phase * 2.3 + drift * 1.7 + 1)) * swell
			end
			local offset = if normal
				then side * (sway * amplitude * fade)
				else side * (math.sin(phase) * amplitude * fade) + Vector3.yAxis * (math.cos(phase * 0.7) * amplitude * 0.4 * fade)
			if fromCenter and normal then
				-- Now and then a stretch arches off the surface, the arch running back
				-- toward the ball like an inchworm's.
				local wave = math.max(0, math.sin((along + serverNow * s.ArmHumpSpeed) / s.ArmHumpSpacing * TAU))
				local gate = math.clamp((math.noise(along * 0.03 - serverNow * 0.2, seed, 7.1) + 0.05) * 4, 0, 1)
				offset += normal * (s.ArmHumpHeight * wave * wave * wave * gate * fade * (grapple.Slither or 0))
			end
			local rear = grapple.Rear or 0
			if fromCenter and rear > 0.01 then
				-- Cobra: the last ArmRearLength studs lift off the ground, highest at
				-- the head, swaying slowly side to side.
				local back = distance - along
				if back < s.ArmRearLength then
					local w = 1 - back / s.ArmRearLength
					w = w * w * (3 - 2 * w)
					local up = normal or Vector3.yAxis
					local sway = math.sin(serverNow * s.ArmRearSwaySpeed * TAU + seed) * s.ArmRearSway
					offset += (up * s.ArmRearHeight + side * sway) * (w * rear)
				end
			end
			local position = point + offset
			if fromCenter and laid then
				local key = count - i
				local before = laid[key] or position
				local eased = before:Lerp(position, if i == count then tipFollow else follow)
				laid[key] = eased
				positions[i] = eased
				previous[i] = eased -- no leftover motion, no gravity: smooth
				continue
			else
				previous[i] = position - (position - positions[i]) * 0.2 -- keep a little motion for when it lets go
			end
			positions[i] = position
		end
	end
end

-- Push wave: while the centre arm pushes out, swells squeeze along it from
-- the ball (pieces get fatter as one passes), as if forced through. Some
-- pieces (ArmThrobShare) also throb on their own, swelling and shrinking.
function TentacleBall._armSwell(self: TentacleBall, limb: Limb, grapple: Grapple, serverNow: number)
	local s = self._settings
	local scales, swells = grapple.PieceScale, grapple.PieceSwell
	if scales == nil or swells == nil then
		return
	end
	local push = grapple.Push or 0
	local spacing = math.max(s.GrappleSegmentLength, 0.25)
	-- (Runs while the arm is out: throbbing pieces keep throbbing at the end too.)
	local pieces = grapple.Parts
	local count = #pieces
	local period = s.ArmPulseSpeed * s.ArmPulseInterval
	for k, part in pieces do
		-- Piece k (1 = innermost): how far out from the ball it is.
		local out = grapple.ProbeDistance - (count - k + 0.5) * spacing
		local swell = 0
		if push > 0.01 and out > 0 then
			local phase = (serverNow * s.ArmPulseSpeed - out) / period
			local frac = phase - math.floor(phase)
			local gap = math.min(frac, 1 - frac) * period
			swell = math.exp(-(gap / s.ArmPulseWidth) ^ 2) * push
		end
		-- Some pieces throb on their own, each at its own pace.
		local size = 1 + s.ArmPulseSwell * swell
		local throbs = grapple.PieceThrob or {}
		grapple.PieceThrob = throbs
		local tag = throbs[part]
		if tag == nil then
			tag = self.Random:NextNumber()
			throbs[part] = tag
		end
		if tag < s.ArmThrobShare then
			local rate = s.ArmThrobRate * (0.75 + tag / math.max(s.ArmThrobShare, 1e-3) * 0.5)
			local beat = math.sin(serverNow * rate * TAU + tag * 40)
			beat = math.max(beat, 0) ^ 2 -- a pulse, then rest
			size += s.ArmThrob * beat
		end
		if math.abs(size - 1 - (swells[part] or 0)) > 0.015 then
			swells[part] = size - 1
			self._library:Rescale(part, scales[part] or 1, s.ArmLimbThickness * size)
		end
	end
end

-- Where the hunted player's head is (ball attribute ArmTargetId), if they're here.
function TentacleBall._armTargetHead(self: TentacleBall): Vector3?
	local id = BallState.Get(self.Ball, "ArmTargetId")
	if typeof(id) ~= "number" or id == 0 then
		return nil
	end
	local player = game:GetService("Players"):GetPlayerByUserId(id)
	local character = player and player.Character
	local head = character and (character:FindFirstChild("Head") or character:FindFirstChild("HumanoidRootPart"))
	return if head and head:IsA("BasePart") then head.Position else nil
end

-- The head: looks ahead round corners on the way out (and glances aside),
-- looks about at the end (at a player if one is near), and on the way back
-- turns to face the ball, as if reeled in against its will.
function TentacleBall._armLook(self: TentacleBall, limb: Limb, grapple: Grapple, serverNow: number, dt: number)
	local s = self._settings
	local path, cumulative = grapple.ProbePath, grapple.ProbeCumulative
	local chain = limb.Chain
	if path == nil or cumulative == nil or chain.Count < 2 then
		return
	end
	local distance = grapple.ProbeDistance
	local length = cumulative[#cumulative] or 0
	local tip = chain.Positions[chain.Count]
	local normals = self._probeNormals
	local up = if normals then normalAt(normals, cumulative, distance) else Vector3.yAxis
	local ahead = ProbeRoute.PointAt(path, cumulative, math.min(distance + s.ArmLookAhead, length))
	local look = ahead - tip
	if look.Magnitude < 0.5 then
		local _, way = ProbeRoute.PointAt(path, cumulative, distance)
		look = way
	end
	look = look.Unit

	local phase = tostring(BallState.Get(self.Ball, "Probe") or "")
	local seed = grapple.Start % 97
	local stare = if phase == "Rear" or phase == "Follow" then self:_armTargetHead() else nil
	if (grapple.Backing or 0) > 0.5 and phase == "Follow" then
		-- Backing down its trail: the head turns round and leads the way back.
		local behind = ProbeRoute.PointAt(path, cumulative, math.max(distance - s.ArmLookAhead, 0))
		local back = behind - tip
		if back.Magnitude > 0.5 then
			look = back.Unit
		end
	elseif stare and (phase == "Rear" or (stare - tip).Magnitude < s.ArmLookPlayer * 0.5) then
		-- Hunting: stares at the player (always once reared, in close while following).
		look = (stare - tip).Unit
	elseif phase == "Hold" then
		local target = self._armLookAt
		if target and (target - tip).Magnitude < s.ArmLookPlayer then
			look = (target - tip).Unit
		else
			local yaw = math.rad(s.ArmLookHold) * math.noise(serverNow * 0.6, seed, 1.3) * 2
			local pitch = math.rad(s.ArmLookHold * 0.4) * math.noise(serverNow * 0.5, seed, 9.2) * 2
			local side = look:Cross(up)
			look = CFrame.fromAxisAngle(up, yaw):VectorToWorldSpace(look)
			if side.Magnitude > 1e-3 then
				look = CFrame.fromAxisAngle(side.Unit, pitch):VectorToWorldSpace(look)
			end
		end
	elseif phase == "Retract" then
		-- Turns to face the ball over the last part of the way back.
		local duration = tonumber(BallState.Get(self.Ball, "ArmRetractTime")) or 1
		local start = tonumber(BallState.Get(self.Ball, "ProbeRetractStart")) or serverNow
		local u = math.clamp((serverNow - start) / math.max(duration, 1e-3), 0, 1)
		local w = math.clamp((u - 0.35) / 0.4, 0, 1)
		w = w * w * (3 - 2 * w)
		local home = path[1] - tip
		if home.Magnitude > 1e-3 then
			look = look:Lerp(home.Unit, w)
			look = if look.Magnitude > 1e-3 then look.Unit else home.Unit
		end
	else
		local yaw = math.rad(s.ArmLookYaw) * math.noise(serverNow * 0.45, seed, 4.4) * 2
		look = CFrame.fromAxisAngle(up, yaw):VectorToWorldSpace(look)
	end

	local current = limb.TipLook or look
	local eased = current:Lerp(look, 1 - math.exp(-s.ArmLookTurn * dt))
	limb.TipLook = if eased.Magnitude > 1e-3 then eased.Unit else look
	local tipUp = limb.TipUp or up
	limb.TipUp = tipUp:Lerp(up, 1 - math.exp(-s.ArmLookTurn * dt))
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

	local follow = grapple.FollowPart
	if follow and follow.Parent then
		-- Caught a hand / foot: the tip slides onto it and stays on it.
		grapple.Anchor = grapple.Anchor:Lerp(follow.Position, 1 - math.exp(-dt * s.GrabFollowRate))
		limb.Grip = grapple.Anchor
		local body = follow.Parent:FindFirstChild("HumanoidRootPart")
		if body and body:IsA("BasePart") then
			grapple.Aim = body.Position
		end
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
	local needed = (target - root).Magnitude * s.GrappleSlack + (grapple.Detour or 0)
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
	self:_updateLegs(dt, ctx, ballCFrame)
	self:_updateGrabs(dt, ctx, ballCFrame)
	self:_updateGrapple(ballCFrame, ctx.GrabParams)
	local serverNow = workspace:GetServerTimeNow()
	self:_updateDangle(ballCFrame, serverNow, ctx.GrabParams)
	self:_skinBall() -- the skin can arrive after the ball (MaterialService loading)
	self:_updateStrike(ballCFrame, serverNow)
	self:_wearCollection(serverNow)
	self:_updateProbe(ballCFrame)
	local probeLimb = self._probeLimb
	self._armLookAt = nil
	if probeLimb and probeLimb.Grapple and probeLimb.Grapple.FromCenter then
		local head = probeLimb.Chain.Positions[probeLimb.Chain.Count]
		local nearest = s.ArmLookPlayer
		for _, character in ctx.Characters do
			local d = (character - head).Magnitude
			if d < nearest then
				nearest = d
				self._armLookAt = character
			end
		end
	end
	local armExit = self._armExit
	if armExit and serverNow > armExit.Until then
		self._armExit = nil
		armExit = nil
	end
	local rear = self._strikeRear
	local rearDirection = if rear and (rear - center).Magnitude > 1e-3 then (rear - center).Unit else nil

	local reach: Vector3? = nil
	if ctx.ReachTarget and (ctx.ReachTarget - center).Magnitude <= s.ReachDistance then
		reach = ctx.ReachTarget
	end

	-- Stroking (NavCrawler): the limbs pointing backward go limp and drag,
	-- hardest during the pull.
	local limpScale = 0
	local facingDir = ballCFrame.LookVector
	local surfaceUp = ballCFrame.UpVector
	if self.Ball:GetAttribute("Stroking") == true then
		limpScale = 1 / s.LimpPullBoost
		local start = self.Ball:GetAttribute("StrokeStart")
		local reachTime = self.Ball:GetAttribute("StrokeReach")
		if typeof(start) == "number" and typeof(reachTime) == "number" and serverNow - start >= reachTime then
			limpScale = 1
		end
	end

	-- Rowing: how wide (0..1), and which way it goes.
	local rowing, rowDir = 0, Vector3.zero
	local legPace = self.Ball:GetAttribute("LegPace")
	if typeof(legPace) == "number" and self.Ball:GetAttribute("SpiderLegs") == true then
		local going = self.Ball.AssemblyLinearVelocity
		going -= self._surface * going:Dot(self._surface)
		if going.Magnitude > 0.5 then
			rowing = math.min(going.Magnitude / ROW_FULL, 1)
			rowDir = going.Unit
		end
		self._rowClock += dt * ROW_RATE * legPace ^ 0.7 * TAU * rowing
	end
	local rowSide = rowDir:Cross(self._surface)

	-- A steered ball has many limbs out at once. Those that only row take turns: each is worked out
	-- every second step, over twice the time, and goes along with the body in between. The ones that
	-- walk, grab or shoot are worked out every step.
	local turns = typeof(legPace) == "number" and armExit == nil and rear == nil
	self._turn += 1

	for index, limb in self.Limbs do
		local chain = limb.Chain
		local count = chain.Count
		local positions = chain.Positions
		local resting = turns and limb.GripState == "None" and limb.Grapple == nil
		if resting and (index + self._turn) % 2 == 0 then
			local shift = ballCFrame:PointToWorldSpace(limb.LocalRoot) - positions[1]
			local previous = chain.Previous
			for i = 1, count do
				positions[i] += shift
				previous[i] += shift
			end
			continue
		end
		local span = if resting then dt * 2 else dt
		local span2 = span * span
		local grappling = limb.Grapple
		local root = if grappling and grappling.FromCenter then center else ballCFrame:PointToWorldSpace(limb.LocalRoot)
		chain:Integrate(root, gravity, span, if resting then s.Damping * s.Damping else s.Damping)

		-- Grapple: the tip flies to / holds the anchor while the limb grows.
		-- Out and taut, it skips world collision (it would snag on corners).
		local grapple = limb.Grapple
		local collideWorld = true
		if grapple then
			self:_stepGrapple(limb, grapple, root, span, serverNow)
			collideWorld = limb.Grapple == nil or grapple.State == "Retract" or grapple.State == "Windup" or grapple.State == "Drop"
			count = chain.Count
		end

		-- Grabbing limbs are steered by IK (FABRIK) toward the grip; physics
		-- (gravity, collision, length constraints) still runs on top.
		local free = limb.GripState == "None"
		if limb.GripState == "Leg" then
			-- Spider leg: IK to the foot with the knee bent up, away from the surface.
			local up = limb.GripNormal -- the surface's normal (the ball's own up isn't)
			local pole = (root + limb.Grip) * 0.5 + up * (limb.TotalLength * 0.6)
			chain:SolveIK(limb.Grip, s.LegIKIterations, pole, s.LegIKBlend)
		elseif not free and limb.GripState ~= "Grapple" then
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

		-- How limp this limb is (0..1): pointing backward while stroking.
		local limp = 0
		if free and limpScale > 0 then
			local behind = -ballCFrame:VectorToWorldSpace(limb.LocalDirection):Dot(facingDir)
			limp = math.clamp((behind - s.LimpFacing) / 0.5, 0, 1)
			limp = limp * limp * (3 - 2 * limp) * limpScale
		end

		if free and s.Stiffness > 0 then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local stiffness = s.Stiffness * (1 - limp * (1 - s.LimpStiffness))
			if rowing > 0 then
				-- Its two sides take turns.
				local phase = self._rowClock + outward:Dot(rowDir) * ROW_WAVE + (if outward:Dot(rowSide) > 0 then math.pi else 0)
				local swing = rowDir * (math.sin(phase) * ROW_SWING) + self._surface * (math.cos(phase) * ROW_LIFT)
				outward = (outward + swing * rowing).Unit
				stiffness += (ROW_STIFFNESS - stiffness) * rowing
			end
			if resting then
				stiffness = 1 - (1 - stiffness) ^ 2 -- two steps' worth
			end
			local targets = limb.Targets
			for i = 1, count do
				targets[i] = root + outward * limb.Rest[i]
			end
			chain:PullToward(targets, stiffness)
		end

		-- Limp: dragged along behind and pressed onto the surface.
		if limp > 0.01 then
			local drag = (-facingDir * s.LimpDrag - surfaceUp * s.LimpSag) * (limp * span2)
			for i = 2, count do
				chain:Nudge(i, drag * ((i - 1) / (count - 1)))
			end
		end

		-- An arm forcing its way out: limbs round the exit point part, and all shudder.
		if free and armExit then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local facing = outward:Dot(armExit.Dir)
			local away = outward - armExit.Dir * facing
			local push = if facing > 0.4 and away.Magnitude > 1e-3 then away.Unit * (s.ArmRecoil * (facing - 0.4) / 0.6) else Vector3.zero
			for i = 2, count do
				local weight = (i - 1) / math.max(count - 1, 1)
				chain:Nudge(i, (push + self.Random:NextUnitVector() * s.ArmRecoil * 0.15) * (weight * span2))
			end
		end

		-- Squirm: only while this worm is in a move, and only the beads in its mask.
		-- Resting worms keep a faint, slow breath so nothing is ever fully dead.
		if free and wiggle * (1 - limp) > 0.01 then
			local sideA = ballCFrame:VectorToWorldSpace(limb.LocalSideA)
			local sideB = ballCFrame:VectorToWorldSpace(limb.LocalSideB)
			local activity = limb.Activity
			activity = activity * activity * (3 - 2 * activity) -- ease in/out

			local burst = 1
			if s.WiggleBurstiness > 0 then
				local n = math.noise(limb.NoiseSeed, ctx.Time * s.WiggleBurstRate)
				burst = math.clamp(1 + n * 2 * s.WiggleBurstiness, 0, 1 + s.WiggleBurstiness)
			end
			local amplitude = wiggle * burst * activity * (1 - limp)
			local breath = wiggle * s.BreathAmount * (1 - limp)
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
					chain:Nudge(i, push * span2)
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
					chain:Nudge(i, toward * (s.ReachStrength * weight * span2 / distance))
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
					chain:Nudge(i, (back + shake) * (weight * span2))
				end
			end
		end

		if free and self.Random:NextNumber() < s.TwitchChance then
			chain:Nudge(count, self.Random:NextUnitVector() * s.TwitchStrength)
		end

		if not collideWorld then
			local probing = limb.Grapple
			-- The centre arm is laid exactly on its route: no relax (it would push
			-- the part still inside out of the body, and that shakes).
			if not (probing and probing.State == "Probe" and probing.FromCenter) then
				chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
			end
			if probing and probing.State == "Probe" then
				self:_layProbe(limb, probing, serverNow, span)
				if probing.FromCenter then
					self:_armSwell(limb, probing, serverNow)
					self:_armLook(limb, probing, serverNow, span)
				end
			end
		elseif s.CollideEveryIteration then
			-- Collide only on the last CollisionPasses relax iterations.
			local firstPass = s.Iterations - (if resting then 1 else math.max(1, s.CollisionPasses)) + 1
			chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction, function(last: boolean, iteration: number)
				if iteration >= firstPass then
					self:_collideWorld(limb, ctx, last)
				end
			end)
		else
			chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
			self:_collideWorld(limb, ctx, true)
		end
		local shot = limb.Grapple
		if shot and shot.Aim and shot.State ~= "Windup" then
			self:_keepOut(limb, shot, ctx, center)
		end
	end
end

-- Appends this ball's parts and CFrames to the shared BulkMoveTo batch.
-- How far from the ball's middle its limbs reach right now, tips and all (studs):
-- the ball that ViewCull asks the camera about.
function TentacleBall.Reach(self: TentacleBall): number
	local center = self.Ball.Position
	local most = self.Radius
	for _, limb in self.Limbs do
		local chain = limb.Chain
		local tip = chain.Positions[chain.Count]
		if tip then
			local away = (tip - center).Magnitude + (limb.TipLength or 0)
			if away > most then
				most = away
			end
		end
	end
	return most
end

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
			local steered = limb.TipLook
			local tipCFrame: CFrame
			if steered then
				local tipUp = limb.TipUp or Vector3.yAxis
				if math.abs(steered:Dot(tipUp.Unit)) > 0.98 then
					tipUp = steered:Cross(Vector3.xAxis) -- looking straight along its up: any up will do
				end
				tipCFrame = CFrame.lookAt(center, center + steered, tipUp)
			elseif limb.TipIsHead then
				tipCFrame = CFrame.lookAt(center, center + direction)
			else
				tipCFrame = CFrame.lookAt(center, center + direction) * limb.SegmentOffsets[1]
			end
			table.insert(cframes, tipCFrame)
			-- A captured tip's accessories ride along where they sat on it.
			local extras = self._tipExtras[tip]
			if extras then
				for _, extra in extras do
					table.insert(parts, extra.Part)
					table.insert(cframes, tipCFrame * extra.Offset)
				end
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
		local phase = BallState.Get(ball, "Strike")
		local look = BallState.Get(ball, "StrikeLook")
		if (phase == "Telegraph" or phase == "Volley") and typeof(look) == "Vector3" then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 40, 40))
			Ceive.Sphere:Draw(CFrame.new(look), s.StrikeHitRadius, 12, 360)
			Ceive.Text:Draw(center + Vector3.new(0, self.Radius + 4, 0), string.format("Strike %s shot %s hits %s", phase, tostring(BallState.Get(ball, "StrikeShot")), tostring(ball:GetAttribute("StrikeHits") or 0)), 16)
			local aim = BallState.Get(ball, "StrikeAim")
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
			Ceive.Text:Draw(tip + Vector3.new(0, 2, 0), string.format("Probe %s %.0f/%.0f", tostring(BallState.Get(ball, "Probe")), grapple.ProbeDistance, tonumber(BallState.Get(ball, "ProbeLength")) or 0), 14)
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
			self:_skinBulb(limb.Bulb, nil) -- plain again for the shared pool
			self._jointCache:ReturnPart(limb.Bulb)
		end
		for _, part in limb.Segments do
			if limb.FromLibrary or self._isCaptured[part] then
				self:_releaseTip(part)
			else
				self._segmentCache:ReturnPart(part)
			end
		end
		for _, joint in limb.Joints do
			self._jointCache:ReturnPart(joint)
		end
		if limb.Tip then
			self:_releaseTip(limb.Tip)
		end
		local saved = limb.Grapple and limb.Grapple.SavedTip
		if saved and saved.Part then
			self:_releaseTip(saved.Part) -- parked while a captured / head tip leads
		end
	end
	table.clear(self.Limbs)
	table.clear(self.Chains)
	if self.Ball.Parent then
		self.Ball.Color = self._originalColor
		self.Ball.Material = self._originalMaterial
		self.Ball.MaterialVariant = self._originalVariant
	end
end

return TentacleBall
