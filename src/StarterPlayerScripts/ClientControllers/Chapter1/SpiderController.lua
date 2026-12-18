--!strict
--[[
	SpiderController (client)

	Draws every wandering spider: a SpiderBody (the rigged model and its IK
	legs) for each root part tagged Spider, created and destroyed with the tag
	(so streaming in and out just works). Sounds come from the spider itself:
	Spider.Skitter loops on its body while it walks, Spider.Step plays where
	each foot lands (both silent until a sound is found).

	Debug window section "Spider": leg and body tuning (applies live), the
	server's wander tuning (sent to SpiderService), Respawn and Rebuild, and
	gizmo groups.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local SpiderConfig = require(ReplicatedStorage.Source.Shared.SpiderConfig)
local SpiderScale = require(ReplicatedStorage.Source.Shared.SpiderScale)
local SpiderBody = require((script:FindFirstAncestor("ClientControllers") :: Instance).Parent.Components.SpiderBody)

local Tuning = table.clone(SpiderConfig) :: { [string]: any }
local DebugDraw = { Enabled = false, Normal = true, Feelers = true, Targets = true, Feet = true, Chains = false }

-- key, min, max, step
local SERVER_TUNING = {
	{ "Speed", 0, 20, 0.1 },
	{ "TurnRate", 0, 5, 0.05 },
	{ "WanderChange", 0.2, 5, 0.1 },
	{ "PauseChance", 0, 1, 0.01 },
	{ "PauseTime", 0, 6, 0.1 },
	{ "Count", 0, 40, 1 }, -- (Respawn to apply)
	{ "MinScale", 0.15, 2, 0.05 }, -- (Respawn to apply)
	{ "MaxScale", 0.15, 2, 0.05 }, -- (Respawn to apply)
	{ "ClimbChance", 0, 1, 0.05 },
	{ "BodyHeight", 0.3, 3, 0.05 },
	{ "SnapDistance", 0.2, 5, 0.1 },
	{ "ProbeAhead", 0.2, 5, 0.1 },
	{ "ZoneMargin", 0, 10, 0.5 },
}
local CLIENT_TUNING = {
	{ "HipInset", 0, 0.95, 0.01 },
	{ "JointGap", 0, 0.6, 0.01 },
	{ "StanceReach", 0.3, 1, 0.01 },
	{ "LegSplay", 0, 80, 1 },
	{ "StepDistance", 0.2, 4, 0.05 },
	{ "StepTime", 0.05, 0.6, 0.01 },
	{ "StepHeight", 0, 2, 0.05 },
	{ "CoxaLift", -20, 80, 1 },
	{ "TarsusAngle", -30, 70, 1 },
	{ "BodySmoothing", 1, 40, 0.5 },
	{ "BobAmount", 0, 0.5, 0.01 },
	{ "TiltFollow", 0, 1, 0.05 },
	{ "LegLodDistance", 20, 300, 5 },
}
local GIZMO_GROUPS = {
	{ "Normal", "Surface normal and heading (green / blue)" },
	{ "Feelers", "Feeler rays the server uses (yellow)" },
	{ "Targets", "Leg footholds (white)" },
	{ "Feet", "Feet: planted red, stepping orange" },
	{ "Chains", "IK chains (cyan)" },
}

local STEP_HEARING = 20 -- studs; matches Spider.Step's Max distance in SoundConfig

local SpiderController = Knit.CreateController({ Name = "SpiderController" })

type Record = { Body: SpiderBody.SpiderBody, Skitter: any?, Settings: { [string]: any }, Pending: number, Frame: number }

function SpiderController:KnitInit()
	self._trove = Trove.new()
	self._spiders = {} :: { [BasePart]: Record }
end

function SpiderController:_add(root: Instance)
	if not root:IsA("BasePart") or self._spiders[root] then
		return
	end
	local audio = self._audio
	local scale = root:GetAttribute("Scale")
	local size = if type(scale) == "number" and scale > 0 then scale else 1
	local settings = SpiderScale.view(Tuning, size)
	local body = SpiderBody.new(root, settings, function(at: Vector3)
		-- Out of earshot: skip, so far spiders don't take the step voices
		-- (MaxVoices) from the ones near you.
		local camera = Workspace.CurrentCamera
		if camera and (camera.CFrame.Position - at).Magnitude > STEP_HEARING then
			return
		end
		-- Big spiders thud lower and louder, small ones tick higher and softer.
		audio:Play("Spider.Step", at, { Volume = math.clamp(size, 0.3, 1.3), Pitch = math.clamp(size ^ -0.5, 0.8, 1.6) })
	end)
	local record: Record = { Body = body, Skitter = nil, Settings = settings, Pending = 0, Frame = 0 }
	local mesh = body.Model and body.Model:FindFirstChildWhichIsA("MeshPart", true)
	if mesh and audio:Has("Spider.Skitter") then
		record.Skitter = audio:Loop("Spider.Skitter", mesh, 0)
		record.Skitter:SetPitch(math.clamp(size ^ -0.4, 0.8, 1.5))
	end
	self._spiders[root] = record
end

function SpiderController:_remove(root: Instance)
	local record = self._spiders[root :: BasePart]
	if record then
		self._spiders[root :: BasePart] = nil
		if record.Skitter then
			record.Skitter:Stop(0.3)
		end
		record.Body:Destroy()
	end
end

function SpiderController:_rebuild()
	local roots = {}
	for root in self._spiders do
		table.insert(roots, root)
	end
	for _, root in roots do
		self:_remove(root)
		self:_add(root)
	end
end

function SpiderController:_update(dt: number)
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	for root, record in self._spiders do
		-- Far spiders update every 4th frame (with the time they missed).
		record.Pending += dt
		record.Frame += 1
		local far = (root.Position - eye).Magnitude > Tuning.LegLodDistance
		if not far or record.Frame % 4 == 0 then
			record.Body:Update(math.min(record.Pending, 0.15))
			record.Pending = 0
		end
		if record.Skitter then
			local walking = (root:GetAttribute("Speed") or 0) :: number > 0
			record.Skitter:SetVolume(if walking then math.clamp(record.Settings.Scale, 0.3, 1.3) else 0, 0.25)
		end
	end
end

---------------------------------------------------------------------------
-- Gizmos
---------------------------------------------------------------------------
function SpiderController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	for root, record in self._spiders do
		local cf = root.CFrame
		local up, forward = cf.UpVector, cf.LookVector
		if DebugDraw.Normal then
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 230, 120))
			Ceive.Ray:Draw(cf.Position, cf.Position + up * 2.5)
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 140, 255))
			Ceive.Ray:Draw(cf.Position, cf.Position + forward * 2.5)
		end
		if DebugDraw.Feelers then
			-- The same rays SpiderCrawler casts (ahead, below the next spot).
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
			local s = record.Settings
			Ceive.Ray:Draw(cf.Position, cf.Position + forward * s.ProbeAhead)
			local next = cf.Position + forward * 0.5
			Ceive.Ray:Draw(next + up * s.BodyHeight * 0.5, next - up * (s.BodyHeight + s.SnapDistance))
		end
		for _, leg in record.Body.Legs do
			if DebugDraw.Targets then
				Ceive.PushProperty("Color3", Color3.new(1, 1, 1))
				Ceive.Sphere:Draw(CFrame.new(leg.Target), 0.12, 6, 360)
			end
			if DebugDraw.Feet then
				Ceive.PushProperty("Color3", if leg.Stepping then Color3.fromRGB(255, 160, 40) else Color3.fromRGB(240, 60, 60))
				Ceive.Sphere:Draw(CFrame.new(leg.Foot), 0.18, 8, 360)
			end
			if DebugDraw.Chains then
				Ceive.PushProperty("Color3", Color3.fromRGB(60, 230, 255))
				for i = 1, #leg.Joints - 1 do
					Ceive.Ray:Draw(leg.Joints[i], leg.Joints[i + 1])
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Debug window section
---------------------------------------------------------------------------
function SpiderController:_drawPanel()
	local service = self._service
	local count, walking, paused = 0, 0, 0
	for root in self._spiders do
		count += 1
		if root:GetAttribute("Paused") == true then
			paused += 1
		elseif ((root:GetAttribute("Speed") or 0) :: number) > 0 then
			walking += 1
		end
	end
	Iris.Text({ string.format("%d spider(s) drawn: %d walking, %d pausing", count, walking, paused) })
	Iris.SameLine()
	if Iris.Button({ "Respawn" }).clicked() then
		service.Respawn:Fire()
	end
	if Iris.Button({ "Rebuild visuals" }).clicked() then
		self:_rebuild()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in SpiderConfig do
			Tuning[key] = value
		end
		for _, e in SERVER_TUNING do
			service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	Iris.End()

	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end

	Iris.SeparatorText({ "Wandering (server)" })
	for _, e in SERVER_TUNING do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	Iris.SeparatorText({ "Legs and body (client)" })
	for _, e in CLIENT_TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
end

function SpiderController:KnitStart()
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("SpiderService")
	local trove = self._trove

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Spider), function(root)
		self:_add(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Spider), function(root)
		self:_remove(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Spider) do
		self:_add(root)
	end
	trove:Add(function()
		for root in self._spiders do
			self:_remove(root)
		end
	end)

	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_update(math.min(dt, 0.1))
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Spider", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute SpiderDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("SpiderDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("SpiderDebug"), fromAttribute)
	fromAttribute()
end

return SpiderController
