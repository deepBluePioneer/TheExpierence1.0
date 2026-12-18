--!strict
--[[
	LightSwitchController (client, cosmetics only)

	Shows LightSwitchService's room light state: in a room switched off, every
	fixture (parts tagged LightFixture with that Room) has its lights disabled
	and its glowing parts dimmed, except exit signs
	(Emergency), which stay lit. Each switch is a big wall lever: it swings
	up for on and down for off, and its indicator lamp glows green or red so
	it can be found in the dark. The click (Lights.Switch) plays from the
	switch whenever its room changes.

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

-- Lever geometry, matching LevelBuilder's Fixtures.switch.
local LEVER_ON = math.rad(-30)
local LEVER_OFF = math.rad(-150)
local LEVER_SPEED = 14 -- easing rate per second
local HUB_OFFSET = CFrame.new(0, 0, -0.25)
local LAMP_ON = Color3.fromRGB(60, 255, 90)
local LAMP_OFF = Color3.fromRGB(255, 40, 30)

type Lever = { Plate: BasePart, Lever: BasePart?, Grip: BasePart?, Lamp: BasePart?, Angle: number, Target: number }
local DebugDraw = { Enabled = false, Switches = true }

type Fixture = { Part: BasePart, Lights: { Light }, Glows: { { Part: BasePart, Material: Enum.Material } }, Room: string?, Emergency: boolean }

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
end

-- The parts that glow with a fixture: its light part, plus the other neon
-- parts of a built ceiling fixture (the iron ring's flames).
local function glowsOf(part: BasePart): { { Part: BasePart, Material: Enum.Material } }
	local list = {}
	local function add(p: BasePart)
		if p.Material == Enum.Material.Neon then
			table.insert(list, { Part = p, Material = p.Material })
		end
	end
	add(part)
	local model = part.Parent
	if model and model:IsA("Model") and model.Name == "CeilingLamp" then
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d ~= part then
				add(d)
			end
		end
	end
	return list
end

function LightSwitchController:_apply(fixture: Fixture)
	local on = fixture.Emergency or fixture.Room == nil or not self._off[fixture.Room :: string]
	for _, light in fixture.Lights do
		light.Enabled = on
	end
	for _, glow in fixture.Glows do
		glow.Part.Material = if on then glow.Material else Enum.Material.SmoothPlastic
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
		Glows = glowsOf(instance),
		Room = if typeof(room) == "string" then room else nil,
		Emergency = instance:GetAttribute("Emergency") == true,
	}
	self._fixtures[instance] = fixture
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
	local hub = lever.Plate.CFrame * HUB_OFFSET * CFrame.Angles(lever.Angle, 0, 0)
	if lever.Lever then
		lever.Lever.CFrame = hub * CFrame.new(0, 0.65, 0)
	end
	if lever.Grip then
		lever.Grip.CFrame = hub * CFrame.new(0, 1.35, 0)
	end
end

-- Set where a lever is going; instant (no swing) the first time.
function LightSwitchController:_setLever(plate: BasePart, on: boolean, instant: boolean)
	local lever = self._levers[plate]
	if not lever then
		return
	end
	lever.Target = if on then LEVER_ON else LEVER_OFF
	if lever.Lamp then
		lever.Lamp.Color = if on then LAMP_ON else LAMP_OFF
		local glow = lever.Lamp:FindFirstChildWhichIsA("Light")
		if glow then
			glow.Color = lever.Lamp.Color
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
		Angle = LEVER_OFF,
		Target = LEVER_OFF,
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
		for fixture in self._byRoom[room] or {} do
			self:_apply(fixture)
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
	if not (DebugDraw.Enabled and DebugDraw.Switches) then
		return
	end
	for plate, room in self._switches do
		Ceive.PushProperty("Color3", if self._off[room] then Color3.fromRGB(80, 80, 120) else Color3.fromRGB(80, 150, 255))
		Ceive.Sphere:Draw(CFrame.new(plate.Position), 0.7, 8, 360)
		Ceive.Text:Draw(plate.Position + Vector3.new(0, 1.2, 0), room .. (if self._off[room] then " (off)" else " (on)"), 12)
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
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Switches", "Switches: on (blue), off (grey)")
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
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Light switches", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute LightSwitchDebug.
	if Workspace:GetAttribute("LightSwitchDebug") == true then
		DebugDraw.Enabled = true
	end
end

return LightSwitchController
