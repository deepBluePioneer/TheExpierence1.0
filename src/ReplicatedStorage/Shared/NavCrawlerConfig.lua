--!strict
--[[
	NavCrawler defaults (frozen): the proving grounds' ball monster, which
	follows the navigation mesh on floors and climb routes (PathfindingLinks
	labelled LinkLabel) over walls and ceilings. Wander is its only behaviour.
	See ServerStorage/Components/NavCrawler.
]]
return table.freeze({
	-- Movement
	FloorSpeed = 11, -- studs/s on floors
	ClimbSpeed = 7, -- studs/s on walls and ceilings
	Accel = 14, -- studs/s^2 it brakes at when coming to a stop
	SurfaceGap = 0.25, -- gap kept between the body and the surface it is on
	SampleSpacing = 0.5, -- studs between points of the smoothed track
	MoveResponsiveness = 35, -- AlignPosition: how tightly it holds the track
	TurnResponsiveness = 12, -- AlignOrientation: how fast it turns to face the way it goes
	ForceScale = 6, -- AlignPosition force, as multiples of the ball's weight

	-- Gait: "Spider" (raised on its bottom limbs as legs, steady walk; the client
	-- steps the legs with IK) or "Stroke" (drags itself along in surges).
	Gait = "Spider",

	-- Spider gait
	SpiderLift = 1.8, -- studs the body is held above the surface (legs fill the gap)
	SpiderFloorSpeed = 8, -- studs/s on floors
	SpiderClimbSpeed = 5.5, -- studs/s on walls and ceilings
	SpiderAccel = 10, -- studs/s^2 when speeding up
	SpiderBob = 0.12, -- studs the body bobs while walking
	SpiderBobRate = 7, -- bobs per second at floor speed (scales with speed)
	-- The body never turns upright to the surface: it keeps its own orientation
	-- and the client uses whichever limbs face the surface as legs. A slow roll
	-- (share of a true roll) keeps bringing new limbs round to walk on.
	SpiderRoll = 0.2,

	-- Stroke gait: it drags itself along in strokes. Reach: the body almost stops
	-- while hands go out and plant on the track ahead. Pull: it surges toward
	-- them. Over a stroke it averages FloorSpeed / ClimbSpeed.
	StrokeReach = 0.3, -- seconds of reaching
	StrokePull = 0.5, -- seconds of pulling
	StrokeReachSpeed = 0.25, -- body speed while reaching, as a fraction of cruise
	PlantMargin = 1.5, -- hands plant this far past where the body will be at the end of the pull
	LeanAngle = 10, -- degrees it leans into the pull (and half of it back while reaching)
	-- Turning happens in the pulls: each stroke turns from the facing it had to the
	-- way the track goes at the plant point (StrokeTurn tells the client how far).
	MaxStrokeTurn = 90, -- degrees one stroke may turn; bigger turns take several strokes

	-- Pathfinding
	-- PathfindingLink.Label of every climb route. Not "Climb": that label is Roblox's own
	-- (truss climbing), and with AgentCanClimb off the nav mesh ignores links named so.
	LinkLabel = "SurfaceRoute",
	ClimbCost = 2, -- path cost of a climb link (higher = climbs only when it saves more)
	AgentPadding = 0.5, -- added to the ball's radius for AgentRadius

	-- Behaviour: "Grapple" (stays put and fires arms at a player's hands and feet,
	-- sticking the ones it catches: NavGrapple), "Reach" (stays put and sends a
	-- snaking arm out along the nav mesh and climb links, over and over: NavArm)
	-- or "Wander" (walks about, resting between).
	Behavior = "Grapple",

	-- Grapple (NavGrapple): the grab attack
	GrabRange = 40, -- a player this close (and in sight) is attacked (studs)
	GrabCooldown = 3, -- seconds after letting go before the next attack
	GrabTelegraphTime = 0.7, -- seconds it rears back facing them before the first arm
	GrabWindupTime = 0.35, -- each arm coils and shivers this long before it flies
	GrabIntervalMin = 0.15, -- random gap after each arm before the next winds up (seconds)
	GrabIntervalMax = 0.45,
	GrabShotSpeed = 80, -- studs/s an arm flies
	GrabLead = 0.8, -- 0..1 how much it aims ahead of a moving limb
	GrabMaxLead = 6, -- never leads by more than this (studs)
	GrabCatchRadius = 2.5, -- the hand/foot this close to the tip when it arrives = caught
	GrabStickForce = 6, -- how hard a caught limb is held, as multiples of the character's weight
	GrabStickResponsiveness = 60, -- how tightly it's held in place
	GrabHoldTime = 4, -- seconds caught limbs stay stuck (from the last catch) before it lets go
	GrabMissHold = 0.6, -- nothing caught: seconds before the arms reel in
	GrabRipGapMin = 0.25, -- seconds between one arm tearing its part off (and reeling in) and the next
	GrabRipGapMax = 0.7,
	GrabRipTail = 1, -- seconds after the last rip before the attack is over (the last arm is still reeling in)
	GrabLimbs = { "LeftHand", "RightHand", "LeftFoot", "RightFoot", "UpperTorso", "Head" }, -- R15 parts it aims at (one arm each)
	GrabLimbsR6 = { "Left Arm", "Right Arm", "Left Leg", "Right Leg", "Torso", "Head" },

	-- Reach (NavArm)
	ArmMinLength = 30, -- shortest route worth sending the arm along (studs)
	ArmMaxLength = 110, -- snaking about: the arm never gets longer than this (hunting has no limit)
	ArmClimbChance = 0.6, -- chance an arm heads for the far end of a climb route (over walls / ceilings)
	ArmAgentRadius = 1.6, -- path clearance: thin (fits where the ball can't), with room for its slither
	ArmSurfaceGap = 0.6, -- it slithers this far off floors, walls and ceilings
	ArmSpacing = 1.5, -- studs between points of the smoothed route (more if the route is long)
	ArmRiseTime = 0.5, -- lifts out of the ball and sways before it sets off
	ArmSpeed = 16, -- studs/s the tip travels out
	ArmHoldTime = 2, -- hovers at the end this long
	ArmRetractSpeed = 30, -- studs/s sliding back
	ArmRest = 0.8, -- seconds between arms

	-- Wandering, not straight: a route is several legs, each turning from the last...
	ArmLegs = 4, -- most legs in one route
	ArmLegMin = 10, -- studs per leg
	ArmLegMax = 26,
	ArmTurn = 110, -- degrees a leg may turn from the one before
	-- ...with a slow side-to-side drift, pulled toward walls it passes near
	ArmMeander = 2.2, -- studs it drifts to either side
	ArmMeanderScale = 0.05, -- how quickly the drift changes (per stud)
	ArmHug = 0.7, -- 0..1 how strongly it's pulled to a wall within ArmHugRange
	ArmHugRange = 7, -- studs sideways it feels for a wall to hug
	ArmWallGap = 1.8, -- closest it comes to a wall or pillar beside it (room for its slither and girth)

	-- Timing: slower into bends, surging on straights, and now and then a dead stop
	ArmCornerSlow = 0.4, -- speed in the tightest bend, as a share of ArmSpeed
	ArmSurge = 0.3, -- +/- share of speed it surges and slows by on its own
	ArmPauseChance = 0.02, -- chance per stud it stops dead, as if listening
	ArmPauseMin = 0.25, -- seconds a stop lasts
	ArmPauseMax = 0.8,
	ArmRetractTimeScale = 1.6, -- the eased retract takes this x a straight slide at ArmRetractSpeed
	ArmShudder = 0.18, -- studs the ball shudders while an arm comes out of it

	-- Hunting: the arm goes straight for the nearest player, wherever they are,
	-- following them (re-pathing as they move); with its head close it rears up
	-- like a cobra. No length limit and no distance it gives up at (ArmMaxLength
	-- is for snaking about only): it follows until they leave or die.
	ArmHuntClimbCost = 0.35, -- path cost of a climb link while hunting (low: it goes over walls and along ceilings whenever that's anywhere near as short)
	ArmHuntClimbDetour = 1.6, -- hunting rides a wall/ceiling route on purpose when that way is at most this many times the floor way
	ArmHuntClimbReach = 50, -- ...and the route's near end is within this many studs of where the arm sets off from
	ArmFollowSpeed = 9, -- studs/s the head closes in (unhurried: it stalks)
	ArmFollowBack = 7, -- studs/s it draws back when the player comes nearer the ball
	ArmFollowReplan = 1, -- seconds between new paths to the player: it reacts with a delay
	ArmFollowMoved = 3, -- ...and only once they've moved this far from where it last aimed
	ArmStopShort = 4, -- the head stops this far (along the route) short of the player
	ArmRearRange = 8, -- head this close to the player: rear up
	ArmRearLeave = 13, -- ...and back down to following once they're this far from the head

	-- Wander
	WanderRadius = 70, -- how far a floor wander may go from where it is
	ClimbChance = 0.5, -- chance a wander takes a climb route instead of a floor walk
	HangChance = 0.6, -- chance it stops partway along a climb route and hangs there
	HangMin = 1.5, -- seconds it hangs on a wall or ceiling
	HangMax = 4,
	IdleMin = 1, -- seconds it rests between wanders
	IdleMax = 3,
	PickAttempts = 8, -- random floor spots tried before giving up for this round

	-- Getting stuck
	StuckDistance = 5, -- this far from where it should be on the track...
	StuckTime = 1.5, -- ...for this long: drop the leg and pick a new one
})
