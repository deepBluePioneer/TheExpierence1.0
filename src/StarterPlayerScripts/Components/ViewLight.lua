--!strict
--[[
	ViewLight (client): how much light the museum's lamps give at a point, for
	things drawn in a ViewportFrame, which the world's lights don't reach.

	It adds up the lamps tagged LightFixture as they burn right now, so a lamp that
	flickers, dies or is switched off shows. Only the strongest few are checked for
	walls in between.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Tags = require(ReplicatedStorage.Source.Tags)

local STRONGEST = 4 -- lamps looked at for walls in between
local SHORT = 1.5 -- studs: the look stops this far before the lamp, short of its own fitting

local ViewLight = {}
ViewLight.__index = ViewLight

export type ViewLight = typeof(setmetatable(
	{} :: {
		_trove: any,
		_lights: { [Instance]: { Light } },
		_ray: RaycastParams,
	},
	ViewLight
))

function ViewLight.new(): ViewLight
	local self = setmetatable({
		_trove = Trove.new(),
		_lights = {},
		_ray = RaycastParams.new(),
	}, ViewLight) :: any
	self._ray.FilterType = Enum.RaycastFilterType.Exclude
	local function add(part: Instance)
		local lights = {}
		for _, child in part:GetChildren() do
			if child:IsA("Light") then
				table.insert(lights, child)
			end
		end
		self._lights[part] = lights
	end
	self._trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LightFixture), add)
	self._trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LightFixture), function(part)
		self._lights[part] = nil
	end)
	for _, part in CollectionService:GetTagged(Tags.LightFixture) do
		add(part)
	end
	return self
end

-- How strongly one light shines on a point (0: not at all).
local function strength(light: Light, from: BasePart, at: Vector3): number
	local range = (light :: any).Range :: number
	local off = at - from.Position
	local distance = off.Magnitude
	local cone = 1 -- a spotlight fades towards the edge of its cone
	if not light.Enabled or distance >= range then
		return 0
	end
	if light:IsA("SpotLight") and distance > 0.1 then
		local ahead = from.CFrame:VectorToWorldSpace(Vector3.fromNormalId(light.Face))
		local edge = math.cos(math.rad(light.Angle / 2))
		cone = math.clamp((ahead:Dot(off / distance) - edge) / math.max(1 - edge, 1e-3), 0, 1)
	end
	return light.Brightness * cone * (1 - distance / range) ^ 2
end

-- The light at a point: its colour (red, green and blue may pass 1) and which way it falls.
function ViewLight.At(self: ViewLight, at: Vector3, ignore: { Instance }): (Vector3, Vector3)
	local found: { { Part: BasePart, Color: Color3, Strength: number } } = {}
	for part, lights in self._lights do
		if not part:IsA("BasePart") then
			continue
		end
		for _, light in lights do
			local much = strength(light, part, at)
			if much > 0.005 then
				table.insert(found, { Part = part, Color = light.Color, Strength = much })
			end
		end
	end
	table.sort(found, function(a, b)
		return a.Strength > b.Strength
	end)
	self._ray.FilterDescendantsInstances = ignore
	local sum, falls = Vector3.zero, Vector3.zero
	for i = 1, math.min(STRONGEST, #found) do
		local lamp = found[i]
		local way = lamp.Part.Position - at
		local long = way.Magnitude
		if long > SHORT and Workspace:Raycast(at, way.Unit * (long - SHORT), self._ray) then
			continue
		end
		sum += Vector3.new(lamp.Color.R, lamp.Color.G, lamp.Color.B) * lamp.Strength
		falls -= way.Unit * lamp.Strength
	end
	return sum, if falls.Magnitude > 1e-3 then falls.Unit else -Vector3.yAxis
end

function ViewLight.Destroy(self: ViewLight)
	self._trove:Destroy()
end

return ViewLight
