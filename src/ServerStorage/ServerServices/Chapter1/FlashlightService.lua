--!strict
--[[
	FlashlightService (server)

	Every character gets a Flashlight Tool when it spawns, built from the
	LevelObjects package Flashlight_Vintage (LevelService:Template): its Handle
	and Lens meshes welded together, and an Attachment "Lamp" (tagged
	Tags.HeadLamp) just past the lens holding three lights from
	FlashlightConfig: the Beam hot spot, the wide Halo and the Spill glow.

	  Click (Tool.Activated)  toggles the tool's On attribute; the lights'
	                          Enabled follows it, so everyone sees it. The tool
	                          is ManualActivationOnly: FlashlightController
	                          activates it only for clicks the art doesn't take,
	                          and the server ignores it while carrying or wiping.
	  Carrying or wiping      while the character's HumanoidRootPart has a
	                          CarryId (carrying art, Simulation/Carry) or a
	                          Restoring easel (wiping, RestorationService), the
	                          tool is put away in the backpack and can't be
	                          taken out; afterwards it goes back to the hand if
	                          it was out before.

	Tool attributes: On (bool), Busy (bool: put away for carrying/wiping).
	Lamp attribute: Rest (CFrame, the lamp's place in the Handle), which
	FlashlightController aims your own lamp from.

	Built on the server so every player sees everyone's light. Others' beams
	point where their torch points; FlashlightController aims your own at the
	middle of your screen.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlashlightConfig = require(ReplicatedStorage.Source.Shared.FlashlightConfig)
local HoldGrip = require(ServerStorage.Source.Components.HoldGrip)

local FlashlightService = Knit.CreateService({ Name = "FlashlightService", Client = {} })

function FlashlightService:KnitInit()
	self._trove = Trove.new()
	self._fitted = setmetatable({}, { __mode = "k" }) :: { [Model]: boolean } -- characters given a flashlight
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

local function setLights(tool: Tool, on: boolean)
	for _, d in tool:GetDescendants() do
		if d:IsA("Light") then
			d.Enabled = on
		end
	end
end

-- A plain torch made of parts, used when the place has no flashlight model:
-- a dark body (Handle, its lens end at -Z) and a glowing Lens disc.
local function plainTorch(): Model
	local model = Instance.new("Model")
	model.Name = FlashlightConfig.Template
	-- The body is a block so its own -Z is the lens end, as _makeTool expects.
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(0.35, 0.35, 1.2)
	handle.Material = Enum.Material.Metal
	handle.Color = Color3.fromRGB(40, 40, 44)
	handle.Parent = model
	-- A glowing disc on the -Z end (a cylinder's flat faces are its X ends).
	local lens = Instance.new("Part")
	lens.Name = "Lens"
	lens.Shape = Enum.PartType.Cylinder
	lens.Size = Vector3.new(0.06, 0.42, 0.42)
	lens.CFrame = handle.CFrame * CFrame.new(0, 0, -0.63) * CFrame.Angles(0, math.rad(90), 0)
	lens.Material = Enum.Material.Neon
	lens.Color = Color3.fromRGB(255, 240, 200)
	lens.Parent = model
	return model
end

-- A Flashlight Tool from the package's Handle and Lens, or a plain torch
-- made of parts when the place has no flashlight model.
function FlashlightService:_makeTool(): Tool?
	local template = self._level:Template("LevelObjects", FlashlightConfig.Template)
	local model = if template then template:Clone() else plainTorch()
	local handle = model:FindFirstChild("Handle", true)
	local lens = model:FindFirstChild("Lens", true)
	if not (handle and handle:IsA("BasePart")) then
		model:Destroy()
		warn("[FlashlightService] the flashlight template has no Handle part")
		return nil
	end
	local tool = Instance.new("Tool")
	tool.Name = FlashlightConfig.ToolName
	tool.ToolTip = "Click to switch it on or off"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	-- Clicks go to the art first: FlashlightController calls Activate only
	-- when a click isn't picking up, throwing or cleaning a painting.
	tool.ManualActivationOnly = true
	tool.Grip = FlashlightConfig.Grip
	for _, part in { handle, lens } do
		if part and part:IsA("BasePart") then
			part.Anchored = false
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false -- never shadows its own beam
			part.Massless = true
			part.Parent = tool
		end
	end
	if lens and lens:IsA("BasePart") then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = lens
		weld.Parent = handle
	end
	model:Destroy() -- Root and the package link stay behind

	-- The lights just past the lens front (the -Z end of the torch).
	local tip = if lens and lens:IsA("BasePart")
		then lens.Position
		else handle.CFrame:PointToWorldSpace(Vector3.new(0, 0, -handle.Size.Z / 2))
	local front = handle.CFrame:PointToObjectSpace(tip) + Vector3.new(0, 0, -FlashlightConfig.LensAhead)
	local lamp = Instance.new("Attachment")
	lamp.Name = "Lamp"
	lamp.CFrame = CFrame.new(front)
	lamp:SetAttribute("Rest", lamp.CFrame)
	lights(lamp)
	lamp.Parent = handle
	CollectionService:AddTag(lamp, Tags.HeadLamp)

	tool:SetAttribute("Hold", "Torch")
	tool:AddTag(Tags.HeldItem)
	tool:SetAttribute("On", FlashlightConfig.StartOn)
	tool:SetAttribute("Busy", false)
	setLights(tool, FlashlightConfig.StartOn)
	return tool
end

-- Hands the character its flashlight and keeps it put away while carrying or wiping.
function FlashlightService:_onCharacter(player: Player, character: Model)
	if self._fitted[character] then
		return
	end
	self._fitted[character] = true
	local trove = Trove.new()
	self._trove:Add(trove)
	trove:Connect(character.AncestryChanged, function()
		if not character:IsDescendantOf(game) then
			trove:Destroy()
		end
	end)
	local humanoid = character:WaitForChild("Humanoid", 10)
	local root = character:WaitForChild("HumanoidRootPart", 10)
	local backpack = player:FindFirstChildOfClass("Backpack")
	if not (humanoid and humanoid:IsA("Humanoid") and root and root:IsA("BasePart") and backpack) then
		return
	end
	local tool = self:_makeTool()
	if tool == nil then
		return
	end
	HoldGrip.Fit(tool, character)
	trove:Add(tool)
	trove:Connect(tool.Activated, function()
		if tool:GetAttribute("Busy") then
			return
		end
		local on = not tool:GetAttribute("On")
		tool:SetAttribute("On", on)
		setLights(tool, on)
	end)
	tool.Parent = backpack
	if FlashlightConfig.StartEquipped then
		humanoid:EquipTool(tool)
	end

	local wasOut = false
	local function busy(): boolean
		local carrying = root:GetAttribute("CarryId")
		local restoring = root:GetAttribute("Restoring")
		return (typeof(carrying) == "string" and carrying ~= "") or (typeof(restoring) == "string" and restoring ~= "")
	end
	local function update()
		local now = busy()
		local was = tool:GetAttribute("Busy") == true
		if now and not was then
			wasOut = tool.Parent == character
			tool:SetAttribute("Busy", true)
			if wasOut then
				humanoid:UnequipTools()
			end
		elseif not now and was then
			tool:SetAttribute("Busy", false)
			if wasOut and tool.Parent == backpack and humanoid.Health > 0 then
				humanoid:EquipTool(tool)
			end
			wasOut = false
		end
	end
	trove:Connect(root:GetAttributeChangedSignal("CarryId"), update)
	trove:Connect(root:GetAttributeChangedSignal("Restoring"), update)
	-- Taken out while busy: straight back into the backpack (deferred: the
	-- equip is still being handled when Parent changes).
	trove:Connect(tool.AncestryChanged, function()
		if tool:GetAttribute("Busy") and tool.Parent == character then
			task.defer(function()
				if tool:GetAttribute("Busy") and tool.Parent == character then
					humanoid:UnequipTools()
				end
			end)
		end
	end)
	update()
end

function FlashlightService:_onPlayer(player: Player)
	self._trove:Connect(player.CharacterAdded, function(character)
		self:_onCharacter(player, character)
	end)
	if player.Character then
		task.spawn(self._onCharacter, self, player, player.Character)
	end
end

function FlashlightService:KnitStart()
	self._level = Knit.GetService("LevelService")
	-- Characters only spawn once the level (and its packages) is ready.
	self._level:OnReady():andThen(function()
		self._trove:Connect(Players.PlayerAdded, function(player)
			self:_onPlayer(player)
		end)
		for _, player in Players:GetPlayers() do
			self:_onPlayer(player)
		end
	end)
end

return FlashlightService
