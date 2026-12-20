--!strict
--[[
	KeySign (client component): the sign on both faces of a door a key opens, in
	that key's shape and color. Shown while the door's Locked attribute is true.

	  KeySign.new(door, def) -> KeySign     one per tagged Door with a KeyId (KeyController)
	  sign:Destroy()
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)

local New, Children, Value = Fusion.New, Fusion.Children, Fusion.Value

local KeySign = {}
KeySign.__index = KeySign

-- The key's shape as UI, in the middle of its parent.
local function emblem(def: KeyConfig.KeyDef): Frame
	return New("Frame")({
		Name = "Emblem",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(0.42, 0.42),
		Rotation = if def.Shape == "Diamond" then 45 else 0,
		BackgroundColor3 = def.Color,
		BorderSizePixel = 0,
		[Children] = {
			New("UICorner")({ CornerRadius = if def.Shape == "Circle" then UDim.new(1, 0) else UDim.new(0.08, 0) }),
		},
	}) :: Frame
end

function KeySign.new(door: BasePart, def: KeyConfig.KeyDef)
	local trove = Trove.new()
	local locked = Value(door:GetAttribute("Locked") == true)
	trove:Connect(door:GetAttributeChangedSignal("Locked"), function()
		locked:set(door:GetAttribute("Locked") == true)
	end)
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		trove:Add(New("SurfaceGui")({
			Name = "KeySign",
			Face = face,
			Adornee = door,
			SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
			PixelsPerStud = 30,
			LightInfluence = 0, -- readable before the lights are on
			Enabled = locked,
			Parent = door,
			[Children] = {
				New("Frame")({
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromOffset(150, 150),
					BackgroundColor3 = GiltStyle.Colors.Ink,
					BackgroundTransparency = 0.15,
					[Children] = {
						New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
						New("UIStroke")({ Color = def.Color, Thickness = 6 }),
						emblem(def),
					},
				}),
			},
		}))
	end
	return setmetatable({ _trove = trove }, KeySign)
end

export type KeySign = typeof(KeySign.new(nil :: any, nil :: any))

function KeySign.Destroy(self: KeySign)
	self._trove:Destroy()
end

return KeySign
