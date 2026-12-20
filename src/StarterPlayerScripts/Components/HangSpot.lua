--!strict
--[[
	HangSpot (client component): shows where the clean painting in your hands
	goes back on the wall. A see-through ghost of the painting in a bright frame,
	with a Highlight round it that pulses and shows through walls (and through
	the painting you hold in front of it). Only on this client.

	  HangSpot.new(spot, art, settings) -> HangSpot   spot: the PaintingSpot part; art: the painting's root
	  hang:Step(now)                                  every frame
	  hang:Destroy()

	hang.Spot is the part it was made for. settings (live): PlaceColor,
	PlacePulse, PlaceFill (RestorationConfig).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)

local BAR = 0.22 -- studs: how thick the bright frame is
local GHOST = 0.45 -- how see-through the ghost's picture is

export type Settings = { PlaceColor: Color3, PlacePulse: number, PlaceFill: number }

local HangSpot = {}
HangSpot.__index = HangSpot

local function picture(art: BasePart): string
	local canvas = art.Parent and art.Parent:FindFirstChild("Canvas", true)
	for _, child in if canvas then canvas:GetChildren() else {} do
		if child:IsA("Decal") and child.Texture ~= "" then
			return child.Texture
		end
	end
	return ""
end

function HangSpot.new(spot: BasePart, art: BasePart, settings: Settings)
	local trove = Trove.new()
	local model = trove:Add(Instance.new("Model"))
	model.Name = "HangSpot"

	local function piece(name: string, size: Vector3, offset: Vector3): Part
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.CanCollide = false
		p.CanTouch = false
		p.CanQuery = false -- never in the way of a click or a throw
		p.CastShadow = false
		p.Size = size
		p.CFrame = spot.CFrame * CFrame.new(offset)
		p.Material = Enum.Material.Neon
		p.Parent = model
		return p
	end
	local width, height = spot.Size.X, spot.Size.Y
	local bars = {
		piece("Top", Vector3.new(width + BAR * 2, BAR, 0.16), Vector3.new(0, (height + BAR) / 2, 0)),
		piece("Bottom", Vector3.new(width + BAR * 2, BAR, 0.16), Vector3.new(0, -(height + BAR) / 2, 0)),
		piece("Left", Vector3.new(BAR, height, 0.16), Vector3.new(-(width + BAR) / 2, 0, 0)),
		piece("Right", Vector3.new(BAR, height, 0.16), Vector3.new((width + BAR) / 2, 0, 0)),
	}
	local ghost = piece("Ghost", Vector3.new(width, height, 0.05), Vector3.zero)
	ghost.Material = Enum.Material.SmoothPlastic
	ghost.Color = Color3.fromRGB(20, 24, 24)
	ghost.Transparency = 0.5
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Front
	decal.Texture = picture(art)
	decal.Transparency = GHOST
	decal.Parent = ghost

	local highlight = Instance.new("Highlight")
	highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
	highlight.OutlineTransparency = 0
	highlight.Adornee = model
	highlight.Parent = model
	model.Parent = spot

	local self = setmetatable({
		Spot = spot,
		_settings = settings,
		_trove = trove,
		_bars = bars,
		_highlight = highlight,
	}, HangSpot)
	self:Step(time())
	return self
end

export type HangSpot = typeof(HangSpot.new(nil :: any, nil :: any, nil :: any))

function HangSpot.Step(self: HangSpot, now: number)
	local settings = self._settings
	local beat = 0.5 + 0.5 * math.sin(now * 2 * math.pi / math.max(settings.PlacePulse, 0.1)) -- 0..1
	local highlight = self._highlight
	highlight.FillColor = settings.PlaceColor
	highlight.OutlineColor = settings.PlaceColor:Lerp(Color3.new(1, 1, 1), 0.5 * beat)
	highlight.FillTransparency = 1 - settings.PlaceFill * beat
	for _, bar in self._bars do
		bar.Color = settings.PlaceColor
	end
end

function HangSpot.Destroy(self: HangSpot)
	self._trove:Destroy()
end

return HangSpot
