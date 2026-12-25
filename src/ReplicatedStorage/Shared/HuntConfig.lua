--!strict
--[[
	HuntConfig (frozen): the numbers of the ball monster's Hunt behaviour
	(ServerStorage/Components/NavHunt). Studs, seconds, studs a second.
	How it moves and grabs is in NavCrawlerConfig (gait; of Grapple: which
	parts it grabs, how it leads, holds and tears).

	Preset picks a set that changes several of them together; For(name) gives
	the numbers with that set laid over them.

	Which moves it makes, and how often: HuntMoves, in Moves.
]]
local HuntMoves = require(script.Parent.HuntMoves)

local Base = {
	ThinkTime = 0.1, -- seconds between thoughts (senses and jobs)
	Grudge = 0, -- 0 to 1: hints and scares go rather to whoever has got the most done (HuntWorth on the player, 0 to 1); below 0: the least

	-- Sight: a player in any cone, with nothing in between, is seen at once and it
	-- goes for them. Angle is the whole width in degrees and Height the whole
	-- height, round the way it looks, up or down too.
	Cones = {
		{ Name = "Close", Angle = 360, Height = 360, Range = 8 },
		{ Name = "Normal", Angle = 70, Height = 45, Range = 60 },
		{ Name = "Edge", Angle = 150, Height = 70, Range = 25 },
	},
	LookSweep = 0.25, -- how far it looks up and down by itself while it stands (radians)
	LookClimb = -0.5, -- on a wall or ceiling it looks down this far (radians)
	LookLimit = 1.35, -- never further up or down than this (radians)
	SightRange = 1, -- x every cone's range but Close's
	SightWide = 0, -- 0 to 1: how much of the way each of those has widened, to all round at 1. It is a ball
	SightFade = 3, -- out of its sight: seconds until it has nothing left to go by...
	SightKeep = 0.35, -- ...and it is certain of them until only this part is left
	FlashlightRange = 1.5, -- a flashlight that is on is seen this many times as far (not in Close)
	RevealRange = 10, -- it sees into a crawlspace this close (a flashlight in there: as if in the open)

	-- Hearing: a noise carries as far as it is loud; walls between halve that.
	WalkLoudness = 35, -- studs a player's steps carry at full walking speed (in step with their speed)
	WalkSpeed = 16, -- ...which is this
	SilentSpeed = 2, -- slower than this makes no noise
	HearFill = 0.7, -- seconds of steps right beside it before it goes to look
	HearFade = 4, -- seconds a full Hearing takes to fade
	LoudNoise = 50, -- a noise this loud also brings it back when it has withdrawn

	TouchRange = 5.5, -- a player this close to its middle bumps into it: certain at once
	FeelRange = 6, -- the feeler finds a player this close to its tip, with nothing in between

	-- Walking: x its wandering speed (NavCrawlerConfig.SpiderFloorSpeed)
	SweepPace = 1,
	StalkPace = 1.15,
	HurryPace = 1.6, -- to a noise further off than HurryRange
	HurryRange = 35,
	WithdrawPace = 1.5,

	-- It doesn't walk the shortest way: it drifts, and takes corners wide (LooseWay)
	StrayOff = 9, -- studs to either side at most, where there is room...
	StrayLength = 26, -- ...going over about this many studs from one side to the other
	StrayWobble = 5, -- studs more, to and fro three times as quickly
	StrayTime = 25, -- seconds after which it drifts another way at the same place
	CornerOff = 9, -- studs it swings out round a right-angled corner, more or less
	RushStray = 0.75, -- x both while it is after someone...
	RushStraight = 40, -- ...but none for the last studs, well over GrabFrom: else nobody can slip past it as it grabs

	Legs = 16, -- legs it walks on, all round it (the other limbs haul and row: TentacleBall)

	-- Chase: rushes, with slow spells between them
	RushPace = 3.25, -- 26 studs a second
	RushMin = 1, -- seconds a rush lasts
	RushMax = 2,
	EasePace = 1.5, -- 12 studs a second: slower than they walk
	EaseMin = 0.5,
	EaseMax = 1,
	RushAccel = 35, -- studs a second, each second: how sharply it speeds up and slows down
	RushTurn = 15, -- ...and turns. Lower: it swings wider, and runs on past more doorways
	FleeSpeed = 8, -- they run from it at this speed: no dead stops, and darts are only a weave (DartWeave)
	-- ...dead stops: instead of a slow spell
	FreezeChance = 0.35,
	FreezeMin = 0.9, -- seconds, with the 0.75 it takes to skid to a stop
	FreezeMax = 1.2,
	FreezeApart = 3, -- at least this many seconds between two
	-- ...darts: a snap to the side, and in again
	DartFrom = 14, -- not when they are closer than this
	DartMin = 0.6, -- seconds between two
	DartMax = 1.4,
	DartAngleMin = 35, -- degrees off the straight way to them, either side...
	DartAngleMax = 70,
	DartWeave = 0.55, -- behind someone who runs, x those angles
	DartBackChance = 0.1, -- ...or now and then back, twice that far round
	DartLengthMin = 13, -- studs it aims; it turns in again DartTurn before that
	DartLengthMax = 19,
	DartTurn = 5,
	-- ...over a wall or ceiling, by a climb route
	ClimbChance = 0.8, -- when there is one that will do (asked once a second)
	ClimbApart = 8, -- seconds between two
	ClimbReach = 20, -- the route starts this close to it
	ClimbNear = 12, -- it passes this close to over them
	ClimbLonger = 1.6, -- the way there by it is at most this many times as long
	ClimbPatience = 9, -- seconds before it gives up on one

	ShowRange = 90, -- studs: it hauls itself along or up to a ceiling only with a clear line to a player this close, for them
	-- to see it (0: at any time). Not when it climbs up to lie in wait (Lurk): that nobody may see

	-- Down a long straight: it stops, grapples the walls ahead and hauls itself along (NavHaul)
	HaulFrom = 36, -- studs of straight, level way ahead that are worth it
	HaulApartMin = 6, -- seconds between two
	HaulApartMax = 12,
	HaulClear = 34, -- not with a player it is after closer than this
	HaulBrake = 60, -- studs a second, each second: how sharply it stops for it...
	HaulBrace = 0.45, -- ...and it takes at least this long
	HaulReach = 48, -- studs its arms reach for a wall
	HaulNear = 14, -- a spot on it must be this far on at least
	HaulShotSpeed = 110, -- studs a second the arms fly
	HaulGrip = 0.08, -- seconds they hold before it goes
	HaulPace = 4.5, -- 36 studs a second in a chase...
	HaulCalmPace = 3, -- ...24 at any other time
	HaulAccel = 90,
	HaulRelease = 6, -- it lets go this far before it is level with the first arm...
	HaulAgain = 26, -- ...and shoots again with this much of the straight left
	HaulMost = 5, -- times in a row
	HaulStop = 14, -- lets go this far before the straight ends

	-- On ceilings: it hauls itself up to one, does its jobs from up there for a while, and drops (NavCeiling)
	CeilFrom = 20, -- studs of the way ahead that must have a ceiling to go along
	CeilReach = 44, -- studs it hauls itself up at most
	CeilApartMin = 12, -- seconds on the floor between two
	CeilApartMax = 28,
	CeilBrace = 0.35, -- seconds it stands before its arms fly
	CeilShotSpeed = 90, -- studs a second they fly
	CeilGrip = 0.1, -- seconds they hold before it goes
	CeilMin = 9, -- seconds up there
	CeilMax = 20,
	CeilLand = 0.35, -- seconds it gathers itself after a drop
	CeilOver = 10, -- too high up to grab them, it drops this close to over them
	-- ...hanging still, with limbs down to just over the floor. It waits for a touch: it does not go
	-- for whom it only sees, but a loud noise still draws it
	DangleMin = 9, -- seconds
	DangleMax = 20,
	DangleFrom = 14, -- studs its middle is over the floor, at least (lower, its other limbs reach down as far)...
	DangleReach = 30, -- ...and at most
	DangleLimbsMin = 4,
	DangleLimbsMax = 6,
	DangleShoot = 0.6, -- seconds they take down
	DangleFeel = 3.5, -- it feels a player this close to a tip

	-- The grab, on the run (NavSnatch)
	GrabFrom = 24, -- goes for a player it sees this close
	SnatchWarn = 0.25, -- seconds its limbs rear before the first arm
	SnatchCoil = 0.15, -- seconds that arm winds up
	SnatchSpeed = 120, -- studs a second the arms fly
	SnatchReach = 34, -- calls it off if they are further than this by then
	SnatchLimp = 0.3, -- missed: seconds before the arm reels in...
	SnatchMissRest = 1.2, -- ...and before it may try again
	SnatchNextCoil = 0.1, -- it holds them: each other arm winds up this long...
	SnatchGap = 0.05, -- ...this long after the one before flew
	SnatchHold = 2, -- seconds it holds on before it tears
	SnatchClose = 7, -- it closes in to this far from whom it holds
	FakeChance = 0.25, -- a warning with no arm behind it, never two running
	FakeRest = 0.7, -- seconds before it may try again

	-- Seen coming: it grabs only from where they look, and doesn't stay behind them for long
	GrabFront = 110, -- degrees, the whole width of what they see: it must be in there to grab
	GrabBeside = 230, -- ...or in here, once they have stood still for GrabPatience with it this close (they may face a wall)
	GrabPatience = 4, -- seconds
	GrabAnyway = 8, -- seconds they have stood still with it this close: from any side (they face a dead end)
	GrabTouch = 5, -- studs: right on top of someone who stands still (in a corner)...
	GrabTouchAfter = 0.8, -- ...it needs only this many seconds, from any side
	GrabPulled = 3, -- seconds after it pulled someone out of hiding: from any side, they were looking at it
	GrabSteep = 60, -- degrees over them at most
	CircleFrom = 30, -- someone who stands still, closer than this: it goes round to in front of them...
	CircleAt = 13, -- ...this far from them
	CirclePace = 2.25, -- 18 studs a second
	TrailMin = 1.5, -- seconds it stays out of sight behind someone on the move...
	TrailMax = 3.5, -- ...before it does something else, never the same twice running if there is room for another:
	PassSides = { 10, 7 }, -- Pass: by them, this far to one side (the first there is room for)...
	PassLeads = { 26, 18 }, -- ...to this far ahead, where it turns on them (so too)
	PassPace = 4, -- 32 studs a second
	PassMost = 4, -- seconds before it gives up on it
	AroundLeads = { 45, 60, 32 }, -- Around: another way, to a spot this far ahead of them and out of their sight...
	AroundClear = 20, -- ...at least this far from them...
	AroundTries = 5, -- places it looks at, for each of those
	AroundVias = 4, -- places it may go there by way of...
	AroundWide = 70, -- ...this far from them at most
	AroundFurthest = 170, -- studs it goes for it at most
	AroundBeside = 12, -- never by a way that goes past them closer than this
	AroundMost = 8, -- seconds it may take
	AroundWaitMin = 2, -- seconds it waits there for them
	AroundWaitMax = 4,
	PauseMin = 1.2, -- Pause: stands still, seconds, and lets them run
	PauseMax = 2.2,
	HintFront = 6, -- of this many places for a hint, the one most in front of them

	-- Never straight at them
	ApproachFrom = 24, -- it sees someone further off than this: how it sets off after them, how often each...
	RoundChance = 0.75, -- to a hint it goes by another way than the shortest, when there is one...
	RoundFrom = 40, -- ...and it is this far to walk
	RoundOff = 24, -- a way is another one if it passes this far from the shortest...
	RoundLonger = 2.2, -- ...and it is at most this many times as long
	RoundTries = 6, -- places it looks at for that
	HearOff = 0.3, -- steps: it goes to somewhere this far from them, x how far away they were (a loud noise: right there)

	-- Losing them
	ChaseMemory = 1.5, -- seconds out of sight before a chase counts as lost
	ChaseReplan = 0.3, -- seconds between new ways to a moving player...
	ChaseMoved = 3, -- ...once they have moved this far
	CutOffLead = 3.5, -- cutting off: seconds ahead of where they were going
	CutOffSide = 18, -- ...by way of a spot this far to the side

	-- Stalk: a search round a noise or where it lost someone, tighter each time
	StalkPasses = { 45, 32, 20 }, -- radius of each pass
	StalkSpotsMin = 6, -- spots in all
	StalkSpotsMax = 9,
	StalkRingChance = 0.4, -- chance a pass leaves out the middle
	StalkLookChance = 0.35, -- a spot it can see from where it is, it may only look at
	StalkFeelChance = 0.5, -- a spot out of sight, it may feel for with an arm...
	StalkFeels = 1, -- ...this many times in one search
	StalkGuess = 1.5, -- it starts this many seconds on from where it lost them
	LookTime = 1.3, -- seconds it looks round at a spot, at most: only at what it hasn't seen yet
	LookAgain = 60, -- seconds before it looks at the same place again, without a reason
	LookFar = 45, -- studs its eyes take in at a glance...
	LookWide = 90, -- ...this many degrees wide
	LookEye = 5, -- ...from this high at most
	AvoidTime = 45, -- seconds it keeps away from a spot it found no way to

	-- The feeler arm
	FeelMaxLength = 55, -- longest way it feels along
	FeelSpeed = 20,
	FeelHold = 1, -- seconds it feels about at the end
	FeelRetract = 34, -- back in...
	FeelAlarm = 75, -- ...or when it must be quick

	-- Hiding spots
	SawHideTime = 2, -- it checks a spot when it saw them this shortly before they hid...
	SawHideRange = 18, -- ...within this distance of it
	PryTime = 1.6, -- seconds it takes to get a cabinet open
	PryReach = 3, -- from this close to the front
	CheckRange = 30,
	CheckAgain = 60, -- seconds before it checks the same one again

	-- Sweep: patrolling when nothing is up
	SweepRadius = 45, -- round where it came in
	SweepMin = 60, -- seconds a sweep lasts before it goes away for a while
	SweepMax = 120,
	SweepRestMin = 0.6, -- seconds it stands between walks at most, while there is something it hasn't seen
	SweepRestMax = 1.4,

	-- The director: how much each player has had to bear, 0 to 100
	MenaceNearRange = 45, -- studs of walking that count as near
	MenaceNear = 4, -- a second while it is near...
	MenaceBehindWalls = 0.4, -- ...x this with no line of sight
	MenaceView = 8, -- more while they can see it (within ViewRange)
	ViewRange = 70,
	MenaceChase = 8, -- more while it is after them
	MenaceFall = 4, -- a second when none of that is so
	PeakTime = 8, -- seconds at 100 before it is told to go
	Scares = 3, -- or this many chases in one visit
	WithdrawPatience = 45, -- it may finish what it is doing first, for this long at most

	AwayDistance = 80, -- from every player
	AwayFar = 150, -- further than this from everyone it comes back nearer: it is gone, but still about
	AwayKeep = 45, -- ...and it goes about by ways that keep this far from them
	AwayPace = 1.25, -- never long in one part: 10 studs a second
	GlanceMin = 6, -- seconds between two looks over its shoulder on its way, for someone who follows it
	GlanceMax = 12,
	GlanceTime = 1.3, -- seconds: most of that goes into turning
	AwayMin = 20, -- seconds away
	AwayMax = 45,
	AwayCalm = 30, -- and until everyone's menace is below this...
	AwayOver = 15, -- ...but at most this many seconds more (someone may be standing by it)
	LeaveGrace = 8, -- seconds after it leaves in which it lets be whom it sees...
	ProvokeRange = 8, -- ...unless they come this close
	ProvokeGrace = 3, -- which counts after this many seconds
	Cooldown = 10, -- seconds after it comes back before the first hint

	HintAfter = 25, -- seconds without a trace of anyone
	HintMin = 20, -- a hint is this far off at least...
	HintMax = 45, -- ...and at most
	HintArea = 2.75, -- x StalkPasses: how wide it searches round one

	-- Terror: while it is away it shows itself from the next room, or makes the lights flicker from there (TerrorDirector)
	TerrorFirst = 0, -- minutes from when it wakes in which it does nothing else, and hunts nobody. The night's pacing sets it
	TerrorChance = 0.75, -- each time it could, later on
	TerrorAfterMin = 5, -- seconds after it went away...
	TerrorAfterMax = 14,
	TerrorApartMin = 18, -- ...and from one time to the next
	TerrorApartMax = 40,
	TerrorVain = 0.3, -- ...x this if nobody got scared
	TerrorOften = 0.5, -- ...x this in those first minutes
	TerrorRetry = 1.5, -- seconds before it looks again, if there was nowhere to do it from
	TerrorCalm = 60, -- only to someone whose menace is below this
	TerrorNear = 24, -- studs from them, at least...
	TerrorFar = 70, -- ...and at most
	TerrorLintel = 18, -- studs over the floor: there is wall up there over a doorway (they are 16 high)
	TerrorSide = 45, -- degrees off where they look: best
	TerrorKeep = 18, -- its way there keeps this far from everyone, and if they come this close it is off
	TerrorWalk = 600, -- studs it walks for it at most
	TerrorPace = 2.25, -- 18 studs a second
	TerrorSneakMost = 15, -- seconds longer than the way there takes
	TerrorShowMin = 6, -- seconds it stands there, if they don't look
	TerrorShowMax = 11,
	TerrorLost = 1.5, -- seconds out of each other's sight before it tries another spot...
	TerrorTries = 3, -- ...as often as this
	TerrorLook = 70, -- degrees, the whole width: looking its way
	TerrorGlimpse = 0.2, -- seconds they do before it scurries off
	ScurryPace = 4.25, -- 34 studs a second
	TerrorScurryMost = 25, -- seconds, with someone after it all the time
	ScurryFar = 160, -- studs: how far off it looks for somewhere they can't see...
	ScurryOff = 130, -- ...best this far from them, or more
	ScurryOn = 24, -- with someone still behind it, it picks the next one this far before it is there
	ScurryAgain = 0.7, -- seconds before it changes its mind about where to, if they would be there first
	ChasedSpeed = 6, -- studs a second towards it, in the open: someone is after it
	ScurryHidden = 1, -- seconds out of everyone's sight, and...
	ScurryCalm = 45, -- ...studs from them, before it calms down
	HauntFar = 55, -- studs from them at most: well within LightingConfig's BallRange
	HauntWalk = 100, -- studs to walk from there to them at most: next door
	HauntMin = 7, -- seconds
	HauntMax = 14,
	LurkAttack = 0.7, -- of the times someone does without looking its way, it goes for them; else it drops and scurries off. Never in those first minutes
	LurkFar = 100, -- studs from them at most, where it goes up: the lights needn't flicker, so further off than HauntFar...
	LurkWalk = 150, -- ...and to walk from there to them
	LurkFrom = 16, -- studs the ceiling is over the floor there, at least (at most CeilReach)
	LurkAhead = 0.4, -- studs nearer that count as much as a degree nearer to where they look
	LurkNew = 60, -- ...and as somewhere nobody has been yet
	LurkSize = 3.5, -- studs round its middle that must be free, all the way up
	LurkCrawl = 30, -- studs it crawls along the ceiling at most, to where it waits
	LurkCrawlMost = 12, -- seconds
	LurkRiseMost = 8, -- seconds to get up there
	LurkPace = 1.25, -- 10 studs a second
	LurkMin = 25, -- seconds it waits, if they neither come nor go away
	LurkMax = 45,
	LurkReach = 24, -- studs over the floor from under it: someone this close, in its sight, has come in
	LurkSteep = 42, -- degrees: further up than this it is over their head, and they don't notice it
	LurkCling = 0.5, -- of the times it scurries off from up there: along the ceiling, not down first
	LurkLeave = 130, -- everyone further off than this: it gives up
	DartPace = 4.25, -- 34 studs a second across the doorway
	DartAccel = 90, -- studs a second, each second
	DartSeenMin = 0.3, -- seconds they can see it...
	DartSeenMax = 1,
	DartWait = 16, -- seconds it waits for them to look
	LimbIn = 2.6, -- studs along the wall of their room, at most
	LimbHold = 4, -- seconds it feels about there
	LimbMost = 9, -- seconds in all
	LimbGlimpse = 1, -- seconds they look at it before it slips back
	LimbNear = 12, -- ...or once they are this near to it
	FollowNear = 22, -- studs behind them at least
	FollowPace = 1.5, -- 12 studs a second
	FollowFast = 2.4, -- ...19 when they get away from it
	FollowMost = 40, -- seconds
	FollowWait = 10, -- ...and this long where the ceiling ends short of them, if they stay put
	FollowSeen = 60, -- studs from under it: from further off nobody notices it up there
	FollowStill = 3, -- seconds it stops dead when they turn, the first time
	FollowScare = 13, -- this close it is off at once
	LurkTell = 0.7, -- seconds the lights flicker before it drops

	AmbushLeads = { 40, 55, 28 }, -- studs ahead, tried in turn, of the way they are going
	AmbushClear = 25, -- at least this far from them, and out of their sight
	AmbushMin = 8, -- seconds before it gives up
	AmbushMax = 16,

	-- Never the same twice: in a group that varies (HuntMoves), a move it made is that much less likely...
	MoveStale = 0.25, -- x its share, growing back over...
	MoveFresh = 180, -- ...these seconds
	MoveNew = 1.5, -- x the share of one it hasn't made tonight

	-- What people do again and again (HuntHabits), from 0 to 1.
	HabitStep = 0.35, -- how much one time adds
	HabitHalf = 240, -- seconds until half of it is forgotten
	ExitStep = 0.5, -- the same for a way out they took...
	ExitKnown = 0.8, -- ...it goes by those from here on: twice within a few minutes
	ExitNear = 90, -- studs from where they are

	Strength = 1, -- 0 to 1: how strong it is now, for the moves that take some (HuntMoves: From)
}

local Presets: { [string]: { [string]: any } } = {
	Calm = {
		SightRange = 0.67,
		WalkLoudness = 23,
		RushPace = 2.75,
		EasePace = 1.25,
		SweepRadius = 60,
		AwayMin = 40,
		AwayMax = 80,
		PeakTime = 4,
		Scares = 2,
		HintAfter = 45,
		Cooldown = 20,
	},
	Normal = {},
	Relentless = {
		SightRange = 1.15,
		WalkLoudness = 45,
		RushPace = 3.75,
		EasePace = 1.75,
		SweepRadius = 32,
		AwayMin = 10,
		AwayMax = 20,
		PeakTime = 16,
		Scares = 5,
		HintAfter = 14,
		Cooldown = 4,
	},
}

local HuntConfig = {
	Preset = "Normal", -- "Calm" | "Normal" | "Relentless"
	Base = Base,
	Presets = Presets,
}

-- With the lists in it copied too, so that one ball's numbers can be changed (HuntPace.Tune) and no other's.
local function copy(from: { [any]: any }): { [any]: any }
	local all = table.clone(from)
	for key, value in all do
		if type(value) == "table" then
			all[key] = copy(value)
		end
	end
	return all
end

function HuntConfig.For(name: string?): { [string]: any }
	local all: { [string]: any } = copy(Base)
	for key, value in Presets[name or HuntConfig.Preset] or {} do
		all[key] = value
	end
	all.Moves = HuntMoves.New() -- which moves it makes, and how often
	return all
end

return HuntConfig
