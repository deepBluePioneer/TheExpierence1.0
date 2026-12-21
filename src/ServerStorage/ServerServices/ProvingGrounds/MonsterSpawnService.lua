--!strict
--[[
	MonsterSpawnService (server, proving grounds only)

	Brings the tentacle ball into the proving grounds from the model saved in
	the place:

	  1. Clones ReplicatedStorage.Assets.Monsters.TentacleBall (Ball + LimbDonors).
	  2. Puts the limb donor folders in ReplicatedStorage.LiveMonster.LimbDonors
	     (clients read them there, so they never stream out) and the Ball in
	     Workspace at the first station, turning TemplateTags back into tags.
	     TentacleBallService finds the ball by its tag and gives it a crawler.

	Stations are parts tagged Tags.MonsterSpawn in the test arena, each with a
	Station attribute (its name) and an optional Order number. Respawn (dev
	only: Studio or DebugConfig.AllowedUserIds) puts a fresh ball on one.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

local MODEL_NAME = "TentacleBall"
local SPAWN_HEIGHT = 4 -- studs above the station pad

local MonsterSpawnService = Knit.CreateService({
	Name = "MonsterSpawnService",
	Client = {
		Stations = Knit.CreateProperty({} :: { string }), -- station names, in Order
		Respawn = Knit.CreateSignal(), -- (station: string), dev only
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

-- Every instance (root included) with a TemplateTags attribute gets those tags.
local function applyTemplateTags(root: Instance)
	local list = root:GetDescendants()
	table.insert(list, root)
	for _, instance in list do
		local tags = instance:GetAttribute("TemplateTags")
		if typeof(tags) == "string" then
			for tag in string.gmatch(tags, "[^,%s]+") do
				instance:AddTag(tag)
			end
			instance:SetAttribute("TemplateTags", nil)
		end
	end
end

-- The monster template saved in this place (ReplicatedStorage.Assets.Monsters),
-- cloned. No package: the old one belongs to another creator and won't load here.
local function loadTemplate(): any
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local monsters = assets and assets:FindFirstChild("Monsters")
	local saved = monsters and monsters:FindFirstChild(MODEL_NAME)
	if not (saved and saved:IsA("Model")) then
		return Promise.reject("no " .. MODEL_NAME .. " model in ReplicatedStorage.Assets.Monsters")
	end
	local copy = saved:Clone()
	local link = copy:FindFirstChildOfClass("PackageLink")
	if link then
		link:Destroy()
	end
	return Promise.resolve(copy)
end

function MonsterSpawnService:KnitInit()
	self._trove = Trove.new()
	self._template = nil :: Model?
	self._ball = nil :: BasePart?
end

-- Station pads in Order (then by name).
function MonsterSpawnService:_stations(): { BasePart }
	local pads = {}
	for _, pad in CollectionService:GetTagged(Tags.MonsterSpawn) do
		if pad:IsA("BasePart") and pad:IsDescendantOf(Workspace) then
			table.insert(pads, pad)
		end
	end
	table.sort(pads, function(a, b)
		local oa, ob = a:GetAttribute("Order") or math.huge, b:GetAttribute("Order") or math.huge
		if oa ~= ob then
			return oa < ob
		end
		return tostring(a:GetAttribute("Station") or a.Name) < tostring(b:GetAttribute("Station") or b.Name)
	end)
	return pads
end

function MonsterSpawnService:_publishStations()
	local names = {}
	for _, pad in self:_stations() do
		table.insert(names, tostring(pad:GetAttribute("Station") or pad.Name))
	end
	self.Client.Stations:Set(names)
end

-- Where a station puts the ball (the first station, or the origin with none).
function MonsterSpawnService:_spawnCFrame(station: string?): CFrame
	local pads = self:_stations()
	local pick = pads[1]
	if station then
		for _, pad in pads do
			if (pad:GetAttribute("Station") or pad.Name) == station then
				pick = pad
				break
			end
		end
	end
	if not pick then
		return CFrame.new(0, SPAWN_HEIGHT, 0)
	end
	return CFrame.new(pick.Position + Vector3.new(0, pick.Size.Y / 2 + SPAWN_HEIGHT, 0))
end

-- A fresh ball on a station (removes the one there is).
function MonsterSpawnService:Respawn(station: string?)
	local template = self._template
	if not template then
		return
	end
	if self._ball then
		self._ball:Destroy()
		self._ball = nil
	end
	local source = template:FindFirstChild("Ball")
	if not (source and source:IsA("BasePart")) then
		warn("[MonsterSpawnService] the package has no Ball part")
		return
	end
	local ball = source:Clone()
	ball.Name = "TentacleBall"
	ball.Anchored = false
	ball.CFrame = self:_spawnCFrame(station)
	ball.AssemblyLinearVelocity = Vector3.zero
	-- No heads on the ball's surface here: the limbs grow straight out of the
	-- (meat) ball. A TentacleBallConfig override the client reads per ball.
	ball:SetAttribute("HeadRoots", false)
	ball.Parent = Workspace
	applyTemplateTags(ball) -- tagged after parenting: TentacleBallService starts its crawler now
	self._ball = ball
end

function MonsterSpawnService:KnitStart()
	local trove = self._trove

	self:_publishStations()
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.MonsterSpawn), function()
		self:_publishStations()
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.MonsterSpawn), function()
		self:_publishStations()
	end)

	trove:AddPromise(loadTemplate()
		:andThen(function(model: Model)
			self._template = model

			-- Limb donors: one live set, where every client can read them.
			local live = trove:Add(Instance.new("Folder"))
			live.Name = "LiveMonster"
			local donors = model:FindFirstChild("LimbDonors")
			if donors then
				local copy = donors:Clone()
				copy.Parent = live
				applyTemplateTags(copy)
			else
				warn("[MonsterSpawnService] the package has no LimbDonors folder: limbs fall back to blocks")
			end
			live.Parent = ReplicatedStorage

			self:Respawn(nil)
		end)
		:catch(function(err)
			warn("[MonsterSpawnService] no monster: " .. tostring(err))
		end))

	trove:Connect(self.Client.Respawn, function(player: Player, station: unknown)
		if not canTune(player) then
			return
		end
		if station ~= nil and typeof(station) ~= "string" then
			return
		end
		self:Respawn(station :: string?)
	end)
end

return MonsterSpawnService
