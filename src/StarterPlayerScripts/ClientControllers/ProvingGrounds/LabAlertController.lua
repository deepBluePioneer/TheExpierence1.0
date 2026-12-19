--!strict
--[[
	LabAlertController (client, proving grounds only)

	The cage lab's lighting: its bloom, and its "alert" mode.

	Bloom: while the local player is inside the lab (a ZoneRoot Zone on each
	LabZone part) a Bloom of the lab's own fades in (LabBloom*), and fades
	out when they leave.

	Alert: while any ball has CageAlert = true (set by NavCageCrack from its
	first barrage at the glass, kept on through CageBreak / CageEscape):
	  - every LabLight-tagged fixture goes dark red: neon parts take
	    LabAlertNeon, their lights LabAlertColor dimmed to LabAlertDim and
	    pulsing (LabAlertPulse), so the sirens light the room
	  - every AlertSiren (a model with a Rotor mirror holding back-to-back
	    shadowed SpotLights and Beam light shafts, round a Bulb) switches
	    on and spins (SirenSpin turns a second; a wall siren, with a Sweep
	    attribute in degrees, swings to and fro across the room instead of
	    turning into its wall), and plays the Lab.Alarm
	    loop from its rotor (silent until SoundConfig gives it an Asset)
	When it ends, everything goes back as it was.

	Tag pattern on TentacleBall, LabLight, AlertSiren and LabZone, so
	streaming and respawns are handled. Settings: TentacleBallConfig "Lab alert".
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)

local ALARM = "Lab.Alarm"

type LightState = { Light: Light, Color: Color3, Brightness: number }
type Fixture = { Part: BasePart, Color: Color3, Lights: { LightState } }
type Siren = {
	Model: Instance,
	Rotor: BasePart,
	Home: CFrame, -- the rotor's resting CFrame
	Bulb: BasePart?, -- glows in alert
	BulbColor: Color3,
	BulbMaterial: Enum.Material,
	Glows: { Instance }, -- its Lights and Beams, on only in alert
	Sweep: number?, -- radians it sweeps across (a wall siren), or nil: spins all the way round
	Angle: number,
	Alarm: any?, -- the Lab.Alarm loop handle while on
}

local LabAlertController = Knit.CreateController({ Name = "LabAlertController" })

function LabAlertController:KnitInit()
	self._trove = Trove.new()
	self._balls = {} :: { [Instance]: any }
	self._fixtures = {} :: { [Instance]: Fixture }
	self._sirens = {} :: { [Instance]: Siren }
	self._waiting = {} :: { [Instance]: RBXScriptConnection } -- sirens whose Rotor hasn't streamed in yet
	self._on = false
	self._clock = 0
	self._live = nil :: any -- the per-frame trove while alert is on
	self._inside = {} :: { [Instance]: boolean } -- LabZone parts the local player is in
	self._zoneTroves = {} :: { [Instance]: any }
	self._bloom = nil :: BloomEffect?
end

-- ---------------------------------------------------------------- state

function LabAlertController:_anyAlert(): boolean
	for ball in self._balls do
		if ball:GetAttribute("CageAlert") == true then
			return true
		end
	end
	return false
end

function LabAlertController:_refresh()
	local on = self:_anyAlert()
	if on == self._on then
		return
	end
	self._on = on
	if on then
		self:_start()
	else
		self:_stop()
	end
end

-- ---------------------------------------------------------------- fixtures

local function tween(instance: Instance, props: { [string]: any })
	TweenService:Create(instance, TweenInfo.new(Config.LabAlertFade, Enum.EasingStyle.Sine), props):Play()
end

function LabAlertController:_redden(fixture: Fixture)
	local part = fixture.Part
	if part.Material == Enum.Material.Neon then
		tween(part, { Color = Config.LabAlertNeon })
	end
	for _, entry in fixture.Lights do
		tween(entry.Light, { Color = Config.LabAlertColor, Brightness = entry.Brightness * Config.LabAlertDim })
	end
end

function LabAlertController:_restore(fixture: Fixture)
	tween(fixture.Part, { Color = fixture.Color })
	for _, entry in fixture.Lights do
		tween(entry.Light, { Color = entry.Color, Brightness = entry.Brightness })
	end
end

function LabAlertController:_onFixture(part: Instance)
	if not part:IsA("BasePart") or self._fixtures[part] then
		return
	end
	local lights = {}
	for _, light in part:GetChildren() do
		if light:IsA("Light") then
			table.insert(lights, { Light = light, Color = light.Color, Brightness = light.Brightness })
		end
	end
	local fixture: Fixture = { Part = part, Color = part.Color, Lights = lights }
	self._fixtures[part] = fixture
	if self._on then
		self:_redden(fixture)
	end
end

function LabAlertController:_offFixture(part: Instance)
	self._fixtures[part] = nil -- streamed out: it comes back as it was saved
end

-- ---------------------------------------------------------------- sirens

function LabAlertController:_onSiren(model: Instance)
	if self._sirens[model] then
		return
	end
	local rotor = model:FindFirstChild("Rotor")
	if rotor == nil or not rotor:IsA("BasePart") then
		-- Streamed in before its rotor (the models are Atomic, but just in case): try again when it arrives.
		if self._waiting[model] == nil then
			self._waiting[model] = model.ChildAdded:Connect(function(child)
				if child.Name == "Rotor" then
					self._waiting[model]:Disconnect()
					self._waiting[model] = nil
					self:_onSiren(model)
				end
			end)
		end
		return
	end
	local glows = {}
	for _, inst in model:GetDescendants() do
		if inst:IsA("Light") or inst:IsA("Beam") then
			table.insert(glows, inst)
		end
	end
	local bulb = model:FindFirstChild("Bulb")
	local siren: Siren = {
		Model = model,
		Rotor = rotor,
		Home = rotor.CFrame,
		Bulb = if bulb and bulb:IsA("BasePart") then bulb else nil,
		BulbColor = if bulb and bulb:IsA("BasePart") then bulb.Color else Color3.new(),
		BulbMaterial = if bulb and bulb:IsA("BasePart") then bulb.Material else Enum.Material.Glass,
		Glows = glows,
		Sweep = if typeof(model:GetAttribute("Sweep")) == "number"
			then math.rad(model:GetAttribute("Sweep") :: number)
			else nil,
		Angle = math.random() * math.pi * 2, -- not all in step
		Alarm = nil,
	}
	self._sirens[model] = siren
	if self._on then
		self:_sirenOn(siren)
	end
end

function LabAlertController:_offSiren(model: Instance)
	local waiting = self._waiting[model]
	if waiting then
		waiting:Disconnect()
		self._waiting[model] = nil
	end
	local siren = self._sirens[model]
	if siren then
		self:_sirenOff(siren)
		self._sirens[model] = nil
	end
end

function LabAlertController:_sirenOn(siren: Siren)
	local bulb = siren.Bulb
	if bulb then
		bulb.Color = Config.LabAlertColor
		bulb.Material = Enum.Material.Neon
	end
	for _, glow in siren.Glows do
		(glow :: any).Enabled = true
	end
	if siren.Alarm == nil then
		siren.Alarm = self._audio:Loop(ALARM, siren.Rotor)
	end
end

function LabAlertController:_sirenOff(siren: Siren)
	siren.Rotor.CFrame = siren.Home
	local bulb = siren.Bulb
	if bulb then
		bulb.Color = siren.BulbColor
		bulb.Material = siren.BulbMaterial
	end
	for _, glow in siren.Glows do
		(glow :: any).Enabled = false
	end
	if siren.Alarm then
		siren.Alarm:Stop(0.5)
		siren.Alarm = nil
	end
end

-- ---------------------------------------------------------------- bloom

-- The lab's bloom: on while the player is inside the lab, off outside it.
function LabAlertController:_applyBloom()
	local bloom = self._bloom
	if bloom == nil then
		return
	end
	local inside = next(self._inside) ~= nil
	tween(bloom, {
		Intensity = if inside then Config.LabBloomIntensity else 0,
		Size = Config.LabBloomSize,
		Threshold = Config.LabBloomThreshold,
	})
end

function LabAlertController:_onZone(part: Instance)
	if not part:IsA("BasePart") then
		return
	end
	local trove = self._trove:Extend()
	local zone = trove:Add(Zone.new(part), "destroy")
	-- The Zone's own signals (its connections aren't Trove-able; destroying the zone drops them).
	zone.localPlayerEntered:Connect(function()
		self._inside[part] = true
		self:_applyBloom()
	end)
	zone.localPlayerExited:Connect(function()
		self._inside[part] = nil
		self:_applyBloom()
	end)
	trove:Add(function()
		self._inside[part] = nil
		self:_applyBloom()
	end)
	self._zoneTroves[part] = trove
	if zone:findLocalPlayer() then
		self._inside[part] = true
		self:_applyBloom()
	end
end

function LabAlertController:_offZone(part: Instance)
	local trove = self._zoneTroves[part]
	if trove then
		self._zoneTroves[part] = nil
		trove:Destroy()
	end
end

-- ---------------------------------------------------------------- alert on / off

function LabAlertController:_start()
	self:_applyBloom()
	for _, fixture in self._fixtures do
		self:_redden(fixture)
	end
	for _, siren in self._sirens do
		self:_sirenOn(siren)
	end
	local live = self._trove:Extend()
	self._live = live
	-- Each frame: the sirens spin, and the red lights pulse once they've faded in.
	local since = 0
	live:Connect(RunService.RenderStepped, function(dt: number)
		since += dt
		self._clock += dt
		local turn = dt * Config.SirenSpin * math.pi * 2
		for _, siren in self._sirens do
			siren.Angle = (siren.Angle + turn) % (math.pi * 2)
			local sweep = siren.Sweep
			-- A wall siren swings to and fro across the room (one swing there and back per turn); others spin.
			local yaw = if sweep then math.sin(siren.Angle) * sweep / 2 else siren.Angle
			siren.Rotor.CFrame = siren.Home * CFrame.Angles(0, yaw, 0)
		end
		if since < Config.LabAlertFade then
			return
		end
		local pulse = 1
			- Config.LabAlertPulse * (0.5 + 0.5 * math.sin(self._clock * math.pi * 2 * Config.LabAlertPulseRate))
		for _, fixture in self._fixtures do
			for _, entry in fixture.Lights do
				entry.Light.Brightness = entry.Brightness * Config.LabAlertDim * pulse
			end
		end
	end)
end

function LabAlertController:_stop()
	if self._live then
		self._live:Destroy()
		self._live = nil
	end
	self:_applyBloom()
	for _, fixture in self._fixtures do
		self:_restore(fixture)
	end
	for _, siren in self._sirens do
		self:_sirenOff(siren)
	end
end

-- ---------------------------------------------------------------- balls

function LabAlertController:_onBall(ball: Instance)
	if self._balls[ball] then
		return
	end
	local trove = self._trove:Extend()
	self._balls[ball] = trove
	trove:Connect(ball:GetAttributeChangedSignal("CageAlert"), function()
		self:_refresh()
	end)
	self:_refresh()
end

function LabAlertController:_offBall(ball: Instance)
	local trove = self._balls[ball]
	if trove then
		self._balls[ball] = nil
		trove:Destroy()
		self:_refresh()
	end
end

local function watch(trove: any, tag: string, added: (Instance) -> (), removed: (Instance) -> ())
	trove:Connect(CollectionService:GetInstanceAddedSignal(tag), added)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(tag), removed)
	for _, inst in CollectionService:GetTagged(tag) do
		added(inst)
	end
end

function LabAlertController:KnitStart()
	self._audio = Knit.GetController("AudioController")
	local trove = self._trove
	-- The lab's own bloom (off until the player is inside).
	local bloom = trove:Add(Instance.new("BloomEffect"))
	bloom.Name = "LabBloom"
	bloom.Intensity = 0
	bloom.Parent = Lighting
	self._bloom = bloom
	watch(trove, Tags.LabZone, function(inst)
		self:_onZone(inst)
	end, function(inst)
		self:_offZone(inst)
	end)
	watch(trove, Tags.LabLight, function(inst)
		self:_onFixture(inst)
	end, function(inst)
		self:_offFixture(inst)
	end)
	watch(trove, Tags.AlertSiren, function(inst)
		self:_onSiren(inst)
	end, function(inst)
		self:_offSiren(inst)
	end)
	watch(trove, Tags.TentacleBall, function(inst)
		self:_onBall(inst)
	end, function(inst)
		self:_offBall(inst)
	end)
end

return LabAlertController
