--!strict
--[[
	GameFlowService (server, Chapter 1): the round's steps.

	  Gathering  players spawn in the start elevator (doors shut, ball off).
	             Ends when the whole party has loaded (party size comes from
	             the Hub's teleport data), or after GatherTimeout. With no
	             party size (Studio, or joining the place directly) it starts
	             StudioGatherTime after the first player loads.
	  Ride       the elevator "moves" for RideTime (faked on clients by
	             ElevatorController; the cab never moves).
	  Arrive     ding, ArrivePause, then the doors slide open and the
	             LightsOnRoom lights switch on (LightSwitchService).
	  Play       the night's work (RestorationService). The ball wakes
	             WakeAfterExit after the first player steps out of the
	             elevator, or WakeMax after the doors open, whichever is first
	             (it only exists while TentacleBallService spawns it).
	  Departing  someone pressed "Leave for the night" in the elevator (or every
	             painting is restored): Depart(), any time during Play. The
	             doors shut and every screen fades to black for FadeTime.
	  Results    the results screen for ResultsTime (RestorationService
	             pays the crew), then everyone goes back to the Hub.

	Published on Workspace (clients read these, no remotes needed):
	  FlowState        "Gathering" | "Ride" | "Arrive" | "Play" | "Departing" | "Results"
	  FlowStateAt      server time (GetServerTimeNow) the step began
	  FlowStateEnds    server time it ends (nil when open-ended)
	  FlowRideTime     the ride's length, for the client effects
	  FlowExpected     party size (0 = unknown), FlowLoaded = players loaded
	  FlowMonsterAwake true once the ball is on

	The elevator: parts tagged Tags.Elevator (an invisible box inside the cab)
	become ZoneRoot zones (Zone.fromRegion); its doors are ordinary Tags.Door
	panels with DoorId = Config.DoorId, opened through DoorService:SetOpen.

	Dev only (Studio / DebugConfig.AllowedUserIds): Command ("SkipToDoors",
	"RestartRide", "WakeMonster", "Depart") and SetTuning, from the debug window's
	"Game flow" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.GameFlowConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

local STEP = 0.1 -- seconds between state checks

local TUNABLE = table.freeze({
	GatherTimeout = true,
	StudioGatherTime = true,
	RideTime = true,
	ArrivePause = true,
	DoorOpenTime = true,
	WakeAfterExit = true,
	WakeMax = true,
})

local GameFlowService = Knit.CreateService({
	Name = "GameFlowService",
	Client = {
		Command = Knit.CreateSignal(), -- (name: string), dev only
		SetTuning = Knit.CreateSignal(), -- (key: string, value: number), dev only
	},
})

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function GameFlowService:KnitInit()
	self.Tuning = table.clone(Config) :: { [string]: any }
	self._trove = Trove.new()
	self.State = "Gathering"
	self._stateAt = now()
	self._ends = nil :: number?
	self._expected = 0 -- party size from teleport data (0 = unknown)
	self._loaded = {} :: { [Player]: boolean }
	self._firstLoadedAt = nil :: number?
	self._zones = {} :: { [BasePart]: any }
	self._exitedAt = nil :: number?
	self._awake = false
	self._sentHome = false
end

---------------------------------------------------------------------------
-- Steps
---------------------------------------------------------------------------
function GameFlowService:_elevatorDoors(): { BasePart }
	local list = {}
	for _, door in CollectionService:GetTagged(Tags.Door) do
		if door:IsA("BasePart") and door:GetAttribute("DoorId") == self.Tuning.DoorId then
			table.insert(list, door)
		end
	end
	return list
end

function GameFlowService:_doorsOpen(): boolean
	local doors = self:_elevatorDoors()
	return doors[1] ~= nil and doors[1]:GetAttribute("DoorOpen") == true
end

function GameFlowService:_setDoors(open: boolean)
	for _, door in self:_elevatorDoors() do
		door:SetAttribute("DoorOpenTimeOverride", true)
		door:SetAttribute("DoorOpenTime", self.Tuning.DoorOpenTime)
	end
	self._doorService:SetOpen(self.Tuning.DoorId, open)
end

-- The room outside the elevator is dark for the ride and switches on (the
-- clients flicker its lamps on one by one) as the doors open.
function GameFlowService:_setArrivalLights(on: boolean)
	local room = self.Tuning.LightsOnRoom
	if self._lights and type(room) == "string" and room ~= "" then
		self._lights:SetRoom(room, on)
	end
end

function GameFlowService:_setMonster(awake: boolean)
	self._awake = awake
	self._ball:SetEnabled(awake)
	Workspace:SetAttribute("FlowMonsterAwake", awake)
end

function GameFlowService:_enter(state: string, duration: number?)
	self.State = state
	self._stateAt = now()
	self._ends = if duration then self._stateAt + duration else nil
	Workspace:SetAttribute("FlowRideTime", self.Tuning.RideTime)
	Workspace:SetAttribute("FlowStateEnds", self._ends)
	Workspace:SetAttribute("FlowStateAt", self._stateAt)
	Workspace:SetAttribute("FlowState", state) -- last: clients react to this one

	if state == "Gathering" or state == "Ride" then
		if self:_doorsOpen() then
			self:_setDoors(false)
		end
	elseif state == "Play" then
		self._exitedAt = nil
		self:_setDoors(true)
	elseif state == "Departing" then
		self:_setDoors(false)
	elseif state == "Results" and self._crew then
		self._crew:OnResults()
	end
	self:_setArrivalLights(state == "Play")
end

function GameFlowService:_loadedCount(): number
	local count = 0
	for player in self._loaded do
		if player.Parent == Players then
			count += 1
		end
	end
	return count
end

-- Anyone standing outside every elevator zone?
function GameFlowService:_someoneOut(): boolean
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local inside = false
			for _, zone in self._zones do
				if zone:findPoint(root.Position) == true then
					inside = true
					break
				end
			end
			if not inside then
				return true
			end
		end
	end
	return false
end

function GameFlowService:_step()
	local t = self.Tuning
	local time_ = now()
	local state = self.State

	if state == "Gathering" then
		local loaded = self:_loadedCount()
		Workspace:SetAttribute("FlowLoaded", loaded)
		local first = self._firstLoadedAt
		if loaded == 0 or first == nil then
			return
		end
		local waited = time_ - first
		local ready = if self._expected > 0 then loaded >= self._expected else waited >= t.StudioGatherTime
		if ready or waited >= t.GatherTimeout then
			self:_enter("Ride", t.RideTime)
		end
	elseif state == "Ride" then
		if self:_doorsOpen() then
			self:_setDoors(false) -- a restart that was blocked by someone in the doorway
		end
		if self._ends and time_ >= self._ends then
			self:_enter("Arrive", t.ArrivePause)
		end
	elseif state == "Arrive" then
		if self._ends and time_ >= self._ends then
			self:_enter("Play")
		end
	elseif state == "Departing" then
		if self._ends and time_ >= self._ends then
			self:_enter("Results", self._crew.Tuning.ResultsTime)
		end
	elseif state == "Results" then
		if self._ends and time_ >= self._ends and not self._sentHome then
			self._sentHome = true
			self._crew:SendHome(Players:GetPlayers())
		end
	elseif state == "Play" and not self._awake then
		if self._exitedAt == nil and self:_someoneOut() then
			self._exitedAt = time_
		end
		local wakeAt = self._stateAt + t.WakeMax
		if self._exitedAt then
			wakeAt = math.min(wakeAt, self._exitedAt + t.WakeAfterExit)
		end
		Workspace:SetAttribute("FlowWakeAt", wakeAt)
		if time_ >= wakeAt then
			self:_setMonster(true)
		end
	end
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------
function GameFlowService:_onPlayerAdded(player: Player)
	local ok, joinData = pcall(function()
		return player:GetJoinData()
	end)
	local data = if ok and typeof(joinData) == "table" then joinData.TeleportData else nil
	if typeof(data) == "table" and typeof(data.Party) == "number" then
		self._expected = math.clamp(math.max(self._expected, math.floor(data.Party)), 0, 50)
		Workspace:SetAttribute("FlowExpected", self._expected)
	end
	local function loaded()
		self._loaded[player] = true
		self._firstLoadedAt = self._firstLoadedAt or now()
	end
	self._trove:Connect(player.CharacterAdded, loaded)
	if player.Character then
		loaded()
	end
end

-- Dev: put everyone back in the cab (a ride restart).
function GameFlowService:_gatherEveryone()
	local cab: BasePart? = next(self._zones)
	if cab == nil then
		return
	end
	local random = Random.new()
	local half = cab.Size / 2 - Vector3.new(3, 0, 3)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			local offset = Vector3.new(
				random:NextNumber(-half.X, half.X),
				-cab.Size.Y / 2 + 3.5,
				random:NextNumber(-half.Z, half.Z)
			)
			character:PivotTo(CFrame.new(cab.CFrame:PointToWorldSpace(offset)) * cab.CFrame.Rotation)
		end
	end
end

-- The crew leaves: only during Play.
function GameFlowService:Depart(): boolean
	if self.State ~= "Play" then
		return false
	end
	self:_enter("Departing", self._crew.Tuning.FadeTime)
	return true
end

function GameFlowService:Command(name: string): string
	if name == "SkipToDoors" then
		if self.State == "Gathering" or self.State == "Ride" then
			self:_enter("Arrive", 0.3)
		end
	elseif name == "RestartRide" then
		self:_setMonster(false)
		self:_gatherEveryone()
		self:_enter("Ride", self.Tuning.RideTime)
	elseif name == "Depart" then
		if self.State ~= "Play" then
			self:_enter("Play")
		end
		self:Depart()
	elseif name == "WakeMonster" then
		if not self._awake then
			self:_setMonster(true)
		end
	else
		return "unknown"
	end
	return "ok"
end

function GameFlowService:KnitStart()
	local trove = self._trove
	self._doorService = Knit.GetService("DoorService")
	self._ball = Knit.GetService("TentacleBallService")
	self._crew = Knit.GetService("RestorationService")
	self._lights = Knit.GetService("LightSwitchService")

	-- The ball sleeps until the round starts.
	self:_setMonster(false)
	Workspace:SetAttribute("FlowExpected", 0)
	Workspace:SetAttribute("FlowLoaded", 0)
	-- The round flow (it closes the elevator doors), the elevator zones (made
	-- from where the elevator stands) and the flow's step start once the level
	-- is built: the builder moves the elevator while it builds.
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		self:_enter("Gathering")

		local function onZoneAdded(instance: Instance)
			if instance:IsA("BasePart") and self._zones[instance] == nil then
				self._zones[instance] = Zone.fromRegion(instance.CFrame, instance.Size)
			end
		end
		local function onZoneRemoved(instance: Instance)
			local zone = self._zones[instance :: BasePart]
			if zone then
				self._zones[instance :: BasePart] = nil
				zone:destroy()
			end
		end
		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Elevator), onZoneAdded)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Elevator), onZoneRemoved)
		for _, instance in CollectionService:GetTagged(Tags.Elevator) do
			onZoneAdded(instance)
		end
		trove:Add(function()
			for part in self._zones do
				onZoneRemoved(part)
			end
		end)

		local timer = trove:Add(Timer.new(STEP))
		trove:Connect(timer.Tick, function()
			self:_step()
		end)
		timer:StartNow()
	end))

	trove:Connect(Players.PlayerAdded, function(player)
		self:_onPlayerAdded(player)
	end)
	for _, player in Players:GetPlayers() do
		self:_onPlayerAdded(player)
	end
	trove:Connect(Players.PlayerRemoving, function(player)
		self._loaded[player] = nil
	end)

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if canTune(player) and typeof(name) == "string" then
			self:Command(name)
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or not TUNABLE[key] then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 600 then
			return
		end
		self.Tuning[key] = value
		if key == "RideTime" then
			Workspace:SetAttribute("FlowRideTime", value)
		end
	end)
end

return GameFlowService
