--!strict
--[[
	CleanShine (client): what a painting does the moment its web is gone. A
	band of light sweeps across the picture, its edge lights up gold and fades,
	and a few gold sparkles drift off it. Everyone nearby sees it.

	CleanShine.Play(canvas, seconds) -> a Trove; it cleans itself up when done,
	or Destroy it sooner.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)

local GILT = GiltStyle.Colors.Gilt
local SPARKLES = 45
local SPARKLE_LIFE = 1.6 -- seconds, at most

local CleanShine = {}

function CleanShine.Play(canvas: BasePart, seconds: number): any
	local trove = Trove.new()
	local size = math.sqrt(canvas.Size.X * canvas.Size.Y)

	local gui = trove:Add(Instance.new("SurfaceGui"))
	gui.Name = "CleanShine"
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0
	gui.Brightness = 2
	gui.ZOffset = 1
	gui.ClipsDescendants = true

	local band = Instance.new("Frame")
	band.Name = "Band"
	band.Size = UDim2.fromScale(1, 1)
	band.BackgroundColor3 = Color3.fromRGB(255, 246, 220)
	band.BorderSizePixel = 0
	local sweep = Instance.new("UIGradient")
	sweep.Rotation = 25
	sweep.Offset = Vector2.new(-1, 0)
	sweep.Transparency = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 1),
		NumberSequenceKeypoint.new(0.3, 1),
		NumberSequenceKeypoint.new(0.5, 0.3),
		NumberSequenceKeypoint.new(0.7, 1),
		NumberSequenceKeypoint.new(1, 1),
	})
	sweep.Parent = band
	band.Parent = gui

	local thick = math.max(size * 50 * 0.015, 2) -- pixels
	local edge = Instance.new("Frame")
	edge.Name = "Edge"
	edge.Position = UDim2.fromOffset(thick, thick)
	edge.Size = UDim2.new(1, -2 * thick, 1, -2 * thick)
	edge.BackgroundTransparency = 1
	local stroke = Instance.new("UIStroke")
	stroke.Color = GILT
	stroke.Thickness = thick
	stroke.Parent = edge
	edge.Parent = gui
	gui.Parent = canvas

	local sparkles = trove:Add(Instance.new("ParticleEmitter"))
	sparkles.Name = "CleanSparkles"
	sparkles.Enabled = false
	sparkles.Texture = "rbxasset://textures/particles/sparkles_main.dds"
	sparkles.Color = ColorSequence.new(GILT)
	sparkles.LightEmission = 1
	sparkles.LightInfluence = 0
	sparkles.EmissionDirection = Enum.NormalId.Front
	sparkles.Speed = NumberRange.new(size * 0.03, size * 0.12)
	sparkles.SpreadAngle = Vector2.new(60, 60)
	sparkles.Acceleration = Vector3.new(0, -size * 0.05, 0)
	sparkles.Lifetime = NumberRange.new(SPARKLE_LIFE * 0.5, SPARKLE_LIFE)
	sparkles.Size = NumberSequence.new({
		NumberSequenceKeypoint.new(0, 0),
		NumberSequenceKeypoint.new(0.2, size * 0.05),
		NumberSequenceKeypoint.new(1, 0),
	})
	sparkles.Parent = canvas
	sparkles:Emit(SPARKLES)

	local function play(instance: Instance, info: TweenInfo, goal: { [string]: any })
		trove:Add(TweenService:Create(instance, info, goal), "Cancel"):Play()
	end
	play(
		sweep,
		TweenInfo.new(seconds * 0.6, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut),
		{ Offset = Vector2.new(1, 0) }
	)
	play(stroke, TweenInfo.new(seconds, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { Transparency = 1 })
	trove:AddPromise(Promise.delay(math.max(seconds, SPARKLE_LIFE)):andThen(function()
		trove:Destroy()
	end))
	return trove
end

return CleanShine
