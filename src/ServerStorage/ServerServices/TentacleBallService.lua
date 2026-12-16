--!strict
--[[
	TentacleBallService (server)

	Gives every ball tagged Tags.TentacleBall a TentacleCrawler, which crawls it
	over surfaces toward the nearest player (see Components/TentacleCrawler).

	Tuning: the crawl settings live in Shared/TentacleBallConfig. The server
	keeps a live copy; the client's Iris debug panel can change it through
	SetTuning, which only works in Studio or for DebugConfig.AllowedUserIds.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local TentacleCrawler = require(ServerStorage.Source.Components.TentacleCrawler)

-- Settings the panel may change on the server.
local SERVER_KEYS = table.freeze({
	CrawlEnabled = true,
	CrawlSpeed = true,
	CrawlForce = true,
	CrawlStick = true,
	CrawlHover = true,
	CrawlSenseRange = true,
	ClimbBias = true,
	ClimbLookAhead = true,
	AirControl = true,
	AggroRange = true,
	PathInterval = true,
	PathLookAhead = true,
	ThinkRate = true,
	SenseSideRange = true,
	SenseAheadRange = true,
	CorridorWidth = true,
	CorridorCentering = true,
	DoorwayWidth = true,
	DoorLookAhead = true,
	DoorSpeedScale = true,
	StairsSpeedScale = true,
	DropHeight = true,
	LungeDistance = true,
	LungeSpeedScale = true,
	SearchTime = true,
	StuckWindow = true,
	StuckDistance = true,
	UnstuckBackTime = true,
	UnstuckSideTime = true,
	UnstuckClimbTime = true,
	UnstuckRepathNudge = true,
	RepathTargetMove = true,
	DoorWaitDistance = true,
	ProwlRadius = true,
	ProwlSpotTime = true,
	ProwlSpeedScale = true,
	RecoveryEnabled = true,
	RecoverySampleRate = true,
	EmbedFit = true,
	SafeFit = true,
	SafeSpotSpacing = true,
	SafeSpotCount = true,
	EscapeStep = true,
	EscapeSearchDistance = true,
	SqueezeRetarget = true,
	RecoverSpeed = true,
	RecoverAfterUnstucks = true,
	TeleportAfter = true,
	TeleportHiddenRange = true,
	GrappleEnabled = true,
	GrappleCheckInterval = true,
	GrappleChance = true,
	GrappleCooldown = true,
	GrappleRange = true,
	GrappleMinDistance = true,
	GrappleUpBias = true,
	GrappleSpread = true,
	GrappleShootSpeed = true,
	GrappleBraceScale = true,
	GrapplePullSpeed = true,
	GrapplePullAccel = true,
	GrappleRelease = true,
	StrikeEnabled = true,
	StrikeMinRange = true,
	StrikeMaxRange = true,
	StrikeCooldown = true,
	StrikeChance = true,
	StrikeTelegraphTime = true,
	StrikeShotsMin = true,
	StrikeShotsMax = true,
	StrikeWindupTime = true,
	StrikeIntervalMin = true,
	StrikeIntervalMax = true,
	StrikeShotSpeed = true,
	StrikeLead = true,
	StrikeMaxLead = true,
	StrikeOvershoot = true,
	StrikeHitRadius = true,
	StrikeDamage = true,
	StrikeKnockback = true,
	StrikeHoldTime = true,
	StrikeNeedsLook = true,
	StrikeLookDot = true,
	ProbeEnabled = true,
	ProbeCheckInterval = true,
	ProbeChance = true,
	ProbeCooldown = true,
	ProbeMinLength = true,
	ProbeMaxLength = true,
	ProbeHeight = true,
	ProbeAgentRadius = true,
	ProbeRiseTime = true,
	ProbeSpeed = true,
	ProbeHoldTime = true,
	ProbeRetractSpeed = true,
	ProbeAbortSpeed = true,
	ProbeSenseRadius = true,
	PublishBrainDebug = true,
	DoorScanStep = true,
	DoorMinClearance = true,
	DoorApproachDistance = true,
	DoorPassSpeedScale = true,
	DoorLaneGain = true,
	DoorCommitTime = true,
	DoorCooldown = true,
	ErraticEnabled = true,
	MoodMin = true,
	MoodMax = true,
	MoodRate = true,
	LurchAmount = true,
	LurchRate = true,
	WeaveAmount = true,
	WeaveRate = true,
	PauseChance = true,
	PauseMin = true,
	PauseMax = true,
	BurstAfterPauseChance = true,
	BurstChance = true,
	BurstTime = true,
	BurstSpeedScale = true,
	LungeErratic = true,
	RollEnabled = true,
	RollChance = true,
	RollMinTime = true,
	RollMaxTime = true,
	RollSpeedScale = true,
	RollMinDistance = true,
	RollCooldown = true,
	RollGrip = true,
	FlankChance = true,
	FlankDistance = true,
	FlankTime = true,
	SearchPredictTime = true,
	SearchSweepRadius = true,
	SearchPointTime = true,
})

local TentacleBallService = Knit.CreateService({
	Name = "TentacleBallService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key: string, value: number | boolean), dev only
	},
})

function TentacleBallService:KnitInit()
	self._trove = Trove.new()
	self._crawlers = {} :: { [Instance]: any }
	self.Tuning = table.clone(Config)
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function TentacleBallService:KnitStart()
	local trove = self._trove

	local function onAdded(instance: Instance)
		if not instance:IsA("BasePart") or self._crawlers[instance] then
			return
		end
		self._crawlers[instance] = TentacleCrawler.new(instance, self.Tuning)
	end
	local function onRemoved(instance: Instance)
		local crawler = self._crawlers[instance]
		if crawler then
			self._crawlers[instance] = nil
			crawler:Destroy()
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TentacleBall), onAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TentacleBall), onRemoved)
	for _, instance in CollectionService:GetTagged(Tags.TentacleBall) do
		onAdded(instance)
	end

	trove:Connect(RunService.Heartbeat, function(dt: number)
		for _, crawler in self._crawlers do
			crawler:Step(dt)
		end
	end)

	-- Validate everything: the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or not SERVER_KEYS[key] then
			return
		end
		local current = self.Tuning[key]
		if typeof(value) ~= typeof(current) then
			return
		end
		if typeof(value) == "number" and (value ~= value or math.abs(value) > 1e6) then
			return -- NaN or absurd
		end
		self.Tuning[key] = value
	end)
end

return TentacleBallService
