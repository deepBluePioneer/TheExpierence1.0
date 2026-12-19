--!strict
--[[
	GiltStyle (client UI): the museum-gilt look shared by the heist's haul
	meter, toasts and results (HeistController) and the Hub's leaderboard
	(LeaderboardController). Bodoni titles and Garamond text in parchment and
	gilt, like the museum's own wall labels.

	  GiltStyle.Colors   Gilt, Parchment, Faded, Ink
	  GiltStyle.Fonts    Title (Bodoni), Body (Garamond), Italic (Garamond italic)
	  GiltStyle.Label(props)          a transparent TextLabel in the style (props win)
	  GiltStyle.Rule(order, width)    a thin gilt rule with a small diamond in the middle
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local New, Children = Fusion.New, Fusion.Children

local Colors = table.freeze({
	Gilt = Color3.fromRGB(214, 178, 98),
	Parchment = Color3.fromRGB(236, 228, 210),
	Faded = Color3.fromRGB(168, 158, 138),
	Ink = Color3.fromRGB(14, 12, 10),
})

local body = Font.fromEnum(Enum.Font.Garamond)
local Fonts = table.freeze({
	Title = Font.fromEnum(Enum.Font.Bodoni),
	Body = body,
	Italic = Font.new(body.Family, Enum.FontWeight.Regular, Enum.FontStyle.Italic),
})

local GiltStyle = {
	Colors = Colors,
	Fonts = Fonts,
}

-- A transparent text label in the gilt style (props override the defaults).
function GiltStyle.Label(props: { [any]: any }): TextLabel
	local base: { [any]: any } = {
		BackgroundTransparency = 1,
		TextColor3 = Colors.Parchment,
		FontFace = Fonts.Body,
		TextSize = 18,
		TextStrokeColor3 = Colors.Ink,
		TextStrokeTransparency = 0.45,
	}
	for k, v in props do
		base[k] = v
	end
	return New("TextLabel")(base) :: TextLabel
end

-- A thin gilt rule with a small diamond in the middle.
function GiltStyle.Rule(order: number, width: number): Frame
	return New("Frame")({
		LayoutOrder = order,
		Size = UDim2.fromOffset(width, 9),
		BackgroundTransparency = 1,
		[Children] = {
			New("Frame")({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Colors.Gilt,
				BackgroundTransparency = 0.35,
				BorderSizePixel = 0,
			}),
			New("Frame")({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(6, 6),
				Rotation = 45,
				BackgroundColor3 = Colors.Gilt,
				BorderSizePixel = 0,
			}),
		},
	}) :: Frame
end

return table.freeze(GiltStyle)
