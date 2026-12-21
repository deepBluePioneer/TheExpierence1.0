--!strict
--[[
	ElevatorController (client): makes the start elevator feel like it moves.

	The cab never moves. GameFlowService publishes the round's step on
	Workspace (FlowState, FlowStateAt, FlowRideTime, ...); during "Ride" every
	client, in sync from server time:
	  - scrolls the fake shaft's light bars and floor beam (Tags.ShaftLight)
	    down past the cab window, speeding up, cruising, then slowing
	  - counts the floors up on the display above the doors
	    (Tags.ElevatorDisplay; a Fusion SurfaceGui)
	  - rumbles the camera (Shake), with a bump as it starts and stops
	  - hums (Elevator.Hum, pitch and volume follow the speed), clunks at the
	    start and stop (Elevator.Jolt), dings on arrival (Elevator.Ding)
	  - stutters the cab light once (Tags.ElevatorLight) at FlickerAt
	The doors are ordinary doors (DoorController plays their sound). The lever
	that ends the night (Tags.LeaveLever) is a LeaveLever component: its sign,
	lamp and swing, and Elevator.Lever as it's pulled.

	Debug window (F4) section "Game flow": the step and time left, Skip to
	doors open / Restart ride / Wake monster now, server and client tuning,
	gizmos of the cab zone, the shaft-light loop and the lever's reach.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Shake = require(ReplicatedStorage.Packages.Shake)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.GameFlowConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local LeaveLever = require(script.Parent.Parent.Parent.Components.LeaveLever)

local New, Children, Value = Fusion.New, Fusion.Children, Fusion.Value

local Tuning = table.clone(Config) :: { [string]: any }
local DebugDraw = { Zone = false, Shaft = false, Lever = false }

local FLICKER_TIME = 0.6 -- seconds the cab light stutters
local FLICKER_STEP = 0.07

type ShaftPart = { Part: BasePart, Base: CFrame, Span: number, Bottom: number }
type Lamp = { Part: BasePart, Light: PointLight?, Color: Color3, Material: Enum.Material }

local ElevatorController = Knit.CreateController({ Name = "ElevatorController" })

function ElevatorController:KnitInit()
	self._trove = Trove.new()
	self._shaft = {} :: { [BasePart]: ShaftPart }
	self._lamps = {} :: { [BasePart]: Lamp }
	self._cabs = {} :: { [BasePart]: any } -- Elevator box -> zone
	self._levers = {} :: { [BasePart]: any } -- housing -> LeaveLever
	self._displays = {} :: { [BasePart]: any } -- display part -> trove
	self._state = nil :: string?
	self._travel = 0 -- studs the shaft lights have moved this ride
	self._flickerAt = nil :: number?
	self._flickered = false
	self._hum = nil :: any
	self._speed = 0
	self._floor = Value(Config.Floors[1])
	self._status = Value("")
end

---------------------------------------------------------------------------
-- Ride maths (pure; from server time, so every client agrees)
---------------------------------------------------------------------------
local function smoothstep(x: number): number
	x = math.clamp(x, 0, 1)
	return x * x * (3 - 2 * x)
end

-- Integral of smoothstep from 0 to x.
local function rampArea(x: number): number
	x = math.clamp(x, 0, 1)
	return x ^ 3 - x ^ 4 / 2
end

-- Speed (0..1) at ride progress p.
local function speedAt(p: number): number
	local a, d = math.max(Tuning.AccelPart, 1e-3), math.max(Tuning.DecelPart, 1e-3)
	if p <= 0 or p >= 1 then
		return 0
	elseif p < a then
		return smoothstep(p / a)
	elseif p > 1 - d then
		return smoothstep((1 - p) / d)
	end
	return 1
end

-- Share of the distance covered at ride progress p (0..1).
local function distanceAt(p: number): number
	local a, d = math.max(Tuning.AccelPart, 1e-3), math.max(Tuning.DecelPart, 1e-3)
	p = math.clamp(p, 0, 1)
	local total = 0.5 * a + math.max(1 - a - d, 0) + 0.5 * d
	local covered
	if p < a then
		covered = a * rampArea(p / a)
	elseif p <= 1 - d then
		covered = 0.5 * a + (p - a)
	else
		covered = 0.5 * a + math.max(1 - a - d, 0) + d * (0.5 - rampArea((1 - p) / d))
	end
	return covered / total
end

local function floorAt(share: number): string
	local floors = Tuning.Floors
	local index = math.clamp(math.floor(share * (#floors - 1) + 0.5) + 1, 1, #floors)
	return floors[index]
end

---------------------------------------------------------------------------
-- Tagged parts
---------------------------------------------------------------------------
function ElevatorController:_watchTag(tag: string, added: (BasePart) -> (), removed: (BasePart) -> ())
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(tag), function(instance)
		if instance:IsA("BasePart") then
			added(instance)
		end
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(tag), function(instance)
		if instance:IsA("BasePart") then
			removed(instance)
		end
	end)
	for _, instance in CollectionService:GetTagged(tag) do
		if instance:IsA("BasePart") then
			added(instance)
		end
	end
end

function ElevatorController:_addDisplay(part: BasePart)
	if self._displays[part] then
		return
	end
	local trove = Trove.new()
	self._displays[part] = trove
	local faceName = tostring(part:GetAttribute("Face") or "Front")
	local ok, face = pcall(function()
		return (Enum.NormalId :: any)[faceName]
	end)
	trove:Add(New("SurfaceGui")({
		Name = "ElevatorDisplay",
		Adornee = part,
		Face = if ok and face then face else Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = 60,
		LightInfluence = 0,
		ResetOnSpawn = false,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			New("Frame")({
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.fromRGB(8, 6, 6),
				BorderSizePixel = 0,
				[Children] = {
					New("TextLabel")({
						Size = UDim2.fromScale(1, 0.68),
						BackgroundTransparency = 1,
						Font = Enum.Font.Arcade,
						TextScaled = true,
						TextColor3 = Color3.fromRGB(255, 150, 40),
						Text = self._floor,
					}),
					New("TextLabel")({
						Position = UDim2.fromScale(0, 0.68),
						Size = UDim2.fromScale(1, 0.3),
						BackgroundTransparency = 1,
						Font = Enum.Font.Code,
						TextScaled = true,
						TextColor3 = Color3.fromRGB(200, 120, 40),
						Text = self._status,
					}),
				},
			}),
		},
	}))
end

function ElevatorController:_removeDisplay(part: BasePart)
	local trove = self._displays[part]
	if trove then
		self._displays[part] = nil
		trove:Destroy()
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
local function flowNumber(name: string): number?
	local v = Workspace:GetAttribute(name)
	return if typeof(v) == "number" then v else nil
end

function ElevatorController:_cabPart(): BasePart?
	return next(self._cabs)
end

function ElevatorController:_inCab(): boolean
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local point = if root and root:IsA("BasePart") then root.Position elseif camera then camera.CFrame.Position else nil
	if point == nil then
		return false
	end
	for _, zone in self._cabs do
		if zone:findPoint(point) == true then
			return true
		end
	end
	return false
end

function ElevatorController:_jolt()
	local camera = Workspace.CurrentCamera
	if camera and self:_inCab() then
		-- A finished Shake unbinds itself, so each bump is a fresh clone.
		local jolt = self._joltPreset:Clone()
		jolt:Start()
		jolt:BindToRenderStep(Shake.NextRenderName(), Enum.RenderPriority.Camera.Value + 2, function(pos: Vector3, rot: Vector3)
			local strength = Tuning.Jolt
			camera.CFrame *= CFrame.new(pos * strength) * CFrame.Angles(rot.X * strength, rot.Y * strength, rot.Z * strength)
		end)
	end
	local cab = self:_cabPart()
	if cab then -- no cab in this level (e.g. the grid level): nothing to play from
		self._audio:Play("Elevator.Jolt", cab)
	end
end

function ElevatorController:_enter(state: string)
	local previous = self._state
	self._state = state
	if state == "Gathering" then
		self._travel = 0
	elseif state == "Ride" then
		self._travel = 0
		self._flickered = false
		self._flickerAt = nil
		self:_jolt()
		local cab = self:_cabPart()
		if self._hum == nil and cab then
			self._hum = self._audio:Loop("Elevator.Hum", cab, 0)
		end
	elseif state == "Arrive" then
		if previous == "Ride" then
			self:_jolt()
		end
		local cab = self:_cabPart()
		if cab then
			self._audio:Play("Elevator.Ding", cab)
		end
	end
	if state ~= "Ride" and self._hum then
		self._hum:Stop(1)
		self._hum = nil
	end
end

function ElevatorController:_setLamps(on: boolean)
	for _, lamp in self._lamps do
		if lamp.Light then
			lamp.Light.Enabled = on
		end
		lamp.Part.Material = if on then lamp.Material else Enum.Material.SmoothPlastic
		lamp.Part.Color = if on then lamp.Color else Color3.fromRGB(70, 66, 60)
	end
end

function ElevatorController:_render(dt: number)
	local state = Workspace:GetAttribute("FlowState")
	if typeof(state) ~= "string" then
		return
	end
	if state ~= self._state then
		self:_enter(state)
	end
	local now = Workspace:GetServerTimeNow()
	local floors = Tuning.Floors

	if state == "Ride" then
		local startedAt = flowNumber("FlowStateAt") or now
		local length = math.max(flowNumber("FlowRideTime") or Tuning.RideTime, 0.1)
		local p = (now - startedAt) / length
		local speed = speedAt(p)
		self._speed = speed
		self._floor:set("▲ " .. floorAt(distanceAt(p)))
		self._status:set("")
		self._travel += Tuning.ShaftSpeed * speed * dt
		if self._hum then
			self._hum:SetVolume(0.25 + 0.75 * speed, 0.15)
			self._hum:SetPitch(0.85 + 0.3 * speed)
		end
		if not self._flickered and p >= Tuning.FlickerAt then
			self._flickered = true
			self._flickerAt = now
			local lamp = next(self._lamps)
			if lamp then
				self._audio:Play("Light.Crackle", lamp)
			end
		end
	else
		self._speed = 0
		if state == "Gathering" then
			self._floor:set(floors[1])
			local expected, loaded = flowNumber("FlowExpected") or 0, flowNumber("FlowLoaded") or 0
			self._status:set(if expected > 0 then string.format("WAITING %d/%d", loaded, expected) else "WAITING")
		else
			self._floor:set(floors[#floors])
			self._status:set(if state == "Arrive" then "ARRIVED" else "")
		end
	end

	-- Shaft lights scroll down while the cab "rises".
	for _, light in self._shaft do
		local base = light.Base
		local y = base.Position.Y - light.Bottom - self._travel
		y = light.Bottom + (y % light.Span)
		light.Part.CFrame = base.Rotation + Vector3.new(base.Position.X, y, base.Position.Z)
	end

	-- One short stutter of the cab light.
	local flickerAt = self._flickerAt
	if flickerAt then
		local t = now - flickerAt
		if t >= FLICKER_TIME then
			self._flickerAt = nil
			self:_setLamps(true)
		else
			self:_setLamps(math.floor(t / FLICKER_STEP) % 2 == 1)
		end
	end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
local function checkbox(target: { [string]: any }, key: string, label: string)
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
	end
	Iris.PopId()
end

local SERVER_SLIDERS = {
	{ "RideTime", 2, 60, 0.5 },
	{ "GatherTimeout", 1, 120, 1 },
	{ "StudioGatherTime", 0, 30, 0.5 },
	{ "ArrivePause", 0, 10, 0.1 },
	{ "DoorOpenTime", 0.2, 8, 0.1 },
	{ "WakeAfterExit", 0, 120, 1 },
	{ "WakeMax", 0, 300, 1 },
	{ "LeaveHold", 0, 5, 0.1 },
	{ "LeaveRange", 3, 20, 0.5 },
}
local CLIENT_SLIDERS = {
	{ "ShaftSpeed", 0, 150, 1 },
	{ "Rumble", 0, 0.5, 0.005 },
	{ "Jolt", 0, 2, 0.05 },
	{ "AccelPart", 0.01, 0.5, 0.01 },
	{ "DecelPart", 0.01, 0.5, 0.01 },
	{ "FlickerAt", 0, 1, 0.01 },
	{ "LeverSwing", 0, 100, 1 },
	{ "LeverTime", 0.05, 3, 0.05 },
}

function ElevatorController:_slider(target: { [string]: any }, e: { any }, onChange: ((string, number) -> ())?)
	local key = e[1]
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	if Iris.SliderNum({ key, e[4], e[2], e[3] }, { number = state }).numberChanged() then
		target[key] = state:get()
		if onChange then
			onChange(key, target[key])
		end
	end
	Iris.PopId()
end

function ElevatorController:_drawPanel()
	local state = Workspace:GetAttribute("FlowState")
	local now = Workspace:GetServerTimeNow()
	local ends = flowNumber("FlowStateEnds")
	Iris.Text({ string.format("Step: %s%s", tostring(state), if ends then string.format("  (%.1fs left)", math.max(ends - now, 0)) else "") })
	Iris.Text({ string.format("Party: %d loaded of %d expected (0 = unknown)", flowNumber("FlowLoaded") or 0, flowNumber("FlowExpected") or 0) })
	Iris.Text({ string.format("Aboard: %d of %d (the lever needs everyone)", flowNumber("FlowAboard") or 0, flowNumber("FlowCrew") or 0) })
	local wakeAt = flowNumber("FlowWakeAt")
	local awake = Workspace:GetAttribute("FlowMonsterAwake") == true
	Iris.Text({ if awake then "Monster: awake" elseif wakeAt and state == "Play" then string.format("Monster: wakes in %.1fs", math.max(wakeAt - now, 0)) else "Monster: asleep" })
	Iris.Text({ string.format("Ride speed %.2f, shaft travel %.0f studs, in cab: %s", self._speed, self._travel, tostring(self:_inCab())) })

	if Iris.Button({ "Skip to doors open" }).clicked() then
		self._flow.Command:Fire("SkipToDoors")
	end
	Iris.SameLine()
	if Iris.Button({ "Restart ride" }).clicked() then
		self._flow.Command:Fire("RestartRide")
	end
	if Iris.Button({ "Wake monster now" }).clicked() then
		self._flow.Command:Fire("WakeMonster")
	end
	Iris.End()

	Iris.SeparatorText({ "Server (round)" })
	for _, e in SERVER_SLIDERS do
		self:_slider(self._serverTuning, e, function(key, value)
			self._flow.SetTuning:Fire(key, value)
		end)
	end
	Iris.SeparatorText({ "Client (the ride's feel)" })
	for _, e in CLIENT_SLIDERS do
		self:_slider(Tuning, e)
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Config do
			Tuning[k] = v
		end
		for _, e in SERVER_SLIDERS do
			self._serverTuning[e[1]] = Config[e[1]]
			self._flow.SetTuning:Fire(e[1], Config[e[1]])
		end
	end
	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Zone", "Elevator zone (yellow)")
	checkbox(DebugDraw, "Shaft", "Shaft-light loop (cyan)")
	checkbox(DebugDraw, "Lever", "Leave lever's reach (green)")
end

function ElevatorController:_drawGizmos()
	if Ceive.Enabled == false then
		return
	end
	if DebugDraw.Zone then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 210, 60))
		for part in self._cabs do
			Ceive.Box:Draw(part.CFrame, part.Size, false)
			Ceive.Text:Draw(part.Position + Vector3.new(0, part.Size.Y / 2 - 1, 0), "Elevator · " .. tostring(Workspace:GetAttribute("FlowState")), 13)
		end
	end
	if DebugDraw.Lever then
		Ceive.PushProperty("Color3", Color3.fromRGB(90, 230, 120))
		for housing in self._levers do
			Ceive.Sphere:Draw(CFrame.new(PromptLocation.Position(housing)), self._serverTuning.LeaveRange, 20, 360)
		end
	end
	if DebugDraw.Shaft then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 230, 255))
		for _, light in self._shaft do
			local base = light.Base.Position
			local from = Vector3.new(base.X, light.Bottom, base.Z)
			Ceive.Ray:Draw(from, from + Vector3.new(0, light.Span, 0))
			Ceive.Box:Draw(light.Part.CFrame, light.Part.Size + Vector3.one * 0.2, false)
		end
	end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
function ElevatorController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._flow = Knit.GetService("GameFlowService")
	self._serverTuning = table.clone(Config) :: { [string]: any }

	self:_watchTag(Tags.ShaftLight, function(part)
		local span = part:GetAttribute("Span")
		local bottom = part:GetAttribute("Bottom")
		self._shaft[part] = {
			Part = part,
			Base = part.CFrame,
			Span = if typeof(span) == "number" and span > 0 then span else 24,
			Bottom = if typeof(bottom) == "number" then bottom else 0,
		}
	end, function(part)
		self._shaft[part] = nil
	end)
	self:_watchTag(Tags.ElevatorLight, function(part)
		self._lamps[part] = {
			Part = part,
			Light = part:FindFirstChildWhichIsA("PointLight"),
			Color = part.Color,
			Material = part.Material,
		}
	end, function(part)
		self._lamps[part] = nil
	end)
	self:_watchTag(Tags.Elevator, function(part)
		if self._cabs[part] == nil then
			self._cabs[part] = Zone.fromRegion(part.CFrame, part.Size)
		end
	end, function(part)
		local zone = self._cabs[part]
		if zone then
			self._cabs[part] = nil
			zone:destroy()
		end
	end)
	self:_watchTag(Tags.LeaveLever, function(part)
		if self._levers[part] == nil then
			self._levers[part] = LeaveLever.new(part, Tuning :: any, function(housing)
				self._audio:Play("Elevator.Lever", housing)
			end)
		end
	end, function(part)
		local lever = self._levers[part]
		if lever then
			self._levers[part] = nil
			lever:Destroy()
		end
	end)
	self:_watchTag(Tags.ElevatorDisplay, function(part)
		self:_addDisplay(part)
	end, function(part)
		self:_removeDisplay(part)
	end)
	trove:Add(function()
		for part in self._displays do
			self:_removeDisplay(part)
		end
		for _, lever in self._levers do
			lever:Destroy()
		end
		for _, zone in self._cabs do
			zone:destroy()
		end
		if self._hum then
			self._hum:Stop()
		end
	end)

	-- Camera: a sustained rumble scaled by the ride's speed, and one-shot bumps.
	local camera = Workspace.CurrentCamera
	local priority = Enum.RenderPriority.Camera.Value + 1
	local rumble = Shake.new()
	rumble.Sustain = true
	rumble.FadeInTime = 0
	rumble.Frequency = 0.08
	rumble.Amplitude = 1
	rumble.PositionInfluence = Vector3.new(0.6, 1, 0.6)
	rumble.RotationInfluence = Vector3.new(0.02, 0.01, 0.02)
	rumble:Start()
	rumble:BindToRenderStep(Shake.NextRenderName(), priority, function(pos: Vector3, rot: Vector3)
		local strength = Tuning.Rumble * self._speed
		if strength > 0 and camera and self:_inCab() then
			camera.CFrame *= CFrame.new(pos * strength) * CFrame.Angles(rot.X * strength, rot.Y * strength, rot.Z * strength)
		end
	end)
	trove:Add(rumble)
	local jolt = Shake.new()
	jolt.FadeInTime = 0
	jolt.SustainTime = 0.05
	jolt.FadeOutTime = 0.4
	jolt.Frequency = 0.05
	jolt.Amplitude = 1
	jolt.PositionInfluence = Vector3.new(0.2, 1, 0.2)
	jolt.RotationInfluence = Vector3.new(0.03, 0, 0.03)
	self._joltPreset = jolt

	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_render(dt)
		for _, lever in self._levers do
			lever:Step(dt)
		end
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Game flow", function()
		self:_drawPanel()
	end))
end

function ElevatorController:Destroy()
	self._trove:Destroy()
end

return ElevatorController
