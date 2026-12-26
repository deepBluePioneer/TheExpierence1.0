--!strict
--[[
	RestorationHud (client, Fusion): everything the restoration shows on screen,
	in the museum-gilt style. RestorationController sets the Values and calls
	Toast / ShowResults; nothing here decides anything.

	  State     FlowState
	  Restored, Total   paintings
	  Hover     the painting on your easel: { Title, Artist, Note, Clean }
	  Cleaning  at an easel: "Wiping", then "Clean" once the web is gone; else nil
	  Pointer, Radius   the cloth ring on screen (nil = hidden)
	  Black     1 clear .. 0 black
	  ReturnIn  whole seconds until the results screen ends (0 = leaving now)
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local ArtFee = require(ReplicatedStorage.Source.Shared.ArtFee)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)

local New, Children, Value, Computed, Tween =
	Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed, Fusion.Tween

local CREAM = Color3.fromRGB(240, 236, 226)
local DIM = Color3.fromRGB(20, 20, 24)
local GILT = GiltStyle.Colors.Gilt
local FADED = GiltStyle.Colors.Faded
local INK = GiltStyle.Colors.Ink
local TITLE_FONT = GiltStyle.Fonts.Title
local ITALIC_FONT = GiltStyle.Fonts.Italic
local giltLabel = GiltStyle.Label
local giltRule = GiltStyle.Rule

local RestorationHud = {}
RestorationHud.__index = RestorationHud

export type Hover = { Title: string, Artist: string, Note: string, Clean: boolean }

local function fadeInfo(seconds: number): TweenInfo
	return TweenInfo.new(seconds, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
end

function RestorationHud.new(fadeTime: number)
	local self = setmetatable({
		State = Value("Gathering"),
		Restored = Value(0),
		Total = Value(0),
		OnGlass = Value(false), -- the counter shows in your helmet (HelmetController), and not here
		Hover = Value(nil :: Hover?),
		Cleaning = Value(nil :: string?),
		Pointer = Value(nil :: Vector2?),
		Radius = Value(20),
		Black = Value(1),
		ReturnIn = Value(0),
		_fade = Value(fadeInfo(fadeTime)),
		_trove = Trove.new(),
		_toastCount = 0,
		_toasts = nil :: Frame?,
		_results = nil :: Frame?,
		Gui = nil :: ScreenGui?,
	}, RestorationHud)
	self:_build()
	return self
end

function RestorationHud:SetFadeTime(seconds: number)
	self._fade:set(fadeInfo(seconds))
end

function RestorationHud:_build()
	local playing = Computed(function()
		local state = self.State:get()
		return state == "Play" or state == "Arrive"
	end)

	local toasts = New("Frame")({
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -24, 0, 120),
		Size = UDim2.fromOffset(340, 300),
		BackgroundTransparency = 1,
		[Children] = {
			New("UIListLayout")({
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 6),
				HorizontalAlignment = Enum.HorizontalAlignment.Right,
			}),
		},
	})
	self._toasts = toasts

	local gui = New("ScreenGui")({
		Name = "Restoration",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 6,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			-- The counter at the top of the screen: "12 / 504", nothing else.
			New("Frame")({
				Name = "Objective",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 14),
				Size = UDim2.fromOffset(300, 30),
				BackgroundTransparency = 1,
				Visible = Computed(function()
					return playing:get() and not self.OnGlass:get()
				end),
				[Children] = {
					giltLabel({
						Name = "Figures",
						Size = UDim2.new(1, 0, 0, 30),
						FontFace = TITLE_FONT,
						TextSize = 30,
						Text = Computed(function()
							return string.format("%d / %d", self.Restored:get(), self.Total:get())
						end),
					}),
				},
			}),
			-- The art label: in the corner, only while at an easel.
			New("Frame")({
				Name = "ArtLabel",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.new(0, 24, 1, -28),
				Size = UDim2.fromOffset(320, 58),
				BackgroundColor3 = DIM,
				BackgroundTransparency = 0.4,
				Visible = Computed(function()
					return self.Hover:get() ~= nil and playing:get()
				end),
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(0, 6) }),
					New("UIStroke")({
						Color = GILT,
						Transparency = Computed(function()
							local hover = self.Hover:get()
							return if hover and hover.Clean then 0 else 1
						end),
						Thickness = 1.5,
					}),
					New("TextLabel")({
						Position = UDim2.fromOffset(10, 4),
						Size = UDim2.new(1, -20, 0, 20),
						BackgroundTransparency = 1,
						Font = Enum.Font.GothamBold,
						TextSize = 15,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						TextColor3 = CREAM,
						Text = Computed(function()
							local hover = self.Hover:get()
							return if hover then hover.Title else ""
						end),
					}),
					New("TextLabel")({
						Position = UDim2.fromOffset(10, 26),
						Size = UDim2.new(1, -20, 0, 26),
						BackgroundTransparency = 1,
						Font = Enum.Font.Gotham,
						TextSize = 14,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						RichText = true,
						TextColor3 = Color3.fromRGB(200, 196, 188),
						Text = Computed(function()
							local hover = self.Hover:get()
							if not hover then
								return ""
							end
							return string.format(
								'%s   <font color="#%s"><b>%s</b></font>',
								hover.Artist,
								if hover.Clean then "d6b262" else "b8b4ac",
								hover.Note
							)
						end),
					}),
				},
			}),
			-- At an easel, the moment the web is gone.
			New("Frame")({
				Name = "Cleaning",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -28),
				Size = UDim2.fromOffset(420, 30),
				BackgroundTransparency = 1,
				Visible = Computed(function()
					return self.Cleaning:get() == "Clean" and playing:get()
				end),
				[Children] = {
					giltLabel({
						Size = UDim2.fromScale(1, 1),
						FontFace = TITLE_FONT,
						TextSize = 30,
						TextColor3 = GILT,
						Text = "Wiped clean",
					}),
				},
			}),
			-- The cloth: a ring the size of what it wipes.
			New("Frame")({
				Name = "Cloth",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = Computed(function()
					local at = self.Pointer:get()
					return if at then UDim2.fromOffset(at.X, at.Y) else UDim2.fromOffset(0, 0)
				end),
				Size = Computed(function()
					return UDim2.fromOffset(self.Radius:get() * 2, self.Radius:get() * 2)
				end),
				BackgroundColor3 = CREAM,
				BackgroundTransparency = 0.88,
				Visible = Computed(function()
					return self.Pointer:get() ~= nil
				end),
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
					New("UIStroke")({ Color = CREAM, Thickness = 2, Transparency = 0.2 }),
				},
			}),
			toasts,
			-- The fade to black, and the results screen opens over it.
			New("Frame")({
				Name = "Fade",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = Tween(self.Black, self._fade),
				ZIndex = 10,
			}),
		},
	}) :: ScreenGui
	self.Gui = gui
	self._trove:Add(gui)
end

function RestorationHud:Toast(userId: number, label: string, value: number, seconds: number)
	local toasts = self._toasts
	if not toasts then
		return
	end
	self._toastCount += 1
	local player = Players:GetPlayerByUserId(userId)
	local who = if player then player.DisplayName else ""
	-- A small gilt-edged card: the fee, then the title in italics.
	local frame = New("Frame")({
		Size = UDim2.fromOffset(330, 32),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.25,
		LayoutOrder = -self._toastCount, -- newest on top
		Parent = toasts,
		[Children] = {
			New("UIStroke")({
				Color = GILT,
				Thickness = 1,
				Transparency = 0.5,
				ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			}),
			giltLabel({
				Position = UDim2.fromOffset(12, 0),
				Size = UDim2.new(1, -24, 1, 0),
				TextSize = 17,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
				RichText = true,
				Text = string.format(
					'<font color="#d6b262"><b>+%s</b></font>   <i>%s</i>%s',
					ArtFee.Format(value),
					label,
					if who ~= "" then '<font color="#a89e8a">  \u{00B7}  ' .. who .. "</font>" else ""
				),
			}),
		},
	})
	self._trove:AddPromise(Promise.delay(seconds):andThen(function()
		frame:Destroy()
	end))
end

function RestorationHud:ShowResults(results: any)
	if self._results or not self.Gui then
		return
	end
	-- One line per player: name on the left, what they did and their pay on the right.
	local rows = {}
	for i, row in results.Players or {} do
		local works = if row.Hung + row.Cleaned > 0
			then string.format("%d hung, %d cleaned", row.Hung, row.Cleaned)
			else "kept watch"
		if row.Out then
			works ..= ", out of lives"
		end
		if row.NewBest then
			works ..= '  <font color="#f0c450">\u{2726} best night yet</font>'
		end
		table.insert(
			rows,
			New("Frame")({
				LayoutOrder = i,
				Size = UDim2.new(1, 0, 0, 26),
				BackgroundTransparency = 1,
				[Children] = {
					giltLabel({
						Size = UDim2.fromScale(0.4, 1),
						FontFace = TITLE_FONT,
						TextSize = 19,
						TextXAlignment = Enum.TextXAlignment.Left,
						TextTruncate = Enum.TextTruncate.AtEnd,
						Text = row.Name,
					}),
					giltLabel({
						AnchorPoint = Vector2.new(1, 0),
						Position = UDim2.fromScale(1, 0),
						Size = UDim2.fromScale(0.6, 1),
						TextSize = 17,
						TextXAlignment = Enum.TextXAlignment.Right,
						RichText = true,
						Text = string.format(
							'<i>%s</i>   <font color="#d6b262">paid %s</font>',
							works,
							ArtFee.Format(row.Cut)
						),
					}),
				},
			})
		)
	end
	local restored, total = results.Restored or 0, results.Total or 0
	local whole = total > 0 and restored >= total
	local minutes = math.floor((results.Seconds or 0) / 60)
	local seconds = (results.Seconds or 0) % 60
	local panel = New("Frame")({
		Name = "Results",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(600, 420),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.05,
		ZIndex = 11,
		Parent = self.Gui,
		[Children] = {
			New("UIStroke")({ Color = GILT, Thickness = 1.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
			-- The inner hairline of a double gilt border.
			New("Frame")({
				Position = UDim2.fromOffset(8, 8),
				Size = UDim2.new(1, -16, 1, -16),
				BackgroundTransparency = 1,
				[Children] = {
					New("UIStroke")({
						Color = GILT,
						Thickness = 1,
						Transparency = 0.55,
						ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
					}),
				},
			}),
			New("Frame")({
				Position = UDim2.fromOffset(40, 30),
				Size = UDim2.new(1, -80, 1, -60),
				BackgroundTransparency = 1,
				[Children] = {
					New("UIListLayout")({
						SortOrder = Enum.SortOrder.LayoutOrder,
						Padding = UDim.new(0, 6),
						HorizontalAlignment = Enum.HorizontalAlignment.Center,
					}),
					giltLabel({
						LayoutOrder = 1,
						Size = UDim2.new(1, 0, 0, 16),
						FontFace = TITLE_FONT,
						TextSize = 13,
						TextColor3 = GILT,
						Text = "A F T E R   H O U R S",
					}),
					giltLabel({
						LayoutOrder = 2,
						Size = UDim2.new(1, 0, 0, 48),
						FontFace = TITLE_FONT,
						TextSize = 46,
						TextColor3 = GILT,
						Text = if results.Lost
							then "Nobody Came Back"
							elseif whole then "The Museum Restored"
							else "The Night's Work",
					}),
					giltLabel({
						LayoutOrder = 3,
						Size = UDim2.new(1, 0, 0, 22),
						FontFace = ITALIC_FONT,
						TextSize = 19,
						TextColor3 = FADED,
						Text = if results.Lost
							then "No one reached the elevator, so nobody is paid"
							elseif whole then "Every painting is back where it belongs"
							elseif restored > 0 then "The rest still sleeps under the webs"
							else "The webs won tonight",
					}),
					giltRule(4, 240),
					giltLabel({
						LayoutOrder = 5,
						Size = UDim2.new(1, 0, 0, 26),
						TextSize = 19,
						RichText = true,
						Text = string.format(
							'Restored <b>%d</b> of %d paintings for %s  <font color="#a89e8a">\u{00B7}  %d:%02d inside</font>',
							restored,
							total,
							ArtFee.Format(results.Fees or 0),
							minutes,
							seconds
						),
					}),
					giltRule(8, 420),
					New("Frame")({
						LayoutOrder = 9,
						Size = UDim2.new(1, 0, 0, 150),
						BackgroundTransparency = 1,
						[Children] = {
							New("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }),
							rows,
						},
					}),
					-- No button: everyone goes back together when this runs out.
					giltLabel({
						Name = "ReturnIn",
						LayoutOrder = 10,
						Size = UDim2.new(1, 0, 0, 40),
						FontFace = TITLE_FONT,
						TextSize = 22,
						TextColor3 = GILT,
						Text = Computed(function()
							local left = self.ReturnIn:get()
							return if left > 0
								then string.format("Returning to the Hub in %d", left)
								else "Returning to the Hub\u{2026}"
						end),
					}),
				},
			}),
		},
	})
	self._results = panel
end

function RestorationHud:Destroy()
	self._trove:Destroy()
end

return RestorationHud
