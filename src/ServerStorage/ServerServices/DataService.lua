--!strict
--[[
	DataService (server, every place): each player's saved data, through
	ProfileService (store "PlayerData_v1").

	Profile: { Cash, Heists, BestHaul }. Cash shows as a "Cash" stat on the
	player list (leaderstats) in the Hub and the Chapters.

	In Studio without API access ProfileService falls back to a mock store by
	itself (it warns once), so nothing is saved there.

	API (server):
	  AddCash(player, amount)   adds (negative takes away, never below 0)
	  RecordHeist(player, haul) one more heist; BestHaul keeps the largest
	  Get(player)               the profile's data table, or nil while loading
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local ProfileService = require(ReplicatedStorage.CustomPackages.ProfileService.ProfileService) :: any

local TEMPLATE = {
	Cash = 0,
	Heists = 0,
	BestHaul = 0,
}

local DataService = Knit.CreateService({
	Name = "DataService",
	Client = {},
})

function DataService:KnitInit()
	self._trove = Trove.new()
	self._store = ProfileService.GetProfileStore("PlayerData_v1", TEMPLATE)
	self._profiles = {} :: { [Player]: any }
	self._cash = {} :: { [Player]: IntValue }
end

function DataService:Get(player: Player): { [string]: any }?
	local profile = self._profiles[player]
	return if profile then profile.Data else nil
end

function DataService:_show(player: Player)
	local data = self:Get(player)
	local cash = self._cash[player]
	if data and cash then
		cash.Value = data.Cash
	end
end

function DataService:AddCash(player: Player, amount: number)
	local data = self:Get(player)
	if not data or amount ~= amount then
		return
	end
	data.Cash = math.max(0, math.floor(data.Cash + amount))
	self:_show(player)
end

function DataService:RecordHeist(player: Player, haul: number)
	local data = self:Get(player)
	if not data then
		return
	end
	data.Heists += 1
	data.BestHaul = math.max(data.BestHaul, math.floor(haul))
end

-- The leaderstats Cash stat now; the profile loads in a Promise (it yields).
function DataService:_onPlayerAdded(player: Player)
	local stats = player:FindFirstChild("leaderstats") or Instance.new("Folder")
	stats.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = stats
	stats.Parent = player
	self._cash[player] = cash

	self._trove:AddPromise(Promise.new(function(resolve)
		resolve(self._store:LoadProfileAsync("Player_" .. player.UserId))
	end):andThen(function(profile: any)
		self:_loaded(player, profile)
	end))
end

function DataService:_loaded(player: Player, profile: any)
	if profile == nil then
		player:Kick("Your data couldn't be loaded. Please rejoin.")
		return
	end
	profile:AddUserId(player.UserId)
	profile:Reconcile()
	profile:ListenToRelease(function()
		self._profiles[player] = nil
		if player.Parent == Players then
			player:Kick("Your data was loaded on another server. Please rejoin.")
		end
	end)
	if player.Parent ~= Players then
		profile:Release() -- left while loading
		return
	end
	self._profiles[player] = profile
	self:_show(player)
end

function DataService:KnitStart()
	self._trove:Connect(Players.PlayerAdded, function(player)
		self:_onPlayerAdded(player)
	end)
	for _, player in Players:GetPlayers() do
		self:_onPlayerAdded(player)
	end
	self._trove:Connect(Players.PlayerRemoving, function(player)
		local profile = self._profiles[player]
		self._profiles[player] = nil
		self._cash[player] = nil
		if profile then
			profile:Release()
		end
	end)
end

return DataService
