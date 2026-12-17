--!strict
--[[
	GoldService (server)

	Each player's gold for this session, shown as a "Gold" stat in the player
	list (leaderstats). Not saved: it resets when they leave.

	API (server): AddGold(player, amount), GetGold(player), SetGold(player, amount)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GoldService = Knit.CreateService({
	Name = "GoldService",
	Client = {},
})

function GoldService:KnitInit()
	self._trove = Trove.new()
end

local function goldValue(player: Player): IntValue?
	local stats = player:FindFirstChild("leaderstats")
	local value = stats and stats:FindFirstChild("Gold")
	return if value and value:IsA("IntValue") then value else nil
end

local function setUp(player: Player)
	if goldValue(player) then
		return
	end
	local stats = player:FindFirstChild("leaderstats") or Instance.new("Folder")
	stats.Name = "leaderstats"
	local gold = Instance.new("IntValue")
	gold.Name = "Gold"
	gold.Value = 0
	gold.Parent = stats
	stats.Parent = player
end

function GoldService:GetGold(player: Player): number
	local value = goldValue(player)
	return if value then value.Value else 0
end

function GoldService:SetGold(player: Player, amount: number)
	setUp(player)
	local value = goldValue(player) :: IntValue
	value.Value = math.max(0, math.floor(amount))
end

function GoldService:AddGold(player: Player, amount: number)
	self:SetGold(player, self:GetGold(player) + amount)
end

function GoldService:KnitStart()
	self._trove:Connect(Players.PlayerAdded, setUp)
	for _, player in Players:GetPlayers() do
		setUp(player)
	end
end

return GoldService
