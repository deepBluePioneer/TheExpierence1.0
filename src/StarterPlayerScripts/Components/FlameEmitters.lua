--!strict
--[[
	FlameEmitters (client): one flamethrower's fire, made of ParticleEmitters
	from FlameConfig's layers, and its light. They hang in Workspace.Terrain,
	not on the Tool, as your own Tool is drawn somewhere else than it is
	(HeldView). FlamethrowerController makes one for each Tool tagged
	Flamethrower.

	  Update(dt, t, held, firing, nozzle, pilot, ignore, velocity)   every frame: where the fire leaves (-Z is the way
	      it goes), whether it does, what its light goes through, and how fast whoever holds it moves
	  State   how far it has come up, how hot it is... (FlameFeel)
	  Apply()   takes changed settings
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local FlameFeel = require(ReplicatedStorage.Source.Shared.FlameFeel)

local WALL = 1.5 -- studs: the light in the stream stays this far off a wall

local FlameEmitters = {}
FlameEmitters.__index = FlameEmitters

export type FlameEmitters = typeof(setmetatable(
	{} :: {
		State: FlameFeel.State,
		_settings: any,
		_trove: any,
		_layers: { [string]: ParticleEmitter },
		_marks: { [string]: Attachment }, -- Near, Far, and one for each layer
		_near: PointLight,
		_far: PointLight,
		_ray: RaycastParams,
	},
	FlameEmitters
))

local function curve(keys: { { number } }, change: (value: number) -> number): NumberSequence
	local made = {}
	for _, key in keys do
		table.insert(made, NumberSequenceKeypoint.new(key[1], change(key[2])))
	end
	return NumberSequence.new(made)
end

local function range(a: number, b: number): NumberRange
	return NumberRange.new(math.min(a, b), math.max(a, b)) -- the sliders may cross
end

function FlameEmitters.new(settings: any): FlameEmitters
	local trove = Trove.new()
	local marks = {}
	local names = table.clone(settings.Order)
	table.insert(names, "Near")
	table.insert(names, "Far")
	for _, name in names do
		local mark = trove:Add(Instance.new("Attachment"))
		mark.Name = "Flame" .. name
		mark.Parent = Workspace.Terrain
		marks[name] = mark
	end
	local layers = {}
	for _, name in settings.Order do
		local emitter = trove:Add(Instance.new("ParticleEmitter"))
		emitter.Name = name
		emitter.EmissionDirection = Enum.NormalId.Front
		emitter.Rate = 0
		emitter.Parent = marks[name]
		layers[name] = emitter
	end
	local function lamp(mark: Attachment, shadows: boolean): PointLight
		local light = trove:Add(Instance.new("PointLight"))
		light.Enabled = false
		light.Shadows = shadows
		light.Parent = mark
		return light
	end
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Exclude
	local self = setmetatable({
		State = FlameFeel.New(),
		_settings = settings,
		_trove = trove,
		_layers = layers,
		_marks = marks,
		_near = lamp(marks.Near, false), -- (it would throw your own body's shadow all over)
		_far = lamp(marks.Far, true),
		_ray = ray,
	}, FlameEmitters) :: any
	self:Apply()
	return self
end

-- One emitter's look, from its layer (BurnFire has its own). `size`: times the layer's own.
function FlameEmitters.Dress(emitter: ParticleEmitter, layer: any, size: number)
	emitter.Texture = layer.Texture
	emitter.Lifetime = range(layer.LifeMin, layer.LifeMax)
	emitter.SpreadAngle = Vector2.new(layer.Spread, layer.Spread)
	emitter.Drag = layer.Drag
	emitter.Acceleration = Vector3.new(0, layer.Rise, 0)
	local long = layer.Long > 0
	emitter.Orientation = if long then Enum.ParticleOrientation.VelocityParallel else Enum.ParticleOrientation.FacingCamera
	emitter.Squash = NumberSequence.new(-layer.Long) -- less than 0 stretches it along its way
	emitter.Rotation = if long then NumberRange.new(0) else NumberRange.new(0, 360)
	emitter.RotSpeed = if long then NumberRange.new(0) else NumberRange.new(-layer.Turn, layer.Turn)
	emitter.LightEmission = layer.Glow
	emitter.LightInfluence = layer.Lit
	emitter.Brightness = layer.Bright
	emitter.Size = curve(layer.Sizes, function(at)
		return at * layer.Size * size
	end)
	emitter.Transparency = curve(layer.Fades, function(solid)
		return FlameFeel.Solid(layer, solid)
	end)
	local tints = {}
	for _, tint in layer.Colors do
		table.insert(tints, ColorSequenceKeypoint.new(tint.At, tint.Color))
	end
	emitter.Color = ColorSequence.new(tints)
end

function FlameEmitters.Apply(self: FlameEmitters)
	local settings = self._settings
	for name, emitter in self._layers do
		FlameEmitters.Dress(emitter, settings.Layers[name], 1)
	end
	for _, light in { self._near, self._far } do
		light.Color = settings.LightColor
	end
	self._near.Range = settings.NearRange
	self._far.Range = settings.FarRange
end

-- The stream starts slow, reaches further as it comes up to strength, and surges. Its particles leave with the speed
-- of whoever holds it as well: an emitter can't be told that, so it is turned to where both together take them.
function FlameEmitters._aim(self: FlameEmitters, t: number, stream: CFrame, pilot: CFrame, velocity: Vector3)
	local reach = FlameFeel.Reach(self._settings, self.State, t)
	for name, emitter in self._layers do
		local layer = self._settings.Layers[name]
		local share = if layer.When == "Firing" then reach else 1
		local least, most = layer.SpeedMin * share, layer.SpeedMax * share
		local from, middle = if layer.When == "Held" then pilot else stream, (least + most) / 2
		local way = from.LookVector * middle + FlameFeel.Carry(self._settings, layer, velocity)
		local fast = way.Magnitude
		if fast > 0.05 then
			from = CFrame.lookAlong(from.Position, way, from.UpVector)
		end
		self._marks[name].WorldCFrame = from
		emitter.Speed = range(math.max(0, least + fast - middle), most + fast - middle)
	end
end

function FlameEmitters.Update(
	self: FlameEmitters,
	dt: number,
	t: number,
	held: boolean,
	firing: boolean,
	nozzle: CFrame,
	pilot: CFrame,
	ignore: { Instance },
	velocity: Vector3
)
	local settings, state = self._settings, self.State
	local turned = FlameFeel.Step(settings, state, firing, dt)
	local stream = nozzle * FlameFeel.Sway(settings, t)
	self:_aim(t, stream, pilot, velocity)
	for name, emitter in self._layers do
		local layer = settings.Layers[name]
		emitter.Rate = FlameFeel.Rate(settings, layer, state, held, t)
		if held and layer.Burst > 0 and (turned == layer.When or (turned == "Start" and layer.When == "Firing")) then
			emitter:Emit(layer.Burst)
		end
	end

	local lit = held and state.Power > 0
	self._near.Enabled, self._far.Enabled = lit, lit
	if lit then
		-- Straight from the nozzle to where the light has wandered, so that it never gets behind a wall.
		local to = stream.LookVector * settings.FarAhead + FlameFeel.Stray(settings, t)
		local far, ahead = to.Magnitude, to.Unit
		self._ray.FilterDescendantsInstances = ignore
		local hit = Workspace:Raycast(nozzle.Position, ahead * (far + WALL), self._ray)
		local clear = if hit then math.max(hit.Distance - WALL, 0) else far
		local much = FlameFeel.Light(settings, state, t)
		self._marks.Near.WorldPosition = nozzle.Position + ahead * math.min(settings.NearAhead, clear)
		self._marks.Far.WorldPosition = nozzle.Position + ahead * clear
		self._near.Brightness = settings.NearBrightness * much
		self._far.Brightness = settings.FarBrightness * much
	end
end

function FlameEmitters.Destroy(self: FlameEmitters)
	self._trove:Destroy()
end

return FlameEmitters
