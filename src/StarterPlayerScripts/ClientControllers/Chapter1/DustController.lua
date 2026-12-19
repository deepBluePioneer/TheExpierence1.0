--!strict
--[[
	DustController (client, cosmetic): tiny dust motes floating through every
	room, corridor and the Lobby.

	Each AmbienceZone box (LevelBuilder "Audio", one per room/corridor, its
	interior) gets a local invisible box Part in Workspace.Terrain's sibling
	folder "_Dust" with a ParticleEmitter filling its volume. Motes live long,
	drift slowly in any direction and settle a little; LightInfluence 1 means
	they only show where light falls on them, so they glint in lit rooms and
	in the flashlight beam and vanish in the dark.

	Cost: on a Timer (Refresh) only rooms whose box is within ActiveRange of
	the camera emit. A room that starts emitting is filled at once (Emit), so
	you never see dust "pour in" as you walk through a door.

	Debug window (F4) section "Dust": live tuning, emitting room count and
	motes, gizmo of the boxes (green emitting, grey idle).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local DustConfig = require(ReplicatedStorage.Source.Shared.DustConfig)

local TEXTURE = "rbxasset://textures/particles/smoke_main.dds" -- a soft blob at this size

local Tuning = table.clone(DustConfig) :: { [string]: any }
local DebugDraw = { Boxes = false }

-- key, min, max, step
local TUNING = {
	{ "Density", 0, 12, 0.1 },
	{ "MaxPerRoom", 50, 3000, 10 },
	{ "ActiveRange", 0, 200, 1 },
	{ "LifetimeMin", 1, 40, 0.5 },
	{ "LifetimeMax", 1, 40, 0.5 },
	{ "SizeMin", 0.01, 0.5, 0.01 },
	{ "SizeMax", 0.01, 0.5, 0.01 },
	{ "SpeedMin", 0, 2, 0.01 },
	{ "SpeedMax", 0, 2, 0.01 },
	{ "Sink", -0.2, 0.2, 0.005 },
	{ "Drag", 0, 3, 0.05 },
	{ "Opacity", 0, 1, 0.01 },
	{ "LightInfluence", 0, 1, 0.05 },
	{ "LightEmission", 0, 1, 0.05 },
	{ "Brightness", 0, 6, 0.1 },
}

type Room = {
	Zone: BasePart,
	Box: Part,
	Emitter: ParticleEmitter,
	Volume: number,
	Active: boolean,
}

local DustController = Knit.CreateController({ Name = "DustController" })

function DustController:KnitInit()
	self._trove = Trove.new()
	self._rooms = {} :: { [BasePart]: Room }
	self._folder = nil :: Folder?
end

local function motes(room: Room): number
	return math.min(Tuning.MaxPerRoom, room.Volume / 1000 * Tuning.Density)
end

local function lifetime(): number
	return (Tuning.LifetimeMin + math.max(Tuning.LifetimeMax, Tuning.LifetimeMin)) / 2
end

-- Push Tuning onto one emitter (also called live from the panel).
local function apply(room: Room)
	local e = room.Emitter
	local lo, hi = Tuning.LifetimeMin, math.max(Tuning.LifetimeMax, Tuning.LifetimeMin)
	e.Lifetime = NumberRange.new(lo, hi)
	e.Rate = motes(room) / lifetime()
	e.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, Tuning.SizeMin, 0),
		NumberSequenceKeypoint.new(0.5, math.max(Tuning.SizeMax, Tuning.SizeMin), 0),
		NumberSequenceKeypoint.new(1, Tuning.SizeMin, 0),
	})
	local seen = 1 - Tuning.Opacity
	e.Transparency = NumberSequence.new({ -- fade in, linger, fade out
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.06, seen), -- short: a room filled on entry shows at once
		NumberSequenceKeypoint.new(0.8, seen),
		NumberSequenceKeypoint.new(1, 1),
	})
	e.Speed = NumberRange.new(Tuning.SpeedMin, math.max(Tuning.SpeedMax, Tuning.SpeedMin))
	e.Acceleration = Vector3.new(0, -Tuning.Sink, 0)
	e.Drag = Tuning.Drag
	e.LightInfluence = Tuning.LightInfluence
	e.LightEmission = Tuning.LightEmission
	e.Brightness = Tuning.Brightness
	e.Color = ColorSequence.new(Tuning.Color)
end

function DustController:_onZoneAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._rooms[instance] or not self._folder then
		return
	end
	local box = Instance.new("Part")
	box.Name = "Dust_" .. tostring(instance:GetAttribute("Room") or instance.Name)
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	box.CastShadow = false
	box.Transparency = 1
	box.Size = instance.Size
	box.CFrame = instance.CFrame

	local emitter = Instance.new("ParticleEmitter")
	emitter.Texture = TEXTURE
	emitter.Shape = Enum.ParticleEmitterShape.Box
	emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	emitter.ShapeInOut = Enum.ParticleEmitterShapeInOut.Outward
	emitter.SpreadAngle = Vector2.new(180, 180) -- drift any way
	emitter.RotSpeed = NumberRange.new(-20, 20)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.Orientation = Enum.ParticleOrientation.FacingCamera
	emitter.Enabled = false
	emitter.Parent = box

	local room: Room = {
		Zone = instance,
		Box = box,
		Emitter = emitter,
		Volume = instance.Size.X * instance.Size.Y * instance.Size.Z,
		Active = false,
	}
	apply(room)
	box.Parent = self._folder
	self._rooms[instance] = room
end

function DustController:_onZoneRemoved(instance: Instance)
	local room = self._rooms[instance :: BasePart]
	if room then
		self._rooms[instance :: BasePart] = nil
		room.Box:Destroy()
	end
end

-- Distance from a point to a room's box (0 inside).
local function boxDistance(room: Room, point: Vector3): number
	local p = room.Box.CFrame:PointToObjectSpace(point)
	local h = room.Box.Size / 2
	local d = Vector3.new(math.max(math.abs(p.X) - h.X, 0), math.max(math.abs(p.Y) - h.Y, 0), math.max(math.abs(p.Z) - h.Z, 0))
	return d.Magnitude
end

function DustController:_setActive(room: Room, active: boolean)
	if room.Active == active then
		return
	end
	room.Active = active
	room.Emitter.Enabled = active
	if active then
		room.Emitter:Emit(math.floor(motes(room))) -- full of dust already
	else
		room.Emitter:Clear()
	end
end

function DustController:_refresh()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local at = camera.CFrame.Position
	for _, room in self._rooms do
		self:_setActive(room, Tuning.Enabled and boxDistance(room, at) <= Tuning.ActiveRange)
	end
end

function DustController:_drawPanel()
	local active, alive = 0, 0
	for _, room in self._rooms do
		if room.Active then
			active += 1
			alive += motes(room)
		end
	end
	local total = 0
	for _ in self._rooms do
		total += 1
	end
	Iris.Text({ string.format("%d of %d rooms emitting, ~%d motes", active, total, alive) })
	if IrisBind.Checkbox(Tuning, "Enabled", "Dust on") then
		self:_refresh()
	end
	local changed = false
	for _, e in TUNING do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			changed = true
		end
	end
	Iris.PushId("DustColor")
	local color = IrisBind.State(Tuning, "Color")
	if Iris.InputColor3({ "Color" }, { color = color }).numberChanged() then
		Tuning.Color = color:get()
		changed = true
	end
	Iris.PopId()
	if Iris.Button({ "Refill rooms" }).clicked() then
		for _, room in self._rooms do
			if room.Active then
				room.Emitter:Clear()
				room.Emitter:Emit(math.floor(motes(room)))
			end
		end
	end
	Iris.SameLine()
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in DustConfig do
			Tuning[k] = v
		end
		changed = true
	end
	Iris.End()
	if changed then
		for _, room in self._rooms do
			apply(room)
		end
		self:_refresh()
	end
	IrisBind.Checkbox(DebugDraw, "Boxes", "Dust boxes (green emitting, grey idle)")
end

function DustController:_drawGizmos()
	if not (DebugDraw.Boxes and Ceive.Enabled ~= false) then
		return
	end
	for _, room in self._rooms do
		Ceive.PushProperty("Color3", if room.Active then Color3.fromRGB(90, 230, 120) else Color3.fromRGB(140, 140, 140))
		Ceive.Box:Draw(room.Box.CFrame, room.Box.Size, false)
	end
end

function DustController:KnitStart()
	local trove = self._trove
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "_Dust"
	folder.Parent = Workspace
	self._folder = folder

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.AmbienceZone) do
		self:_onZoneAdded(instance)
	end

	local timer = trove:Add(Timer.new(Tuning.Refresh))
	trove:Connect(timer.Tick, function()
		self:_refresh()
	end)
	timer:StartNow()
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Dust", function()
		self:_drawPanel()
	end))
end

function DustController:Destroy()
	self._trove:Destroy()
end

return DustController
