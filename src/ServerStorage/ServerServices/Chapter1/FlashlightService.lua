--!strict
--[[
	FlashlightService (server)

	Every character gets a head lamp when it spawns: an Attachment named
	HeadLamp on its Head (tagged HeadLamp) holding a SpotLight beam and a faint
	PointLight spill, from FlashlightConfig. It is always on and has no
	battery. Built on the server so every player sees everyone's beam;
	FlashlightController aims your own beam where your camera looks.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlashlightConfig = require(ReplicatedStorage.Source.Shared.FlashlightConfig)

local FlashlightService = Knit.CreateService({ Name = "FlashlightService", Client = {} })

function FlashlightService:KnitInit()
	self._trove = Trove.new()
end

local function fit(head: BasePart)
	if head:FindFirstChild("HeadLamp") then
		return
	end
	local c = FlashlightConfig
	local mount = Instance.new("Attachment")
	mount.Name = "HeadLamp"
	mount.CFrame = CFrame.new(0, c.Up, -c.Forward)

	local beam = Instance.new("SpotLight")
	beam.Name = "Beam"
	beam.Face = Enum.NormalId.Front
	beam.Brightness = c.Brightness
	beam.Range = c.Range
	beam.Angle = c.Angle
	beam.Color = c.Color
	beam.Shadows = c.Shadows
	beam.Parent = mount

	local spill = Instance.new("PointLight")
	spill.Name = "Spill"
	spill.Brightness = c.SpillBrightness
	spill.Range = c.SpillRange
	spill.Color = c.Color
	spill.Shadows = false
	spill.Parent = mount

	mount.Parent = head
	CollectionService:AddTag(mount, Tags.HeadLamp)
end

function FlashlightService:_onCharacter(character: Model)
	local head = character:FindFirstChild("Head")
	if head and head:IsA("BasePart") then
		fit(head)
		return
	end
	-- The head arrives with the rest of the rig: fit it when it does.
	local connection: RBXScriptConnection
	connection = character.ChildAdded:Connect(function(child)
		if child.Name == "Head" and child:IsA("BasePart") then
			connection:Disconnect()
			fit(child)
		end
	end)
	self._trove:Add(connection)
end

function FlashlightService:_onPlayer(player: Player)
	self._trove:Connect(player.CharacterAdded, function(character)
		self:_onCharacter(character)
	end)
	if player.Character then
		self:_onCharacter(player.Character)
	end
end

function FlashlightService:KnitStart()
	self._trove:Connect(Players.PlayerAdded, function(player)
		self:_onPlayer(player)
	end)
	for _, player in Players:GetPlayers() do
		self:_onPlayer(player)
	end
end

return FlashlightService
