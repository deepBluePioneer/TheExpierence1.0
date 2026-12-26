--!strict
--[[
	LivesHud (client, Fusion): lives on screen, in the museum-gilt style.
	LivesController and SpectateController set the Values; nothing here decides
	anything.

	  Shown     whether the night is on
	  OnGlass   your own lives show in your helmet (HelmetController), and not here
	  Crew      { { Name, Lives, State, Mine } }, you first: a row under the counter
	  Lives     what a full set of lives is (the empty diamonds)
	  Notice    { Title, Detail } over a darkened screen ("Caught"); nil: none
	  Watching  { Name, Detail } in the bar at the bottom; nil: not spectating
	  Keys      { Back, Next }: what the arrows say
	  Back, Next   the arrow buttons themselves (for an InputBinding's UIButton)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)

local New, Children, Value, Computed, Tween = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed, Fusion.Tween

local GILT, FADED, INK = GiltStyle.Colors.Gilt, GiltStyle.Colors.Faded, GiltStyle.Colors.Ink
local TITLE_FONT, ITALIC_FONT = GiltStyle.Fonts.Title, GiltStyle.Fonts.Italic
local label = GiltStyle.Label
local FADE = TweenInfo.new(0.5, Enum.EasingStyle.Sine, Enum.EasingDirection.Out)
local DIM = 0.25 -- how see-through the screen is behind a notice

export type Member = { Name: string, Lives: number, State: string, Mine: boolean }

local LivesHud = {}
LivesHud.__index = LivesHud

function LivesHud.new()
	local self = setmetatable({
		Shown = Value(false),
		OnGlass = Value(false),
		Crew = Value({} :: { Member }),
		Lives = Value(3),
		Notice = Value(nil :: { Title: string, Detail: string }?),
		Watching = Value(nil :: { Name: string, Detail: string }?),
		Keys = Value({ Back = "", Next = "" }),
		Back = nil :: TextButton?,
		Next = nil :: TextButton?,
		Gui = nil :: ScreenGui?,
	}, LivesHud)
	self:_build()
	return self
end

-- One of the crew: their lives as diamonds, and their name.
function LivesHud:_member(order: number, member: Member, full: number): Frame
	local out = member.State == "Out"
	local pips = {}
	for k = 1, full do
		local left = k <= member.Lives
		table.insert(
			pips,
			New("Frame")({
				Name = "Life",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0, k * 14 - 6, 0.5, 0),
				Size = UDim2.fromOffset(7, 7),
				Rotation = 45,
				BackgroundColor3 = GILT,
				BackgroundTransparency = if left then 0 else 1,
				BorderSizePixel = 0,
				[Children] = {
					New("UIStroke")({ Color = if left then GILT else FADED, Thickness = 1 }),
				},
			})
		)
	end
	return New("Frame")({
		Name = member.Name,
		LayoutOrder = order,
		AutomaticSize = Enum.AutomaticSize.X,
		Size = UDim2.fromOffset(0, 20),
		BackgroundTransparency = 1,
		[Children] = {
			New("UIListLayout")({
				FillDirection = Enum.FillDirection.Horizontal,
				VerticalAlignment = Enum.VerticalAlignment.Center,
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 6),
			}),
			New("Frame")({
				LayoutOrder = 1,
				Size = UDim2.new(0, full * 14, 1, 0),
				BackgroundTransparency = 1,
				[Children] = pips,
			}),
			label({
				LayoutOrder = 2,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromScale(0, 1),
				TextSize = 16,
				TextColor3 = if out then FADED else GiltStyle.Colors.Parchment,
				RichText = true,
				-- (your own name needn't be there: the first one is you)
				Text = if member.Mine then "" elseif out then `<s>{member.Name}</s>` else member.Name,
				Visible = not member.Mine,
			}),
		},
	}) :: Frame
end

function LivesHud:_arrow(name: string, side: number, sign: string): TextButton
	return New("TextButton")({
		Name = name,
		AnchorPoint = Vector2.new(side, 0.5),
		Position = UDim2.fromScale(side, 0.5),
		Size = UDim2.fromOffset(64, 48),
		BackgroundTransparency = 1,
		FontFace = TITLE_FONT,
		TextSize = 24,
		TextColor3 = GILT,
		Text = Computed(function()
			local key = (self.Keys:get() :: any)[name]
			if key == "" then
				return sign
			end
			return if side == 0 then `{sign} {key}` else `{key} {sign}`
		end),
	}) :: TextButton
end

function LivesHud:_build()
	local watching = Computed(function()
		return self.Watching:get() ~= nil
	end)
	self.Back = self:_arrow("Back", 0, "\u{2039}")
	self.Next = self:_arrow("Next", 1, "\u{203A}")
	self.Gui = New("ScreenGui")({
		Name = "Lives",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 5, -- under the counter, toasts and the fade to black (RestorationHud)
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			New("Frame")({
				Name = "Dark",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = INK,
				BackgroundTransparency = Tween(
					Computed(function()
						return if self.Notice:get() then DIM else 1
					end),
					FADE
				),
			}),
			New("Frame")({
				Name = "Crew",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 50),
				Size = UDim2.new(1, 0, 0, 20),
				BackgroundTransparency = 1,
				Visible = self.Shown,
				[Children] = {
					New("UIListLayout")({
						FillDirection = Enum.FillDirection.Horizontal,
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						SortOrder = Enum.SortOrder.LayoutOrder,
						Padding = UDim.new(0, 22),
					}),
					Computed(function()
						local rows = {}
						local onGlass = self.OnGlass:get()
						for k, member in self.Crew:get() do
							if member.Mine and onGlass then
								continue
							end
							table.insert(rows, self:_member(k, member, self.Lives:get()))
						end
						return rows
					end, Fusion.cleanup),
				},
			}),
			New("Frame")({
				Name = "Notice",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.45),
				Size = UDim2.new(1, -40, 0, 110),
				BackgroundTransparency = 1,
				Visible = Computed(function()
					return self.Notice:get() ~= nil
				end),
				[Children] = {
					New("UIListLayout")({
						SortOrder = Enum.SortOrder.LayoutOrder,
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
						Padding = UDim.new(0, 8),
					}),
					label({
						LayoutOrder = 1,
						Size = UDim2.new(1, 0, 0, 48),
						FontFace = TITLE_FONT,
						TextSize = 46,
						TextColor3 = GILT,
						Text = Computed(function()
							local notice = self.Notice:get()
							return if notice then notice.Title else ""
						end),
					}),
					GiltStyle.Rule(2, 240),
					label({
						LayoutOrder = 3,
						Size = UDim2.new(1, 0, 0, 26),
						FontFace = ITALIC_FONT,
						TextSize = 21,
						Text = Computed(function()
							local notice = self.Notice:get()
							return if notice then notice.Detail else ""
						end),
					}),
				},
			}),
			New("Frame")({
				Name = "Watching",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -28),
				Size = UDim2.new(1, -40, 0, 58),
				BackgroundColor3 = INK,
				BackgroundTransparency = 0.35,
				Visible = watching,
				[Children] = {
					New("UISizeConstraint")({ MaxSize = Vector2.new(440, 58) }),
					New("UIStroke")({ Color = GILT, Thickness = 1, Transparency = 0.4 }),
					self.Back,
					self.Next,
					label({
						Position = UDim2.fromOffset(64, 6),
						Size = UDim2.new(1, -128, 0, 26),
						FontFace = TITLE_FONT,
						TextSize = 22,
						TextTruncate = Enum.TextTruncate.AtEnd,
						Text = Computed(function()
							local who = self.Watching:get()
							return if who then who.Name else ""
						end),
					}),
					label({
						Position = UDim2.fromOffset(64, 32),
						Size = UDim2.new(1, -128, 0, 18),
						FontFace = ITALIC_FONT,
						TextSize = 16,
						TextColor3 = FADED,
						TextTruncate = Enum.TextTruncate.AtEnd,
						Text = Computed(function()
							local who = self.Watching:get()
							return if who then who.Detail else ""
						end),
					}),
				},
			}),
		},
	}) :: ScreenGui
end

function LivesHud:Destroy()
	if self.Gui then
		self.Gui:Destroy()
	end
end

export type LivesHud = typeof(LivesHud.new())

return LivesHud
