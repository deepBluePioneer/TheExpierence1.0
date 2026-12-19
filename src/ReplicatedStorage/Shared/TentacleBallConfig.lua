--!strict
--[[
	Tunables for the tentacle ball enemy's Verlet worms (visual only).
	Any number/boolean/Color3 here can be overridden per ball with an attribute of
	the same name on the tagged ball part (e.g. ball:SetAttribute("Coverage", 1.5)).

	Debug gizmos: set the attribute TentacleBallDebug = true on Workspace (or on one
	ball) to draw velocity, forward direction, ground contact, worm chains, built
	distance-field chunks and points the field pushed out.
]]

return table.freeze({
	-- Coverage: enough worms that their root bulbs overlap over the whole ball
	AutoLimbCount = true, -- raise LimbCount until the surface is covered
	Coverage = 1.25, -- >1 = bulbs overlap; higher = denser
	RootBulbRatio = 0.5, -- root bulb diameter as a fraction of ball radius
	LimbCount = 36, -- minimum (or exact, if AutoLimbCount is false)
	MaxLimbs = 120, -- hard cap for performance

	-- Worm shape
	Segments = 4, -- segments per worm (beads = Segments + 1)
	MinLength = 3, -- total worm length range, studs
	MaxLength = 9,
	LengthJitter = 0.25,
	Seed = 1337, -- same seed = same worms on every client

	-- Look
	Thickness = 0.35, -- minimum root thickness (raised to match the bulb)
	TipThickness = 0.12,
	JointScale = 1.5,
	LimbColor = Color3.fromRGB(38, 30, 34),
	JointColor = Color3.fromRGB(92, 58, 60),
	TintBody = true, -- tint the ball (client only) so gaps read as worm

	-- Body parts (from folders tagged LimbDonor; falls back to blocks if none)
	UseLimbParts = true, -- build worms from real character arms, legs and heads
	HeadRoots = true, -- every worm grows out of a head on the ball
	LegChance = 0.5, -- chance a worm is a leg instead of an arm
	HeadTipChance = 0.2, -- chance a worm ends in another head instead of a hand/foot
	MixDonorChance = 0.15, -- chance a segment comes from a different character
	HeadScale = 1.4, -- root head height as a multiple of the bulb size
	TipHeadScale = 0.6, -- tip heads relative to root heads
	LimbThicknessScale = 0.8, -- limb girth relative to its natural proportions
	LimbTipTaper = 0.7, -- girth at the tip relative to the root
	LimbOverlap = 1.15, -- stretch pieces past their segment so elbows/knees overlap

	-- Physics
	Gravity = 120,
	Damping = 0.965,
	Iterations = 4,
	Stiffness = 0.06,
	BendRatio = 0.55,
	GroundFriction = 0.6,
	BodyMargin = 0.15,

	-- Collisions (video technique: distance field + spatial hash)
	PointRadius = 0.3, -- bead radius for worm-vs-worm collision; minimum world-collision radius
	CollisionRadiusScale = 0.9, -- world-collision radius as a fraction of each piece's drawn girth
	ExactCollision = true, -- near surfaces, measure the real parts (sharp edges, exact normals)
	SegmentProbes = 1, -- extra collision points along each segment (0 = joints only)
	CollideEveryIteration = true, -- collide inside the relax loop (no sinking back into walls)
	CollisionPasses = 2, -- how many of the last relax iterations collide (cost scales with this)
	CollisionFriction = 0.5, -- 0..1 sliding velocity removed on world contact
	SelfCollision = true, -- worms push each other apart (spatial hash)
	CharacterPushRadius = 2.2, -- characters shove worms out of this radius
	FieldCellSize = 1, -- distance field grid spacing, studs
	FieldChunkCells = 8, -- cells per chunk side
	FieldMaxDistance = 4, -- distances clamped to this
	FieldChunksPerFrame = 2, -- chunk build budget per frame

	-- "Brain": squirm + reach (no pathfinding)
	WiggleAmplitude = 70, -- sideways squirm acceleration, studs/s^2
	WiggleSpeed = 1.6, -- waves per second
	WiggleWavelength = 0.9, -- phase shift per bead (radians)
	WiggleFadeStart = 6, -- ball speed (studs/s) where squirming starts to fade
	WiggleFadeEnd = 16, -- ball speed where squirming is gone
	WiggleFadeOutTime = 0.15, -- seconds to calm down once it rolls
	WiggleFadeInTime = 0.8, -- seconds to start squirming again once still
	WiggleBurstiness = 0.6, -- 0 = steady; higher = worms surge and pause unevenly
	WiggleBurstRate = 0.7, -- how fast the surges come and go

	-- Life: each worm rests, then makes a move, then rests again
	MoveRate = 0.6, -- chance per second a resting worm starts moving (after its minimum rest)
	AgitatedMoveRate = 3, -- same, while a player is within ReachDistance
	IdleMinTime = 0.4, -- shortest rest, seconds
	IdleMaxTime = 3.5, -- longest rest (also staggers the start)
	ActiveMinTime = 0.4, -- shortest move
	ActiveMaxTime = 2.2, -- longest move
	ActivityRampTime = 0.25, -- seconds to ease into / out of a move
	ContagionChance = 0.45, -- chance each neighbour joins in when a worm starts moving
	ContagionDelay = 0.35, -- neighbours join within this many seconds (ripples)
	CurlChance = 0.25, -- move types (the rest are waves)
	ShiverChance = 0.15,
	GropeChance = 0.35, -- only when a player is near
	CurlStrength = 0.8,
	ShiverSpeed = 7, -- shivers per second
	ShiverStrength = 0.35,
	BreathAmount = 0.06, -- faint sway while resting, as a fraction of WiggleAmplitude
	ReachDistance = 18, -- tips grope toward a player closer than this
	ReachStrength = 90, -- studs/s^2 at the tip

	-- Crawl (server: TentacleBallService / TentacleCrawler). Rolling is replaced
	-- by crawling over surfaces toward the nearest player.
	CrawlEnabled = true,
	CrawlSpeed = 9, -- studs/s along surfaces
	CrawlForce = 400, -- max acceleration (studs/s^2) the crawl may apply
	CrawlStick = 3, -- how hard it hugs the surface it's on (walls and ceilings too)
	CrawlHover = 0.6, -- gap kept between the body and the surface
	CrawlSenseRange = 5, -- how far past the body it can feel a surface to hold
	ClimbBias = 1.2, -- how strongly it climbs when something blocks the way
	ClimbLookAhead = 2, -- how far ahead it checks for walls to climb
	AirControl = 0.15, -- steering while falling (0..1 of CrawlForce)
	AggroRange = 300, -- chases players closer than this
	PathInterval = 0.7, -- seconds between path recomputes
	PathLookAhead = 4, -- aim at the furthest of the next N path points in clear view

	-- Brain (server behaviour tree: CrawlerBrain / CrawlerSenses)
	ThinkRate = 10, -- brain ticks per second
	SenseSideRange = 20, -- how far it feels to each side (corridor width)
	SenseAheadRange = 16, -- how far it looks ahead
	CorridorWidth = 16, -- narrower than this (left + right space) is a corridor
	CorridorCentering = 0.6, -- 0..1 how hard it keeps to the middle of corridors
	DoorwayWidth = 12, -- an opening narrower than this ahead is a doorway
	DoorLookAhead = 10, -- how far ahead it looks for doorways
	DoorScanStep = 0.75, -- spacing of the width samples along the route
	DoorMinClearance = 0.4, -- an opening must be at least body width + this
	DoorApproachDistance = 2.5, -- lines up this far in front of the opening
	DoorPassSpeedScale = 0.8, -- speed while going through
	DoorLaneGain = 0.6, -- how hard it steers back to the centre line
	DoorCommitTime = 6, -- gives up on a door after this long
	DoorCooldown = 2, -- ignores the door it just went through this long
	DoorSpeedScale = 0.7, -- slows down to line up with doorways
	StairsSpeedScale = 0.75, -- slows down on stairs
	DropHeight = 5, -- a floor this far below just ahead is a ledge
	LungeDistance = 12, -- in sight and this close: dash at them
	LungeSpeedScale = 1.8,
	SearchTime = 10, -- keeps hunting the last-seen spot this long
	StuckWindow = 1.5, -- seconds per stuck check
	StuckDistance = 1.5, -- moved less than this in a window (while trying) = stuck
	UnstuckBackTime = 0.5, -- unstuck: back off this long...
	UnstuckSideTime = 0.7, -- ...then slide sideways this long...
	UnstuckClimbTime = 0.8, -- ...then try climbing, then repath
	UnstuckRepathNudge = 4, -- repath from this far to the side
	RepathTargetMove = 8, -- the target moved this far from where the path led: repath now
	DoorWaitDistance = 4, -- no route but through a closed door: wait this far in front of it
	ProwlRadius = 18, -- no route at all: creep between spots this close
	ProwlSpotTime = 3, -- seconds per prowl spot
	ProwlSpeedScale = 0.5,

	-- Recovery (server: CrawlerRecovery). Gets it out of geometry or back to a
	-- recent safe spot; teleports there only while no player can see.
	RecoveryEnabled = true,
	RecoverySampleRate = 4, -- inside-geometry checks per second
	EmbedFit = 0.6, -- something solid inside this fraction of the body = embedded
	SafeFit = 0.9, -- the body counts as free when this fraction of it is clear
	SafeSpotSpacing = 4, -- remembers a safe spot every this many studs travelled
	SafeSpotCount = 10, -- how many safe spots it remembers
	EscapeStep = 1, -- spacing of the free-space search when embedded
	EscapeSearchDistance = 14, -- how far it searches for free space
	SqueezeRetarget = 0.75, -- re-searches the way out this often while squeezing
	RecoverSpeed = 8, -- studs/s while squeezing out or returning
	RecoverAfterUnstucks = 2, -- failed unstuck tries (without getting away) before it returns to a safe spot
	TeleportAfter = 4, -- seconds recovering before it may teleport (only while unseen)
	TeleportHiddenRange = 160, -- players further than this can't "see" it
	PublishBrainDebug = true, -- publish sense/path attributes for the debug window

	-- Grapple pull (server: CrawlerGrapple; client: the limb grows to reach).
	-- Now and then it shoots one limb ahead along its route, the tip sticks
	-- where it hits, and the ball is pulled along the line to it.
	GrappleEnabled = true,
	GrappleCheckInterval = 0.5, -- how often it considers grappling (seconds)
	GrappleChance = 0.45, -- chance per check, when everything else allows it
	GrappleCooldown = 2.5, -- seconds after a pull before the next
	GrappleRange = 45, -- furthest it shoots
	GrappleMinDistance = 14, -- closer than this: just crawl
	GrappleUpBias = 0.12, -- aims a little up, so it also catches walls and ceilings
	GrappleSpread = 0.08, -- random aim spread
	GrappleShootSpeed = 110, -- studs/s the tip flies out
	GrappleBraceScale = 0.25, -- crawl speed while the limb is out
	GrapplePullSpeed = 42, -- top speed of the pull
	GrapplePullAccel = 120, -- how fast the pull gets up to speed
	GrappleRelease = 3, -- lets go this far from where it is hauled to (a radius off the anchor)
	-- Client (the stretching limb)
	GrappleSegmentLength = 2.2, -- a new segment grows every this many studs
	GrappleMaxSegments = 24, -- most extra segments on one limb
	GrappleSlack = 1.04, -- limb length vs the straight line (more = more sag)
	GrappleRetractSpeed = 60, -- studs/s it reels back in after letting go
	GrappleLimbsMin = 2, -- each shot fires a random number of limbs between these
	GrappleLimbsMax = 4,
	GrappleAnchorSpread = 3.5, -- the extra limbs land this far around the anchor
	GrappleStagger = 0.07, -- seconds between each extra limb leaving

	-- Strike (server: CrawlerStrike; client: the limbs that shoot at the player).
	-- In sight and in range: it stops, rears up (telegraph), then fires a
	-- volley of limbs at the player one after another, each winding up first,
	-- holds them out a moment, reels them in and carries on.
	StrikeEnabled = true,
	StrikeMinRange = 14, -- closer than this it lunges instead
	StrikeMaxRange = 40,
	StrikeCooldown = 7, -- seconds after a strike before the next
	StrikeChance = 0.12, -- chance per think tick once in range and ready
	StrikeTelegraphTime = 0.8, -- standing still, rearing up, before the first shot
	StrikeShotsMin = 2, -- a random number of shots between these
	StrikeShotsMax = 4,
	StrikeWindupTime = 0.35, -- each limb coils and shivers this long before it flies
	StrikeIntervalMin = 0.2, -- random gap after each shot before the next limb winds up
	StrikeIntervalMax = 0.6,
	StrikeShotSpeed = 90, -- studs/s the limb flies at the player
	StrikeLead = 0.7, -- 0..1 how much it aims ahead of a moving player
	StrikeMaxLead = 8, -- never leads by more than this
	StrikeOvershoot = 4, -- a miss flies this far past where the player was
	StrikeHitRadius = 2.5, -- the player this close to the limb's line when it arrives = hit
	StrikeDamage = 0, -- per hit (0 = no damage yet)
	StrikeKnockback = 0, -- studs/s shove per hit (0 = none)
	StrikeHoldTime = 0.5, -- the last limb stays out this long before everything reels in
	StrikeNeedsLook = true, -- only strikes while the player is facing it
	StrikeLookDot = 0.5, -- how directly they must face it (1 = dead on, 0.5 = within 60 degrees)
	-- Client
	StrikeCoil = 60, -- how hard a winding-up limb pulls back
	StrikeShiver = 90, -- how hard it shakes while winding up
	StrikeShiverSpeed = 14, -- shakes per second
	StrikeRear = 30, -- telegraph: limbs facing the player pull back this hard
	StrikeDropTime = 0.45, -- a limb that hit nothing goes limp and falls this long, then reels in
	GrabFollowRate = 18, -- grab attack: how fast a caught arm's tip slides onto the hand / foot (1/s)
	-- Lab alert (LabAlertController: the cage lab goes red with spinning sirens once the ball attacks the glass)
	LabAlertColor = Color3.fromRGB(255, 35, 25), -- the lab's lights in alert (and the sirens' bulbs)
	LabAlertNeon = Color3.fromRGB(120, 12, 10), -- the lab's light panels and lit strips in alert (dark, so the sirens stand out)
	LabAlertDim = 0.22, -- the lab's lights shine at this much of their normal brightness, in red...
	LabAlertPulse = 0.35, -- ...dipping by up to this much as they pulse...
	LabAlertPulseRate = 0.7, -- ...this many times a second
	LabAlertFade = 0.6, -- seconds to fade into (and out of) alert
	SirenSpin = 0.9, -- turns a second each siren light makes
	LabBloomIntensity = 0.7, -- while the player is inside the lab (LabZone): glow round the lab's lights, neon and siren beams
	LabBloomSize = 28,
	LabBloomThreshold = 0.92,

	-- Cage camera shake (CageShakeController: the caged ball's arms slamming its glass)
	CageShakeRange = 80, -- studs from the hit within which a camera shakes (fading to nothing at the edge)
	CageShakeAmount = 1.5, -- shake per unit of a hit's force (barrages 1, 1.4, 1.8...; the smash 5)
	CageShakeShatter = 8, -- the force the glass shattering shakes with
	CageShakeGlassRange = 40, -- studs from the player to the nearest glass over which the shake grows as they get closer...
	CageShakeGlassBoost = 1.6, -- ...to this much stronger right up against the glass...
	CageShakeGlassFloor = 0.5, -- ...from this much at that distance or further
	CageShakeMax = 10, -- no single jolt shakes harder than this
	CageShakeTurn = 0.06, -- radians of camera turn per unit of shake (at most about a quarter of this per unit)
	CageShakeMove = 0.4, -- studs of camera move per unit of shake (same)
	CageShakeFrequency = 0.04, -- smaller is a faster rattle (the Shake package's Frequency)
	CageShakeFade = 0.35, -- seconds a jolt takes to die away

	-- Glass cracks (CrackController, the caged ball's CageCrack behaviour)
	CrackColor = Color3.fromRGB(235, 245, 250), -- the crack lines
	CrackTransparency = 0, -- solid: see-through lines behind see-through glass can vanish
	CrackWidth = 0.12, -- studs, where a line starts (it thins toward its end)
	CrackLines = 6, -- lines out from a new crack...
	CrackLinesPerStud = 1.5, -- ...plus this many per stud of size
	CrackLinesMax = 18, -- never more lines than this on one crack (big cracks get longer lines instead)
	CrackRingFrom = 2.4, -- cracks this big also get a ring of splinters
	MaxTrophyLimbs = 30, -- grab attack: most extra limbs it grows, one per captured head (the head is its end piece)

	-- Probe (server: CrawlerProbe; client: the limb that snakes along the route).
	-- While idle, prowling or waiting at a closed door it stops and feels
	-- around: one limb snakes through the level along a pathfinding route to a
	-- random spot, hovers there, then slides back the way it came. If its tip
	-- comes near a player it can see, it knows where they are.
	ProbeEnabled = true,
	ProbeCheckInterval = 1, -- how often it considers probing (seconds)
	ProbeChance = 0.3, -- chance per check when it's allowed
	ProbeCooldown = 6, -- seconds after a probe before the next
	ProbeMinLength = 35, -- shortest route worth probing
	ProbeMaxLength = 120, -- the limb never gets longer than this
	ProbeHeight = 3, -- floats this far above the floor
	ProbeAgentRadius = 1.2, -- route clearance (thin: it fits where the ball can't)
	ProbeRiseTime = 0.4, -- the limb lifts and sways before it sets off
	ProbeSpeed = 14, -- studs/s the tip travels out
	ProbeHoldTime = 3, -- hovers (and gropes about) this long at the end
	ProbeRetractSpeed = 28, -- studs/s sliding back
	ProbeAbortSpeed = 60, -- studs/s when it snaps back (found someone, or got busy)
	ProbeSenseRadius = 6, -- a player this close to the tip (and in its sight) is found
	-- Client
	ProbeWiggle = 0.8, -- side-to-side slither (studs)
	-- The proving grounds' arm out of the ball's centre (NavArm routes, which lie on surfaces):
	ArmWiggle = 0.55, -- slither across the surface (studs)
	ArmWiggleSpeed = 1.2, -- waves per second
	ArmWiggleWavelength = 0.1, -- waves per stud (long, smooth S-bends)
	ArmWiggleFade = 5, -- how fast the slither fades in and out (per second); it fades out while retracting
	ArmSwellScale = 0.08, -- how quickly the slither's size changes along the arm (per stud)
	ArmPhaseDrift = 2.5, -- how far bends drift out of step (radians)
	ArmFollow = 10, -- how quickly arm pieces catch up with their spot on the route (lower = more lag; no overshoot)
	ArmTipFollow = 14, -- the same for the head
	ArmPulseInterval = 0.55, -- seconds between swells squeezing out along the arm while it pushes out
	ArmPulseSpeed = 22, -- studs/s a swell travels
	ArmPulseWidth = 1.6, -- studs: how long a swell is
	ArmPulseSwell = 0.45, -- how much fatter a piece gets as a swell passes
	ArmHumpHeight = 0.9, -- studs a stretch of arm arches off the surface (now and then)
	ArmHumpSpacing = 7, -- studs between arches
	ArmHumpSpeed = 4, -- studs/s the arches travel back toward the ball
	ArmLookYaw = 35, -- degrees the head glances aside on the way out
	ArmLookHold = 70, -- ... and looks about while it holds at the end
	ArmLookAhead = 4, -- studs ahead on the route the head looks (it turns into corners first)
	ArmLookPlayer = 25, -- studs: a player this near the head gets looked at while it holds
	ArmLookTurn = 6, -- how fast the head turns (per second)
	ArmRecoil = 140, -- how hard limbs round the exit point part as an arm comes out
	ArmRecoilTime = 0.4, -- seconds they stay parted after it sets off
	ArmThrobShare = 0.3, -- share of the arm's pieces that throb (swell and shrink on their own)
	ArmThrob = 0.35, -- how much fatter a throbbing piece gets at its biggest
	ArmThrobRate = 1.4, -- throbs per second (each piece a little different)
	ArmTipEase = 6, -- how quickly the hunting arm's head eases to where the server says (per second)
	ArmRearLength = 7, -- studs of arm behind the head that lift off the ground when it rears
	ArmRearHeight = 4.5, -- studs the head rises
	ArmRearRate = 3, -- how fast it rears up and settles back (per second)
	ArmRearSway = 0.6, -- studs the raised neck sways side to side
	ArmRearSwaySpeed = 0.5, -- sways per second
	ArmLimbThickness = 0.85, -- girth of the avatar limb pieces it grows from (x their natural proportions)
	ArmHeadSize = 1.8, -- studs tall: the head (with its face) that leads the arm
	ProbeWiggleSpeed = 2.5, -- waves per second
	ProbeWiggleWavelength = 0.35, -- waves per stud along the limb
	ProbeFindsCabinetChance = 0.4, -- the probe's tip touching an occupied cabinet finds them this often
	ProbeMaxSegments = 60, -- segment cap for the probing limb (ProbeMaxLength / GrappleSegmentLength)
	ProbeRise = 35, -- how hard the limb lifts and sways before it sets off

	-- Erratic movement (server). Each behaviour scales how erratic it is
	-- (chase 1, lunge LungeErratic, corridor 0.7, stairs 0.3, doorway 0.2).
	ErraticEnabled = true,
	MoodMin = 0.55, -- slowest mood (x speed): sluggish, dragging itself
	MoodMax = 1.6, -- fastest mood: frantic
	MoodRate = 0.08, -- how fast the mood drifts (lower = longer moods)
	LurchAmount = 0.45, -- +/- speed wobble within a mood
	LurchRate = 1.3,
	WeaveAmount = 0.45, -- swerving side to side (0 = straight lines)
	WeaveRate = 0.6,
	PauseChance = 0.25, -- freezes per second
	PauseMin = 0.15,
	PauseMax = 0.8,
	BurstAfterPauseChance = 0.6, -- freeze, then dart
	BurstChance = 0.3, -- sudden darts per second
	BurstTime = 0.35,
	BurstSpeedScale = 2.4,
	LungeErratic = 1.3,

	-- Rolling (server): sometimes it just rolls at you across open floor
	RollEnabled = true,
	RollChance = 0.1, -- chance per second to start rolling (when allowed)
	RollMinTime = 1.2,
	RollMaxTime = 3.5,
	RollSpeedScale = 2, -- x CrawlSpeed
	RollMinDistance = 18, -- stops rolling when the player is closer than this
	RollCooldown = 4, -- seconds before it may roll again
	RollGrip = 0.6, -- 0..1 of CrawlForce used to steer while rolling

	-- Other routes (server)
	FlankChance = 0.15, -- per second while it can't see the player: route around to their side
	FlankDistance = 18, -- how far to the side the flank point is
	FlankTime = 6, -- gives up on a flank after this long
	SearchPredictTime = 1.5, -- lost them: first checks where they were heading this many seconds on
	SearchSweepRadius = 25, -- then sweeps random spots this far around the last sighting
	SearchPointTime = 5, -- moves on to another spot after this long

	-- Grab (client visuals): limbs grab surfaces ahead and pull, using IK
	GrabEnabled = true,
	GrabMax = 10, -- most limbs reaching/holding at once
	GrabAttemptsPerStep = 2, -- new grab tries per step while moving
	GrabFacing = 0, -- only limbs facing the movement at least this much (-1..1) grab
	GrabForwardBias = 1.2, -- how far forward (vs straight out) a limb reaches
	GrabReachScale = 1.1, -- grab range as a multiple of the limb's length
	GrabReachTime = 0.22, -- seconds for a hand to travel to its grip
	GrabArc = 1.5, -- how high the hand lifts on the way (studs)
	GrabIKBlend = 0.7, -- 0..1 how strongly IK steers a reaching limb
	GrabHoldBlend = 0.35, -- 0..1 IK pull while holding (bends the limb nicely)
	GrabReleaseStretch = 1.15, -- let go when the grip is this far beyond the limb's length
	-- Stroke gait (NavCrawler balls: Stroking / StrokeStart / PlantAt attributes):
	-- each stroke, this many limbs plant on the track ahead and haul the body in.
	StrokeLimbs = 3,
	StrokePlantSpread = 1.6, -- studs between planted hands, across the way it goes
	StrokeReachShare = 0.9, -- hands land this far through the reach phase
	StrokeHookTurn = 0.35, -- radians: a stroke turning more than this hooks a hand round the inside
	StrokeHookOut = 4, -- studs out to the inside of the turn that hand plants
	StrokeHookExtra = 1.2, -- radians: turning more than this hooks a second hand
	-- Limp back limbs while stroking: the limbs pointing backward go slack and drag.
	LimpFacing = 0.15, -- how far behind (dot with the facing) a limb starts going limp
	LimpStiffness = 0.15, -- what's left of Stiffness on a fully limp limb
	LimpDrag = 70, -- studs/s^2 pulling limp beads back, opposite the way it faces
	LimpSag = 45, -- studs/s^2 pressing limp beads onto the surface it's on
	LimpPullBoost = 1.6, -- limpness is this much stronger during the pull than the reach
	-- Skin: every limb piece but the heads gets this MaterialVariant (its own
	-- skin texture cleared), when the place's MaterialService has it.
	LimbSkinVariant = "RawMeat",
	LimbSkinMaterial = Enum.Material.Leather, -- the variant's base material
	LimbSkinColor = Color3.fromRGB(255, 255, 255), -- tint over the variant's colour map

	-- Spider legs (NavCrawler balls with SpiderLegs): whichever limbs face the
	-- surface it's on (SurfaceNormal) walk like the spiders' legs (SpiderBody):
	-- feet planted by raycast, a foot steps once it drifts StepDistance from its
	-- spot, neighbours never step together, IK knee up. As the ball rolls or
	-- moves onto another surface, limbs that turn away let go and new ones reach in.
	LegCount = 8, -- legs, spread evenly round the body (fewer if there aren't enough long limbs facing the surface)
	LegMinDown = 0.15, -- a limb must point at least this far toward the surface to become a leg (0 = sideways)
	LegKeepDown = -0.15, -- a leg lets go once it points less toward the surface than this
	LegStance = 0.8, -- feet rest this share of the leg's length from its root
	LegStepDistance = 1.6, -- studs a foot drifts from its spot before it steps
	LegStepTime = 0.17, -- seconds a step takes
	LegStepHeight = 1.1, -- studs a foot lifts mid-step
	LegLeadTime = 0.22, -- seconds ahead of the body a stepping foot aims
	LegIKBlend = 0.85, -- 0..1 how strongly IK bends a leg to its foot
	LegIKIterations = 6,
	GrabMaxHold = 2, -- let go after this many seconds
	GrabMinSpeed = 1, -- slower than this counts as standing still
	GrabIdleRate = 1.5, -- idle grabs per second while still
	GrabReleaseFlick = 0.25, -- snap when letting go

	-- Creepy twitching
	TwitchChance = 0.004,
	TwitchStrength = 0.6,

	-- Stepping and level of detail
	StepRate = 60,
	MaxStepsPerFrame = 4,
	HalfRateDistance = 120,
	FreezeDistance = 300,

	-- Debug
	Debug = false,
	DebugVelocityScale = 0.4,
	DebugLookAhead = 8,

	-- Hiding players (server: CrawlerHide + the brain's CheckHide). The player
	-- side (Hide key, stun, ...) is HidingConfig.
	HideRevealDistance = 10, -- it sees a crawlspace hider this close (cabinets: never)
	HideGrabDistance = 8.5, -- and drags them out from this close
	HideSawWindow = 2, -- saw a player this many seconds before they hid: checks that spot
	HideSawRadius = 18, -- ...if the spot is this close to where it last saw them
	HideSuspectTime = 25, -- gives up on a suspected spot after this long
	HidePryReach = 3, -- pries from this close to the spot's front
	HidePryTime = 1.6, -- seconds of rattling before the doors fly open
	HideCheckSpeedScale = 1.1, -- speed heading to a suspected spot
	HideCheckCooldown = 20, -- won't search-check the same cabinet again for this long
	HideSearchCheckChance = 0.35, -- per second while searching: check a cabinet nearby
	HideSearchCheckRadius = 30, -- ...within this distance
})
