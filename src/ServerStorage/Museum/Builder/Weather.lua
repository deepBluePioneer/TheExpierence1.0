--!strict
--[[
	Weather: what the storm needs at each stretch of glass (StormController): its
	flash of lightning, the sound of rain on it, and rain falling outside.

	  Weather.At(parent, room, kind, glass, source, rain?)
	    kind    "Window" or "Roof"
	    glass   the part that is it (tagged StormWindow); an invisible one over a roof
	    source  CFrame outside, looking in: where the lightning shines from
	    rain    where it falls (Museum/Rain.lua), if it can there
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Solids = require(script.Parent.Solids)
local Tags = require(ReplicatedStorage.Source.Tags)

local STREAK = "rbxassetid://118141077671559" -- Storm Rain Streak (assets/textures/RainStreak.png)
local LOOK = table.freeze({ color = Color3.fromRGB(120, 140, 160), material = Enum.Material.SmoothPlastic, clear = 1 })
local FULL = 24 * 16 -- square studs of rain that get all of StormConfig.ParticleRate

local Weather = {}
Weather.Hidden = LOOK

function Weather.At(parent: Instance, room: string, kind: string, glass: BasePart, source: CFrame, rain: any)
	glass:SetAttribute("Room", room)
	glass:SetAttribute("Kind", kind)
	-- On a part of its own: the glass would shade a light inside it.
	local flash = Solids.Ghost(Solids.Box(parent, "FlashSource", source, Vector3.one * 0.2, LOOK))
	local spot = Instance.new("SpotLight")
	spot.Face = Enum.NormalId.Front
	spot.Color = Color3.fromRGB(205, 218, 255)
	spot.Brightness = 0
	spot.Range = if kind == "Roof" then 60 else 46
	spot.Angle = if kind == "Roof" then 90 else 75
	spot.Shadows = false
	spot.Enabled = false
	spot.Parent = flash
	local link = Instance.new("ObjectValue")
	link.Name = "Flash"
	link.Value = flash
	link.Parent = glass
	local patter = Instance.new("Attachment")
	patter.Name = "Rain"
	patter.Parent = glass
	CollectionService:AddTag(glass, Tags.StormWindow)

	if rain == nil then
		return
	end
	local along = Vector3.new(rain.u[1], 0, rain.u[2])
	local at = CFrame.fromMatrix(Vector3.new(rain.x, rain.y, rain.z), along, Vector3.yAxis)
	local box = Solids.Ghost(Solids.Box(parent, "RainEmitter", at, Vector3.new(rain.wide, 0.2, rain.deep), LOOK))
	box:SetAttribute("Room", room)
	box:SetAttribute("Share", math.clamp(rain.wide * rain.deep / FULL, 0.1, 2)) -- as thick in a narrow box as in a wide one
	local e = Instance.new("ParticleEmitter")
	e.Name = "Rain"
	e.Enabled = false
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Speed = NumberRange.new(42, 52)
	e.Lifetime = NumberRange.new(0.8, 1.1)
	e.Rate = 320
	e.Texture = STREAK
	e.Size = NumberSequence.new(0.35)
	e.Squash = NumberSequence.new(-3) -- negative stretches it tall, along the fall
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Color = ColorSequence.new(Color3.fromRGB(215, 228, 248))
	e.Transparency = NumberSequence.new(0.1)
	e.LightEmission = 0.7
	e.Brightness = 2.5
	e.Acceleration = Vector3.new(0, -20, 0)
	if rain.fall then -- drops go through everything, so they end above the roof
		local speed = 46
		e.Speed = NumberRange.new(speed)
		e.Acceleration = Vector3.zero
		e.Lifetime = NumberRange.new(rain.fall / speed * 0.85, rain.fall / speed)
	end
	e.Parent = box
	CollectionService:AddTag(box, Tags.RainEmitter)
end

return Weather
