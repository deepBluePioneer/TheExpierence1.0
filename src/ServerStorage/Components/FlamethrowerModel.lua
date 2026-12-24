--!strict
--[[
	FlamethrowerModel: builds the flamethrower Tool from plain parts, a stand-in
	until there is a real model. A one-handed gun: its Handle's -Z is where the
	fire goes, a fuel can under the barrel, a gauge on its back.

	  Tool() -> Tool   its Handle has the Attachments Nozzle and Pilot, facing where the fire goes
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local FlameConfig = require(ReplicatedStorage.Source.Shared.FlameConfig)
local Tags = require(ReplicatedStorage.Source.Tags)

local STEEL, DARK, BRASS = Color3.fromRGB(78, 80, 84), Color3.fromRGB(38, 38, 42), Color3.fromRGB(150, 128, 86)
local RED, SOOT, DIAL = Color3.fromRGB(138, 34, 26), Color3.fromRGB(24, 22, 22), Color3.fromRGB(226, 220, 204)
local ALONG = CFrame.Angles(0, math.rad(90), 0) -- a cylinder lies along its X: this lays it along Z

local FlamethrowerModel = {}

function FlamethrowerModel.Tool(): Tool
	local tool = Instance.new("Tool")
	tool.Name = FlameConfig.ToolName
	tool.ToolTip = "Hold to fire"
	tool.CanBeDropped = false
	tool.ManualActivationOnly = true
	tool.Grip = FlameConfig.Grip
	tool:SetAttribute("Hold", "Flamethrower")
	tool:AddTag(Tags.HeldItem)
	tool:AddTag(Tags.Flamethrower)

	local handle: BasePart? = nil
	local function part(name: string, size: Vector3, at: CFrame, color: Color3, round: boolean?): BasePart
		local p = Instance.new("Part")
		if round then
			p.Shape = Enum.PartType.Cylinder
		end
		p.Name = name
		p.Size = size
		p.Color = color
		p.Material = Enum.Material.Plastic -- matte, like all metal in the level (MatteFinish)
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false
		p.CastShadow = false -- its own fire would throw it over the whole room
		p.Massless = true
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		p.CFrame = at
		if handle then
			local weld = Instance.new("WeldConstraint")
			weld.Part0 = handle
			weld.Part1 = p
			weld.Parent = p
		end
		p.Parent = tool
		return p
	end
	-- A tube along the gun: thick across, long, its middle at x, y, z.
	local function tube(name: string, thick: number, long: number, x: number, y: number, z: number, color: Color3)
		part(name, Vector3.new(long, thick, thick), CFrame.new(x, y, z) * ALONG, color, true)
	end

	local body = part("Handle", Vector3.new(0.22, 0.24, 0.8), CFrame.identity, STEEL)
	handle = body
	part("Grip", Vector3.new(0.2, 0.5, 0.26), CFrame.new(0, -0.32, 0.24) * CFrame.Angles(math.rad(-15), 0, 0), DARK)
	part("Rib", Vector3.new(0.08, 0.05, 0.62), CFrame.new(0, 0.14, -0.06), DARK)
	tube("Cap", 0.2, 0.1, 0, 0, 0.43, DARK)
	tube("Barrel", 0.19, 1.1, 0, 0, -0.85, DARK)
	tube("Shroud", 0.28, 0.42, 0, 0, -1.2, STEEL)
	tube("Ring", 0.32, 0.06, 0, 0, -0.98, BRASS)
	tube("Muzzle", 0.34, 0.1, 0, 0, -1.45, SOOT)
	tube("Mouth", 0.22, 0.03, 0, 0, -1.515, Color3.fromRGB(10, 9, 9))
	tube("Can", 0.36, 0.74, 0, -0.37, -0.72, RED)
	tube("CanBand", 0.38, 0.08, 0, -0.37, -0.72, BRASS)
	tube("CanEnd", 0.24, 0.84, 0, -0.37, -0.72, DARK)
	tube("PilotPipe", 0.06, 0.5, 0, -0.19, -1.31, BRASS)
	tube("Gauge", 0.13, 0.08, 0, 0.22, 0.2, BRASS)
	tube("GaugeDial", 0.1, 0.02, 0, 0.22, 0.245, DIAL)

	for name, at in { Nozzle = FlameConfig.Nozzle, Pilot = FlameConfig.PilotAt } do
		local mark = Instance.new("Attachment")
		mark.Name = name
		mark.CFrame = CFrame.new(at) -- its -Z is the way the fire goes
		mark.Parent = body
	end
	return tool
end

return FlamethrowerModel
