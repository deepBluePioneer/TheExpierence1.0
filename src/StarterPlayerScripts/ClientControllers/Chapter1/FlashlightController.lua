--!strict
--[[
	FlashlightController (client)

	Aims your own chest lamp (FlashlightService's "Lamp" attachment on your
	torso, tagged HeadLamp) at whatever is under the middle of your screen,
	smoothed by AimSpeed, so the hot spot lands where you look even though the
	lamp sits below and beside your eyes. Other players' lamps point the way
	their chest faces (the aim is local and isn't sent anywhere).

	Roblox lights stop at 60 studs, so your own lamp also has a Reach light
	(client only, in Workspace.Terrain): a SpotLight held ReachBack studs short
	of wherever the beam lands, out to Reach studs, aimed along the beam. It
	fades in once the beam lands beyond ReachFrom, so up close nothing changes
	and far walls get a pool of light.

	The artwork you're carrying hangs between the lamp and the room, so on your
	screen it casts no shadows while you hold it (CastShadow off, put back when
	you let go). Everyone else still sees its shadow.

	Debug window section "Flashlight": light sliders (local preview: they change
	your own lamp only; copy good values into FlashlightConfig) and gizmos for
	every lamp's aim.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlashlightConfig = require(ReplicatedStorage.Source.Shared.FlashlightConfig)

local Tuning = table.clone(FlashlightConfig) :: { [string]: any }
local TUNING = {
	{ "Brightness", 0, 10, 0.05 },
	{ "Range", 4, 60, 1 }, -- SpotLight range tops out at 60
	{ "Angle", 5, 90, 1 },
	{ "HaloBrightness", 0, 5, 0.05 },
	{ "HaloRange", 4, 60, 1 },
	{ "HaloAngle", 20, 150, 1 },
	{ "SpillBrightness", 0, 3, 0.05 },
	{ "SpillRange", 1, 20, 0.5 },
	{ "Reach", 60, 300, 5 },
	{ "ReachBrightness", 0, 15, 0.1 },
	{ "ReachAngle", 10, 120, 1 },
	{ "ReachBack", 4, 40, 1 },
	{ "ReachFrom", 10, 60, 1 },
	{ "ReachFull", 10, 80, 1 },
	{ "AimSpeed", 1, 60, 1 },
	{ "AimMinDistance", 1, 20, 0.5 },
}
local DebugDraw = { Enabled = false, Aim = true, Reach = true }

local FlashlightController = Knit.CreateController({ Name = "FlashlightController" })

function FlashlightController:KnitInit()
	self._trove = Trove.new()
	self._lamps = {} :: { [Attachment]: boolean }
	self._held = {} :: { [BasePart]: boolean } -- carried parts with their shadows off
	self._aimAt = nil :: Vector3?
	self._hitDistance = 0
	self._reach = nil :: Attachment?
	self._reachLight = nil :: SpotLight?
	self._ray = RaycastParams.new()
	self._ray.FilterType = Enum.RaycastFilterType.Exclude
end

function FlashlightController:_own(): (Attachment?, BasePart?)
	local character = Players.LocalPlayer.Character
	for lamp in self._lamps do
		local torso = lamp.Parent
		if torso and torso:IsA("BasePart") and character and torso.Parent == character then
			return lamp, torso
		end
	end
	return nil, nil
end

-- The lamp's resting place on the torso (FlashlightService's mount, past the lens).
local function rest(torso: BasePart): CFrame
	local c = FlashlightConfig
	return CFrame.new(c.MountRight, c.MountUp, -torso.Size.Z / 2 - c.MountForward - 0.3)
end

function FlashlightController:_aim(dt: number)
	local lamp, torso = self:_own()
	local camera = Workspace.CurrentCamera
	-- The trailer camera flies far from you: no reach light chasing its aim.
	local recording = Players.LocalPlayer:GetAttribute("TrailerRecording") == true
	if recording or not (lamp and torso and camera) then
		self._aimAt = nil
		if self._reachLight then
			self._reachLight.Enabled = false
		end
		return
	end
	-- The point under the middle of the screen (past you and what you carry).
	local ignore: { Instance } = { torso.Parent :: Instance }
	for part in self._held do
		table.insert(ignore, part)
	end
	self._ray.FilterDescendantsInstances = ignore
	local from = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local hit = Workspace:Raycast(from, look * Tuning.Reach, self._ray)
	-- Aim the lamp itself within its own range; the Reach light covers beyond.
	local landed = if hit then hit.Distance else Tuning.Reach
	local distance = math.max(math.min(landed, Tuning.Range), Tuning.AimMinDistance)
	local target = from + look * distance
	self._aimAt = from + look * landed
	self._hitDistance = if hit then hit.Distance else 0

	local origin = (torso.CFrame * rest(torso)).Position
	local want = torso.CFrame:ToObjectSpace(CFrame.lookAt(origin, target))
	local alpha = 1 - math.exp(-Tuning.AimSpeed * dt)
	lamp.CFrame = lamp.CFrame:Lerp(want, alpha)
	self:_placeReach(origin, hit, alpha)
end

-- The far light: just short of where the beam lands, aimed along it.
function FlashlightController:_placeReach(origin: Vector3, hit: RaycastResult?, alpha: number)
	if not self._reach then
		local attachment = Instance.new("Attachment")
		attachment.Name = "FlashlightReach"
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Shadows = false
		light.Brightness = 0
		light.Color = FlashlightConfig.Color
		light.Parent = attachment
		attachment.Parent = Workspace.Terrain
		self._trove:Add(attachment)
		self._reach, self._reachLight = attachment, light
	end
	local attachment, light = self._reach :: Attachment, self._reachLight :: SpotLight
	local strength = 0
	if hit then
		local span = math.max(Tuning.ReachFull - Tuning.ReachFrom, 0.01)
		strength = math.clamp((hit.Distance - Tuning.ReachFrom) / span, 0, 1)
	end
	light.Enabled = strength > 0.01
	if not light.Enabled or not hit then
		light.Brightness = 0 -- so it jumps into place when it next lights
		return
	end
	local along = (hit.Position - origin).Unit
	local at = hit.Position - along * Tuning.ReachBack
	local want = CFrame.lookAt(at, hit.Position)
	-- Jump when it first lights; glide after, so it doesn't swim on every frame.
	attachment.WorldCFrame = if light.Brightness <= 0.01 then want else attachment.WorldCFrame:Lerp(want, alpha)
	light.Brightness = Tuning.ReachBrightness * strength
	light.Range = math.min(Tuning.ReachBack + 24, 60)
	light.Angle = Tuning.ReachAngle
end

function FlashlightController:_applyTuning()
	local lamp = self:_own()
	if not lamp then
		return
	end
	local function set(name: string, prefix: string)
		local light = lamp:FindFirstChild(name)
		if light and light:IsA("Light") then
			light.Brightness = Tuning[prefix .. "Brightness"]
			light.Range = Tuning[prefix .. "Range"]
			if light:IsA("SpotLight") then
				light.Angle = Tuning[prefix .. "Angle"]
			end
		end
	end
	set("Beam", "")
	set("Halo", "Halo")
	set("Spill", "Spill")
end

-- Shadows off on the piece you carry; back on when you let go.
function FlashlightController:_watchCarry(root: Instance)
	if not root:IsA("BasePart") then
		return
	end
	local me = Players.LocalPlayer.UserId
	local function parts(): { BasePart }
		local list = {}
		local id = root:GetAttribute("CarryId")
		local model = root:FindFirstAncestorWhichIsA("Model") or root
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("CarryId") == id then
				table.insert(list, d)
			end
		end
		table.insert(list, root)
		return list
	end
	local function update()
		local mine = root:GetAttribute("CarriedBy") == me
		for _, part in parts() do
			if mine and not self._held[part] and part.CastShadow then
				self._held[part] = true
				part.CastShadow = false
			elseif not mine and self._held[part] then
				self._held[part] = nil
				part.CastShadow = true
			end
		end
	end
	self._trove:Connect(root:GetAttributeChangedSignal("CarriedBy"), update)
	if root:GetAttribute("CarriedBy") == me then
		update()
	end
end

function FlashlightController:_drawGizmos()
	if not (DebugDraw.Enabled and DebugDraw.Aim) then
		return
	end
	Ceive.PushProperty("Color3", Color3.fromRGB(255, 230, 120))
	for lamp in self._lamps do
		if lamp.Parent then
			local cf = lamp.WorldCFrame
			Ceive.Sphere:Draw(cf, 0.2, 8, 360)
			Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * math.min(Tuning.Range, 20))
		end
	end
	if self._aimAt then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 120, 60))
		Ceive.Sphere:Draw(CFrame.new(self._aimAt), 0.35, 8, 360)
	end
	local reach = self._reach
	if DebugDraw.Reach and reach and self._reachLight and self._reachLight.Enabled then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 220, 255))
		local cf = reach.WorldCFrame
		Ceive.Sphere:Draw(cf, 0.5, 8, 360)
		Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * Tuning.ReachBack)
	end
end

function FlashlightController:_drawPanel()
	local count, held = 0, 0
	for _ in self._lamps do
		count += 1
	end
	for _ in self._held do
		held += 1
	end
	Iris.Text({ string.format("%d lamps; yours %s; %d carried parts without shadows", count, if self:_own() then "fitted" else "missing", held) })
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Aim", "Lamp aim (yellow), aim point (orange)")
	IrisBind.Checkbox(DebugDraw, "Reach", "Reach light (cyan)")
	Iris.Text({ string.format("beam lands %.0f studs away; reach light %s", self._hitDistance, if self._reachLight and self._reachLight.Enabled then string.format("%.1f", self._reachLight.Brightness) else "off") })
	Iris.SeparatorText({ "Your lamp (local preview)" })
	local changed = false
	for _, e in TUNING do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			changed = true
		end
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in FlashlightConfig do
			Tuning[k] = v
		end
		changed = true
	end
	if changed then
		self:_applyTuning()
	end
end

function FlashlightController:KnitStart()
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.HeadLamp), function(instance)
		if instance:IsA("Attachment") then
			self._lamps[instance] = true
		end
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.HeadLamp), function(instance)
		self._lamps[instance :: Attachment] = nil
	end)
	for _, instance in CollectionService:GetTagged(Tags.HeadLamp) do
		if instance:IsA("Attachment") then
			self._lamps[instance] = true
		end
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Carryable), function(root)
		self:_watchCarry(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Carryable) do
		self:_watchCarry(root)
	end
	trove:Add(function()
		for part in self._held do
			part.CastShadow = true
		end
		table.clear(self._held)
	end)

	trove:Connect(RunService.RenderStepped, function(dt)
		self:_aim(dt)
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Flashlight", function()
		self:_drawPanel()
	end))
end

return FlashlightController
