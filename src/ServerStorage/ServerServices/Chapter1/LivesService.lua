--!strict
--[[
	LivesService (server, Chapter 1): who is in, who comes back and who is out.
	It is the only one that loads characters (Players.CharacterAutoLoads is off).

	A state machine for each player, published as Player attributes:
	  LivesState  "Loading"  not in yet: the level is being built, or they are joining
	              "In"       playing
	              "Waiting"  died; back at RespawnAt (server time)
	              "Out"      no lives left: they watch the others (SpectateController)
	  Lives       how many they have left
	  RespawnRoom, RespawnSpot   where they'll come back (nil: nowhere is safe yet)

	  - Dying costs a life only while the night is on (FlowState "Play"); before
	    the doors open you come back in the elevator, at no cost.
	  - You come back in a room you have been in yourself, never a corridor and
	    never the room the monster is in. The elevator only if you know no other.
	    With nowhere left you wait until the monster has gone.
	  - Lives are kept by UserId: leaving and coming back doesn't refill them.

	  LivesService:IsOut(player) -> boolean
	  LivesService:AllOut() -> number    seconds since nobody has a life left (0: someone has)
	  LivesService:Refill(everyone?)     everyone has all their lives again, and
	                                     whoever isn't in comes back in the elevator
	                                     (everyone: true, the others too)

	Out players tell the server whom they watch (Client.Watch), so that the world
	streams in round that one (Player.ReplicationFocus).

	Dev only (Studio / DebugConfig.AllowedUserIds): Command ("LoseLife",
	"LastLife", "Refill") and SetTuning, from the debug window's "Lives" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Promise = require(ReplicatedStorage.Packages.promise)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Config = require(ReplicatedStorage.Source.Shared.LivesConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local Tags = require(ReplicatedStorage.Source.Tags)

local STEP = 0.25 -- seconds
local ACROSS, HIGH = 4, 6 -- studs of clear space someone needs to come back in
local LIFT = "Elevator" -- the start elevator's room
local STREAM = 5 -- seconds at most to stream the place they come back in
local MONSTER = 0 -- what Watch is sent for the monster, instead of a UserId

local RANGES: { [string]: { number } } = {
	Lives = { 1, 9 },
	RespawnTime = { 0, 60 },
	EndDelay = { 0, 30 },
}

export type State = "Loading" | "In" | "Waiting" | "Out"
type Record = {
	Lives: number,
	State: State,
	Character: Model?, -- the one that is in
	Due: number, -- server time of what comes next: coming back, or (out) their body going
	Night: boolean, -- it happened during the night: back in a known room
	Room: string?,
	Spot: Vector3?,
	Busy: boolean, -- a character is being loaded
	Watching: number?, -- UserId, or MONSTER
}

local LivesService = Knit.CreateService({
	Name = "LivesService",
	Client = {
		Watch = Knit.CreateSignal(), -- client -> server: (UserId or 0), whom they watch
		Command = Knit.CreateSignal(), -- dev: (name)
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
	},
})

local function now(): number
	return Workspace:GetServerTimeNow()
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function ball(): BasePart?
	for _, part in CollectionService:GetTagged(Tags.TentacleBall) do
		if part:IsA("BasePart") and part:IsDescendantOf(Workspace) then
			return part
		end
	end
	return nil
end

function LivesService:KnitInit()
	Players.CharacterAutoLoads = false
	self.Tuning = table.clone(Config) :: { [string]: any }
	self._trove = Trove.new()
	self._records = {} :: { [number]: Record } -- by UserId
	self._allOutAt = nil :: number?
end

function LivesService:_record(player: Player): Record
	local record = self._records[player.UserId]
	if not record then
		record = { Lives = self.Tuning.Lives, State = "Loading", Due = 0, Night = false, Busy = false }
		self._records[player.UserId] = record
	end
	return record
end

function LivesService:_publish(player: Player)
	local record = self:_record(player)
	local waiting = record.State == "Waiting"
	player:SetAttribute("Lives", record.Lives)
	player:SetAttribute("RespawnAt", if waiting then record.Due else nil)
	player:SetAttribute("RespawnRoom", if waiting then record.Room else nil)
	player:SetAttribute("RespawnSpot", if waiting then record.Spot else nil)
	player:SetAttribute("LivesState", record.State) -- last: clients react to this one
end

function LivesService:_enter(player: Player, state: State)
	local record = self:_record(player)
	record.State = state
	if state ~= "Out" then
		record.Watching = nil
		player.ReplicationFocus = nil
	end
	self:_publish(player)
end

---------------------------------------------------------------------------
-- Coming in
---------------------------------------------------------------------------
-- A new character, in the elevator or at a spot on the floor.
function LivesService:_spawn(player: Player, spot: Vector3?)
	local record = self:_record(player)
	if record.Busy then
		return
	end
	record.Busy = true
	record.Character = nil -- (the old one going isn't a death)
	self._trove:AddPromise(Promise.new(function(resolve)
		player:LoadCharacterAsync()
		resolve()
	end)
		:andThen(function()
			local character = player.Character
			if not character or player.Parent ~= Players then
				return
			end
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			local root = character:FindFirstChild("HumanoidRootPart")
			if spot and humanoid and root and root:IsA("BasePart") then
				character:PivotTo(CFrame.new(spot + Vector3.yAxis * (humanoid.HipHeight + root.Size.Y / 2)))
			end
			record.Character = character
			record.Room, record.Spot = nil, nil
			if humanoid then
				humanoid.Died:Once(function()
					self:_lost(player, character)
				end)
			end
			self:_enter(player, "In")
		end)
		:catch(function(err)
			warn(string.format("[LivesService] %s has no character: %s", player.Name, tostring(err)))
		end)
		:finally(function()
			record.Busy = false
		end))
end

-- Somewhere for them to come back: a room they know, without the monster in it.
function LivesService:_choose(player: Player, record: Record, monster: string?)
	record.Room, record.Spot = nil, nil
	local names = {}
	for name in self._rooms:Known(player) do
		if name ~= monster and name ~= LIFT then
			table.insert(names, name)
		end
	end
	Random.new():Shuffle(names)
	if #names == 0 and monster ~= LIFT then
		names = { LIFT }
	end
	for _, name in names do
		local space = self._rooms:Space(name)
		local spot = space and self._rooms:SpotIn(space, ACROSS, HIGH)
		if spot then
			record.Room, record.Spot = name, spot
			self._trove:AddPromise(Promise.new(function(resolve)
				player:RequestStreamAroundAsync(spot, STREAM)
				resolve()
			end):catch(warn))
			break
		end
	end
end

---------------------------------------------------------------------------
-- Going out
---------------------------------------------------------------------------
function LivesService:_lost(player: Player, character: Model)
	local record = self:_record(player)
	if record.Character ~= character or player.Parent ~= Players then
		return
	end
	record.Character = nil
	record.Night = Workspace:GetAttribute("FlowState") == "Play"
	record.Due = now() + self.Tuning.RespawnTime
	record.Room, record.Spot = nil, nil
	if record.Night then
		record.Lives -= 1
	end
	self:_enter(player, if record.Lives <= 0 then "Out" else "Waiting")
end

function LivesService:IsOut(player: Player): boolean
	return self:_record(player).State == "Out"
end

function LivesService:AllOut(): number
	return if self._allOutAt then now() - self._allOutAt else 0
end

function LivesService:Refill(everyone: boolean?)
	table.clear(self._records) -- (those who left, too)
	for _, player in Players:GetPlayers() do
		local record = self:_record(player)
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not everyone and character and humanoid and humanoid.Health > 0 then
			record.Character = character
			self:_enter(player, "In")
		else
			self:_enter(player, "Loading") -- (the next step brings them in)
		end
	end
end

---------------------------------------------------------------------------
-- Every STEP
---------------------------------------------------------------------------
-- Whom an out player watches: the world streams in round that one.
function LivesService:_follow(player: Player, record: Record)
	local focus: BasePart? = nil
	if record.Watching == MONSTER then
		focus = ball()
	elseif record.Watching then
		local other = Players:GetPlayerByUserId(record.Watching)
		local root = other and other.Character and other.Character:FindFirstChild("HumanoidRootPart")
		focus = if root and root:IsA("BasePart") then root else nil
	end
	if focus and player.ReplicationFocus ~= focus then
		player.ReplicationFocus = focus
	end
end

function LivesService:_step()
	local time_ = now()
	local monster = ball()
	local lair = if monster then self._rooms:At(monster.Position) else nil
	local players = Players:GetPlayers()
	local out = 0
	for _, player in players do
		local record = self:_record(player)
		if record.State == "Loading" and not record.Busy then
			-- Once their device has loaded the game. (Tried again if it fails.)
			if player.Presence == Enum.PlayerPresence.Connected then
				self:_spawn(player)
			end
		elseif record.State == "Waiting" and not record.Busy then
			if record.Night then
				if record.Room == nil or record.Room == lair then
					self:_choose(player, record, lair)
					self:_publish(player)
				end
				if time_ >= record.Due and record.Spot then
					self:_spawn(player, record.Spot)
				end
			elseif time_ >= record.Due then
				self:_spawn(player)
			end
		elseif record.State == "Out" then
			out += 1
			if time_ >= record.Due and player.Character then
				player.Character:Destroy()
				player.Character = nil
			end
			self:_follow(player, record)
		end
	end
	if #players > 0 and out == #players then
		self._allOutAt = self._allOutAt or time_
	else
		self._allOutAt = nil
	end
end

function LivesService:Command(player: Player, name: string)
	local record = self:_record(player)
	if name == "Refill" then
		self:Refill()
	elseif (name == "LoseLife" or name == "LastLife") and record.Character then
		if name == "LastLife" then
			record.Lives = 1
		end
		local humanoid = record.Character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			humanoid.Health = 0
		end
	end
end

function LivesService:KnitStart()
	local trove = self._trove
	self._rooms = Knit.GetService("RoomService")

	local function watch(player: Player)
		local record = self:_record(player)
		if record.State ~= "Out" then
			record.State = "Loading" -- (or someone who left and came back)
		end
		self:_publish(player)
		-- Fell out of the world, or was taken away without dying first.
		trove:Connect(player.CharacterRemoving, function(character: Model)
			self:_lost(player, character)
		end)
	end
	trove:Connect(Players.PlayerAdded, watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	trove:Connect(Players.PlayerRemoving, function(player: Player)
		local record = self:_record(player)
		record.Character, record.Watching = nil, nil
	end)

	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		local clock = trove:Add(Timer.new(STEP))
		trove:Connect(clock.Tick, function()
			self:_step()
		end)
		clock:StartNow()
	end))

	trove:Connect(self.Client.Watch, function(player: Player, whom: unknown)
		local record = self:_record(player)
		if record.State ~= "Out" or typeof(whom) ~= "number" then
			return
		end
		if whom == MONSTER or Players:GetPlayerByUserId(whom) then
			record.Watching = whom
			self:_follow(player, record)
		end
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if canTune(player) and typeof(name) == "string" then
			self:Command(player, name)
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		local range = if typeof(key) == "string" then RANGES[key] else nil
		if not canTune(player) or not range or typeof(value) ~= "number" or value ~= value then
			return
		end
		self.Tuning[key :: string] = math.clamp(value, range[1], range[2])
	end)
end

return LivesService
