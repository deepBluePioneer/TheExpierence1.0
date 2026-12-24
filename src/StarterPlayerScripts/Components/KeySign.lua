--!strict
--[[
	KeySign (client component): the sign on both faces of a door a key opens, in
	that key's shape and color. Shown while the door's Locked attribute is true.
	A door with a Model "Lock" of its own (a generated museum's) shows that instead.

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

-- The key's shape as UI, in the middle of its parent: one square, or as many bars as it has pairs of sides.
local BARS: { [string]: number } = { Hexagon = 3, Octagon = 4 }
local function emblem(def: KeyConfig.KeyDef): { Frame }
	local list = {}
	local bars = BARS[def.Shape] or 1
	for k = 1, bars do
		table.insert(
			list,
			New("Frame")({
				Name = "Emblem",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(if bars == 1 then 0.42 else 0.5 * math.tan(math.pi / bars / 2), if bars == 1 then 0.42 else 0.5),
				Rotation = if def.Shape == "Diamond" then 45 else 180 / bars * k,
				BackgroundColor3 = def.Color,
				BorderSizePixel = 0,
				[Children] = {
					New("UICorner")({ CornerRadius = if def.Shape == "Circle" then UDim.new(1, 0) else UDim.new(0.04, 0) }),
				},
			}) :: Frame
		)
	end
	return list
end

function KeySign.new(door: BasePart, def: KeyConfig.KeyDef)
	local trove = Trove.new()
	local own = door:FindFirstChild("Lock")
	if own then
		local function show()
			local gone = if door:GetAttribute("Locked") == true then 0 else 1
			for _, part in own:GetDescendants() do
				if part:IsA("BasePart") then
					part.LocalTransparencyModifier = gone
				end
			end
		end
		trove:Connect(door:GetAttributeChangedSignal("Locked"), show)
		show()
		return setmetatable({ _trove = trove }, KeySign)
	end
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
