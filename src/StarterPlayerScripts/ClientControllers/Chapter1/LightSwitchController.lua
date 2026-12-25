--!strict
--[[
	LightSwitchController (client, cosmetics only)

	Shows LightSwitchService's room light state: in a room switched off, every
	fixture (parts tagged LightFixture with that Room) has its lights disabled
	and its glowing parts (FixtureGlow: bulbs, globes, shades, lenses) unlit,
	except exit signs
	(Emergency), which stay lit. Each switch has a big toggle that swings
	up for on and down for off, and a little bulb that is bright when on and
	dim amber when off, so it can be found in the dark. The click (Lights.Switch) plays from the
	switch whenever its room changes.

	Warm-up (LightWarmupConfig): when a room's lever goes on, each of its
	fixtures starts at its own moment within StaggerMax, blinks a few times at
	its own pace (a tick, Lights.Flicker, from the fixture), then holds with a
	clunk (Lights.Settle). Off is instant. Joining a lit room or a fixture
	streaming in shows its state at once.

	Fixtures streaming in pick up the current state; LightingController's
	shadow budget, flicker and hum skip disabled lights by themselves.
	Fixtures are indexed by room, so a switch touches only its own room.

	Debug window section "Light switches": each room's state with a toggle,
	all on / all off (dev remotes), and gizmos on the switches.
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
local FixtureGlow = require(ReplicatedStorage.Source.Shared.FixtureGlow)
local LightWarmupConfig = require(ReplicatedStorage.Source.Shared.LightWarmupConfig)
local SwitchShape = require(ReplicatedStorage.Source.Shared.SwitchShape)

local Tuning = table.clone(LightWarmupConfig) :: { [string]: any }
local TUNING = { -- key, min, max, step
	{ "StaggerMax", 0, 5, 0.05 },
	{ "BlinksMin", 0, 8, 1 },
	{ "BlinksMax", 0, 10, 1 },
	{ "OnMin", 0.01, 0.5, 0.01 },
	{ "OnMax", 0.01, 0.8, 0.01 },
	{ "OffMin", 0.01, 1, 0.01 },
	{ "OffMax", 0.01, 1.5, 0.01 },
	{ "PaceMin", 0.2, 3, 0.05 },
	{ "PaceMax", 0.2, 3, 0.05 },
	{ "FlickerSoundChance", 0, 1, 0.05 },
}

local LEVER_SPEED = 14 -- easing rate per second
local LAMP_ON, GLOW_ON = Color3.fromRGB(255, 226, 160), 1.4 -- the bulb's color, its light's brightness
local LAMP_OFF, GLOW_OFF = Color3.fromRGB(150, 122, 78), 0.5

type Lever = { Plate: BasePart, Lever: BasePart?, Grip: BasePart?, Lamp: BasePart?, Angle: number, Target: number }
local DebugDraw = { Enabled = false, Switches = true, Warming = true }
-- One fixture warming up: Steps are { At (time()), On, Final }, run in order.
type Step = { At: number, On: boolean, Final: boolean }

type Fixture = { Part: BasePart, Lights: { Light }, Glows: { FixtureGlow.Glow }, Room: string?, Emergency: boolean, Trove: any }

local LightSwitchController = Knit.CreateController({ Name = "LightSwitchController" })

function LightSwitchController:KnitInit()
	self._trove = Trove.new()
	self._fixtures = {} :: { [BasePart]: Fixture }
	self._byRoom = {} :: { [string]: { [Fixture]: boolean } }
	self._switches = {} :: { [BasePart]: string }
	self._levers = {} :: { [BasePart]: Lever }
	self._moving = {} :: { [Lever]: boolean }
	self._off = {} :: { [string]: boolean }
	self._known = {} :: { [string]: boolean } -- rooms the server has told us about
	self._warming = {} :: { [any]: { Steps: { Step }, Index: number } } -- Fixture -> its warm-up
	self._random = Random.new()
end

function LightSwitchController:_apply(fixture: Fixture)
	self._warming[fixture] = nil
	self:_light(fixture, fixture.Emergency or fixture.Room == nil or not self._off[fixture.Room :: string])
end

function LightSwitchController:_light(fixture: Fixture, on: boolean)
	for _, light in fixture.Lights do
		light.Enabled = on
	end
	for _, glow in fixture.Glows do
		FixtureGlow.Set(glow, on)
	end
end

function LightSwitchController:_addFixture(instance: Instance)
	if not instance:IsA("BasePart") or self._fixtures[instance] then
		return
	end
	local lights = {}
	for _, d in instance:GetChildren() do
		if d:IsA("Light") then
			table.insert(lights, d)
		end
	end
	local room = instance:GetAttribute("Room")
	local fixture: Fixture = {
		Part = instance,
		Lights = lights,
		Glows = FixtureGlow.Of(instance),
		Room = if typeof(room) == "string" then room else nil,
		Emergency = instance:GetAttribute("Emergency") == true,
		Trove = Trove.new(),
	}
	self._fixtures[instance] = fixture
	-- Streaming can deliver a fixture's glass or lens after the fixture itself:
	-- pick those up as they arrive.
	local function arrived(d: Instance)
		if d:IsA("BasePart") and d:GetAttribute("Glow") == true then
			fixture.Glows = FixtureGlow.Of(instance)
			local warm = self._warming[fixture]
			if warm then
				local last = warm.Steps[warm.Index - 1]
				self:_light(fixture, last ~= nil and last.On)
			else
				self:_apply(fixture)
			end
		end
	end
	fixture.Trove:Connect(instance.ChildAdded, arrived)
	local model = instance.Parent
	if model and model:IsA("Model") and model:GetAttribute("RoomMin") == nil then
		fixture.Trove:Connect(model.DescendantAdded, arrived)
	end
	if fixture.Room and not fixture.Emergency then
		local set = self._byRoom[fixture.Room :: string]
		if not set then
			set = {}
			self._byRoom[fixture.Room :: string] = set
		end
		set[fixture] = true
	end
	self:_apply(fixture)
end

function LightSwitchController:_removeFixture(instance: Instance)
	local fixture = self._fixtures[instance :: BasePart]
	if not fixture then
		return
	end
	self._fixtures[instance :: BasePart] = nil
	self._warming[fixture] = nil
	fixture.Trove:Destroy()
	local set = fixture.Room and self._byRoom[fixture.Room :: string]
	if set then
		set[fixture] = nil
	end
end

local function child(model: Instance?, name: string): BasePart?
	local found = model and model:FindFirstChild(name)
	return if found and found:IsA("BasePart") then found else nil
end

function LightSwitchController:_poseLever(lever: Lever)
	if lever.Lever then
		lever.Lever.CFrame = SwitchShape.Pose(lever.Plate.CFrame, lever.Angle, SwitchShape.Arm)
	end
	if lever.Grip then
		lever.Grip.CFrame = SwitchShape.Pose(lever.Plate.CFrame, lever.Angle, SwitchShape.Ball)
	end
end

-- Set where a lever is going; instant (no swing) the first time.
function LightSwitchController:_setLever(plate: BasePart, on: boolean, instant: boolean)
	local lever = self._levers[plate]
	if not lever then
		return
	end
	lever.Target = if on then SwitchShape.On else SwitchShape.Off
	if lever.Lamp then
		lever.Lamp.Color = if on then LAMP_ON else LAMP_OFF
		local glow = lever.Lamp:FindFirstChildWhichIsA("Light")
		if glow then
			glow.Brightness = if on then GLOW_ON else GLOW_OFF
		end
	end
	if instant then
		lever.Angle = lever.Target
		self:_poseLever(lever)
	else
		self._moving[lever] = true
	end
end

function LightSwitchController:_swing(dt: number)
	local alpha = 1 - math.exp(-LEVER_SPEED * dt)
	for lever in self._moving do
		lever.Angle += (lever.Target - lever.Angle) * alpha
		if math.abs(lever.Target - lever.Angle) < 0.01 then
			lever.Angle = lever.Target
			self._moving[lever] = nil
		end
		self:_poseLever(lever)
	end
end

function LightSwitchController:_addSwitch(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	local room = instance:GetAttribute("Room")
	if typeof(room) ~= "string" then
		return
	end
	self._switches[instance] = room
	local model = instance.Parent
	self._levers[instance] = {
		Plate = instance,
		Lever = child(model, "Lever"),
		Grip = child(model, "Grip"),
		Lamp = child(model, "Indicator"),
		Angle = SwitchShape.Off,
		Target = SwitchShape.Off,
	}
	self:_setLever(instance, not self._off[room], true)
end

function LightSwitchController:_removeSwitch(instance: Instance)
	self._switches[instance :: BasePart] = nil
	local lever = self._levers[instance :: BasePart]
	if lever then
		self._levers[instance :: BasePart] = nil
		self._moving[lever] = nil
	end
end

-- Plan a fixture's warm-up: dark, then a few flashes at its own pace, then on.
function LightSwitchController:_warm(fixture: Fixture)
	local rng = self._random
	local function between(a: number, b: number): number
		return rng:NextNumber(math.min(a, b), math.max(a, b))
	end
	local pace = math.max(between(Tuning.PaceMin, Tuning.PaceMax), 0.05)
	local lo, hi = math.floor(Tuning.BlinksMin), math.floor(Tuning.BlinksMax)
	local blinks = rng:NextInteger(math.min(lo, hi), math.max(lo, hi, 0))
	local t = time() + between(0, Tuning.StaggerMax)
	local steps: { Step } = {}
	for _ = 1, blinks do
		table.insert(steps, { At = t, On = true, Final = false })
		t += between(Tuning.OnMin, Tuning.OnMax) / pace
		table.insert(steps, { At = t, On = false, Final = false })
		t += between(Tuning.OffMin, Tuning.OffMax) / pace
	end
	table.insert(steps, { At = t, On = true, Final = true })
	self:_light(fixture, false)
	self._warming[fixture] = { Steps = steps, Index = 1 }
end

-- Runs every warm-up step that is due.
function LightSwitchController:_stepWarm()
	local now = time()
	for fixture, warm in self._warming do
		local step = warm.Steps[warm.Index]
		while step and step.At <= now do
			self:_light(fixture, step.On)
			if step.Final then
				self._audio:Play("Lights.Settle", fixture.Part)
			elseif step.On and self._random:NextNumber() < Tuning.FlickerSoundChance then
				self._audio:Play("Lights.Flicker", fixture.Part)
			end
			warm.Index += 1
			step = warm.Steps[warm.Index]
		end
		if not step then
			self._warming[fixture] = nil
		end
	end
end

-- A new state from the server: apply it, flip toggles and click where a room changed.
function LightSwitchController:_onState(state: { [string]: boolean }, first: boolean)
	local off: { [string]: boolean } = {}
	for room, value in state do
		if value == false then
			off[room] = true
		end
	end
	local changed: { [string]: boolean } = {}
	for room in off do
		if not self._off[room] then
			changed[room] = true
		end
	end
	for room in self._off do
		if not off[room] then
			changed[room] = true
		end
	end
	self._off = off
	for room in changed do
		-- A real flip on warms each fixture up; anything else shows at once.
		local warm = Tuning.Enabled and not first and self._known[room] and not off[room]
		for fixture in self._byRoom[room] or {} do
			if warm then
				self:_warm(fixture)
			else
				self:_apply(fixture)
			end
		end
	end
	for plate, room in self._switches do
		if changed[room] then
			self:_setLever(plate, not off[room], first or not self._known[room])
			-- Click only for a real flip, not when a room first reports in dark.
			if not first and self._known[room] then
				self._audio:Play("Lights.Switch", plate)
			end
		end
	end
	for room in state do
		self._known[room] = true
	end
end

function LightSwitchController:_drawGizmos()
	if not DebugDraw.Enabled then
		return
	end
	for plate, room in if DebugDraw.Switches then self._switches else {} do
		Ceive.PushProperty("Color3", if self._off[room] then Color3.fromRGB(80, 80, 120) else Color3.fromRGB(80, 150, 255))
		Ceive.Sphere:Draw(CFrame.new(plate.Position), 0.7, 8, 360)
		Ceive.Text:Draw(plate.Position + Vector3.new(0, 1.2, 0), room .. (if self._off[room] then " (off)" else " (on)"), 12)
	end
	if DebugDraw.Warming then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 160, 40))
		for fixture in self._warming do
			Ceive.Sphere:Draw(CFrame.new(fixture.Part.Position), 0.8, 8, 360)
		end
	end
end

function LightSwitchController:_drawPanel()
	local service = self._service
	local rooms: { string } = {}
	for _, room in self._switches do
		if not table.find(rooms, room) then
			table.insert(rooms, room)
		end
	end
	table.sort(rooms)
	local fixtures = 0
	for _ in self._fixtures do
		fixtures += 1
	end
	Iris.Text({ string.format("%d switches, %d fixtures streamed in", #rooms, fixtures) })
	Iris.SameLine()
	if Iris.Button({ "All on" }).clicked() then
		service.SetAll:Fire(true)
	end
	if Iris.Button({ "All off" }).clicked() then
		service.SetAll:Fire(false)
	end
	Iris.End()
	for _, room in rooms do
		Iris.PushId(room)
		local on = not self._off[room]
		if Iris.Button({ string.format("%s: %s", room, if on then "on" else "off") }).clicked() then
			service.SetRoom:Fire(room, not on)
		end
		Iris.PopId()
	end
	Iris.SeparatorText({ "Warm-up (flicker on)" })
	local warming = 0
	for _ in self._warming do
		warming += 1
	end
	Iris.Text({ string.format("%d fixtures warming up", warming) })
	IrisBind.Checkbox(Tuning, "Enabled", "Flicker on when switched on")
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset warm-up" }).clicked() then
		for k, v in LightWarmupConfig do
			Tuning[k] = v
		end
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Switches", "Switches: on (blue), off (grey)")
	IrisBind.Checkbox(DebugDraw, "Warming", "Fixtures warming up (orange)")
end

function LightSwitchController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("LightSwitchService")

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LightFixture), function(instance)
		self:_addFixture(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LightFixture), function(instance)
		self:_removeFixture(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.LightFixture) do
		self:_addFixture(instance)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LightSwitch), function(instance)
		self:_addSwitch(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LightSwitch), function(instance)
		self:_removeSwitch(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.LightSwitch) do
		self:_addSwitch(instance)
	end

	local first = true
	trove:Add(self._service.RoomLights:Observe(function(state: { [string]: boolean })
		self:_onState(state, first)
		first = false
	end))

	trove:Connect(RunService.RenderStepped, function(dt)
		if next(self._moving) then
			self:_swing(dt)
		end
		if next(self._warming) then
			self:_stepWarm()
		end
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Light switches", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute LightSwitchDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("LightSwitchDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("LightSwitchDebug"), fromAttribute)
	fromAttribute()
end

return LightSwitchController
