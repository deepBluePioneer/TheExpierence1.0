--!strict
--[[
	CarryService (server)

	Support for the Carry simulation group (picking up framed art):
	  - first person only in this chapter (Player.CameraMode = LockFirstPerson)
	  - collision groups: carried art ("Carryable") never collides with
	    characters ("Characters"), so it can't shove you or other players
	  - dev tuning (Studio / DebugConfig.AllowedUserIds): writes Workspace
	    attributes "Carry<Key>", which the simulation reads on both sides

	What a painting is for once it's off the wall (easels, cleaning, hanging it
	back) is RestorationService's job.
]]

local Players = game:GetService("Players")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local CarryConfig = require(ReplicatedStorage.Source.Shared.CarryConfig)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)

local CARRYABLE_GROUP = "Carryable"
local CHARACTER_GROUP = "Characters"

local CarryService = Knit.CreateService({
	Name = "CarryService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- dev: (key, value); value nil resets to the default
	},
})

local canTune = DevAccess.Allowed

local function ensureGroup(name: string)
	if not PhysicsService:IsCollisionGroupRegistered(name) then
		PhysicsService:RegisterCollisionGroup(name)
	end
end

function CarryService:KnitInit()
	self._trove = Trove.new()
	self._characters = {} :: { [Player]: any } -- a Trove each, for what hangs on their character
	ensureGroup(CARRYABLE_GROUP)
	ensureGroup(CHARACTER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(CARRYABLE_GROUP, CHARACTER_GROUP, false)
end

function CarryService:_onCharacter(character: Model)
	local function set(instance: Instance)
		if instance:IsA("BasePart") then
			instance.CollisionGroup = CHARACTER_GROUP
		end
	end
	for _, descendant in character:GetDescendants() do
		set(descendant)
	end
	-- One Trove a player, emptied for each new character, so that the service's
	-- own doesn't grow with every respawn.
	local player = Players:GetPlayerFromCharacter(character)
	local own = if player then self._characters[player] else nil
	if own then
		own:Clean()
		own:Connect(character.DescendantAdded, set)
	end
end

function CarryService:_onPlayer(player: Player)
	player.CameraMode = Enum.CameraMode.LockFirstPerson
	if not self._characters[player] then
		self._characters[player] = Trove.new()
	end
	if player.Character then
		self:_onCharacter(player.Character)
	end
	self._trove:Connect(player.CharacterAdded, function(character)
		self:_onCharacter(character)
	end)
end

function CarryService:KnitStart()
	self._trove:Connect(Players.PlayerAdded, function(player)
		self:_onPlayer(player)
	end)
	self._trove:Connect(Players.PlayerRemoving, function(player)
		local own = self._characters[player]
		if own then
			self._characters[player] = nil
			own:Destroy()
		end
	end)
	for _, player in Players:GetPlayers() do
		self:_onPlayer(player)
	end

	-- Dev tuning: validate everything, the client may send anything.
	self._trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or (CarryConfig :: any)[key] == nil then
			return
		end
		if value == nil then
			Workspace:SetAttribute("Carry" .. key, nil)
			return
		end
		if typeof(value) ~= "number" or value ~= value or math.abs(value) > 1000 then
			return
		end
		Workspace:SetAttribute("Carry" .. key, value)
	end)
end

return CarryService
