--!strict
--[[
	SpiderService (server)

	Spawns SpiderConfig.Count wandering spiders once the level is built
	(Workspace LevelReady) and steps each one every Heartbeat (SpiderCrawler).
	A spider is an invisible anchored root part tagged Spider in
	Workspace.Monsters; clients draw the rigged model and its legs on it.

	It only wanders: it doesn't chase, hurt or notice players.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning and Respawn, used
	by the "Spider" section of the debug window.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local SpiderConfig = require(ReplicatedStorage.Source.Shared.SpiderConfig)
local SpiderScale = require(ReplicatedStorage.Source.Shared.SpiderScale)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local SpiderCrawler = require(ServerStorage.Source.Components.SpiderCrawler)

-- Server-side keys the debug window may change (the rest are client-only).
local TUNABLE: { [string]: boolean } = {
	Speed = true,
	TurnRate = true,
	WanderChange = true,
	PauseChance = true,
	PauseTime = true,
	MinScale = true,
	MaxScale = true,
	Count = true,
	ClimbChance = true,
	BodyHeight = true,
	SnapDistance = true,
	ProbeAhead = true,
	ZoneMargin = true,
}

local SpiderService = Knit.CreateService({
	Name = "SpiderService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		Respawn = Knit.CreateSignal(), -- (), dev only
	},
})

function SpiderService:KnitInit()
	self.Tuning = table.clone(SpiderConfig) :: { [string]: any }
	self._trove = Trove.new()
	self._spiders = {} :: { SpiderCrawler.SpiderCrawler }
	self._seed = 7
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function folder(): Folder
	local existing = Workspace:FindFirstChild("Monsters")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local made = Instance.new("Folder")
	made.Name = "Monsters"
	made.Parent = Workspace
	return made
end

-- On the floor of the spawn room's box, facing a random way.
function SpiderService:_spawnPose(index: number, height: number): CFrame?
	local zone: BasePart? = nil
	for _, candidate in CollectionService:GetTagged(Tags.AmbienceZone) do
		if candidate:IsA("BasePart") and candidate:GetAttribute("Room") == self.Tuning.SpawnRoom then
			zone = candidate
			break
		end
	end
	if zone == nil then
		warn("[SpiderService] no AmbienceZone with Room = " .. tostring(self.Tuning.SpawnRoom))
		return nil
	end
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	local random = Random.new(self._seed + index)

	-- Just outside the start lift, toward the middle of the room.
	local lift = CollectionService:GetTagged(Tags.Elevator)[1]
	if index == 1 and self.Tuning.SpawnOutsideLift > 0 and lift and lift:IsA("BasePart") then
		local toRoom = zone.Position - lift.Position
		toRoom = Vector3.new(toRoom.X, 0, toRoom.Z)
		if toRoom.Magnitude > 1e-3 then
			local dir = toRoom.Unit
			local reach = math.abs(dir.X) * lift.Size.X / 2 + math.abs(dir.Z) * lift.Size.Z / 2
			local spot = lift.Position + dir * (reach + self.Tuning.SpawnOutsideLift) + Vector3.new(0, lift.Size.Y / 2, 0)
			local hit = Workspace:Raycast(spot, Vector3.new(0, -lift.Size.Y * 2, 0), params)
			if hit and hit.Normal.Y > 0.7 then
				local at = hit.Position + Vector3.yAxis * height
				return CFrame.lookAt(at, at + dir) -- facing into the room, away from the lift
			end
		end
	end
	for _ = 1, 12 do
		local offset = Vector3.new(random:NextNumber(-0.35, 0.35) * zone.Size.X, 0, random:NextNumber(-0.35, 0.35) * zone.Size.Z)
		local top = zone.CFrame:PointToWorldSpace(offset + Vector3.new(0, zone.Size.Y / 2 - 1, 0))
		local hit = Workspace:Raycast(top, Vector3.new(0, -zone.Size.Y, 0), params)
		if hit and hit.Normal.Y > 0.7 then
			local heading = CFrame.Angles(0, random:NextNumber(0, math.pi * 2), 0).LookVector
			local at = hit.Position + Vector3.yAxis * height
			return CFrame.lookAt(at, at + heading)
		end
	end
	return nil
end

function SpiderService:_ignoreList(): { Instance }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(list, player.Character)
		end
	end
	return list
end

function SpiderService:_clear()
	for _, spider in self._spiders do
		spider:Destroy()
	end
	table.clear(self._spiders)
end

function SpiderService:_spawnAll()
	self:_clear()
	self._seed += 1
	local sizes = Random.new(self._seed)
	for i = 1, math.clamp(math.floor(self.Tuning.Count), 0, 40) do
		-- The first is the full-size one; the rest mixed sizes (more small ones).
		local scale = if i == 1 then 1 else self.Tuning.MinScale + (self.Tuning.MaxScale - self.Tuning.MinScale) * sizes:NextNumber() ^ 1.6
		local settings = SpiderScale.view(self.Tuning, scale)
		local pose = self:_spawnPose(i, settings.BodyHeight)
		if pose then
			local root = Instance.new("Part")
			root.Name = "Spider"
			root.Size = Vector3.one
			root.Transparency = 1
			root.Anchored = true
			root.CanCollide = false
			root.CanTouch = false
			root.CanQuery = false
			root.CFrame = pose
			root:SetAttribute("Scale", scale)
			root:AddTag(Tags.Spider)
			root.Parent = folder()
			local spider = SpiderCrawler.new(root, settings, self._seed * 100 + i, pose)
			spider:SetIgnore(self:_ignoreList())
			table.insert(self._spiders, spider)
		end
	end
	print(string.format("[SpiderService] %d spider(s) wandering in %s", #self._spiders, tostring(self.Tuning.SpawnRoom)))
end

-- Trailer only (TrailerService's Spider cue): the full-size spider onto a
-- mark (UpVector = the surface it stands on); it wanders off from there.
function SpiderService:PlaceForTrailer(at: CFrame)
	local spider = self._spiders[1]
	if not spider then
		return
	end
	-- It roams only its room (RoamRoomOnly): make the mark's room its home,
	-- or every step out of the Lobby is refused and it turns on the spot.
	local home: string? = nil
	for _, zone in CollectionService:GetTagged(Tags.AmbienceZone) do
		if zone:IsA("BasePart") then
			local p = zone.CFrame:PointToObjectSpace(at.Position)
			local half = zone.Size / 2 + Vector3.one * self.Tuning.ZoneMargin
			if math.abs(p.X) <= half.X and math.abs(p.Y) <= half.Y and math.abs(p.Z) <= half.Z then
				local room = zone:GetAttribute("Room")
				if typeof(room) == "string" then
					home = room
					break
				end
			end
		end
	end
	spider:SetRoom(home)
	spider:Teleport(at)
end

function SpiderService:KnitStart()
	local trove = self._trove

	-- Characters are walked through, not on.
	local function refreshIgnore()
		local list = self:_ignoreList()
		for _, spider in self._spiders do
			spider:SetIgnore(list)
		end
	end
	local function watch(player: Player)
		trove:Connect(player.CharacterAdded, refreshIgnore)
		trove:Connect(player.CharacterRemoving, function()
			-- (the character is still parented now; refresh once it's gone)
			trove:Add(task.defer(refreshIgnore))
		end)
	end
	for _, player in Players:GetPlayers() do
		watch(player)
	end
	trove:Connect(Players.PlayerAdded, watch)

	local function onReady()
		if Workspace:GetAttribute("LevelReady") == true and #self._spiders == 0 then
			self:_spawnAll()
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelReady"), onReady)
	onReady()

	trove:Connect(RunService.Heartbeat, function(dt: number)
		for _, spider in self._spiders do
			spider:Step(math.min(dt, 0.1))
		end
	end)

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or not TUNABLE[key] then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 100 then
			return
		end
		self.Tuning[key] = value
	end)
	trove:Connect(self.Client.Respawn, function(player: Player)
		if canTune(player) and Workspace:GetAttribute("LevelReady") == true then
			self:_spawnAll()
		end
	end)
end

return SpiderService
