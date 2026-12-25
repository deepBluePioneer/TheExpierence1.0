--!strict
--[[
	TentacleBallController (client, visual only)

	Watches CollectionService for Tags.TentacleBall and gives each tagged ball a
	TentacleBall component (Verlet worms covering the ball). One fixed-timestep
	loop on PreRender steps every ball, then moves every worm part in one
	BulkMoveTo call.

	Techniques (see "This pile of worms should melt your computer"):
	  - worms are necklaces of beads (VerletChain), not rigid bodies
	  - world collision reads a lazily built distance field (DistanceField)
	  - worm-vs-worm collision uses a spatial hash (SpatialHash)
	  - "brain" is just squirm + pull toward the nearest player

	Patterns: component per tag, object pool (partcache), fixed-timestep loop,
	data-driven config (TentacleBallConfig + attributes), Trove lifecycle.

	Debug: the "Tentacle Ball" section of the Iris debug window (F4) tunes every
	setting live and toggles each gizmo group. The Workspace attribute
	"TentacleBallDebug" = true still forces gizmos on without the panel.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)
local PartCache = require(ReplicatedStorage.Packages.partcache)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)
local SpatialHash = require(ReplicatedStorage.Source.Verlet.SpatialHash)
local TentacleBall = require((script:FindFirstAncestor("ClientControllers") :: Instance).Parent.Components.TentacleBall)
local LimbLibrary = require((script:FindFirstAncestor("ClientControllers") :: Instance).Parent.Components.LimbLibrary)
local ViewCull = require((script:FindFirstAncestor("ClientControllers") :: Instance).Parent.Components.ViewCull)

local LIMB_MARGIN = 4 -- studs beyond its furthest tip that still count as the ball (a limb's bow, its thickness)

local FLOOR_RAY_LENGTH = 200
local PRECREATED_SEGMENTS = 400
local PRECREATED_JOINTS = 500

-- Live settings: the Iris panel edits this copy; Config stays the defaults.
local Tuning: { [string]: any } = table.clone(Config)

-- Gizmo groups (name, colour shown in the label).
local DebugDraw: TentacleBall.DebugDraw = {
	Enabled = false,
	Body = true,
	Velocity = true,
	Forward = true,
	Spin = true,
	Ground = true,
	Chains = false,
	Pushed = true,
	Label = true,
	Chunks = false,
	Grips = true,
	Brain = true,
	Recovery = true,
	Grapple = true,
	Strike = true,
	Probe = true,
}
local GIZMO_GROUPS = {
	{ "Body", "Body sphere (red)" },
	{ "Velocity", "Movement vector (green)" },
	{ "Forward", "Forward + look-ahead (yellow)" },
	{ "Spin", "Spin axis (purple)" },
	{ "Ground", "Ground ray (white)" },
	{ "Chains", "Worm chains (cyan)" },
	{ "Pushed", "Field push-outs (red dots)" },
	{ "Label", "Speed / worm count text" },
	{ "Chunks", "Distance-field chunks (blue)" },
	{ "Grips", "Grips: holding (orange) / reaching (yellow)" },
	{ "Brain", "Brain: path, goal, senses, doorway, last seen" },
	{ "Recovery", "Recovery: safe spots (blue), way out (orange)" },
	{ "Grapple", "Grapple: line + anchor, last aim (magenta)" },
	{ "Strike", "Strike: target + hit radius, last shot, phase (red)" },
	{ "Probe", "Probe: route, tip + sense radius (green)" },
}

-- Slider groups: { key, min, max, increment }. "Rebuild" groups only apply on Rebuild.
local TUNING_GROUPS = {
	{
		Name = "Physics",
		Keys = {
			{ "Gravity", 0, 400, 1 },
			{ "Damping", 0.8, 1, 0.005 },
			{ "Iterations", 1, 12, 1 },
			{ "Stiffness", 0, 0.5, 0.01 },
			{ "GroundFriction", 0, 1, 0.05 },
			{ "BodyMargin", 0, 1, 0.05 },
		},
	},
	{
		Name = "Squirm + reach",
		Keys = {
			{ "WiggleAmplitude", 0, 300, 5 },
			{ "WiggleSpeed", 0, 6, 0.1 },
			{ "WiggleWavelength", 0, 3, 0.05 },
			{ "WiggleFadeStart", 0, 20, 0.5 },
			{ "WiggleFadeEnd", 0, 40, 0.5 },
			{ "WiggleFadeOutTime", 0, 2, 0.05 },
			{ "WiggleFadeInTime", 0, 4, 0.05 },
			{ "WiggleBurstiness", 0, 1.5, 0.05 },
			{ "WiggleBurstRate", 0, 3, 0.05 },
		},
	},
	{
		Name = "Life (rest / move cycle)",
		Keys = {
			{ "MoveRate", 0, 5, 0.05 },
			{ "AgitatedMoveRate", 0, 10, 0.1 },
			{ "IdleMinTime", 0, 5, 0.05 },
			{ "IdleMaxTime", 0, 10, 0.1 },
			{ "ActiveMinTime", 0.05, 5, 0.05 },
			{ "ActiveMaxTime", 0.05, 8, 0.1 },
			{ "ActivityRampTime", 0.01, 1.5, 0.01 },
			{ "ContagionChance", 0, 1, 0.05 },
			{ "ContagionDelay", 0, 2, 0.05 },
			{ "CurlChance", 0, 1, 0.05 },
			{ "ShiverChance", 0, 1, 0.05 },
			{ "GropeChance", 0, 1, 0.05 },
			{ "CurlStrength", 0, 3, 0.05 },
			{ "ShiverSpeed", 0, 20, 0.5 },
			{ "ShiverStrength", 0, 1.5, 0.05 },
			{ "BreathAmount", 0, 0.5, 0.01 },
			{ "ReachDistance", 0, 60, 1 },
			{ "ReachStrength", 0, 400, 5 },
			{ "TwitchChance", 0, 0.05, 0.001 },
			{ "TwitchStrength", 0, 3, 0.1 },
		},
	},
	{
		Name = "Collision",
		Keys = {
			{ "PointRadius", 0.05, 1, 0.05 },
			{ "CollisionRadiusScale", 0, 1.5, 0.05 },
			{ "SegmentProbes", 0, 4, 1 },
			{ "CollisionPasses", 1, 12, 1 },
			{ "CollisionFriction", 0, 1, 0.05 },
			{ "CharacterPushRadius", 0, 6, 0.1 },
			{ "FieldChunksPerFrame", 1, 16, 1 },
		},
		Flags = { "SelfCollision", "ExactCollision", "CollideEveryIteration" },
	},
	{
		Name = "Level of detail",
		Keys = {
			{ "MaxStepsPerFrame", 1, 8, 1 },
			{ "HalfRateDistance", 0, 500, 10 },
			{ "FreezeDistance", 0, 1000, 10 },
			{ "DebugVelocityScale", 0, 2, 0.05 },
			{ "DebugLookAhead", 0, 30, 1 },
		},
	},
	{
		Name = "Shape (press Rebuild)",
		Rebuild = true,
		Keys = {
			{ "Coverage", 0.3, 3, 0.05 },
			{ "RootBulbRatio", 0.1, 1.5, 0.05 },
			{ "LimbCount", 1, 200, 1 },
			{ "MaxLimbs", 1, 300, 1 },
			{ "Segments", 1, 10, 1 },
			{ "MinLength", 0.5, 20, 0.5 },
			{ "MaxLength", 0.5, 30, 0.5 },
			{ "LengthJitter", 0, 0.9, 0.05 },
			{ "Thickness", 0.05, 2, 0.05 },
			{ "TipThickness", 0.02, 1, 0.02 },
			{ "JointScale", 0.5, 3, 0.1 },
			{ "BendRatio", 0, 1, 0.05 },
			{ "LegChance", 0, 1, 0.05 },
			{ "HeadTipChance", 0, 1, 0.05 },
			{ "MixDonorChance", 0, 1, 0.05 },
			{ "HeadScale", 0.3, 3, 0.05 },
			{ "TipHeadScale", 0.2, 2, 0.05 },
			{ "LimbThicknessScale", 0.2, 2, 0.05 },
			{ "LimbTipTaper", 0.2, 1.5, 0.05 },
			{ "LimbOverlap", 0.8, 1.6, 0.05 },
			{ "Seed", 1, 9999, 1 },
		},
		Flags = { "AutoLimbCount", "TintBody", "UseLimbParts", "HeadRoots" },
		Colors = { "LimbColor", "JointColor" },
	},
}

-- Server-side crawl settings: the panel sends these to TentacleBallService.
local SERVER_GROUP = {
	Name = "Crawl (server)",
	Server = true,
	Keys = {
		{ "CrawlSpeed", 0, 40, 0.5 },
		{ "CrawlForce", 0, 2000, 10 },
		{ "CrawlStick", 0, 20, 0.25 },
		{ "CrawlHover", 0, 3, 0.05 },
		{ "CrawlSenseRange", 0, 20, 0.5 },
		{ "ClimbBias", 0, 4, 0.05 },
		{ "ClimbLookAhead", 0, 10, 0.25 },
		{ "AirControl", 0, 1, 0.05 },
		{ "AggroRange", 0, 1000, 10 },
		{ "PathInterval", 0.1, 5, 0.05 },
		{ "PathLookAhead", 1, 10, 1 },
	},
	Flags = { "CrawlEnabled" },
}
local BRAIN_GROUP = {
	Name = "Brain (server)",
	Server = true,
	Keys = {
		{ "ThinkRate", 1, 30, 1 },
		{ "SenseSideRange", 4, 60, 1 },
		{ "SenseAheadRange", 4, 60, 1 },
		{ "CorridorWidth", 4, 60, 0.5 },
		{ "CorridorCentering", 0, 1, 0.05 },
		{ "DoorwayWidth", 2, 30, 0.5 },
		{ "DoorLookAhead", 1, 20, 0.5 },
		{ "DoorSpeedScale", 0, 2, 0.05 },
		{ "DoorScanStep", 0.25, 3, 0.05 },
		{ "DoorMinClearance", 0, 4, 0.1 },
		{ "DoorApproachDistance", 0, 10, 0.25 },
		{ "DoorPassSpeedScale", 0, 2, 0.05 },
		{ "DoorLaneGain", 0, 3, 0.05 },
		{ "DoorCommitTime", 1, 20, 0.5 },
		{ "DoorCooldown", 0, 10, 0.25 },
		{ "StairsSpeedScale", 0, 2, 0.05 },
		{ "DropHeight", 1, 30, 0.5 },
		{ "LungeDistance", 0, 60, 1 },
		{ "LungeSpeedScale", 0.5, 4, 0.05 },
		{ "SearchTime", 0, 60, 1 },
		{ "StuckWindow", 0.3, 5, 0.1 },
		{ "StuckDistance", 0, 10, 0.25 },
		{ "UnstuckBackTime", 0, 3, 0.05 },
		{ "UnstuckSideTime", 0, 3, 0.05 },
		{ "UnstuckClimbTime", 0, 3, 0.05 },
		{ "UnstuckRepathNudge", 0, 20, 0.5 },
	},
	Flags = { "PublishBrainDebug" },
}
local ERRATIC_GROUP = {
	Name = "Erratic, roll, routes (server)",
	Server = true,
	Keys = {
		{ "MoodMin", 0, 2, 0.05 },
		{ "MoodMax", 0, 4, 0.05 },
		{ "MoodRate", 0, 1, 0.01 },
		{ "LurchAmount", 0, 1, 0.05 },
		{ "LurchRate", 0, 5, 0.05 },
		{ "WeaveAmount", 0, 2, 0.05 },
		{ "WeaveRate", 0, 5, 0.05 },
		{ "PauseChance", 0, 3, 0.05 },
		{ "PauseMin", 0, 3, 0.05 },
		{ "PauseMax", 0, 3, 0.05 },
		{ "BurstAfterPauseChance", 0, 1, 0.05 },
		{ "BurstChance", 0, 3, 0.05 },
		{ "BurstTime", 0, 2, 0.05 },
		{ "BurstSpeedScale", 1, 5, 0.1 },
		{ "LungeErratic", 0, 3, 0.05 },
		{ "RollChance", 0, 2, 0.01 },
		{ "RollMinTime", 0, 10, 0.1 },
		{ "RollMaxTime", 0, 10, 0.1 },
		{ "RollSpeedScale", 0.5, 5, 0.1 },
		{ "RollMinDistance", 0, 60, 1 },
		{ "RollCooldown", 0, 20, 0.5 },
		{ "RollGrip", 0, 1, 0.05 },
		{ "FlankChance", 0, 2, 0.01 },
		{ "FlankDistance", 0, 60, 1 },
		{ "FlankTime", 0, 20, 0.5 },
		{ "SearchPredictTime", 0, 5, 0.1 },
		{ "SearchSweepRadius", 0, 80, 1 },
		{ "SearchPointTime", 0.5, 20, 0.5 },
	},
	Flags = { "ErraticEnabled", "RollEnabled" },
}
local RECOVERY_GROUP = {
	Name = "Routing + recovery (server)",
	Server = true,
	Keys = {
		{ "RepathTargetMove", 1, 40, 0.5 },
		{ "DoorWaitDistance", 1, 12, 0.25 },
		{ "ProwlRadius", 4, 60, 1 },
		{ "ProwlSpotTime", 0.5, 10, 0.1 },
		{ "ProwlSpeedScale", 0, 2, 0.05 },
		{ "RecoverySampleRate", 0.5, 20, 0.5 },
		{ "EmbedFit", 0.2, 1, 0.05 },
		{ "SafeFit", 0.5, 1.2, 0.05 },
		{ "SafeSpotSpacing", 1, 20, 0.5 },
		{ "SafeSpotCount", 1, 12, 1 }, -- the gizmo shows up to 12
		{ "EscapeStep", 0.25, 4, 0.25 },
		{ "EscapeSearchDistance", 2, 40, 1 },
		{ "SqueezeRetarget", 0.1, 3, 0.05 },
		{ "RecoverSpeed", 1, 30, 0.5 },
		{ "RecoverAfterUnstucks", 1, 6, 1 },
		{ "TeleportAfter", 0, 20, 0.5 },
		{ "TeleportHiddenRange", 0, 500, 5 },
	},
	Flags = { "RecoveryEnabled" },
}
local STRIKE_GROUP = {
	Name = "Strike attack (server)",
	Server = true,
	Keys = {
		{ "StrikeMinRange", 0, 60, 1 },
		{ "StrikeMaxRange", 5, 120, 1 },
		{ "StrikeCooldown", 0, 30, 0.5 },
		{ "StrikeChance", 0, 1, 0.01 },
		{ "StrikeTelegraphTime", 0, 3, 0.05 },
		{ "StrikeShotsMin", 1, 10, 1 },
		{ "StrikeShotsMax", 1, 10, 1 },
		{ "StrikeWindupTime", 0, 2, 0.05 },
		{ "StrikeIntervalMin", 0, 2, 0.05 },
		{ "StrikeIntervalMax", 0, 3, 0.05 },
		{ "StrikeShotSpeed", 10, 300, 5 },
		{ "StrikeLead", 0, 1, 0.05 },
		{ "StrikeMaxLead", 0, 30, 0.5 },
		{ "StrikeOvershoot", 0, 15, 0.5 },
		{ "StrikeHitRadius", 0.5, 8, 0.25 },
		{ "StrikeDamage", 0, 100, 1 },
		{ "StrikeKnockback", 0, 150, 5 },
		{ "StrikeHoldTime", 0, 3, 0.05 },
		{ "StrikeLookDot", -1, 1, 0.05 },
	},
	Flags = { "StrikeEnabled", "StrikeNeedsLook" },
}
local PROBE_GROUP = {
	Name = "Probe (server)",
	Server = true,
	Keys = {
		{ "ProbeCheckInterval", 0.1, 5, 0.1 },
		{ "ProbeChance", 0, 1, 0.05 },
		{ "ProbeCooldown", 0, 30, 0.5 },
		{ "ProbeMinLength", 4, 150, 1 },
		{ "ProbeMaxLength", 10, 250, 1 },
		{ "ProbeHeight", 0, 10, 0.25 },
		{ "ProbeAgentRadius", 0.5, 4, 0.1 },
		{ "ProbeRiseTime", 0, 2, 0.05 },
		{ "ProbeSpeed", 1, 80, 1 },
		{ "ProbeHoldTime", 0, 10, 0.1 },
		{ "ProbeRetractSpeed", 1, 120, 1 },
		{ "ProbeAbortSpeed", 1, 200, 5 },
		{ "ProbeSenseRadius", 0, 20, 0.5 },
		{ "ProbeFindsCabinetChance", 0, 1, 0.05 },
	},
	Flags = { "ProbeEnabled" },
}
local HIDE_GROUP = {
	Name = "Hiding players (server)",
	Server = true,
	Keys = {
		{ "HideRevealDistance", 0, 40, 0.5 },
		{ "HideGrabDistance", 0, 30, 0.5 },
		{ "HideSawWindow", 0, 10, 0.1 },
		{ "HideSawRadius", 0, 60, 1 },
		{ "HideSuspectTime", 1, 90, 1 },
		{ "HidePryReach", 0.5, 10, 0.25 },
		{ "HidePryTime", 0, 8, 0.1 },
		{ "HideCheckSpeedScale", 0.2, 3, 0.05 },
		{ "HideCheckCooldown", 0, 120, 1 },
		{ "HideSearchCheckChance", 0, 3, 0.05 },
		{ "HideSearchCheckRadius", 0, 120, 1 },
	},
}
local GRAPPLE_GROUP = {
	Name = "Grapple pull (server)",
	Server = true,
	Keys = {
		{ "GrappleCheckInterval", 0.1, 3, 0.05 },
		{ "GrappleChance", 0, 1, 0.05 },
		{ "GrappleCooldown", 0, 10, 0.1 },
		{ "GrappleRange", 5, 120, 1 },
		{ "GrappleMinDistance", 2, 60, 1 },
		{ "GrappleUpBias", -0.5, 1, 0.02 },
		{ "GrappleSpread", 0, 0.5, 0.01 },
		{ "GrappleShootSpeed", 10, 400, 5 },
		{ "GrappleBraceScale", 0, 1, 0.05 },
		{ "GrapplePullSpeed", 5, 120, 1 },
		{ "GrapplePullAccel", 5, 500, 5 },
		{ "GrappleRelease", 0, 10, 0.25 },
	},
	Flags = { "GrappleEnabled" },
}
table.insert(TUNING_GROUPS, 1, SERVER_GROUP)
table.insert(TUNING_GROUPS, 2, BRAIN_GROUP)
table.insert(TUNING_GROUPS, 3, ERRATIC_GROUP)
table.insert(TUNING_GROUPS, 4, RECOVERY_GROUP)
table.insert(TUNING_GROUPS, 5, GRAPPLE_GROUP)
table.insert(TUNING_GROUPS, 6, STRIKE_GROUP)
table.insert(TUNING_GROUPS, 7, {
	Name = "Strike limbs (client)",
	Keys = {
		{ "StrikeCoil", 0, 300, 5 },
		{ "StrikeShiver", 0, 400, 5 },
		{ "StrikeShiverSpeed", 0, 40, 0.5 },
		{ "StrikeRear", 0, 200, 5 },
		{ "StrikeDropTime", 0, 2, 0.05 },
	},
})
table.insert(TUNING_GROUPS, 8, PROBE_GROUP)
table.insert(TUNING_GROUPS, 9, HIDE_GROUP)
table.insert(TUNING_GROUPS, 10, {
	Name = "Probe limb (client)",
	Keys = {
		{ "ProbeWiggle", 0, 4, 0.05 },
		{ "ProbeWiggleSpeed", 0, 10, 0.1 },
		{ "ProbeWiggleWavelength", 0, 2, 0.05 },
		{ "ProbeMaxSegments", 4, 120, 1 },
		{ "ProbeRise", 0, 150, 5 },
	},
})
table.insert(TUNING_GROUPS, 11, {
	Name = "Grapple limb (client)",
	Keys = {
		{ "GrappleSegmentLength", 0.5, 8, 0.1 },
		{ "GrappleMaxSegments", 1, 60, 1 },
		{ "GrappleSlack", 1, 1.4, 0.01 },
		{ "GrappleRetractSpeed", 5, 300, 5 },
		{ "GrappleLimbsMin", 1, 12, 1 },
		{ "GrappleLimbsMax", 1, 12, 1 },
		{ "GrappleAnchorSpread", 0, 12, 0.25 },
		{ "GrappleStagger", 0, 0.5, 0.01 },
	},
})
table.insert(TUNING_GROUPS, 2, {
	Name = "Grab (IK)",
	Keys = {
		{ "GrabMax", 0, 40, 1 },
		{ "GrabAttemptsPerStep", 0, 10, 1 },
		{ "GrabFacing", -1, 1, 0.05 },
		{ "GrabForwardBias", 0, 4, 0.05 },
		{ "GrabReachScale", 0.3, 2, 0.05 },
		{ "GrabReachTime", 0.02, 1, 0.01 },
		{ "GrabArc", 0, 5, 0.1 },
		{ "GrabIKBlend", 0, 1, 0.05 },
		{ "GrabHoldBlend", 0, 1, 0.05 },
		{ "GrabReleaseStretch", 0.8, 2, 0.05 },
		{ "GrabMaxHold", 0.1, 6, 0.1 },
		{ "GrabMinSpeed", 0, 10, 0.1 },
		{ "GrabIdleRate", 0, 10, 0.1 },
		{ "GrabReleaseFlick", 0, 2, 0.05 },
	},
	Flags = { "GrabEnabled" },
})

local drawBrain: (ball: BasePart) -> ()

-- The server's debug-window data lives on a "BrainDebug" child of the ball
-- (attribute size limits); gameplay state (Behavior, Stuck...) is on the ball.
local function debugOf(ball: BasePart, holder: string?): Instance
	return ball:FindFirstChild(holder or "BrainDebug") or ball
end

-- Reads a point list the server publishes as Name1..NameN plus NameCount.
local function readPoints(ball: BasePart, name: string): { Vector3 }
	local points = {}
	local holder = debugOf(ball, "RouteDebug") -- point lists have their own child (size limit)
	local count = tonumber(holder:GetAttribute(name .. "Count")) or 0
	for i = 1, count do
		local point = holder:GetAttribute(name .. i)
		if typeof(point) == "Vector3" then
			table.insert(points, point)
		end
	end
	return points
end

-- Path (cyan), goal (green), side/ahead space (white), last seen (red), behaviour label.
drawBrain = function(ball: BasePart)
	local position = ball.Position
	local info = debugOf(ball)
	local points = readPoints(ball, "PathPoint")
	Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
	local previous = position
	for _, point in points do
		Ceive.Ray:Draw(previous, point)
		Ceive.Sphere:Draw(CFrame.new(point), 0.25, 6, 360)
		previous = point
	end

	local goal = info:GetAttribute("NavGoal")
	if typeof(goal) == "Vector3" then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
		Ceive.Arrow:Draw(position, goal, 0.3, 0.8, 8)
	end

	local heading = info:GetAttribute("Heading")
	if typeof(heading) == "Vector3" and heading.Magnitude > 1e-3 then
		local forward = Vector3.new(heading.X, 0, heading.Z).Unit
		local right = forward:Cross(Vector3.yAxis)
		local left = tonumber(info:GetAttribute("SenseLeft")) or 0
		local rightDistance = tonumber(info:GetAttribute("SenseRight")) or 0
		local ahead = tonumber(info:GetAttribute("SenseAhead")) or 0
		Ceive.PushProperty("Color3", Color3.fromRGB(230, 230, 230))
		Ceive.Ray:Draw(position, position - right * left)
		Ceive.Ray:Draw(position, position + right * rightDistance)
		Ceive.Ray:Draw(position, position + forward * ahead)
	end

	-- Doorway: the opening jamb to jamb (magenta), its centre, and the way through.
	local doorCenter = info:GetAttribute("DoorCenter")
	local doorAcross = info:GetAttribute("DoorAcross")
	local doorNormal = info:GetAttribute("DoorNormal")
	if typeof(doorCenter) == "Vector3" and typeof(doorAcross) == "Vector3" and typeof(doorNormal) == "Vector3" then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 255))
		Ceive.Ray:Draw(doorCenter - doorAcross, doorCenter + doorAcross)
		Ceive.Sphere:Draw(CFrame.new(doorCenter), 0.4, 8, 360)
		Ceive.Arrow:Draw(doorCenter - doorNormal * 4, doorCenter + doorNormal * 4, 0.2, 0.6, 8)
		Ceive.Text:Draw(doorCenter + Vector3.new(0, 3, 0), tostring(info:GetAttribute("DoorInfo")), 14)
	end

	if DebugDraw.Recovery then
		Ceive.PushProperty("Color3", Color3.fromRGB(90, 140, 255))
		for _, spot in readPoints(ball, "SafeSpot") do
			Ceive.Sphere:Draw(CFrame.new(spot), 0.5, 8, 360)
		end
		local way = info:GetAttribute("RecoverTarget")
		if typeof(way) == "Vector3" then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 40))
			Ceive.Arrow:Draw(position, way, 0.35, 1, 8)
			Ceive.Sphere:Draw(CFrame.new(way), 0.8, 10, 360)
		end
	end

	local lastSeen = info:GetAttribute("LastSeen")
	if typeof(lastSeen) == "Vector3" then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 60, 60))
		Ceive.Sphere:Draw(CFrame.new(lastSeen), 0.6, 10, 360)
	end

	local behavior = ball:GetAttribute("Behavior")
	if typeof(behavior) == "string" then
		local stuck = ball:GetAttribute("Stuck") == true
		Ceive.PushProperty("Color3", if stuck then Color3.fromRGB(255, 60, 60) else Color3.fromRGB(255, 255, 255))
		local context = ball:GetAttribute("Context")
		Ceive.Text:Draw(position + Vector3.new(0, 7, 0), behavior .. " / " .. tostring(context), 18)
	end
end

local TentacleBallController = Knit.CreateController({ Name = "TentacleBallController" })

local function makeTemplate(shape: Enum.PartType): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.Massless = true
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function TentacleBallController:KnitInit()
	self._trove = Trove.new()
	self._balls = {} :: { [Instance]: any }
	self._drawnAt = {} :: { [Instance]: { At: Vector3, Reach: number } } -- where each ball's limbs were last put
	self._accumulator = 0
	self._batchParts = {} :: { BasePart }
	self._batchCFrames = {} :: { CFrame }
	self._chains = {} :: { any }
	self._characters = {} :: { Vector3 }
end

function TentacleBallController:KnitStart()
	local trove = self._trove

	-- Client-created visuals: not under a server instance, so they never stream out on their own.
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "TentacleBallVisuals"
	folder.Parent = Workspace
	self._folder = folder

	local segmentCache = PartCache.new(makeTemplate(Enum.PartType.Block), PRECREATED_SEGMENTS, folder)
	local jointCache = PartCache.new(makeTemplate(Enum.PartType.Ball), PRECREATED_JOINTS, folder)
	segmentCache.ExpansionSize = 100
	jointCache.ExpansionSize = 100
	trove:Add(function()
		segmentCache:Dispose()
		jointCache:Dispose()
	end)

	-- Character arms, legs and heads used as worm pieces.
	local library = LimbLibrary.new(folder)
	trove:Add(library)
	-- Meat skin on every limb but the heads, in places whose MaterialService has the variant.
	local function updateSkin()
		local variant = game:GetService("MaterialService"):FindFirstChild(Config.LimbSkinVariant, true)
		library:SetSkin(if variant and variant:IsA("MaterialVariant")
			then { Material = Config.LimbSkinMaterial, Variant = Config.LimbSkinVariant, Color = Config.LimbSkinColor }
			else nil)
	end
	updateSkin()
	trove:Connect(game:GetService("MaterialService").DescendantAdded, updateSkin)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	self._rayParams = rayParams

	local grabParams = RaycastParams.new()
	grabParams.FilterType = Enum.RaycastFilterType.Exclude
	grabParams.RespectCanCollide = true
	self._grabParams = grabParams
	self._grabExclude = {} :: { Instance }

	self._field = DistanceField.new({
		CellSize = Config.FieldCellSize,
		ChunkCells = Config.FieldChunkCells,
		MaxDistance = Config.FieldMaxDistance,
		ChunksPerFrame = Config.FieldChunksPerFrame,
		Exclude = { folder },
	})
	self._hash = SpatialHash.new(Config.PointRadius)

	-- Rebuild distance-field chunks when static parts stream in or out.
	local function onWorldChanged(instance: Instance)
		if instance:IsA("BasePart") and instance.Anchored and not instance:IsDescendantOf(folder) then
			self._field:Invalidate(instance)
		end
	end
	trove:Connect(Workspace.DescendantAdded, onWorldChanged)
	trove:Connect(Workspace.DescendantRemoving, onWorldChanged)

	-- Tag handler: one component per ball, created on stream-in, destroyed on stream-out.
	local function onAdded(instance: Instance)
		if not instance:IsA("BasePart") or self._balls[instance] then
			return
		end
		self._balls[instance] = TentacleBall.new(instance, segmentCache, jointCache, library, Tuning, DebugDraw)
	end
	local function onRemoved(instance: Instance)
		local component = self._balls[instance]
		if component then
			self._balls[instance] = nil
			self._drawnAt[instance] = nil
			component:Destroy()
		end
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TentacleBall), onAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TentacleBall), onRemoved)
	for _, instance in CollectionService:GetTagged(Tags.TentacleBall) do
		onAdded(instance)
	end
	trove:Add(function()
		for instance in self._balls do
			onRemoved(instance)
		end
	end)

	self:_startSounds()

	-- Destroy and recreate every ball's worms (for build-time settings).
	self._rebuild = function()
		local instances = {}
		for instance in self._balls do
			table.insert(instances, instance)
		end
		for _, instance in instances do
			onRemoved(instance)
			onAdded(instance)
		end
	end

	-- Donor folders arriving later (or removed) rebuild the worms.
	trove:Connect(library.Changed, function()
		self._rebuild()
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Tentacle Ball", function()
		self:_drawPanel()
	end))

	trove:Connect(RunService.PreRender, function(dt: number)
		self:_onFrame(dt)
	end)
end

function TentacleBallController:_floorUnder(ball: BasePart): number
	self._rayParams.FilterDescendantsInstances = { self._folder, ball }
	local result = Workspace:Raycast(ball.Position, Vector3.new(0, -FLOOR_RAY_LENGTH, 0), self._rayParams)
	return if result then result.Position.Y else -math.huge
end

function TentacleBallController:_gatherCharacters(): { Vector3 }
	local characters = self._characters
	table.clear(characters)
	local exclude = self._grabExclude
	table.clear(exclude)
	table.insert(exclude, self._folder)
	for ball in self._balls do
		table.insert(exclude, ball)
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			table.insert(exclude, character) -- hands grab the level, not players
			local root = character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				table.insert(characters, root.Position)
			end
		end
	end
	self._grabParams.FilterDescendantsInstances = exclude
	return characters
end

local function nearest(points: { Vector3 }, to: Vector3): Vector3?
	local best, bestDistance = nil, math.huge
	for _, point in points do
		local distance = (point - to).Magnitude
		if distance < bestDistance then
			best, bestDistance = point, distance
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Sounds (AudioController keys Ball.* and Music.Chase)
---------------------------------------------------------------------------
local SOUND_STEP = 1 / 15
local CHASE_MUSIC_RANGE = 120 -- studs: chase music is full when it's on top of you, silent beyond
-- A one-shot when the brain switches into a behaviour; repeated ones space themselves by Cooldown.
local ENTER_CUES: { [string]: string } = {
	Chase = "Ball.Spotted",
	Strike = "Ball.Strike",
	CheckHide = "Ball.CheckHide",
	Drop = "Ball.Thud",
	Lunge = "Ball.Thud",
}
local REPEAT_CUES: { [string]: string } = {
	Prowl = "Ball.Prowl",
	Search = "Ball.Search",
	DoorWait = "Ball.Prowl",
}

type BallSound = { Move: any?, Behavior: string?, Last: Vector3 }

function TentacleBallController:_startSounds()
	local trove = self._trove
	local audio = Knit.GetController("AudioController")
	self._audio = audio
	self._ballSounds = {} :: { [BasePart]: BallSound }
	-- Chase music is 3D: it plays from the ball that's chasing you (the anchor follows it).
	self._chaseAnchor = trove:Add(Instance.new("Attachment"))
	self._chaseAnchor.Name = "ChaseMusicAnchor"
	self._chaseAnchor.Parent = Workspace.Terrain
	self._chaseMusic = audio:Loop("Music.Chase", self._chaseAnchor, 0, { Min = 40, Max = 220 })
	self._lastHealth = nil :: number?

	local function added(instance: Instance)
		if not instance:IsA("BasePart") or self._ballSounds[instance] then
			return
		end
		self._ballSounds[instance] = { Move = audio:Loop("Ball.Move", instance, 0), Behavior = nil, Last = instance.Position }
	end
	local function removed(instance: Instance)
		local sound = self._ballSounds[instance :: BasePart]
		if sound then
			self._ballSounds[instance :: BasePart] = nil
			if sound.Move then
				sound.Move:Stop(0.3)
			end
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TentacleBall), added)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TentacleBall), removed)
	for _, instance in CollectionService:GetTagged(Tags.TentacleBall) do
		added(instance)
	end
	trove:Add(function()
		for instance in self._ballSounds do
			removed(instance)
		end
		if self._chaseMusic then
			self._chaseMusic:Stop()
		end
	end)

	local timer = trove:Add(Timer.new(SOUND_STEP))
	trove:Connect(timer.Tick, function()
		self:_updateSounds(SOUND_STEP)
	end)
	timer:StartNow()
end

function TentacleBallController:_updateSounds(dt: number)
	local audio = self._audio
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local me = if root and root:IsA("BasePart") then root.Position else nil
	local chase = 0
	local closest = math.huge
	local closestBall: BasePart? = nil

	for ball, sound in self._ballSounds do
		local position = ball.Position
		local speed = (position - sound.Last).Magnitude / dt
		sound.Last = position
		local behavior = ball:GetAttribute("Behavior")
		local active = typeof(behavior) == "string" and behavior ~= "Off" and behavior ~= "Idle"
		-- Slither: louder and higher as it moves faster.
		if sound.Move then
			local amount = if active then math.clamp(speed / 25, 0.15, 1) else 0
			sound.Move:SetVolume(amount, 0.2)
			sound.Move:SetPitch(0.85 + amount * 0.35)
		end
		if typeof(behavior) == "string" then
			if behavior ~= sound.Behavior then
				local cue = ENTER_CUES[behavior]
				if cue and sound.Behavior ~= nil then
					audio:Play(cue, ball)
				end
				sound.Behavior = behavior
			end
			local repeating = REPEAT_CUES[behavior]
			if repeating then
				audio:Play(repeating, ball) -- its Cooldown spaces them
			end
		end
		if me then
			local distance = (position - me).Magnitude
			if distance < closest then
				closest, closestBall = distance, ball
			end
			if behavior == "Chase" or behavior == "Strike" or behavior == "Lunge" then
				local amount = 1 - distance / CHASE_MUSIC_RANGE
				if amount > chase and self._chaseAnchor then
					self._chaseAnchor.WorldPosition = position
				end
				chase = math.max(chase, amount)
			end
		end
	end

	if self._chaseMusic then
		self._chaseMusic:SetVolume(math.clamp(chase, 0, 1), if chase > 0 then 0.5 else 3)
	end

	-- Hit: your health drops with a ball close by.
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local health = if humanoid then humanoid.Health else nil
	if health and self._lastHealth and health < self._lastHealth and closest < 30 then
		audio:Play("Ball.Hit", closestBall) -- from the ball that hit you
	end
	self._lastHealth = health
end

function TentacleBallController:_onFrame(dt: number)
	if next(self._balls) == nil then
		return
	end

	local camera = Workspace.CurrentCamera
	local cameraPosition = if camera then camera.CFrame.Position else Vector3.zero
	local characters = self:_gatherCharacters()
	local field = self._field
	local now = time()

	-- Level of detail + per-ball context
	ViewCull.Refresh()
	local all, stepped = 0, 0
	local active = {}
	local chains = self._chains
	table.clear(chains)
	for ball, component in self._balls do
		local part = ball :: BasePart
		local distance = (part.Position - cameraPosition).Magnitude
		if distance <= Tuning.FreezeDistance then
			all += 1
			-- Seen: near enough that its limbs' shadows matter, or on screen where
			-- it is now, or where its limbs were last put (so none are left
			-- standing in view). Unseen it goes on at half rate, limbs not moved.
			local reach = component:Reach() + LIMB_MARGIN
			local drawn = self._drawnAt[ball]
			local seen = distance <= ViewCull.Tuning.BallNear
				or ViewCull.Sees(part.Position, reach)
				or (drawn ~= nil and ViewCull.Sees(drawn.At, drawn.Reach))
			if seen then
				stepped += 1
				if drawn then
					drawn.At, drawn.Reach = part.Position, reach
				else
					self._drawnAt[ball] = { At = part.Position, Reach = reach }
				end
			end
			component.StepCounter += 1
			component:BeginFrame()
			component:SetFloor(self:_floorUnder(part))
			field:EnsureAround(part.Position, component.Radius + Tuning.MaxLength + Config.FieldMaxDistance)
			table.insert(active, {
				Component = component,
				Seen = seen,
				HalfRate = not seen or distance > Tuning.HalfRateDistance,
				Context = {
					Time = now,
					Field = field,
					Characters = characters,
					ReachTarget = nearest(characters, part.Position),
					GrabParams = self._grabParams,
				},
			})
			for _, chain in component.Chains do
				table.insert(chains, chain)
			end
		end
	end
	ViewCull.Count("Ball monsters", stepped, all)
	field.ChunksPerFrame = Tuning.FieldChunksPerFrame
	field:Process()

	local hash = self._hash
	hash.Radius = Tuning.PointRadius
	hash.CellSize = Tuning.PointRadius * 2

	-- Fixed timestep
	local STEP = 1 / Tuning.StepRate
	self._accumulator = math.min(self._accumulator + dt, STEP * Tuning.MaxStepsPerFrame)
	local steps = 0
	while self._accumulator >= STEP do
		self._accumulator -= STEP
		steps += 1
		for _, entry in active do
			if not entry.HalfRate then
				entry.Component:Step(STEP, entry.Context)
			elseif (entry.Component.StepCounter + steps) % 2 == 0 then
				entry.Component:Step(STEP * 2, entry.Context)
			end
		end
		if Tuning.SelfCollision and #chains > 0 then
			hash:Solve(chains)
		end
	end

	-- Render: one BulkMoveTo for every worm part
	local parts, cframes = self._batchParts, self._batchCFrames
	table.clear(parts)
	table.clear(cframes)
	local anyDebug = false
	for _, entry in active do
		if entry.Seen then
			entry.Component:Collect(parts, cframes)
		end
		if entry.Component:IsDebugOn() then
			anyDebug = true
			entry.Component:DrawDebug(Ceive)
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- Debug: what the server brain sees and wants (published as ball attributes)
	if anyDebug and DebugDraw.Brain then
		for _, entry in active do
			drawBrain(entry.Component.Ball)
		end
	end

	-- Debug: outline built distance-field chunks
	if anyDebug and DebugDraw.Chunks then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 120, 255))
		local size = field.ChunkSize
		for _, origin in field.Built do
			Ceive.Box:Draw(CFrame.new(origin + Vector3.one * (size / 2)), Vector3.one * size, false)
		end
	end
end

-- Brain status text for one ball, from the attributes the server publishes.
local function brainLines(ball: BasePart): { string }
	local info = debugOf(ball)
	local function attr(name: string): string
		local value = ball:GetAttribute(name)
		if value == nil then
			value = info:GetAttribute(name)
		end
		return if value == nil then "-" else tostring(value)
	end
	return {
		string.format(
			"%s  [%s]  %s%s",
			attr("Behavior"),
			attr("Context"),
			attr("Gait"),
			if ball:GetAttribute("Stuck") then "  STUCK" else ""
		),
		"tree: " .. attr("BrainTrace"),
		string.format("space  left %s  right %s  ahead %s", attr("SenseLeft"), attr("SenseRight"), attr("SenseAhead")),
	}
end

-- One Iris checkbox bound to a boolean in `target`.
local checkbox = IrisBind.Checkbox -- (label, live value, and it follows a Reset)

-- Push a server-side crawl setting to TentacleBallService (Studio / allow-listed only).
function TentacleBallController:_sendServer(key: string)
	local service = Knit.GetService("TentacleBallService")
	service.SetTuning:Fire(key, Tuning[key])
end

-- Iris section inside the shared Debug window. Runs every frame the window is open.
function TentacleBallController:_drawPanel()
	local count, worms = 0, 0
	for _, component in self._balls do
		count += 1
		worms += #component.Limbs
	end
	local built = 0
	for _ in self._field.Built do
		built += 1
	end
	-- Whole-monster switch (server takes the ball out of the game / puts it back at its start).
	local enabled = Workspace:GetAttribute("TentacleBallEnabled") ~= false
	Iris.SameLine({})
	if Iris.Button({ if enabled then "Disable ball monster" else "Enable ball monster" }).clicked() then
		Knit.GetService("TentacleBallService").SetEnabled:Fire(not enabled)
	end
	Iris.Text({ if enabled then "Ball monster: ON" else "Ball monster: OFF" })
	Iris.End()
	Iris.Text({ string.format("%d balls  %d worms  %d field chunks", count, worms, built) })

	Iris.SeparatorText({ "Brain (server)" })
	for _, component in self._balls do
		Iris.PushId(component.Ball:GetFullName())
		for _, line in brainLines(component.Ball) do
			Iris.Text({ line })
		end
		Iris.PopId()
	end

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	for _, group in TUNING_GROUPS do
		Iris.PushId(group.Name)
		Iris.Tree({ group.Name })
		for _, entry in group.Keys do
			local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
			Iris.PushId(key)
			local state = IrisBind.State(Tuning, key)
			local slider = Iris.SliderNum({ key, increment, min, max }, { number = state })
			if slider.numberChanged() then
				Tuning[key] = state:get()
				if group.Server then
					self:_sendServer(key)
				end
			end
			Iris.PopId()
		end
		for _, key in group.Flags or {} do
			if checkbox(Tuning, key, key) and group.Server then
				self:_sendServer(key)
			end
		end
		for _, key in group.Colors or {} do
			Iris.PushId(key)
			local state = IrisBind.State(Tuning, key)
			local picker = Iris.InputColor3({ key }, { color = state })
			if picker.numberChanged() then
				Tuning[key] = state:get()
			end
			Iris.PopId()
		end
		Iris.End()
		Iris.PopId()
	end

	Iris.Separator()
	Iris.SameLine()
	if Iris.Button({ "Rebuild worms" }).clicked() then
		self._rebuild()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in Config do
			Tuning[key] = value
		end
		for _, group in { SERVER_GROUP, BRAIN_GROUP, ERRATIC_GROUP, RECOVERY_GROUP, GRAPPLE_GROUP, STRIKE_GROUP, PROBE_GROUP, HIDE_GROUP } do
			for _, entry in group.Keys do
				self:_sendServer(entry[1])
			end
			for _, key in (group :: any).Flags or {} do
				self:_sendServer(key)
			end
		end
		self._rebuild()
	end
	Iris.End()
end

function TentacleBallController:Destroy()
	self._trove:Destroy()
end

return TentacleBallController
