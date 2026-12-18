--!strict
--[[
	FlashlightController (client)

	Aims your own head lamp (FlashlightService's HeadLamp attachment on your
	Head) where your camera looks, smoothed by AimSpeed, so the beam goes where
	you look in first and third person. Other players' lamps point the way
	their heads face (the aim is local and isn't sent anywhere). Your own
	lamp's spill light is turned off on your screen: it sits right in front
	of the camera in first person and blows the view out. Others still see
	the spill on you.

	Debug window section "Flashlight": beam sliders (local preview: they
	change your own lamp only; copy good values into FlashlightConfig) and
	gizmos for every head lamp's beam.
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

local Tuning = table.clone(FlashlightConfig)
local TUNING = {
	{ "Brightness", 0, 10, 0.05 },
	{ "Range", 4, 60, 1 }, -- SpotLight range tops out at 60
	{ "Angle", 10, 120, 1 },
	{ "Forward", 0, 2, 0.05 },
	{ "Up", -1, 1, 0.05 },
	{ "AimSpeed", 1, 60, 1 },
}
local DebugDraw = { Enabled = false, Beams = true }

local FlashlightController = Knit.CreateController({ Name = "FlashlightController" })

function FlashlightController:KnitInit()
	self._trove = Trove.new()
	self._lamps = {} :: { [Attachment]: boolean }
end

function FlashlightController:_own(): (Attachment?, BasePart?)
	for lamp in self._lamps do
		local head = lamp.Parent
		local character = head and head.Parent
		if head and head:IsA("BasePart") and character and Players:GetPlayerFromCharacter(character) == Players.LocalPlayer then
			return lamp, head
		end
	end
	return nil, nil
end

function FlashlightController:_aim(dt: number)
	local lamp, head = self:_own()
	local camera = Workspace.CurrentCamera
	if not (lamp and head and camera) then
		return
	end
	local spill = lamp:FindFirstChild("Spill")
	if spill and spill:IsA("Light") and spill.Enabled then
		spill.Enabled = false
	end
	local origin = head.CFrame * CFrame.new(0, Tuning.Up, -Tuning.Forward)
	local look = camera.CFrame.LookVector
	local want = head.CFrame:ToObjectSpace(CFrame.lookAt(origin.Position, origin.Position + look))
	local alpha = 1 - math.exp(-Tuning.AimSpeed * dt)
	lamp.CFrame = lamp.CFrame:Lerp(want, alpha)
end

function FlashlightController:_applyTuning()
	local lamp = self:_own()
	if not lamp then
		return
	end
	local beam = lamp:FindFirstChild("Beam")
	if beam and beam:IsA("SpotLight") then
		beam.Brightness = Tuning.Brightness
		beam.Range = Tuning.Range
		beam.Angle = Tuning.Angle
	end
end

function FlashlightController:_drawGizmos()
	if not (DebugDraw.Enabled and DebugDraw.Beams) then
		return
	end
	Ceive.PushProperty("Color3", Color3.fromRGB(255, 230, 120))
	for lamp in self._lamps do
		if lamp.Parent then
			local cf = lamp.WorldCFrame
			Ceive.Sphere:Draw(cf, 0.25, 8, 360)
			Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * math.min(Tuning.Range, 20))
		end
	end
end

function FlashlightController:_drawPanel()
	local count = 0
	for _ in self._lamps do
		count += 1
	end
	Iris.Text({ string.format("%d head lamps; yours %s", count, if self:_own() then "fitted" else "missing") })
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Beams", "Beam direction (yellow)")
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

	trove:Connect(RunService.RenderStepped, function(dt)
		self:_aim(dt)
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Flashlight", function()
		self:_drawPanel()
	end))
end

return FlashlightController
