--!strict
--[[
	Egg (client, visual only): one Hatchery egg, opened on this screen. The
	server builds it shut (the museum's Builder), tags its Model Egg and says
	when it began to burst (attribute Hatch, the server's time:
	HatchlingService); after that it stays open, and dark. This plays its tapes
	by Shared/EggFeel and moves its parts by Shared/EggModel, the same as the
	level viewer does. The parts it moves only show: the model's Collider is left
	alone.

	Settings are read every step, in this order: an attribute on the Model named
	as an EggConfig slider (this egg only), then the controller's Tuning.

	  Step(seen) -> boolean       every frame. true as it begins to burst (not for one that burst long ago)
	  Dress() -> boolean          makes its smooth shell (Machines/SkinMesh), if it has none yet: true if it did. Until
	                              then, or where that can't be made, its shell is the server's plates
	  Light(on)                   whether its glow lights the room
	  At, Hatch, Lit, State, Glow   where it stands, when it burst, how bright it is, how far open, its glowing part

	Patterns: component (one per tagged Model, made by EggController); its state
	machine is EggFeel's.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local EggModel = require(ReplicatedStorage.Source.Shared.EggModel)
local Shell = require(ReplicatedStorage.Source.Shared.Machines.Shell)
local Skin = require(ReplicatedStorage.Source.Shared.Machines.Skin)
local SkinMesh = require(ReplicatedStorage.Source.Shared.Machines.SkinMesh)
local Body = require(ReplicatedStorage.Source.Shared.Machines.Body)

local LATE = 1 -- seconds after it began to burst that this is still news

local Egg = {}
Egg.__index = Egg

export type Egg = typeof(setmetatable(
	{} :: {
		At: Vector3,
		Hatch: number?,
		Lit: number,
		State: EggFeel.State,
		Glow: BasePart?,
		_own: number,
		_record: EggModel.Egg,
		_settings: any,
		_body: Body.Body,
		_input: { number },
		_list: { EggModel.Part },
		_damage: number,
		_light: PointLight?,
		_shut: boolean, -- its parts are where the server put them
		_model: Model,
		_skin: SkinMesh.SkinMesh?,
		_smooth: boolean, -- that is what is shown
		_told: number?, -- the Hatch it last said it burst at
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
	local hatch = model:GetAttribute("Hatch")
	self.At = at
	self.Hatch = if typeof(hatch) == "number" then hatch else nil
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
	self._input = table.clone(EggModel.Rest())
	self._list = EggModel.Parts(self._record)
	self._body = Body.new(self._list, model, true)
	self._damage = 0
	self._shut = true
	self._model, self._smooth = model, false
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
		if name == "Hatch" then
			local value = model:GetAttribute("Hatch")
			self.Hatch = if typeof(value) == "number" then value else nil
		else
			read(name)
		end
	end)

	self.Glow = self._body.Lit
	if self.Glow then
		local light = Instance.new("PointLight")
		light.Enabled = false
		light.Shadows = false
		light.Parent = self.Glow
		self._light = self._trove:Add(light)
	end
	return self
end

function Egg.Dress(self: Egg): boolean
	if self._skin or not self._settings.Skin.Smooth then
		return false
	end
	local skin = SkinMesh.new(EggModel.Def, self._settings.Skin, self._model)
	self._skin = skin
	if skin then
		self._trove:Add(skin)
	end
	return skin ~= nil
end

-- seen = false (the camera can't see it, ViewCull): its clock, sounds and glow
-- go on, its parts aren't moved; they are put right the frame it is seen again.
function Egg.Step(self: Egg, seen: boolean?): boolean
	local settings, state, hatch = self._settings, self.State, self.Hatch
	local damage = math.floor(settings.Damage or 0)
	local skin = self._skin
	local smooth = settings.Skin.Smooth and damage == 0 and skin ~= nil and skin.Ready
	if not hatch and self._shut and damage == self._damage and smooth == self._smooth then
		return false
	end
	local burst = false
	if hatch then
		-- By the server's clock, so its lift and its brood keep time.
		local since = Workspace:GetServerTimeNow() - hatch
		EggFeel.Hatched(state, since)
		burst = self._told ~= hatch and since < LATE
		self._told = hatch
	else -- whole (again)
		state.Phase, state.Clock = "Asleep", 0
		self._told = nil
	end
	local glow = EggFeel.Pose(settings, state, self._input)
	self.Lit = glow
	if seen == false then
		self._shut = false -- not drawn as it is now: it can't go to sleep like this
		return burst
	end
	self._list = EggModel.Parts(self._record, self._input, if smooth then Shell.HIDES else damage, self._list)
	if smooth then
		Skin.Bare(EggModel.Def, self._list)
	end
	if skin then
		skin:Show(smooth)
		if smooth then
			skin:Draw(self._input, EggModel.Place(self._record), EggModel.Scale(self._record))
			if not self._smooth then
				local biggest = skin:Biggest()
				if biggest then
					biggest.CastShadow = true
				end
			end
		end
	end
	self._smooth = smooth
	self._body:Draw(self._list, settings.GlowColor)
	self._damage = damage
	self._shut = not hatch
	return burst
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
		local color = settings.LightColor
		light.Color = Color3.new(color[1], color[2], color[3])
		light.Brightness = settings.LightBrightness * self.Lit
		light.Range = settings.LightRange
	end
end

function Egg.Destroy(self: Egg)
	self._trove:Destroy()
end

return Egg
