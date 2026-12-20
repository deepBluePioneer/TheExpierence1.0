--!strict
--[[
	LockModel: what physically holds a locked door's button shut. Built locked by
	LevelBuilder (installDoor) into the button's model; the client's ButtonLock
	component opens it.

	  Padlock(def) -> Model   over the button: a brass padlock, its keyhole in an
	                          emblem of the key's shape and color
	  Latch() -> Model        across the button on a door's Bolt side: an iron bar
	                          that swings up, no key needed

	Space: the button model's (origin on the wall, front along -Z). Each part's
	Piece attribute says what it moves with:
	  Padlock  "Body" | "Shackle" | "Plug" (the keyhole)
	  Latch    "Bar" | "Fixed"
	Latch.Pivot (CFrame attribute on the model) is what the bar turns about.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)

local BRASS = Color3.fromRGB(150, 112, 52)
local BRASS_DARK = Color3.fromRGB(96, 70, 32)
local STEEL = Color3.fromRGB(176, 180, 186)
local IRON = Color3.fromRGB(74, 72, 72)
local BLACK = Color3.fromRGB(8, 8, 10)

local BODY = Vector3.new(1, 0.86, 0.34)
local BODY_AT = Vector3.new(0, -0.24, -0.66)
local ARCH = 0.31 -- the shackle's radius
local ARCH_PIECES = 8
local FRONT = BODY_AT.Z - BODY.Z / 2 -- the padlock's face

local LockModel = {}

local function piece(model: Model, group: string, name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Size = size
	p.CFrame = at
	p.Color = color
	p.Material = material
	p.Shape = shape or Enum.PartType.Block
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:SetAttribute("Piece", group)
	p.Parent = model
	return p
end

local function lock(kind: string): Model
	local model = Instance.new("Model")
	model.Name = "Lock"
	model:SetAttribute("Kind", kind)
	model.WorldPivot = CFrame.identity
	return model
end

-- A cylinder whose round face looks out of the wall.
local FACING = CFrame.Angles(0, math.pi / 2, 0)

function LockModel.Padlock(def: KeyConfig.KeyDef): Model
	local model = lock("Padlock")
	local metal = Enum.Material.Metal
	piece(model, "Body", "Body", BODY, CFrame.new(BODY_AT), BRASS, metal)
	for _, y in { -1, 1 } do -- darker bands top and bottom, so it reads as a lock and not a box
		piece(model, "Body", "Band", Vector3.new(BODY.X + 0.06, 0.12, BODY.Z + 0.06), CFrame.new(BODY_AT + Vector3.new(0, y * (BODY.Y / 2 - 0.06), 0)), BRASS_DARK, metal)
	end

	-- The emblem, glowing so it's found in the dark, with the keyhole in it.
	local emblem = CFrame.new(BODY_AT.X, BODY_AT.Y, FRONT)
	local glow = def.Color:Lerp(Color3.new(), 0.45) -- neon at full strength blooms over the keyhole
	if def.Shape == "Circle" then
		piece(model, "Body", "Emblem", Vector3.new(0.08, 0.58, 0.58), emblem * FACING, glow, Enum.Material.Neon, Enum.PartType.Cylinder)
	else
		local turn = if def.Shape == "Diamond" then CFrame.Angles(0, 0, math.pi / 4) else CFrame.identity
		local side = if def.Shape == "Diamond" then 0.43 else 0.54
		piece(model, "Body", "Emblem", Vector3.new(side, side, 0.08), emblem * turn, glow, Enum.Material.Neon)
	end
	local hole = emblem * CFrame.new(0, 0, -0.03)
	piece(model, "Plug", "KeyholeTop", Vector3.new(0.06, 0.25, 0.25), hole * CFrame.new(0, 0.07, 0) * FACING, BLACK, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
	piece(model, "Plug", "KeyholeSlot", Vector3.new(0.12, 0.28, 0.06), hole * CFrame.new(0, -0.08, 0), BLACK, Enum.Material.SmoothPlastic)

	-- The shackle: two legs and a half circle of short rods.
	local top = BODY_AT.Y + BODY.Y / 2
	local z = BODY_AT.Z
	local thick = 0.15
	local bend = top + 0.2
	local upright = CFrame.Angles(0, 0, math.pi / 2)
	for _, x in { -ARCH, ARCH } do
		piece(model, "Shackle", "ShackleLeg", Vector3.new(0.4, thick, thick), CFrame.new(x, bend - 0.2, z) * upright, STEEL, metal, Enum.PartType.Cylinder)
	end
	for i = 1, ARCH_PIECES do
		local a = math.pi * (i - 0.5) / ARCH_PIECES
		local length = 2 * (ARCH + thick / 2) * math.tan(math.pi / ARCH_PIECES / 2)
		piece(model, "Shackle", "ShackleArch", Vector3.new(length, thick, thick), CFrame.new(math.cos(a) * ARCH, bend + math.sin(a) * ARCH, z) * CFrame.Angles(0, 0, a + math.pi / 2), STEEL, metal, Enum.PartType.Cylinder)
	end
	return model
end

function LockModel.Latch(): Model
	local model = lock("Latch")
	local metal = Enum.Material.Metal
	local pivot = CFrame.new(0.55, 0, -0.56)
	model:SetAttribute("Pivot", pivot)
	piece(model, "Fixed", "Hinge", Vector3.new(0.3, 0.36, 0.36), CFrame.new(0.55, 0, -0.36) * FACING, IRON, metal, Enum.PartType.Cylinder)
	-- The catch the bar drops into: a floor and two cheeks, open at the top.
	piece(model, "Fixed", "Catch", Vector3.new(0.16, 0.1, 0.5), CFrame.new(-0.55, -0.19, -0.42), IRON, metal)
	piece(model, "Fixed", "Catch", Vector3.new(0.16, 0.36, 0.08), CFrame.new(-0.55, -0.06, -0.7), IRON, metal)
	piece(model, "Bar", "Bar", Vector3.new(1.3, 0.26, 0.12), pivot * CFrame.new(-0.55, 0, 0), STEEL, metal)
	piece(model, "Bar", "Pin", Vector3.new(0.18, 0.2, 0.2), pivot * CFrame.new(0, 0, -0.04) * FACING, IRON, metal, Enum.PartType.Cylinder)
	piece(model, "Bar", "Handle", Vector3.new(0.3, 0.2, 0.2), pivot * CFrame.new(-0.55, 0, -0.18) * FACING, IRON, metal, Enum.PartType.Cylinder)
	return model
end

return LockModel
