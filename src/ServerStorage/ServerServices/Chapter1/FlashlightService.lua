--!strict
--[[
	FlashlightService (server)

	Every character gets a chest lamp when it spawns: a small torch clipped to
	the upper right of the chest on a strap (a Model "ChestLamp", welded to the
	torso, non-colliding and massless) and an Attachment "Lamp" (tagged
	Tags.HeadLamp) at its lens holding three lights from FlashlightConfig: the
	Beam hot spot, the wide Halo and the Spill glow. Always on, no battery.

	Built on the server so every player sees everyone's lamp. Others' beams
	point the way their chest faces; FlashlightController aims your own at the
	middle of your screen.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlashlightConfig = require(ReplicatedStorage.Source.Shared.FlashlightConfig)

local BODY = Color3.fromRGB(150, 116, 58) -- brass, readable on dark or light clothes
local TRIM = Color3.fromRGB(34, 32, 30)
local STRAP = Color3.fromRGB(46, 38, 30)

local FlashlightService = Knit.CreateService({ Name = "FlashlightService", Client = {} })

function FlashlightService:KnitInit()
	self._trove = Trove.new()
end

local function trim(part: BasePart)
	part.Anchored = false
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false -- never shadows its own beam
	part.Massless = true
end

local function weld(part: BasePart, to: BasePart)
	local w = Instance.new("WeldConstraint")
	w.Part0 = to
	w.Part1 = part
	w.Parent = part
end

-- The lamp's three lights, in an Attachment at the lens.
local function lights(lamp: Attachment)
	local c = FlashlightConfig
	local beam = Instance.new("SpotLight")
	beam.Name = "Beam"
	beam.Face = Enum.NormalId.Front
	beam.Brightness = c.Brightness
	beam.Range = c.Range
	beam.Angle = c.Angle
	beam.Color = c.Color
	beam.Shadows = c.Shadows
	beam.Parent = lamp

	local halo = Instance.new("SpotLight")
	halo.Name = "Halo"
	halo.Face = Enum.NormalId.Front
	halo.Brightness = c.HaloBrightness
	halo.Range = c.HaloRange
	halo.Angle = c.HaloAngle
	halo.Color = c.Color
	halo.Shadows = c.Shadows
	halo.Parent = lamp

	local spill = Instance.new("PointLight")
	spill.Name = "Spill"
	spill.Brightness = c.SpillBrightness
	spill.Range = c.SpillRange
	spill.Color = c.Color
	spill.Shadows = false
	spill.Parent = lamp
end

local function fit(character: Model, torso: BasePart)
	if character:FindFirstChild("ChestLamp") then
		return
	end
	local c = FlashlightConfig
	local front = torso.Size.Z / 2
	-- Mount point on the chest (torso space), facing forward (-Z).
	local mount = CFrame.new(c.MountRight, c.MountUp, -front - c.MountForward)
	local model = Instance.new("Model")
	model.Name = "ChestLamp"

	-- The torch: a short cylinder along the look direction, a bezel and a lens.
	local body = Instance.new("Part")
	body.Name = "Body"
	body.Shape = Enum.PartType.Cylinder
	body.Size = Vector3.new(0.6, 0.4, 0.4) -- a cylinder's length runs along X
	body.CFrame = torso.CFrame * mount * CFrame.new(0, 0, 0.1) * CFrame.Angles(0, math.rad(90), 0)
	body.Color = BODY
	body.Material = Enum.Material.Metal
	trim(body)
	body.Parent = model

	local bezel = Instance.new("Part")
	bezel.Name = "Bezel"
	bezel.Shape = Enum.PartType.Cylinder
	bezel.Size = Vector3.new(0.12, 0.5, 0.5)
	bezel.CFrame = torso.CFrame * mount * CFrame.new(0, 0, -0.2) * CFrame.Angles(0, math.rad(90), 0)
	bezel.Color = TRIM
	bezel.Material = Enum.Material.DiamondPlate
	trim(bezel)
	bezel.Parent = model

	local lens = Instance.new("Part")
	lens.Name = "Lens"
	lens.Shape = Enum.PartType.Cylinder
	lens.Size = Vector3.new(0.04, 0.4, 0.4)
	lens.CFrame = torso.CFrame * mount * CFrame.new(0, 0, -0.27) * CFrame.Angles(0, math.rad(90), 0)
	lens.Color = c.Color
	lens.Material = Enum.Material.Neon
	trim(lens)
	lens.Parent = model

	-- A strap over the right shoulder holding it on.
	local strap = Instance.new("Part")
	strap.Name = "Strap"
	strap.Size = Vector3.new(0.22, torso.Size.Y * 0.75, torso.Size.Z + 0.06)
	strap.CFrame = torso.CFrame * CFrame.new(c.MountRight, torso.Size.Y * 0.12, 0)
	strap.Color = STRAP
	strap.Material = Enum.Material.Fabric
	trim(strap)
	strap.Parent = model

	for _, part in model:GetChildren() do
		weld(part :: BasePart, torso)
	end
	model.Parent = character

	-- The lights sit just past the lens, on the torso (FlashlightController turns your own).
	local lamp = Instance.new("Attachment")
	lamp.Name = "Lamp"
	lamp.CFrame = mount * CFrame.new(0, 0, -0.3)
	lights(lamp)
	lamp.Parent = torso
	CollectionService:AddTag(lamp, Tags.HeadLamp)
end

function FlashlightService:_onCharacter(character: Model)
	local function try(): boolean
		local torso = character:FindFirstChild("UpperTorso") or character:FindFirstChild("Torso")
		if torso and torso:IsA("BasePart") then
			fit(character, torso)
			return true
		end
		return false
	end
	if try() then
		return
	end
	-- The torso arrives with the rest of the rig: fit it when it does.
	local connection: RBXScriptConnection
	connection = character.ChildAdded:Connect(function()
		if try() then
			connection:Disconnect()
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
