--!strict
--[[
	ProvingGroundsController (client, proving grounds only; debug only)

	Adds a "Proving grounds" section to the shared Iris debug window (F4): one
	button per arena station that puts a fresh ball there (MonsterSpawnService,
	dev only), and one that takes you there. The ball's own tuning and gizmos
	are in the "Tentacle Ball" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)

local Tags = require(ReplicatedStorage.Source.Tags)

local ProvingGroundsController = Knit.CreateController({ Name = "ProvingGroundsController" })

function ProvingGroundsController:KnitInit()
	self._trove = Trove.new()
	self._stations = {} :: { string }
end

-- Stand the local player next to a station pad (if it has streamed in).
local function goTo(station: string)
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	for _, pad in CollectionService:GetTagged(Tags.MonsterSpawn) do
		if pad:IsA("BasePart") and (pad:GetAttribute("Station") or pad.Name) == station then
			character:PivotTo(CFrame.new(pad.Position + Vector3.new(0, 6, 12)))
			return
		end
	end
end

function ProvingGroundsController:KnitStart()
	local service = Knit.GetService("MonsterSpawnService")
	self._trove:Add(service.Stations:Observe(function(names: { string })
		self._stations = names
	end))

	self._trove:Add(Knit.GetController("DebugPanelController"):Register("Proving grounds", function()
		Iris.Text({ "Put a fresh ball on a station, or go there yourself." })
		if Iris.Button({ "Respawn ball at start" }).clicked() then
			service.Respawn:Fire(nil)
		end
		Iris.SeparatorText({ "Stations" })
		for _, station in self._stations do
			Iris.PushId(station)
			Iris.SameLine({})
			Iris.Text({ station })
			if Iris.Button({ "Ball here" }).clicked() then
				service.Respawn:Fire(station)
			end
			if Iris.Button({ "Go here" }).clicked() then
				goTo(station)
			end
			Iris.End()
			Iris.PopId()
		end
	end))
end

return ProvingGroundsController
