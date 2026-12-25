--!strict
--[[
	Hatchling (client, visual only): one Hatchling, drawn on this screen. The
	server moves its invisible root (a Part tagged Hatchling, HatchlingService)
	and says what it is doing (attribute Phase). This eases to where the root is,
	plants its six feet and bends its legs to them by Shared/HatchlingBody, the
	same as the level viewer does, and moves its own stand-in parts (a Model
	under the root, made here). Nothing of it collides.

	Settings are read every step, in this order: an attribute on the root named
	as a HatchlingConfig slider (this one only), then the controller's Tuning.

	  Step(dt, eggs) -> landed, turned   every frame. eggs: { { x, z, solid } }, the eggs about.
	                                     landed: how many feet came down; turned: its Phase, when that changed
	  Root, Pose, Legs                   its root, where it is drawn (HatchlingBody's pose), its feet

	Patterns: component (one per tagged Part, made by HatchlingController); its
	state machine is HatchlingMind's, on the server.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local HatchlingBody = require(ReplicatedStorage.Source.Shared.HatchlingBody)

local EASE = 16 -- how fast it comes to where the server has it (times a second)
local JUMP = 12 -- studs off at which it is put there at once
local TAU = 2 * math.pi

local Hatchling = {}
Hatchling.__index = Hatchling

export type Hatchling = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		Pose: any,
		Legs: HatchlingBody.Legs,
		_settings: any,
		_parts: { [string]: BasePart },
		_phase: string,
		_fresh: boolean,
		_trove: any,
	},
	Hatchling
))

local function color(c: { number }): Color3
	return Color3.new(math.clamp(c[1], 0, 1), math.clamp(c[2], 0, 1), math.clamp(c[3], 0, 1))
end

function Hatchling.new(root: BasePart, tuning: any): Hatchling
	local self = setmetatable({}, Hatchling) :: Hatchling
	self.Root = root
	self.Legs = HatchlingBody.New()
	self._parts = {}
	self._fresh = true
	self._trove = Trove.new()
	self._phase = root:GetAttribute("Phase") or "Follow"

	local at = root:GetAttribute("Egg")
	local egg = if typeof(at) == "Vector3" then at else root.Position
	local position, look = root.Position, root.CFrame.LookVector
	self.Pose = {
		X = position.X,
		Y = position.Y,
		Z = position.Z,
		Face = math.atan2(look.Z, look.X),
		Phase = self._phase,
		Floor = egg.Y,
		Egg = { x = egg.X, y = egg.Y, z = egg.Z, size = root:GetAttribute("EggSize") or 1, high = root:GetAttribute("EggHigh") or 3 },
	}

	-- This one's own numbers, over the controller's.
	local own: { [string]: number } = {}
	local tunable: { [string]: boolean } = {}
	for _, e in tuning.Sliders do
		tunable[e[1]] = true
	end
	local function read(name: string)
		if tunable[name] then
			local value = root:GetAttribute(name)
			own[name] = if typeof(value) == "number" then value else nil
		end
	end
	for name in root:GetAttributes() do
		read(name)
	end
	self._settings = setmetatable(own, { __index = tuning })
	self._trove:Connect(root.AttributeChanged, function(name: string)
		if name == "Phase" then
			self._phase = root:GetAttribute("Phase") or self._phase
		else
			read(name)
		end
	end)

	-- Its stand-in parts: a head, two eyes that glow, and two bars a leg.
	local model = Instance.new("Model")
	model.Name = "HatchlingBody"
	for _, name in HatchlingBody.Names do
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
		part.Material = Enum.Material.SmoothPlastic
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Size = Vector3.one * 0.1
		part.CFrame = root.CFrame
		part.Transparency = 1 -- until its first step
		if name == "Head" or name == "EyeL" or name == "EyeR" then
			local round = Instance.new("SpecialMesh") -- an ellipsoid as big as the part
			round.MeshType = Enum.MeshType.Sphere
			round.Parent = part
			part.CastShadow = name == "Head"
		else
			part.Shape = Enum.PartType.Cylinder -- along its X
		end
		part.Parent = model
		self._parts[name] = part
	end
	model.Parent = root
	self._trove:Add(model)
	return self
end

function Hatchling.Step(self: Hatchling, dt: number, eggs: { any }): (number, string?)
	local settings, pose, root = self._settings, self.Pose, self.Root
	local position, look = root.Position, root.CFrame.LookVector
	local want = math.atan2(look.Z, look.X)
	local off = (position - Vector3.new(pose.X, pose.Y, pose.Z)).Magnitude
	if self._fresh or off > JUMP then
		pose.X, pose.Y, pose.Z, pose.Face = position.X, position.Y, position.Z, want
	else
		local blend = 1 - math.exp(-EASE * dt)
		pose.X += (position.X - pose.X) * blend
		pose.Y += (position.Y - pose.Y) * blend
		pose.Z += (position.Z - pose.Z) * blend
		pose.Face += ((want - pose.Face + math.pi) % TAU - math.pi) * blend
	end
	local turned: string? = nil
	if pose.Phase ~= self._phase or self._fresh then
		pose.Phase = self._phase
		turned = self._phase
	end

	local landed = HatchlingBody.Step(settings, self.Legs, pose, eggs, dt)
	for _, p in HatchlingBody.Parts(settings, self.Legs, pose) do
		local part = self._parts[p.Name]
		if not part then
			continue
		end
		local at = Vector3.new(p.At[1], p.At[2], p.At[3])
		local right, up = Vector3.new(p.Right[1], p.Right[2], p.Right[3]), Vector3.new(p.Up[1], p.Up[2], p.Up[3])
		if p.Shape == "Rod" then -- a cylinder lies along its X
			part.Size = Vector3.new(p.Size[2], p.Size[1], p.Size[3])
			part.CFrame = CFrame.fromMatrix(at, up, right)
		else
			part.Size = Vector3.new(p.Size[1], p.Size[2], p.Size[3])
			part.CFrame = CFrame.fromMatrix(at, right, up)
		end
		if self._fresh then
			part.Color = color(p.Color)
			part.Material = if p.Glow then Enum.Material.Neon else Enum.Material.SmoothPlastic
			part.Transparency = 0
		end
	end
	self._fresh = false
	return landed, turned
end

function Hatchling.Destroy(self: Hatchling)
	self._trove:Destroy()
end

return Hatchling
