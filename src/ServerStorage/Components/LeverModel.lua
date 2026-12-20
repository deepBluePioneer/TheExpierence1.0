--!strict
--[[
	LeverModel: the lever at the back of the elevator that ends the night.
	LevelBuilder (section Elevator) stands it in the cab; GameFlowService gives
	it its prompt; the client's LeaveLever component swings it and writes its sign.

	LeverModel.new() -> Model   at the origin: its foot on the floor, front (the
	                            side you pull it toward) along -Z

	  Housing         the root, tagged LeaveLever. Attributes: Hinge (CFrame in
	                  the Housing's space the arm turns about), Pulled (server)
	  Arm, Grip       move with the lever (attribute Piece = "Arm"); built up
	  Lamp, Sign      the client colors the one and writes on the other's Front
	  PromptLocation
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tags = require(ReplicatedStorage.Source.Tags)

local IRON = Color3.fromRGB(52, 52, 56)
local BRASS = Color3.fromRGB(150, 112, 52)
local STEEL = Color3.fromRGB(168, 172, 178)
local RED = Color3.fromRGB(150, 28, 24)
local BLACK = Color3.fromRGB(10, 10, 12)

local HINGE = CFrame.new(0, 2.5, 0) -- from the floor
local REST = math.rad(30) -- how far the arm leans away from you before it's pulled
local ARM = 2.5 -- studs from the hinge to the grip

local LeverModel = {}

function LeverModel.new(): Model
	local model = Instance.new("Model")
	model.Name = "LeaveLever"
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- the component needs all of it

	local function piece(name: string, size: Vector3, at: CFrame, color: Color3, material: Enum.Material, solid: boolean): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = solid
		p.CanQuery = solid
		p.CanTouch = false
		p.Size = size
		p.CFrame = at
		p.Color = color
		p.Material = material
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.Parent = model
		return p
	end
	local metal, smooth = Enum.Material.Metal, Enum.Material.SmoothPlastic

	piece("Foot", Vector3.new(2.9, 0.3, 2), CFrame.new(0, 0.15, 0), IRON, metal, true)
	local housing = piece("Housing", Vector3.new(2.4, 2.6, 1.3), CFrame.new(0, 1.6, 0), IRON, metal, true)
	piece("Cap", Vector3.new(2.6, 0.12, 1.5), CFrame.new(0, 2.96, 0), BRASS, metal, true)
	piece("Slot", Vector3.new(0.34, 0.06, 1.2), CFrame.new(0, 3.01, 0), BLACK, smooth, false)

	local arm = HINGE * CFrame.Angles(REST, 0, 0)
	for _, p in {
		piece("Arm", Vector3.new(0.22, ARM, 0.22), arm * CFrame.new(0, ARM / 2, 0), STEEL, metal, false),
		piece("Grip", Vector3.new(1.3, 0.36, 0.36), arm * CFrame.new(0, ARM, 0), RED, smooth, false),
	} do
		p:SetAttribute("Piece", "Arm")
		if p.Name == "Grip" then
			p.Shape = Enum.PartType.Cylinder
		end
	end

	piece("SignFrame", Vector3.new(2.2, 1.5, 0.08), CFrame.new(0, 1.75, -0.69), BRASS, metal, false)
	piece("Sign", Vector3.new(2.04, 1.34, 0.06), CFrame.new(0, 1.75, -0.73), BLACK, smooth, false)
	local lamp = piece("Lamp", Vector3.one * 0.44, CFrame.new(0.9, 3.16, -0.3), BLACK, Enum.Material.Neon, false)
	lamp.Shape = Enum.PartType.Ball

	local prompt = piece("PromptLocation", Vector3.one * 0.5, CFrame.new(0, 4.1, -0.6), BRASS, smooth, false)
	prompt.Transparency = 1
	prompt.CastShadow = false
	prompt:SetAttribute("ActionText", "Pull")
	prompt:SetAttribute("ObjectText", "Leave for the night")

	housing:SetAttribute("Hinge", housing.CFrame:ToObjectSpace(HINGE))
	housing:SetAttribute("Pulled", false)
	housing:AddTag((Tags :: any).LeaveLever or "LeaveLever") -- (Studio caches modules: an older Tags may lack it)
	model.PrimaryPart = housing
	model.WorldPivot = CFrame.identity
	housing.PivotOffset = housing.CFrame:Inverse()
	return model
end

return LeverModel
