--!strict
--[[
	DataService (server, every place but SoundMix): each player's saved data, through
	ProfileService (store "PlayerData_v1").

	Profile: { Cash, Nights, BestRestored } (older profiles also keep Heists and
	BestHaul, unused). Cash and BestRestored show as "Cash" and "Best Night" on the player list (leaderstats) in the Hub and the
	Chapters.

	BestRestored (paintings a crew restored in one night) is also kept in an OrderedDataStore (LeaderboardConfig.StoreName,
	key "User_<UserId>") for the Hub's leaderboard: written for every player
	when their profile loads (so everyone has an entry) and after each night.

	In Studio without API access ProfileService falls back to a mock store by
	itself (it warns once), so nothing is saved there.

	API (server):
	  AddCash(player, amount)   adds (negative takes away, never below 0)
	  RecordNight(player, restored) one more night; BestRestored keeps the most.
	                            Returns true when it beat the old best.
	  Get(player)               the profile's data table, or nil while loading
]]

local Players = game:GetService("Players")
local DataStoreService = game:GetService("DataStoreService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local ProfileService = require(ReplicatedStorage.CustomPackages.ProfileService.ProfileService) :: any
local LeaderboardConfig = require(ReplicatedStorage.Source.Shared.LeaderboardConfig)
local Places = require(ReplicatedStorage.Source.Shared.Places)

local TEMPLATE = {
	Cash = 0,
	Nights = 0,
	BestRestored = 0,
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
	self._best = {} :: { [Player]: IntValue }
	self._ranked = nil :: OrderedDataStore?
	self._warned = false
end

-- The leaderboard's store (nil when data stores aren't available).
function DataService:_rankedStore(): OrderedDataStore?
	if self._ranked == nil then
		local ok, store = pcall(function()
			return DataStoreService:GetOrderedDataStore(LeaderboardConfig.StoreName)
		end)
		if ok then
			self._ranked = store
		end
	end
	return self._ranked
end

-- Keep the leaderboard's entry at the player's best night (never lowers it).
function DataService:_postBest(player: Player, best: number)
	local store = self:_rankedStore()
	if store == nil then
		return
	end
	local key = LeaderboardConfig.KeyPrefix .. player.UserId
	local value = math.max(0, math.floor(best))
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local ok, err = pcall(function()
			store:UpdateAsync(key, function(old: number?)
				return math.max(old or 0, value)
			end)
		end)
		if ok then
			resolve()
		else
			reject(err)
		end
	end):catch(function(err)
		if not self._warned then
			self._warned = true
			warn("[DataService] leaderboard write failed (data stores off in Studio?): " .. tostring(err))
		end
	end))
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
	local best = self._best[player]
	if data and best then
		best.Value = data.BestRestored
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

function DataService:RecordNight(player: Player, restored: number): boolean
	local data = self:Get(player)
	if not data then
		return false
	end
	data.Nights += 1
	local newBest = math.floor(restored) > data.BestRestored
	data.BestRestored = math.max(data.BestRestored, math.floor(restored))
	self:_show(player)
	self:_postBest(player, data.BestRestored)
	return newBest
end

-- The leaderstats Cash stat now; the profile loads in a Promise (it yields).
function DataService:_onPlayerAdded(player: Player)
	local stats = player:FindFirstChild("leaderstats") or Instance.new("Folder")
	stats.Name = "leaderstats"
	local cash = Instance.new("IntValue")
	cash.Name = "Cash"
	cash.Parent = stats
	local best = Instance.new("IntValue")
	best.Name = "Best Night"
	best.Parent = stats
	stats.Parent = player
	self._cash[player] = cash
	self._best[player] = best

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
	-- Everyone gets a leaderboard entry (0 until their first night).
	self:_postBest(player, profile.Data.BestRestored)
end

function DataService:KnitStart()
	if Places.Current() == "SoundMix" then
		return -- a workshop: loading saves there would kick you from a Chapter open alongside it
	end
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
		self._best[player] = nil
		if profile then
			profile:Release()
		end
	end)
end

return DataService
