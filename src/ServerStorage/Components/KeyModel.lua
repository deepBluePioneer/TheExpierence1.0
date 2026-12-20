--!strict
--[[
	KeyModel: builds a key's parts, its bow shaped by KeyConfig's Shape.

	  Display(def) -> Model   an anchored key to look at (alcove, desk); PrimaryPart = the shaft
	  Tool(id, def) -> Tool   the same key to hold; its KeyId attribute says which
	Both stand upright: bow at the bottom of +Y, bit at the top.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)

local SHAFT = Vector3.new(0.16, 1.1, 0.16)

local KeyModel = {}

local function piece(parent: Instance, name: string, size: Vector3, offset: CFrame, color: Color3, handle: BasePart?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	p.Color = color
	p.Material = Enum.Material.Plastic -- matte, like all metal in the level (MatteFinish)
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.Massless = true
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.CFrame = if handle then handle.CFrame * offset else offset
	if handle then
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = handle
		weld.Part1 = p
		weld.Parent = p
	end
	p.Parent = parent
	return p
end

local function build(parent: Instance, def: KeyConfig.KeyDef): Part
	local color = def.Color
	local shaft = piece(parent, "Handle", SHAFT, CFrame.identity, color, nil)
	local bow = CFrame.new(0, -SHAFT.Y / 2 - 0.22, 0)
	if def.Shape == "Circle" then
		local disc = piece(parent, "Bow", Vector3.new(0.16, 0.62, 0.62), bow * CFrame.Angles(0, math.pi / 2, 0), color, shaft)
		disc.Shape = Enum.PartType.Cylinder
	else
		local turn = if def.Shape == "Diamond" then CFrame.Angles(0, 0, math.pi / 4) else CFrame.identity
		piece(parent, "Bow", Vector3.new(0.5, 0.5, 0.16), bow * turn, color, shaft)
	end
	piece(parent, "Bit", Vector3.new(0.3, 0.14, 0.14), CFrame.new(0.2, SHAFT.Y / 2 - 0.08, 0), color, shaft)
	piece(parent, "Bit", Vector3.new(0.22, 0.14, 0.14), CFrame.new(0.16, SHAFT.Y / 2 - 0.34, 0), color, shaft)
	return shaft
end

function KeyModel.Display(def: KeyConfig.KeyDef): Model
	local model = Instance.new("Model")
	model.Name = "Key"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.PrimaryPart = build(model, def)
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") then
			p.Anchored = true
		end
	end
	return model
end

function KeyModel.Tool(id: string, def: KeyConfig.KeyDef): Tool
	local tool = Instance.new("Tool")
	tool.Name = string.upper(string.sub(def.Name, 1, 1)) .. string.sub(def.Name, 2)
	tool.ToolTip = "Opens the " .. def.Opens
	tool.CanBeDropped = false
	tool.ManualActivationOnly = true
	tool.Grip = CFrame.new(0, -0.5, 0)
	tool:SetAttribute("KeyId", id)
	build(tool, def)
	return tool
end

return KeyModel
