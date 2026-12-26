--!strict
--[[
	FlamethrowerService (server)

	Every character gets a Flamethrower Tool (FlamethrowerModel) in the backpack
	when it spawns, after its flashlight; like that one it is put away while
	carrying or wiping a painting (HandTool). Endless fuel, for now.

	Firing is predicted (Simulation/Flame) and drawn on each client
	(FlamethrowerController). What it sets alight is FireService's, the marks it
	leaves ScorchService's, and the spiders it kills HatchlingService's.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local FlamethrowerModel = require(ServerStorage.Source.Components.FlamethrowerModel)
local HandTool = require(ServerStorage.Source.Components.HandTool)

local FlamethrowerService = Knit.CreateService({ Name = "FlamethrowerService", Client = {} })

function FlamethrowerService:KnitInit()
	self._trove = Trove.new()
end

function FlamethrowerService:_onPlayer(player: Player)
	HandTool.Give(self._trove, player, FlamethrowerModel.Tool, false)
end

function FlamethrowerService:KnitStart()
	Knit.GetService("LevelService"):OnReady():andThen(function()
		self._trove:Connect(Players.PlayerAdded, function(player)
			self:_onPlayer(player)
		end)
		for _, player in Players:GetPlayers() do
			self:_onPlayer(player)
		end
	end)
end

return FlamethrowerService
