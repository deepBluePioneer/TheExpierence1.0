--!strict
--[[
	HoldController (client): arms that really hold their Tools.

	Every Tool tagged HeldItem that is in a character's hand gets a HeldItem
	(IK on the right arm), your own and everyone else's. Your own hand follows
	your view; others hold theirs level. Poses are in HoldConfig.

	In first person your forearm, hand and Tool are drawn over the world by a
	HeldView (a ViewportFrame), lit by what ViewLight finds where you are.

	Debug window (F4) section "Holding": the poses and the elbow, tried on your
	screen only (copy good values into HoldConfig), and a gizmo of each palm's
	target.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local HoldConfig = require(ReplicatedStorage.Source.Shared.HoldConfig)
local HeldItem = require(script.Parent.Parent.Parent.Components.HeldItem)
local HeldView = require(script.Parent.Parent.Parent.Components.HeldView)
local ViewLight = require(script.Parent.Parent.Parent.Components.ViewLight)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local STEP_NAME = "HoldItems"
local ARM_RADIUS = 6 -- studs round a character that hold it and what it holds (for ViewCull)
local LIGHT_STEP = 0.1 -- seconds between looks at the lamps
local LIGHT_SPEED = 14 -- how quickly the arm takes on new light (a flicker still shows)
local GAMMA = 2.2
local FIRST_PERSON = 1.5 -- studs: the camera is this near its subject

local Tuning = TableUtil.Copy(HoldConfig, true) :: any
local POSE_TUNING = {
	{ "X", -2, 2, 0.05 },
	{ "Y", -2, 1, 0.05 },
	{ "Z", -3, 0, 0.05 },
	{ "Pitch", -90, 90, 1 },
	{ "Yaw", -90, 90, 1 },
	{ "Roll", -90, 90, 1 },
}
local TUNING = {
	{ "ElbowOut", -3, 4, 0.1 },
	{ "ElbowDown", -1, 5, 0.1 },
	{ "Edge", 0.2, 1.5, 0.05 },
	{ "BlendTime", 0, 1, 0.01 },
	{ "LampGain", 0, 10, 0.1 },
	{ "Fill", 0, 1, 0.05 },
	{ "Shine", 0, 1, 0.05 },
	{ "Darkest", 0, 0.5, 0.01 },
	{ "TorchGlow", 0, 1, 0.01 },
}
local DebugDraw = { Targets = false }

local HoldController = Knit.CreateController({ Name = "HoldController" })

function HoldController:KnitInit()
	self._trove = Trove.new()
	self._held = {} :: { [Tool]: HeldItem.HeldItem }
	self._view = nil :: HeldView.HeldView? -- your own, in first person
	self._viewed = nil :: HeldItem.HeldItem? -- what it shows
	self._seen, self._seenFalls = Vector3.zero, -Vector3.yAxis -- the light where you are, at the last look
	self._lit, self._falls = Vector3.zero, -Vector3.yAxis -- the same, smoothed
	self._nudge = CFrame.identity -- how your hand trembles, seen from your eye
	self._opening = nil :: HeldView.Opening?
	self._glow = Vector3.zero -- light that what you hold throws on your arm
end

function HoldController:_closeView()
	if self._view then
		self._view:Destroy()
		self._view, self._viewed = nil, nil
	end
end

function HoldController:_drop(tool: Tool)
	local held = self._held[tool]
	if held then
		self._held[tool] = nil
		if self._viewed == held then
			self:_closeView()
		end
		held:Destroy()
	end
end

-- Your eye, while you look out of your own head; nil while the camera is elsewhere (hiding, a cutscene).
local function ownEye(): CFrame?
	local camera = Workspace.CurrentCamera
	if not camera or camera.CameraType ~= Enum.CameraType.Custom then
		return nil
	end
	local eye = camera.Focus.Position
	return if (camera.CFrame.Position - eye).Magnitude < FIRST_PERSON then camera.CFrame.Rotation + eye else nil
end

function HoldController:_step(dt: number)
	local mine = Players.LocalPlayer.Character
	local eye = ownEye()
	local halfWidth = math.huge
	local camera = Workspace.CurrentCamera
	if camera and camera.ViewportSize.Y > 0 then
		halfWidth = math.tan(math.rad(camera.FieldOfView / 2)) * camera.ViewportSize.X / camera.ViewportSize.Y
	end
	ViewCull.Refresh()
	local far = ViewCull.Tuning.HeldFar
	for _, tool in CollectionService:GetTagged(Tags.HeldItem) do
		local holder = tool.Parent
		local held = self._held[tool]
		if held and held.Character ~= holder then
			self:_drop(tool)
			held = nil
		end
		if not held and tool:IsA("Tool") and holder and holder:IsA("Model") and holder:IsDescendantOf(Workspace) then
			held = HeldItem.new(tool, holder)
			self._held[tool] = held
		end
		if held then
			local own = held.Character == mine
			-- Another player's arm is aimed only while the camera can see them.
			if own or ViewCull.Sees(held.Root.Position, ARM_RADIUS, far) then
				held:Update(dt, Tuning, if own then eye else nil, if own then halfWidth else math.huge)
			end
			if own and camera then
				if self._viewed ~= held then
					self:_closeView()
					self._view, self._viewed = HeldView.new(held), held
				end
				self._view:SetOpening(self._opening, camera.ViewportSize)
				self._view:Update(Tuning, eye, halfWidth, camera.FieldOfView, self._nudge)
				if eye then
					self:_light(dt, tool, eye)
				end
			end
			if DebugDraw.Targets then
				Ceive.PushProperty("Color3", Color3.fromRGB(120, 255, 160))
				Ceive.Sphere:Draw(held.Target.WorldCFrame, 0.15, 8, 360)
			end
		end
	end
end

-- How bright the lamps round you are, for the arm on your screen.
function HoldController:_look()
	local eye = ownEye()
	local mine = Players.LocalPlayer.Character
	if self._view and eye and mine then
		self._seen, self._seenFalls = self._lamps:At(eye.Position, { mine })
	end
end

-- A ViewportFrame doesn't turn light into brightness as the world does (GAMMA), so that is done here.
local function shade(light: Vector3, share: number): Color3
	local function channel(x: number): number
		return math.clamp(math.min(x, 1) ^ (1 / GAMMA) * share, 0, 1)
	end
	return Color3.new(channel(light.X), channel(light.Y), channel(light.Z))
end

function HoldController:_light(dt: number, tool: Tool, eye: CFrame)
	local alpha = 1 - math.exp(-LIGHT_SPEED * dt)
	self._lit = self._lit:Lerp(self._seen, alpha)
	self._falls = self._falls:Lerp(self._seenFalls, alpha)
	local around = Lighting.Ambient
	local light = Vector3.new(around.R, around.G, around.B) + self._lit * Tuning.LampGain
	if tool:GetAttribute("On") == true then
		light += Vector3.one * Tuning.TorchGlow
	end
	light += self._glow
	light = light * 2 ^ Lighting.ExposureCompensation + Vector3.one * Tuning.Darkest
	self._view:SetLight(shade(light, Tuning.Fill), shade(light, Tuning.Shine), self._falls, eye)
end

-- Whoever draws the Tool in your hand: how it trembles (seen from your eye) and the light it throws on your arm.
function HoldController:SetFeel(nudge: CFrame, glow: Vector3)
	self._nudge, self._glow = nudge, glow
end

-- What you see your arm through (HelmetController), or nil: nothing is before it. HeldView has its fields.
function HoldController:SetOpening(opening: HeldView.Opening?)
	self._opening = opening
end

-- Your eye and where the Handle in your hand is drawn, both in the world; nil when you don't look out of your own head.
function HoldController:DrawnHandle(): (CFrame?, CFrame?)
	local eye = ownEye()
	local handle = self._view and self._view:Handle()
	if eye and handle then
		return eye, eye * handle
	end
	return nil, nil
end

function HoldController:_drawPanel()
	for tool, held in self._held do
		Iris.Text({ string.format("%s: %s, palm %.2f studs off its pose", held.Character.Name, tool.Name, held:Miss()) })
	end
	IrisBind.Checkbox(DebugDraw, "Targets", "Palm targets (green)")
	IrisBind.Checkbox(Tuning, "ShowArm", "Show my arm in first person")
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	for name, pose in Tuning.Poses do
		Iris.SeparatorText({ name })
		IrisBind.Push(name)
		for _, e in POSE_TUNING do
			IrisBind.Slider(pose, e[1], e[1], e[2], e[3], e[4])
		end
		IrisBind.Pop()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		Tuning = TableUtil.Copy(HoldConfig, true)
	end
end

function HoldController:KnitStart()
	local trove = self._trove
	self._lamps = trove:Add(ViewLight.new())
	local clock = trove:Add(Timer.new(LIGHT_STEP))
	trove:Connect(clock.Tick, function()
		self:_look()
	end)
	clock:Start()
	-- After the camera and its shakes.
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 3, function(dt: number)
		self:_step(dt)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
		for tool in self._held do
			self:_drop(tool)
		end
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.HeldItem), function(tool)
		self:_drop(tool)
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Holding", function()
		self:_drawPanel()
	end))
end

return HoldController
