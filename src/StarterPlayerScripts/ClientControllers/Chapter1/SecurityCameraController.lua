--!strict
--[[
	SecurityCameraController (client: visuals, HUD, debug)

	Per camera (Tags.SecurityCamera, tag pattern so it streams in/out):
	  - turns the Head + Lens locally: the sweep is computed from server time
	    (Shared/SecurityCameras), tracking eases toward the server's AimYaw/AimPitch
	  - the vision cone: a SpotLight plus CONE_RAYS beams from the lens to where
	    the cone's edge meets the room, coloured by state (white sweep, yellow
	    suspicious, red alarm, dark when off)
	  - sounds: a beep that speeds up with Detect, a siren during the alarm
	Bots (Tags.SecurityDrone, small helicopters): client-only rotor blades
	(main + tail) welded to the server's body and spun every frame (RotorSpeed),
	with a faint blur disc.
	Drone shots (SecurityCameraService.Shot): pooled neon tracers (partcache).
	HUD (Fusion, clocked by a Timer): a "spotted" meter while a camera is filling
	on you, and an ALARM banner with a countdown while one is alarmed on you.
	Debug window (F4) "Security cameras": on/off, Force alarm, Recall drones,
	tuning (sent to the server) and gizmos.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local PartCache = require(ReplicatedStorage.Packages.partcache)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.SecurityCameraConfig)
local SecurityCameras = require(ReplicatedStorage.Source.Shared.SecurityCameras)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local CONE_RAYS = 10
local HUD_STEP = 1 / 20
local TRACER_TIME = 0.07
local STATE_COLORS = {
	Sweep = Color3.fromRGB(200, 230, 255),
	Suspicious = Color3.fromRGB(255, 210, 60),
	Alarm = Color3.fromRGB(255, 50, 40),
	Cooldown = Color3.fromRGB(120, 140, 160),
	Off = Color3.fromRGB(40, 40, 40),
}

local Tuning = table.clone(Config)
local TUNING = { -- key, min, max, step
	{ "SweepAngle", 0, 90, 1 },
	{ "SweepPeriod", 1, 30, 0.5 },
	{ "SweepPause", 0, 0.45, 0.01 },
	{ "Pitch", -10, 70, 1 },
	{ "TrackSpeed", 10, 360, 5 },
	{ "ConeAngle", 5, 120, 1 },
	{ "Range", 10, 200, 1 },
	{ "SpotTime", 0.1, 10, 0.1 },
	{ "DecayTime", 0.1, 10, 0.1 },
	{ "AlarmTime", 1, 60, 1 },
	{ "CooldownTime", 0, 30, 0.5 },
	{ "AlertInterval", 0.2, 10, 0.1 },
	{ "DroneSpeed", 2, 80, 1 },
	{ "DroneAccel", 5, 300, 5 },
	{ "DroneHover", 0, 20, 0.5 },
	{ "DroneKeepDistance", 2, 40, 0.5 },
	{ "DroneOrbitSpeed", 0, 180, 1 },
	{ "DroneSeparation", 0, 20, 0.5 },
	{ "DroneSeparationWeight", 0, 5, 0.1 },
	{ "DroneClearance", 0, 8, 0.25 },
	{ "DroneAvoidWeight", 0, 5, 0.1 },
	{ "DroneFeelerLength", 0, 40, 1 },
	{ "DroneArenaMargin", 0, 10, 0.5 },
	{ "DroneStuckTime", 0.2, 5, 0.1 },
	{ "DroneSmoothing", 0.01, 1.5, 0.01 },
	{ "DroneTilt", 0, 45, 1 },
	{ "RotorSpeed", 0, 30, 0.5 },
	{ "DroneFireRange", 5, 150, 1 },
	{ "DroneFireInterval", 0.2, 10, 0.1 },
	{ "DroneBurst", 1, 10, 1 },
	{ "DroneShotGap", 0.02, 1, 0.01 },
	{ "DroneSpread", 0, 20, 0.5 },
	{ "DroneDamage", 0, 100, 1 },
	{ "DroneBulletSpeed", 50, 1000, 10 },
	{ "DroneLoseTime", 0.5, 20, 0.5 },
	{ "DroneSearchRadius", 4, 80, 1 },
	{ "DroneSearchHop", 0.5, 10, 0.1 },
	{ "DroneSearchSpeed", 0.1, 1, 0.05 },
}
local FLAGS = { "Enabled", "AlertBall" }

local DebugDraw = { Enabled = false, Cones = true, Sight = true, Drones = true, Docks = true }
local GIZMO_GROUPS = {
	{ "Cones", "Cone edges + state (white/yellow/red)" },
	{ "Sight", "Sight to you: green seen, grey blocked/out of cone" },
	{ "Drones", "Drone goals (orange), velocity (magenta) + state" },
	{ "Docks", "Drone docks + room arenas (cyan)" },
}

type Rotor = { Main: Weld, Tail: Weld?, Angle: number, Trove: any, Sound: any?, State: string?, Part: BasePart }

type CameraVisual = {
	Model: Model,
	Head: BasePart?,
	Lens: BasePart?,
	Yaw: number,
	Pitch: number,
	Light: SpotLight?,
	Beams: { Beam },
	Ends: { Attachment },
	Servo: any?, -- AudioController loop handles
	Siren: any?,
	State: string?,
	NextBeep: number,
	Trove: any,
}

local function number(instance: Instance, name: string, default: number): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

local SecurityCameraController = Knit.CreateController({ Name = "SecurityCameraController" })

function SecurityCameraController:KnitInit()
	self._trove = Trove.new()
	self._visuals = {} :: { [Model]: CameraVisual }
	self._rotors = {} :: { [BasePart]: Rotor }
	self._clock = Value(Workspace:GetServerTimeNow())
	self._detect = Value(0) -- highest spotted meter on you
	self._alarmUntil = Value(0) -- latest alarm on you (server time), 0 = none
end

---------------------------------------------------------------------------
-- Bot rotors (client cosmetics)
---------------------------------------------------------------------------
local function rotorPart(parent: Instance, name: string, size: Vector3, transparency: number): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = Color3.fromRGB(30, 30, 34)
	p.Material = Enum.Material.SmoothPlastic
	p.Transparency = transparency
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.Parent = parent
	return p
end

-- A hub welded to `base` (Weld C0 spun each frame) carrying `blades` blades.
local function spinner(trove: any, base: BasePart, offset: CFrame, length: number, blades: number): Weld
	local hub = trove:Add(rotorPart(base, "RotorHub", Vector3.new(0.3, 0.2, 0.3), 0))
	hub.CFrame = base.CFrame * offset
	for i = 0, blades - 1 do
		local blade = rotorPart(hub, "Blade", Vector3.new(length, 0.06, 0.32), 0.05)
		blade.CFrame = hub.CFrame * CFrame.Angles(0, i * math.pi / blades, 0)
		local fix = Instance.new("WeldConstraint")
		fix.Part0, fix.Part1 = hub, blade
		fix.Parent = blade
	end
	local weld = trove:Add(Instance.new("Weld"))
	weld.Part0 = base
	weld.Part1 = hub
	weld.C0 = offset
	weld.Parent = hub
	return weld
end

function SecurityCameraController:_onDroneAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._rotors[instance] then
		return
	end
	local mast = instance:FindFirstChild("Mast")
	local tail = instance:FindFirstChild("TailHub")
	if not (mast and mast:IsA("BasePart")) then
		return
	end
	local trove = Trove.new()
	local main = spinner(trove, mast, CFrame.new(0, 0.3, 0), 5.4, 2)
	local disc = trove:Add(rotorPart(mast, "RotorBlur", Vector3.new(0.04, 5.4, 5.4), 0.85))
	disc.Shape = Enum.PartType.Cylinder
	disc.CFrame = mast.CFrame * CFrame.new(0, 0.32, 0) * CFrame.Angles(0, 0, math.pi / 2)
	local fix = Instance.new("WeldConstraint")
	fix.Part0, fix.Part1 = mast, disc
	fix.Parent = disc
	local tailWeld = nil
	if tail and tail:IsA("BasePart") then
		-- Tail rotor spins about the boom's side axis.
		tailWeld = spinner(trove, tail, CFrame.new(0.1, 0, 0) * CFrame.Angles(0, 0, math.pi / 2), 1.1, 2)
	end
	local rotor: Rotor = { Main = main, Tail = tailWeld, Angle = math.random() * math.pi, Trove = trove, Sound = nil, State = nil, Part = instance }
	local hum = self._audio:Loop("Bot.Rotor", instance, 1)
	if hum then
		rotor.Sound = hum
		trove:Add(function()
			hum:Stop()
		end)
	end
	self._audio:Play("Bot.Launch", instance)
	self._rotors[instance] = rotor
end

function SecurityCameraController:_onDroneRemoved(instance: Instance)
	local rotor = self._rotors[instance :: BasePart]
	if rotor then
		self._rotors[instance :: BasePart] = nil
		rotor.Trove:Destroy()
	end
end

function SecurityCameraController:_spinRotors(dt: number)
	local step = Tuning.RotorSpeed * math.pi * 2 * dt
	for _, rotor in self._rotors do
		rotor.Angle = (rotor.Angle + step) % (math.pi * 2)
		rotor.Main.C0 = CFrame.new(0, 0.3, 0) * CFrame.Angles(0, rotor.Angle, 0)
		local tail = rotor.Tail
		if tail then
			tail.C0 = CFrame.new(0.1, 0, 0) * CFrame.Angles(0, 0, math.pi / 2) * CFrame.Angles(0, rotor.Angle * 1.7, 0)
		end
		-- Rotor pitch rises with speed; a chirp on each state change, scan pings while searching.
		local part = rotor.Part
		if rotor.Sound then
			local speed = part.AssemblyLinearVelocity.Magnitude
			rotor.Sound:SetPitch(0.9 + math.clamp(speed / 30, 0, 1) * 0.35)
		end
		local state = part:GetAttribute("DroneState")
		if state ~= rotor.State then
			if rotor.State ~= nil then
				local cue = if state == "Hunt" then "Bot.LockOn" elseif state == "Return" then "Bot.PowerDown" else nil
				if cue then
					self._audio:Play(cue, part)
				end
			end
			rotor.State = if typeof(state) == "string" then state else nil
		end
		if state == "Search" then
			self._audio:Play("Bot.Scan", part) -- its Cooldown spaces the pings
		end
	end
end

---------------------------------------------------------------------------
-- Cameras
---------------------------------------------------------------------------
function SecurityCameraController:_onCameraAdded(instance: Instance)
	if not instance:IsA("Model") or self._visuals[instance] then
		return
	end
	local trove = Trove.new()
	local head = instance:FindFirstChild("Head")
	local lens = instance:FindFirstChild("Lens")
	local visual: CameraVisual = {
		Model = instance,
		Head = if head and head:IsA("BasePart") then head else nil,
		Lens = if lens and lens:IsA("BasePart") then lens else nil,
		Yaw = 0,
		Pitch = number(instance, "Pitch", Tuning.Pitch),
		Light = nil,
		Beams = {},
		Ends = {},
		Servo = nil,
		Siren = nil,
		State = nil,
		NextBeep = 0,
		Trove = trove,
	}
	if visual.Lens then
		local light = trove:Add(Instance.new("SpotLight"))
		light.Face = Enum.NormalId.Front
		light.Shadows = true
		light.Brightness = 1.6
		light.Parent = visual.Lens
		visual.Light = light
		local origin = trove:Add(Instance.new("Attachment"))
		origin.Name = "ConeOrigin"
		origin.Parent = visual.Lens
		-- Beam ends live on one invisible client part (Attachment.WorldPosition is set each frame).
		local holder = trove:Add(Instance.new("Part"))
		holder.Name = "ConeEnds"
		holder.Anchored = true
		holder.CanCollide = false
		holder.CanQuery = false
		holder.CanTouch = false
		holder.Transparency = 1
		holder.Size = Vector3.one
		holder.CFrame = CFrame.identity
		holder.Parent = instance
		for _ = 1, CONE_RAYS do
			local finish = Instance.new("Attachment")
			finish.Parent = holder
			local beam = Instance.new("Beam")
			beam.Attachment0 = origin
			beam.Attachment1 = finish
			beam.FaceCamera = true
			beam.LightEmission = 1
			beam.Width0 = 0.15
			beam.Width1 = 3
			beam.Segments = 1
			beam.Parent = holder
			table.insert(visual.Beams, beam)
			table.insert(visual.Ends, finish)
		end
	end
	if visual.Head then
		local servo = self._audio:Loop("Camera.Servo", visual.Head, 0)
		local siren = self._audio:Loop("Camera.Siren", visual.Head, 0)
		if servo then
			trove:Add(function()
				servo:Stop()
			end)
		end
		if siren then
			trove:Add(function()
				siren:Stop()
			end)
		end
		visual.Servo, visual.Siren = servo, siren
	end
	self._visuals[instance] = visual
end

function SecurityCameraController:_onCameraRemoved(instance: Instance)
	local visual = self._visuals[instance :: Model]
	if visual then
		self._visuals[instance :: Model] = nil
		visual.Trove:Destroy()
	end
end

local function edgeDirections(lens: CFrame, cone: number): { Vector3 }
	local out = {}
	local half = math.rad(cone / 2)
	for i = 1, CONE_RAYS do
		local around = (i - 1) / CONE_RAYS * math.pi * 2
		local dir = (lens * CFrame.Angles(0, 0, around) * CFrame.Angles(half, 0, 0)).LookVector
		table.insert(out, dir)
	end
	return out
end

function SecurityCameraController:_renderCamera(visual: CameraVisual, now: number, dt: number, params: RaycastParams)
	local model = visual.Model
	local pivot = SecurityCameras.Pivot(model)
	if pivot == nil or visual.Head == nil then
		return
	end
	local state = tostring(model:GetAttribute("CameraState") or "Sweep")
	-- Aim: the sweep is exact from server time; tracking eases toward the server's aim.
	local yaw, pitch
	if state == "Off" then
		yaw, pitch = 0, 60
	else
		yaw, pitch = SecurityCameras.Aim(model, now, Tuning)
	end
	if state == "Sweep" then
		visual.Yaw, visual.Pitch = yaw, pitch
	else
		local k = 1 - math.exp(-dt * 10)
		visual.Yaw += (yaw - visual.Yaw) * k
		visual.Pitch += (pitch - visual.Pitch) * k
	end
	local headCFrame = SecurityCameras.HeadCFrame(pivot, visual.Yaw, visual.Pitch)
	visual.Head.CFrame = headCFrame
	local lensOffset = model:GetAttribute("LensOffset")
	local lens = visual.Lens
	if lens and typeof(lensOffset) == "CFrame" then
		lens.CFrame = headCFrame * lensOffset
	end

	-- Cone.
	local color = STATE_COLORS[state] or STATE_COLORS.Sweep
	local on = state ~= "Off" and state ~= "Cooldown"
	local cone = SecurityCameras.Get(model, "ConeAngle", Tuning) :: number
	local range = SecurityCameras.Get(model, "Range", Tuning) :: number
	local light = visual.Light
	if light then
		light.Enabled = state ~= "Off"
		light.Color = color
		light.Angle = cone
		light.Range = math.min(range, 60)
	end
	if lens then
		local from = lens.CFrame
		for i, dir in edgeDirections(from, cone) do
			local hit = Workspace:Raycast(from.Position, dir * range, params)
			visual.Ends[i].WorldPosition = if hit then hit.Position else from.Position + dir * range
			local beam = visual.Beams[i]
			beam.Enabled = on
			beam.Color = ColorSequence.new(color)
			beam.Transparency = NumberSequence.new(if state == "Alarm" then 0.7 else 0.82, 1)
		end
	end

	-- Sounds: servo while it turns, beeps faster as the meter fills, siren in
	-- Alarm, a power-down tone into Cooldown.
	local head = visual.Head
	local tracking = state == "Suspicious" or state == "Alarm"
	if visual.Servo then
		visual.Servo:SetVolume(if state == "Off" or state == "Cooldown" then 0 else (if tracking then 1 else 0.6), 0.25)
		visual.Servo:SetPitch(if tracking then 1.3 else 1)
	end
	if visual.Siren then
		visual.Siren:SetVolume(if state == "Alarm" then 1 else 0, 0.3)
	end
	local clock = time()
	if state == "Suspicious" and head and clock >= visual.NextBeep then
		local detect = number(model, "Detect", 0)
		visual.NextBeep = clock + (0.8 - 0.65 * math.clamp(detect, 0, 1))
		self._audio:Play("Camera.Beep", head, { Pitch = 1 + detect * 0.5 })
	end
	if state ~= visual.State then
		if state == "Cooldown" and visual.State == "Alarm" and head then
			self._audio:Play("Camera.PowerDown", head)
		end
		visual.State = state
	end
end

function SecurityCameraController:_render(dt: number)
	local now = Workspace:GetServerTimeNow()
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	for model in self._visuals do
		table.insert(ignore, model)
	end
	local character = Players.LocalPlayer.Character
	if character then
		table.insert(ignore, character)
	end
	params.FilterDescendantsInstances = ignore
	for _, visual in self._visuals do
		self:_renderCamera(visual, now, dt, params)
	end
	self:_drawGizmos(params)
end

-- Reads the cameras' state for the HUD (Timer tick).
function SecurityCameraController:_updateHud()
	local me = Players.LocalPlayer.UserId
	local detect, alarmUntil = 0, 0
	local watcher: Model? = nil -- the camera these sounds come from
	for model in self._visuals do
		if model:GetAttribute("TargetUserId") == me then
			local state = model:GetAttribute("CameraState")
			if state == "Suspicious" then
				local d = number(model, "Detect", 0)
				if d >= detect then
					watcher = watcher or model
				end
				detect = math.max(detect, d)
			elseif state == "Alarm" then
				alarmUntil = math.max(alarmUntil, number(model, "AlarmUntil", 0))
				watcher = model
			end
		end
	end
	-- The HUD sounds are 3D, from the camera that's watching you.
	local source: Vector3? = if watcher then watcher:GetPivot().Position else nil
	if source and self._alarmAnchor then
		self._alarmAnchor.WorldPosition = source
	end
	local serverNow = Workspace:GetServerTimeNow()
	self._clock:set(serverNow)
	-- HUD sounds: a tick as your meter fills, a sting and an alarm layer while you're the alarm's target.
	local alarmed = alarmUntil > serverNow
	if detect > self._lastDetect + 0.1 then
		self._lastDetect = detect
		self._audio:Play("Ui.MeterTick", source, { Pitch = 1 + detect * 0.5 })
	elseif detect < self._lastDetect then
		self._lastDetect = detect
	end
	if alarmed and not self._wasAlarmed then
		self._audio:Play("Ui.AlarmSting", source)
	end
	self._wasAlarmed = alarmed
	if self._alarmLayer then
		self._alarmLayer:SetVolume(if alarmed then 1 else 0, if alarmed then 0.5 else 2)
	end
	if self._detect:get() ~= detect then
		self._detect:set(detect)
	end
	if self._alarmUntil:get() ~= alarmUntil then
		self._alarmUntil:set(alarmUntil)
	end
end

---------------------------------------------------------------------------
-- HUD (Fusion)
---------------------------------------------------------------------------
function SecurityCameraController:_buildHud()
	local clock, detect, alarmUntil = self._clock, self._detect, self._alarmUntil
	local alarmed = Computed(function()
		return alarmUntil:get() > clock:get()
	end)
	local gui = New("ScreenGui")({
		Name = "SecurityHud",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 6,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui", 10),
		[Children] = {
			New("Frame")({
				Name = "Spotted",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 70),
				Size = UDim2.fromOffset(220, 30),
				BackgroundColor3 = Color3.fromRGB(15, 15, 18),
				BackgroundTransparency = 0.3,
				Visible = Computed(function()
					return detect:get() > 0 and not alarmed:get()
				end),
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(0, 6) }),
					New("Frame")({
						Name = "Fill",
						BackgroundColor3 = STATE_COLORS.Suspicious,
						BorderSizePixel = 0,
						Size = Computed(function()
							return UDim2.fromScale(detect:get(), 1)
						end),
						[Children] = { New("UICorner")({ CornerRadius = UDim.new(0, 6) }) },
					}),
					New("TextLabel")({
						BackgroundTransparency = 1,
						Size = UDim2.fromScale(1, 1),
						Font = Enum.Font.GothamBold,
						TextSize = 16,
						TextColor3 = Color3.new(1, 1, 1),
						TextStrokeTransparency = 0.4,
						Text = "CAMERA",
						ZIndex = 2,
					}),
				},
			}),
			New("TextLabel")({
				Name = "Alarm",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 64),
				Size = UDim2.fromOffset(320, 44),
				BackgroundColor3 = Color3.fromRGB(150, 20, 20),
				BackgroundTransparency = Computed(function()
					return 0.15 + 0.25 * (math.sin(clock:get() * 8) + 1) / 2
				end),
				Font = Enum.Font.GothamBlack,
				TextSize = 24,
				TextColor3 = Color3.new(1, 1, 1),
				Text = Computed(function()
					return string.format("ALARM  ·  %d", math.max(0, math.ceil(alarmUntil:get() - clock:get())))
				end),
				Visible = alarmed,
				[Children] = { New("UICorner")({ CornerRadius = UDim.new(0, 8) }) },
			}),
		},
	})
	self._trove:Add(gui)
end

---------------------------------------------------------------------------
-- Drone shots
---------------------------------------------------------------------------
function SecurityCameraController:_buildTracers()
	local template = Instance.new("Part")
	template.Name = "Tracer"
	template.Anchored = true
	template.CanCollide = false
	template.CanQuery = false
	template.CanTouch = false
	template.CastShadow = false
	template.Material = Enum.Material.Neon
	template.Color = Color3.fromRGB(255, 90, 60)
	template.Size = Vector3.new(0.12, 0.12, 1)
	local folder = self._trove:Add(Instance.new("Folder"))
	folder.Name = "SecurityTracers"
	folder.Parent = Workspace
	self._tracers = PartCache.new(template, 12, folder)
	self._trove:Add(function()
		self._tracers:Dispose()
	end)
end

-- The server's shot starts where the drone is on the server; this client sees
-- the drone a little behind that (replication delay), so the tracer starts at
-- the drone's nose as seen here and ends where the server's shot goes.
function SecurityCameraController:_onShot(drone: unknown, origin: Vector3, direction: Vector3)
	if typeof(origin) ~= "Vector3" or typeof(direction) ~= "Vector3" or direction.Magnitude < 1e-3 then
		return
	end
	local length = Tuning.DroneFireRange * 1.5
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = CollectionService:GetTagged(Tags.SecurityDrone)
	local hit = Workspace:Raycast(origin, direction.Unit * length, params)
	local finish = if hit then hit.Position else origin + direction.Unit * length
	if typeof(drone) == "Instance" and drone:IsA("BasePart") and drone:IsDescendantOf(Workspace) then
		local nose = drone:FindFirstChild("Eye")
		origin = if nose and nose:IsA("BasePart") then nose.Position else drone.Position
	end
	local distance = (finish - origin).Magnitude
	if distance < 0.5 then
		return
	end
	local tracer = self._tracers:GetPart()
	tracer.Size = Vector3.new(0.12, 0.12, math.max(distance, 0.5))
	tracer.CFrame = CFrame.lookAt(origin, finish) * CFrame.new(0, 0, -distance / 2)
	self._trove:AddPromise(Promise.delay(TRACER_TIME):andThen(function()
		self._tracers:ReturnPart(tracer)
	end))
	self._audio:Play("Bot.Shot", origin)
	if hit then
		self._audio:Play("Bot.Impact", finish)
	end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
function SecurityCameraController:_drawGizmos(params: RaycastParams)
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	for model, visual in self._visuals do
		local lens = visual.Lens
		if lens == nil then
			continue
		end
		local state = tostring(model:GetAttribute("CameraState") or "Sweep")
		local cone = SecurityCameras.Get(model, "ConeAngle", Tuning) :: number
		local range = SecurityCameras.Get(model, "Range", Tuning) :: number
		local from = lens.CFrame
		if DebugDraw.Cones then
			Ceive.PushProperty("Color3", STATE_COLORS[state] or STATE_COLORS.Sweep)
			local tips = {}
			for _, dir in edgeDirections(from, cone) do
				table.insert(tips, from.Position + dir * range)
			end
			for i, tip in tips do
				Ceive.Line:Draw(from.Position, tip)
				Ceive.Line:Draw(tip, tips[i % #tips + 1]) -- the rim
			end
			Ceive.Text:Draw(from.Position + Vector3.new(0, 2, 0), string.format("%s  %.0f%%", state, number(model, "Detect", 0) * 100), 14)
		end
		if DebugDraw.Sight and root and root:IsA("BasePart") then
			local inCone = SecurityCameras.InCone(from, root.Position, cone, range)
			local hit = Workspace:Raycast(from.Position, root.Position - from.Position, params)
			Ceive.PushProperty("Color3", if inCone and hit == nil then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(110, 110, 110))
			Ceive.Line:Draw(from.Position, root.Position)
		end
	end
	if DebugDraw.Drones then
		for _, drone in CollectionService:GetTagged(Tags.SecurityDrone) do
			if drone:IsA("BasePart") then
				local goal = drone:GetAttribute("Goal")
				Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 40))
				if typeof(goal) == "Vector3" then
					Ceive.Line:Draw(drone.Position, goal)
					Ceive.Sphere:Draw(goal, 0.6, 8, 8)
				end
				local velocity = drone.AssemblyLinearVelocity
				if velocity.Magnitude > 0.5 then
					Ceive.PushProperty("Color3", Color3.fromRGB(255, 70, 220))
					Ceive.Arrow:Draw(drone.Position, drone.Position + velocity * 0.3, 0.2, 0.5, 8)
				end
				Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 40))
				Ceive.Text:Draw(drone.Position + Vector3.new(0, 2, 0), tostring(drone:GetAttribute("DroneState")), 13)
			end
		end
	end
	if DebugDraw.Docks then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
		for _, dock in CollectionService:GetTagged(Tags.DroneDock) do
			if dock:IsA("BasePart") then
				Ceive.Box:Draw(dock.CFrame, dock.Size, false)
				Ceive.Text:Draw(dock.Position + Vector3.new(0, 2, 0), "Dock " .. tostring(dock:GetAttribute("DockId")), 13)
			end
		end
		for _, arena in CollectionService:GetTagged(Tags.DroneArena) do
			if arena:IsA("BasePart") then
				Ceive.Box:Draw(arena.CFrame, arena.Size, false)
			end
		end
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	local changed = false
	Iris.PushId(key)
	local state = Iris.State(target[key])
	if state:get() ~= target[key] then
		state:set(target[key])
	end
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

function SecurityCameraController:_drawPanel()
	local service = Knit.GetService("SecurityCameraService")
	local enabled = Workspace:GetAttribute("SecurityCamerasEnabled") ~= false
	Iris.SameLine({})
	if Iris.Button({ if enabled then "Disable cameras" else "Enable cameras" }).clicked() then
		service.SetEnabled:Fire(not enabled)
	end
	if Iris.Button({ "Recall drones" }).clicked() then
		service.RecallDrones:Fire()
	end
	Iris.End()
	Iris.Text({ string.format("%d bots out (one per room)", #CollectionService:GetTagged(Tags.SecurityDrone)) })
	for model in self._visuals do
		Iris.PushId(model:GetFullName())
		Iris.SameLine({})
		Iris.Text({ string.format("%s: %s %.0f%%", model.Name, tostring(model:GetAttribute("CameraState")), number(model, "Detect", 0) * 100) })
		if Iris.Button({ "Force alarm (on me)" }).clicked() then
			service.ForceAlarm:Fire(model)
		end
		Iris.End()
		Iris.PopId()
	end

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		checkbox(DebugDraw, g[1], g[2])
	end

	Iris.SeparatorText({ "Tuning (server)" })
	for _, key in FLAGS do
		if checkbox(Tuning, key, key) then
			service.SetTuning:Fire(key, Tuning[key])
		end
	end
	for _, e in TUNING do
		local key = e[1] :: string
		Iris.PushId(key)
		local state = Iris.State(Tuning[key])
		if state:get() ~= Tuning[key] then
			state:set(Tuning[key])
		end
		if Iris.SliderNum({ key, e[4], e[2], e[3] }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
			service.SetTuning:Fire(key, Tuning[key])
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in Config do
			Tuning[key] = value
			if typeof(value) ~= "string" then
				service.SetTuning:Fire(key, value)
			end
		end
	end
end

function SecurityCameraController:KnitStart()
	local trove = self._trove
	local service = Knit.GetService("SecurityCameraService")
	self._audio = Knit.GetController("AudioController")
	self._lastDetect = 0
	self._wasAlarmed = false
	-- The alarm drums play from the alarming camera (the anchor follows it).
	self._alarmAnchor = trove:Add(Instance.new("Attachment"))
	self._alarmAnchor.Name = "AlarmLayerAnchor"
	self._alarmAnchor.Parent = Workspace.Terrain
	self._alarmLayer = self._audio:Loop("Camera.AlarmLayer", self._alarmAnchor, 0, { Min = 30, Max = 160 })
	trove:Add(function()
		if self._alarmLayer then
			self._alarmLayer:Stop()
		end
	end)

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.SecurityCamera), function(instance)
		self:_onCameraAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.SecurityCamera), function(instance)
		self:_onCameraRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.SecurityCamera) do
		self:_onCameraAdded(instance)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.SecurityDrone), function(instance)
		self:_onDroneAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.SecurityDrone), function(instance)
		self:_onDroneRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.SecurityDrone) do
		self:_onDroneAdded(instance)
	end
	trove:Add(function()
		for model in self._visuals do
			self:_onCameraRemoved(model)
		end
		for drone in self._rotors do
			self:_onDroneRemoved(drone)
		end
	end)

	self:_buildHud()
	self:_buildTracers()
	trove:Connect(service.Shot, function(drone: unknown, origin: Vector3, direction: Vector3)
		self:_onShot(drone, origin, direction)
	end)

	-- HUD clock (Fusion values) on a Timer; head turning and cones every frame.
	local hudTimer = trove:Add(Timer.new(HUD_STEP))
	trove:Connect(hudTimer.Tick, function()
		self:_updateHud()
	end)
	hudTimer:StartNow()
	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_render(dt)
		self:_spinRotors(dt)
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Security cameras", function()
		self:_drawPanel()
	end))
end

function SecurityCameraController:Destroy()
	self._trove:Destroy()
end

return SecurityCameraController
