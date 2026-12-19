--!strict
--[[
	TentacleBallService (server; Monster folder: Chapter 1 and the proving grounds)

	Gives every ball tagged Tags.TentacleBall a TentacleCrawler, which crawls it
	over surfaces toward the nearest player (see Components/TentacleCrawler).

	Tuning: the crawl settings live in Shared/TentacleBallConfig. The server
	keeps a live copy; the client's Iris debug panel can change it through
	SetTuning, which only works in Studio or for DebugConfig.AllowedUserIds.

	Enable / disable (dev, SetEnabled): disabling takes every ball out of the
	game (parented to nil, kept here), so its crawler, its client tentacles and
	everything that finds it by tag stop. Enabling puts each back at the spot it
	started from. workspace attribute TentacleBallEnabled shows the state.

	SPAWN_MONSTER (below) is the master switch. While it is false the ball never
	enters the game: balls the level builds are parked at once, and the round
	flow (GameFlowService) can't wake it. Only the dev switch in the Iris panel
	(Studio / DebugConfig users) can still turn it on, for testing.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local Places = require(ReplicatedStorage.Source.Shared.Places)

-- The ball monster is held back in Chapter 1 for now (2026-12-18); it always
-- spawns in the proving grounds, the place built to test it. Set true to bring
-- it back everywhere.
local SPAWN_MONSTER = Places.Current() == "ProvingGrounds"
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local TentacleCrawler = require(ServerStorage.Source.Components.TentacleCrawler)
local NavCrawler = require(ServerStorage.Source.Components.NavCrawler)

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
	ProbeFindsCabinetChance = true,
	HideRevealDistance = true,
	HideGrabDistance = true,
	HideSawWindow = true,
	HideSawRadius = true,
	HideSuspectTime = true,
	HidePryReach = true,
	HidePryTime = true,
	HideCheckSpeedScale = true,
	HideCheckCooldown = true,
	HideSearchCheckChance = true,
	HideSearchCheckRadius = true,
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
		SetEnabled = Knit.CreateSignal(), -- (enabled: boolean), dev only
	},
})

function TentacleBallService:KnitInit()
	self._trove = Trove.new()
	self._crawlers = {} :: { [Instance]: any }
	self._spawns = {} :: { [BasePart]: { CFrame: CFrame, Parent: Instance } } -- where each ball started
	self._parked = {} :: { BasePart } -- balls taken out while disabled
	self.Spawning = SPAWN_MONSTER -- false: the ball stays out unless a dev forces it on
	self.Enabled = SPAWN_MONSTER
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
		if self._spawns[instance] == nil and instance.Parent then
			self._spawns[instance] = { CFrame = instance.CFrame, Parent = instance.Parent }
		end
		if not self.Enabled then
			-- Disabled (or not spawning yet): park it as soon as it appears.
			local ball = instance :: BasePart
			if not table.find(self._parked, ball) then
				table.insert(self._parked, ball)
			end
			task.defer(function()
				if not self.Enabled and ball.Parent ~= nil then
					ball.Parent = nil
				end
			end)
			return
		end
		-- The proving grounds tries the new nav-mesh crawler (wander only); Chapter 1 keeps the full one.
		local Crawler: any = if Places.Current() == "ProvingGrounds" then NavCrawler else TentacleCrawler
		self._crawlers[instance] = Crawler.new(instance, self.Tuning)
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

	Workspace:SetAttribute("TentacleBallEnabled", self.Enabled)
	trove:Connect(self.Client.SetEnabled, function(player: Player, enabled: unknown)
		if canTune(player) and typeof(enabled) == "boolean" then
			if enabled then
				self.Spawning = true -- a dev forcing it on for a test
			end
			self:SetEnabled(enabled)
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

-- Another system (a security camera) saw a player at position: every ball that
-- can't see a player itself treats it as a fresh sighting and goes there to
-- search (CrawlerBrain's Search reads LastSeen / LastSeenTime).
function TentacleBallService:Alert(position: Vector3)
	local now = time()
	for _, crawler in self._crawlers do
		local bb = crawler.Blackboard
		if bb and not bb.CanSee then
			bb.LastSeen = position
			bb.LastSeenTime = now
			bb.LastSeenVelocity = Vector3.zero
		end
	end
end

-- Turns the ball monster on or off entirely (see header).
function TentacleBallService:SetEnabled(enabled: boolean)
	if enabled and not self.Spawning then
		return -- held back: see SPAWN_MONSTER
	end
	if enabled == self.Enabled then
		return
	end
	self.Enabled = enabled
	if enabled then
		for _, ball in self._parked do
			local spawn = self._spawns[ball]
			if spawn and not spawn.Parent:IsDescendantOf(game) then
				-- Its home went (Chapter 1's preview level, replaced by the build): the built level has its own ball.
				self._spawns[ball] = nil
				ball:Destroy()
			elseif spawn then
				ball.AssemblyLinearVelocity = Vector3.zero
				ball.AssemblyAngularVelocity = Vector3.zero
				ball.CFrame = spawn.CFrame
				ball.Parent = spawn.Parent -- tag pattern re-adds its crawler
			end
		end
		table.clear(self._parked)
	else
		for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
			if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
				if self._spawns[ball] == nil and ball.Parent then
					self._spawns[ball] = { CFrame = ball.CFrame, Parent = ball.Parent }
				end
				table.insert(self._parked, ball)
				ball.Parent = nil -- tag pattern removes its crawler (and clients' tentacles)
			end
		end
	end
	Workspace:SetAttribute("TentacleBallEnabled", enabled)
end

return TentacleBallService
