--!strict
--[[
	FlameEmitters (client): one flamethrower's fire, made of ParticleEmitters
	from FlameConfig's layers, and its light. They hang in Workspace.Terrain,
	not on the Tool, as your own Tool is drawn somewhere else than it is
	(HeldView). FlamethrowerController makes one for each Tool tagged
	Flamethrower.

	  Update(dt, t, held, firing, nozzle, pilot)   every frame: where the fire leaves
	                                               (-Z is the way it goes) and whether it does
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
		_marks: { [string]: Attachment }, -- Nozzle, Pilot, Near, Far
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
	for _, name in { "Nozzle", "Pilot", "Near", "Far" } do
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
		emitter.Parent = marks[if settings.Layers[name].When == "Held" then "Pilot" else "Nozzle"]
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

function FlameEmitters.Apply(self: FlameEmitters)
	local settings = self._settings
	for name, emitter in self._layers do
		local layer = settings.Layers[name]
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
		emitter.Size = curve(layer.Sizes, function(size)
			return size * layer.Size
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
	for _, light in { self._near, self._far } do
		light.Color = settings.LightColor
	end
	self._near.Range = settings.NearRange
	self._far.Range = settings.FarRange
end

-- The stream starts slow, reaches further as it comes up to strength, and surges.
function FlameEmitters._speed(self: FlameEmitters, t: number)
	local reach = FlameFeel.Reach(self._settings, self.State, t)
	for name, emitter in self._layers do
		local layer = self._settings.Layers[name]
		local share = if layer.When == "Firing" then reach else 1
		emitter.Speed = range(layer.SpeedMin * share, layer.SpeedMax * share)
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
	ignore: { Instance }
)
	local settings, state = self._settings, self.State
	local turned = FlameFeel.Step(settings, state, firing, dt)
	local stream = nozzle * FlameFeel.Sway(settings, t)
	self._marks.Nozzle.WorldCFrame = stream
	self._marks.Pilot.WorldCFrame = pilot
	self:_speed(t)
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
