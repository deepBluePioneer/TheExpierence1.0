--!strict
--[[
	HuntService (server): the ball monster's night in a generated museum
	(LevelConfig.Builder = "Generated"; elsewhere it does nothing).

	  - builds the ball's parts as the server starts (MonsterModel)
	  - puts a ball in once TentacleBallService is switched on (GameFlowService, after
	    the quiet start): in a room out of the way, near enough to go and scare someone
	    first. Takes it out when it is switched off
	  - every second makes it as strong as the night has made it (HuntPacing, HuntPace):
	    by the time since it came in, paintings restored (Workspace RestoredCount) and
	    rooms discovered
	  - gives it the temper of the group of rooms it is in (HuntTempers)
	  - after it caught someone it stays away for a while (HuntPacing.Breather)
	  - Player HuntWorth: their share of the paintings hung back, next to whoever hung most

	Published on the ball: Room (the space it is in), Strength.
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local HuntPace = require(ServerStorage.Source.Components.HuntPace)
local LevelConfig = require(ReplicatedStorage.Source.Shared.LevelConfig)
local MonsterModel = require(ServerStorage.Source.Components.MonsterModel)
local NavConfig = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Pacing = require(ReplicatedStorage.Source.Shared.HuntPacing)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local Tags = require(ReplicatedStorage.Source.Tags)

local STEP = 1 -- seconds
local CATCH_RANGE = 40 -- studs from the ball: someone who dies this close was caught
local NEAR, FAR = 80, 200 -- studs from everyone: it comes in between these if it can
local BODY = 6 -- studs across, and what it needs clear round it
local HEIGHT = 5 -- studs: its middle over the floor
local SHARE = 0.01 -- a per cent

local HuntService = Knit.CreateService({ Name = "HuntService", Client = {} })

function HuntService:KnitInit()
	self._trove = Trove.new()
	self._out = self._trove:Extend() -- the ball that is in, and what goes with it
	self._ball = nil :: BasePart?
	self._comeAt = nil :: Vector3?
	self._since = 0
	self._pace = nil :: HuntPace.HuntPace?
	self._temper = nil :: string?
	self._tempers = {} :: { [string]: string }
end

---------------------------------------------------------------------------
-- The museum
---------------------------------------------------------------------------
-- Which of its spaces make it fierce or wild.
function HuntService:_survey()
	local spaces, index = self._rooms:Spaces(), {} :: { [string]: number }
	local rooms, start = 0, 1
	for k, space in spaces do
		index[space.Name] = k
		rooms += if space.IsRoom then 1 else 0
		start = if space.Name == "Lobby" then k else start
	end
	-- How far it is to walk between their middles, by way of the doorways (nobody walks through walls).
	local count = #spaces
	local far: { { number } } = {}
	for a = 1, count do
		far[a] = table.create(count, math.huge)
		far[a][a] = 0
	end
	for _, door in CollectionService:GetTagged(Tags.Doorway) do
		local a, b = index[door:GetAttribute("From") or ""], index[door:GetAttribute("To") or ""]
		if a and b and door:IsA("BasePart") then
			local long = (door.Position - spaces[a].Middle).Magnitude + (door.Position - spaces[b].Middle).Magnitude
			far[a][b] = math.min(far[a][b], long)
			far[b][a] = far[a][b]
		end
	end
	for by = 1, count do
		for a = 1, count do
			for b = 1, count do
				far[a][b] = math.min(far[a][b], far[a][by] + far[by][b])
			end
		end
	end
	table.clear(self._tempers)
	if count > 0 then
		local groups = HuntPace.Groups(count, start, rooms, function(a: number, b: number): number
			return far[a][b]
		end)
		for k, temper in groups do
			self._tempers[spaces[k].Name] = temper
		end
	end
end

---------------------------------------------------------------------------
-- In and out
---------------------------------------------------------------------------
-- Everyone who is in and well.
local function bodies(): { [Player]: BasePart }
	local found = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			found[player] = root
		end
	end
	return found
end

-- Where it comes in: not next to anyone, near enough to go and scare someone soon, and with a way from there to the Lobby.
function HuntService:_wayIn(): Vector3?
	local roots, lobby = bodies(), nil :: Vector3?
	local choices: { { At: Vector3, Off: number, Good: boolean } } = {}
	for _, space in self._rooms:Spaces() do
		local at = if space.IsRoom and space.Name ~= "Elevator"
			then self._rooms:SpotIn(space, BODY + 2, BODY + 2)
			else nil
		if at == nil then
			continue
		end
		lobby = if space.Name == "Lobby" then at else lobby
		local off = math.huge
		for _, root in roots do
			off = math.min(off, (root.Position - at).Magnitude)
		end
		table.insert(choices, { At = at, Off = off, Good = off > NEAR and off < FAR })
	end
	table.sort(choices, function(a, b)
		if a.Good ~= b.Good then
			return a.Good
		end
		return a.Off > b.Off
	end)
	for _, choice in choices do
		local path = PathfindingService:CreatePath({
			AgentRadius = BODY / 2 + NavConfig.AgentPadding,
			AgentHeight = BODY,
			AgentCanJump = false,
			AgentCanClimb = false,
		})
		local ok = pcall(path.ComputeAsync, path, choice.At + Vector3.yAxis, (lobby or choice.At) + Vector3.yAxis)
		if ok and path.Status == Enum.PathStatus.Success then
			return choice.At
		end
	end
	return nil
end

function HuntService:_enter()
	local out = self._out
	out:Clean()
	out:AddPromise(MonsterModel.Load()
		:andThen(function()
			self:_survey()
			local at = self._comeAt -- a demo wants it there
			self._comeAt = nil
			return at or self:_wayIn()
		end)
		:andThen(function(at: Vector3?)
			if at == nil then
				warn("[HuntService] no room for the ball to come in")
				return
			end
			local ball = MonsterModel.Ball(CFrame.new(at + Vector3.yAxis * HEIGHT))
			self._ball, self._since = ball, Workspace:GetServerTimeNow()
			self._pace, self._temper = nil, nil
			out:Add(function()
				self._ball, self._pace = nil, nil
				self._balls:Forget(ball)
				ball:Destroy()
			end)
			print("[HuntService] the ball comes in: " .. (self._rooms:At(at + Vector3.yAxis) or tostring(at)))
		end)
		:catch(function(err)
			warn("[HuntService] no monster: " .. tostring(err))
		end))
end

-- It caught someone: it goes off, and everyone gets their breath back.
function HuntService:_caught(at: Vector3)
	local ball, pace = self._ball, self._pace
	local hunt = ball and self._balls:HunterOf(ball)
	if ball and pace and hunt and (ball.Position - at).Magnitude < CATCH_RANGE and Pacing.Breather > 0 then
		pace:Calm(hunt.Director, ball.Position, Pacing.Breather)
	end
end

---------------------------------------------------------------------------
-- Every second
---------------------------------------------------------------------------
function HuntService:_worth()
	local most = 0
	for _, player in Players:GetPlayers() do
		most = math.max(most, player:GetAttribute("Restored") or 0)
	end
	for _, player in Players:GetPlayers() do
		player:SetAttribute("HuntWorth", if most > 0 then (player:GetAttribute("Restored") or 0) / most else 0)
	end
end

function HuntService:_step()
	local ball = self._ball
	local hunt = ball and self._balls:HunterOf(ball)
	if not (ball and hunt) then
		return
	end
	local pace = self._pace
	if pace == nil then
		pace = HuntPace.new(hunt.Config)
		self._pace = pace
		pace:Tune("TerrorFirst", Pacing.Terror)
		pace:Tune("Grudge", Pacing.Grudge * SHARE)
	end
	assert(pace)
	local minutes = (Workspace:GetServerTimeNow() - self._since) / 60
	local part = HuntPace.Built(minutes, Pacing.Build, Pacing.Weakest)
	local restored = Workspace:GetAttribute("RestoredCount") or 0
	local bold = HuntPace.Boldness(Pacing.Bold * SHARE, Pacing.Explore * SHARE, restored, self._rooms:Discovered())
	pace:Strength(part, bold, {
		Faster = Pacing.Faster * SHARE,
		Senses = Pacing.Senses * SHARE,
		Round = Pacing.Round * SHARE,
		Scares = Pacing.Scares * SHARE,
	})
	pace:Step(hunt.Director)
	self:_worth()

	local room = self._rooms:At(ball.Position)
	if room then
		ball:SetAttribute("Room", room)
		local temper = if Pacing.Moods > 0 then self._tempers[room] else nil
		if temper ~= self._temper then
			self._temper = temper
			pace:Temper(temper, Pacing.Moods * SHARE)
		end
	end
	ball:SetAttribute("Strength", hunt.Config.Strength)
end

function HuntService:KnitStart()
	if Places.Current() ~= "Chapter1" or LevelConfig.Builder ~= "Generated" then
		return
	end
	local trove = self._trove
	self._balls = Knit.GetService("TentacleBallService")
	self._rooms = Knit.GetService("RoomService")
	MonsterModel.Load():catch(warn)

	-- A demo brings it in so many studs before you, awake.
	Knit.GetService("DemoService"):On("Ball", function(player: Player, far: any)
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			local room = self._rooms:At(root.Position)
			for studs = far, 10, -2 do
				local at = root.Position + root.CFrame.LookVector * studs - Vector3.yAxis * 3
				if self._rooms:At(at + Vector3.yAxis * 2) == room then
					self._comeAt = at
					break
				end
			end
			Knit.GetService("GameFlowService"):Command("WakeMonster")
		end
	end)

	-- And has it after you at once.
	Knit.GetService("DemoService"):On("BallHunt", function()
		local hunt = self._ball and self._balls:HunterOf(self._ball)
		if hunt then
			hunt.Director:Return(true)
		end
	end)

	local function switched()
		if Workspace:GetAttribute("TentacleBallEnabled") == true and Workspace:GetAttribute("LevelReady") == true then
			self:_enter()
		else
			self._out:Clean()
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("TentacleBallEnabled"), switched)
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelReady"), switched)
	switched()

	-- (Another museum in Studio: a new ball in it.)
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelSeed"), switched)

	local function watch(player: Player)
		local function onCharacter(character: Model)
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if humanoid then
				humanoid.Died:Once(function()
					self:_caught(character:GetPivot().Position)
				end)
			end
		end
		trove:Connect(player.CharacterAppearanceLoaded, onCharacter)
		if player.Character then
			onCharacter(player.Character)
		end
	end
	trove:Connect(Players.PlayerAdded, watch)
	for _, player in Players:GetPlayers() do
		watch(player)
	end

	local clock = trove:Add(Timer.new(STEP))
	trove:Connect(clock.Tick, function()
		self:_step()
	end)
	clock:Start()
end

return HuntService
