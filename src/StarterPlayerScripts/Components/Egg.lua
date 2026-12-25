--!strict
--[[
	Egg (client, visual only): one Hatchery egg, opened on this screen. The
	server builds it shut (the museum's Builder), tags its Model Egg and says
	when someone is near (attribute Near, EggService), and when its Hatchling has
	left it (attribute Hatched, HatchlingService: it stays open, and dark). This moves its parts by
	Shared/EggFeel and Shared/EggModel, the same as the level viewer does. The
	parts it moves only show: the model's Collider is left alone.

	Settings are read every step, in this order: an attribute on the Model named
	as an EggConfig slider (this egg only), then the controller's Tuning.

	  Step(dt, t) -> string?   every frame. "Wake", "Open" or "Close" as it turns (EggFeel)
	  Light(on)                whether its glow lights the room
	  At, Near, Lit, State, Glow   where it stands, whether someone is near, how bright it is,
	                               how far open, its glowing part

	Patterns: component (one per tagged Model, made by EggController); its state
	machine is EggFeel's.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local EggModel = require(ReplicatedStorage.Source.Shared.EggModel)

local Egg = {}
Egg.__index = Egg

export type Egg = typeof(setmetatable(
	{} :: {
		At: Vector3,
		Near: boolean,
		Hatched: boolean,
		Lit: number,
		State: EggFeel.State,
		Glow: BasePart?,
		_own: number,
		_record: EggModel.Egg,
		_settings: any,
		_parts: { [string]: BasePart },
		_light: PointLight?,
		_shut: boolean, -- its parts are where the server put them
		_trove: any,
	},
	Egg
))

function Egg.new(model: Model, tuning: any): Egg?
	local at = model:GetAttribute("At")
	if typeof(at) ~= "Vector3" then
		return nil
	end
	local self = setmetatable({}, Egg) :: Egg
	self.At = at
	self.Near = model:GetAttribute("Near") == true
	self.Hatched = model:GetAttribute("Hatched") == true
	self.Lit = 0
	self.State = EggFeel.New()
	self._own = model:GetAttribute("Own") or 0
	self._record = {
		x = at.X,
		y = at.Y,
		z = at.Z,
		size = model:GetAttribute("Size") or 1,
		turn = model:GetAttribute("Turn") or 0,
		lean = model:GetAttribute("Lean") or 0,
		leanTo = model:GetAttribute("LeanTo") or 0,
	}
	self._parts = {}
	self._shut = true
	self._trove = Trove.new()

	-- This egg's own numbers, over the controller's.
	local own: { [string]: number } = {}
	local tunable: { [string]: boolean } = {}
	for _, e in tuning.Sliders do
		tunable[e[1]] = true
	end
	local function read(name: string)
		if tunable[name] then
			local value = model:GetAttribute(name)
			own[name] = if typeof(value) == "number" then value else nil
		end
	end
	for name in model:GetAttributes() do
		read(name)
	end
	self._settings = setmetatable(own, { __index = tuning })
	self._trove:Connect(model.AttributeChanged, function(name: string)
		if name == "Near" then
			self.Near = model:GetAttribute("Near") == true
		elseif name == "Hatched" then
			self.Hatched = model:GetAttribute("Hatched") == true
		else
			read(name)
		end
	end)

	for _, name in EggModel.Names do
		local part = model:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			self._parts[name] = part
		end
	end
	self.Glow = self._parts.Glow
	if self.Glow then
		local light = Instance.new("PointLight")
		light.Enabled = false
		light.Shadows = false
		light.Parent = self.Glow
		self._light = self._trove:Add(light)
	end
	return self
end

-- seen = false (the camera can't see it, ViewCull): its clock, sounds and glow
-- go on, its parts aren't moved; they are put right the frame it is seen again.
function Egg.Step(self: Egg, dt: number, t: number, seen: boolean?): string?
	local settings, state = self._settings, self.State
	local near = self.Near or self.Hatched
	if state.Phase == "Asleep" and not near and self._shut then
		return nil
	end
	local turned = EggFeel.Step(settings, state, self._own, if near then 0 else math.huge, dt)
	local flaps, swayX, swayZ, glow = EggFeel.Pose(settings, state, self._own, t)
	if self.Hatched then
		glow = 0
	end
	if seen == false then
		self.Lit = glow
		self._shut = false -- not drawn as it is now: it can't go to sleep like this
		return turned
	end
	for _, p in EggModel.Parts(settings, self._record, flaps, swayX, swayZ, glow) do
		local part = self._parts[p.Name]
		if not part then
			continue
		end
		part.CFrame = CFrame.fromMatrix(
			Vector3.new(p.At[1], p.At[2], p.At[3]),
			Vector3.new(p.Right[1], p.Right[2], p.Right[3]),
			Vector3.new(p.Up[1], p.Up[2], p.Up[3])
		)
		if p.Glow then
			part.Color = Color3.new(math.clamp(p.Color[1], 0, 1), math.clamp(p.Color[2], 0, 1), math.clamp(p.Color[3], 0, 1))
			part.Material = if glow > 0.05 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
	self.Lit = glow
	self._shut = EggFeel.Asleep(state)
	return turned
end

function Egg.Light(self: Egg, on: boolean)
	local light, settings = self._light, self._settings
	if not light then
		return
	end
	if light.Enabled ~= on then
		light.Enabled = on
	end
	if on then
		local color = settings.GlowColor
		light.Color = Color3.new(color[1], color[2], color[3])
		light.Brightness = settings.LightBrightness * self.Lit
		light.Range = settings.LightRange
	end
end

function Egg.Destroy(self: Egg)
	self._trove:Destroy()
end

return Egg
