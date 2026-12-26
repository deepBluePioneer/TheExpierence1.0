--!strict
--[[
	BurnFire (client): the fire on one burning thing, made of ParticleEmitters
	from BurnConfig's Layers that fill a box round it, and its light.
	BurnController has a pool of them.

	  Begin(kind)                  what it is on now: a key of BurnConfig.Fires
	  Update(dt, at, size, alight) every frame: the box it fills, upright. It comes up, and dies down once not alight
	  Much                         0 to 1: how far it has come up (0: it is out, and can be given back)
	  Quit()                       it is out at once
	  Apply()                      takes changed settings
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local BurnFeel = require(ReplicatedStorage.Source.Shared.BurnFeel)
local FlameEmitters = require(script.Parent.FlameEmitters)

local BurnFire = {}
BurnFire.__index = BurnFire

export type BurnFire = typeof(setmetatable(
	{} :: {
		Much: number,
		Kind: string,
		_settings: any,
		_box: Part,
		_layers: { [string]: ParticleEmitter },
		_light: PointLight,
		_clock: number,
	},
	BurnFire
))

function BurnFire.new(settings: any, parent: Instance): BurnFire
	local box = Instance.new("Part")
	box.Name = "BurnFire"
	box.Anchored = true
	box.CanCollide, box.CanTouch, box.CanQuery, box.CastShadow = false, false, false, false
	box.Transparency = 1
	local layers = {}
	for _, name in settings.Order do
		local emitter = Instance.new("ParticleEmitter")
		emitter.Name = name
		emitter.Rate = 0
		emitter.EmissionDirection = Enum.NormalId.Top
		emitter.Shape = Enum.ParticleEmitterShape.Box
		emitter.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
		emitter.Parent = box
		layers[name] = emitter
	end
	local light = Instance.new("PointLight")
	light.Enabled = false
	light.Shadows = false
	light.Parent = box
	box.Parent = parent
	return setmetatable({
		Much = 0,
		Kind = "",
		_settings = settings,
		_box = box,
		_layers = layers,
		_light = light,
		_clock = 0,
	}, BurnFire) :: any
end

function BurnFire.Apply(self: BurnFire)
	local settings = self._settings
	local fire = settings.Fires[self.Kind]
	if not fire then
		return
	end
	for name, emitter in self._layers do
		FlameEmitters.Dress(emitter, settings.Layers[name], fire.Size)
	end
	self._light.Color, self._light.Range = settings.LightColor, fire.Range
end

function BurnFire.Begin(self: BurnFire, kind: string)
	self.Much = 0
	if self.Kind ~= kind then
		self.Kind = kind
		self:Apply()
	end
end

function BurnFire.Update(self: BurnFire, dt: number, at: CFrame, size: Vector3, alight: boolean)
	local settings, kind = self._settings, self.Kind
	self.Much = BurnFeel.Strength(settings, self.Much, alight, dt)
	self._clock += dt
	self._box.CFrame, self._box.Size = at, size
	local area = math.max(size.X, size.Z) * size.Y
	for name, emitter in self._layers do
		emitter.Rate = BurnFeel.Rate(settings, kind, settings.Layers[name], if alight then self.Much else 0, area)
	end
	local bright = settings.Fires[kind].Light * self.Much
	self._light.Enabled = bright > 0.01
	self._light.Brightness = bright * BurnFeel.Flicker(self._clock)
end

function BurnFire.Quit(self: BurnFire)
	self.Much = 0
	self._light.Enabled = false
	for _, emitter in self._layers do
		emitter.Rate = 0
	end
end

function BurnFire.Destroy(self: BurnFire)
	self._box:Destroy()
end

return BurnFire
