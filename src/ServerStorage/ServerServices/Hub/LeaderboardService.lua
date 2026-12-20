--!strict
--[[
	LeaderboardService (server, Hub): the best-restoration leaderboard in the
	reception.

	Every RefreshTime seconds (a Timer) it reads the top Rows of the
	OrderedDataStore DataService writes (LeaderboardConfig.StoreName, keys
	"User_<UserId>", value = the most paintings their crew restored in one night), looks up
	the display names in one batch (UserService), and publishes them in
	Client.Top. Reads run in a Promise; a failed read (data stores off, e.g.
	Studio without API access) falls back to the players in this server, from
	their profiles, with Live = false so the board can say so.

	Client.Top: { Rows = { { Rank, UserId, Name, Best } }, Live: boolean, At: number }

	Dev only (Studio / DebugConfig.AllowedUserIds): Command ("Refresh"),
	SetTuning ("RefreshTime"), from the "Leaderboard" debug section.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserService = game:GetService("UserService")
local DataStoreService = game:GetService("DataStoreService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)

local Config = require(ReplicatedStorage.Source.Shared.LeaderboardConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)

type Row = { Rank: number, UserId: number, Name: string, Best: number }

local LeaderboardService = Knit.CreateService({
	Name = "LeaderboardService",
	Client = {
		Top = Knit.CreateProperty({ Rows = {}, Live = false, At = 0 }),
		Command = Knit.CreateSignal(), -- dev: (name)
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function LeaderboardService:KnitInit()
	self.Tuning = table.clone(Config) :: { [string]: any }
	self._trove = Trove.new()
	self._names = {} :: { [number]: string }
	self._busy = false
	self._timer = nil :: any
end

-- Display names for these users (cached; one batched call for the rest).
function LeaderboardService:_namesFor(ids: { number })
	local missing = {}
	for _, id in ids do
		local player = Players:GetPlayerByUserId(id)
		if player then
			self._names[id] = player.DisplayName
		elseif self._names[id] == nil then
			table.insert(missing, id)
		end
	end
	if #missing == 0 then
		return
	end
	local ok, infos = pcall(function()
		return UserService:GetUserInfosByUserIdsAsync(missing)
	end)
	if ok and typeof(infos) == "table" then
		for _, info in infos do
			self._names[info.Id] = info.DisplayName
		end
	end
end

-- The live top rows (yields: run inside a Promise).
function LeaderboardService:_readTop(): { Row }
	local store = DataStoreService:GetOrderedDataStore(self.Tuning.StoreName)
	local pages = store:GetSortedAsync(false, self.Tuning.Rows)
	local rows: { Row } = {}
	local ids = {}
	for i, entry in pages:GetCurrentPage() do
		local id = tonumber(string.sub(entry.key, #self.Tuning.KeyPrefix + 1))
		if id and entry.value > 0 then
			table.insert(rows, { Rank = i, UserId = id, Name = "", Best = entry.value })
			table.insert(ids, id)
		end
	end
	self:_namesFor(ids)
	for _, row in rows do
		row.Name = self._names[row.UserId] or ("Player " .. row.UserId)
	end
	return rows
end

-- When the store can't be read: the players here, from their profiles.
function LeaderboardService:_localTop(): { Row }
	local data = Knit.GetService("DataService")
	local rows: { Row } = {}
	for _, player in Players:GetPlayers() do
		local saved = data:Get(player)
		if saved and saved.BestRestored > 0 then
			table.insert(rows, { Rank = 0, UserId = player.UserId, Name = player.DisplayName, Best = saved.BestRestored })
		end
	end
	table.sort(rows, function(a, b)
		return a.Best > b.Best
	end)
	for i, row in rows do
		row.Rank = i
	end
	return rows
end

function LeaderboardService:Refresh()
	if self._busy then
		return
	end
	self._busy = true
	self._trove:AddPromise(Promise.new(function(resolve)
		resolve(self:_readTop())
	end)
		:andThen(function(rows: { Row })
			self.Client.Top:Set({ Rows = rows, Live = true, At = Workspace:GetServerTimeNow() })
		end)
		:catch(function(err)
			warn("[LeaderboardService] couldn't read the leaderboard; showing this server's players: " .. tostring(err))
			self.Client.Top:Set({ Rows = self:_localTop(), Live = false, At = Workspace:GetServerTimeNow() })
		end)
		:finally(function()
			self._busy = false
		end))
end

function LeaderboardService:KnitStart()
	local trove = self._trove
	local timer = trove:Add(Timer.new(self.Tuning.RefreshTime))
	self._timer = timer
	trove:Connect(timer.Tick, function()
		self:Refresh()
	end)
	timer:StartNow()

	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if canTune(player) and name == "Refresh" then
			self:Refresh()
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or key ~= "RefreshTime" then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 5 or value > 3600 then
			return
		end
		self.Tuning.RefreshTime = value
		timer.Interval = value
	end)
end

return LeaderboardService
