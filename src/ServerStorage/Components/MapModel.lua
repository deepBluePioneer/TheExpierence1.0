--!strict
--[[
	MapModel: the Map tool's sheet, a plain stand-in (MapService gives one to
	every character; the level viewer holds the same one, avatar.mjs).

	  Tool() -> Tool   tagged MapTool and HeldItem, held as HoldConfig's "Map"
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapConfig = require(ReplicatedStorage.Source.Shared.MapConfig)
local Tags = require(ReplicatedStorage.Source.Tags)

local PAPER = Color3.fromRGB(226, 214, 184)
local FOLD = Color3.fromRGB(150, 136, 104)

local MapModel = {}

-- The sheet: a Tool with a paper Handle (held by its near edge, +Z) and a fold across it.
function MapModel.Tool(): Tool
	local size = MapConfig.Sheet
	local tool = Instance.new("Tool")
	tool.Name = MapConfig.ToolName
	tool.ToolTip = "Hold it to see the museum's plan"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.ManualActivationOnly = true -- a click does nothing with it
	tool.Grip = MapConfig.Grip
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(size[1], size[2], size[3])
	handle.Material = Enum.Material.SmoothPlastic
	handle.Color = PAPER
	local fold = Instance.new("Part")
	fold.Name = "Fold"
	fold.Size = Vector3.new(0.03, size[2] + 0.01, size[3])
	fold.Material = Enum.Material.SmoothPlastic
	fold.Color = FOLD
	fold.CFrame = handle.CFrame
	for _, part in { handle, fold } do
		part.Anchored = false
		part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
		part.CastShadow = false
		part.Massless = true
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Parent = tool
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = fold
	weld.Parent = handle
	tool:SetAttribute("Hold", "Map")
	tool:AddTag(Tags.HeldItem)
	tool:AddTag(Tags.MapTool)
	return tool
end

return MapModel
