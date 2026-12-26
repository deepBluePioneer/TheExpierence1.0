--!strict
--[[
	FaceWeb (client): the web over your eyes and the bar to shake it off with
	(Fusion). FaceWebController says how things stand, every frame; nothing here
	decides anything. Which thread is where, and when, is Shared/WebVeil.

	  FaceWeb.new(seed)
	  web:Fit(high)                the screen is so many pixels high
	  web:Strands()                its threads, as WebVeil has them
	  web:Grow(count)              makes up to so many threads of it -> whether that was the last
	  web:Draw(share, wrapped, nudge, spiders, onGlass)     share 0..1 of the web; wrapped 0..1; nudge: how far it hangs back
	                               as the head turns; spiders: where those on the face are, both in screen heights
	                               from the middle: each has a thread to where the web is being spun;
	                               onGlass: the web itself is on your helmet (HelmetController), and not drawn here
	  web.Bar     Value: { Sideways, Mark, End } or nil. The mark goes from end to end of the bar, sideways or up
	              and down; the end it is to reach next (End) is lit
	  web.Hits, web.Need           shakes done and wanted for this spider
	  web.Left                     spiders on the face
	  web.Share                    0..1 of the web, for the meter
	  web.Wrapped                  nil, or 0..1 of the time stuck in it that has gone
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local WebVeil = require(ReplicatedStorage.Source.Shared.WebVeil)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local GILT, FADED, INK, PARCHMENT =
	GiltStyle.Colors.Gilt, GiltStyle.Colors.Faded, GiltStyle.Colors.Ink, GiltStyle.Colors.Parchment
local TITLE_FONT, ITALIC_FONT = GiltStyle.Fonts.Title, GiltStyle.Fonts.Italic
local label = GiltStyle.Label
local ALARM = Color3.fromRGB(196, 62, 44) -- the meter, once the web is nearly whole
local NEARLY = 0.65
local LONG, HIGH = 400, 280 -- pixels: the bar sideways, and up and down
local WIDE = 20
local TALL = 760 -- pixels: on a lower screen, a phone's, the bar and the panel are smaller, on a higher one larger
local THREADS = 5 -- from the spiders, at most

export type Bar = { Sideways: boolean, Mark: number, End: number }

local FaceWeb = {}
FaceWeb.__index = FaceWeb

local function toColor(rgb: { number }): Color3
	return Color3.fromRGB(rgb[1], rgb[2], rgb[3])
end
local SILK, THREAD = toColor(WebVeil.Colors.Silk), toColor(WebVeil.Colors.Thread)

function FaceWeb.new(seed: number)
	local self = setmetatable({
		Bar = Value(nil :: Bar?),
		Hits = Value(0),
		Need = Value(4),
		Left = Value(0),
		Share = Value(0),
		_fit = Value(1),
		Wrapped = Value(nil :: number?),
		_onGlass = Value(false),
		_strands = WebVeil.Make(seed),
		_lines = {} :: { Frame },
		_parts = {} :: { number }, -- how much of each is drawn
		_tied = {} :: { Frame },
		_veil = nil :: ScreenGui?,
		_film = nil :: Frame?,
		_frame = nil :: Frame?,
		_hud = nil :: ScreenGui?,
		_none = false, -- nothing of it was drawn last
	}, FaceWeb)
	self:_build()
	return self
end

local function line(color: Color3, alpha: number, order: number): Frame
	return New("Frame")({
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = color,
		BackgroundTransparency = 1 - alpha,
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = order,
	}) :: Frame
end

local function lay(frame: Frame, x0: number, y0: number, x1: number, y1: number, thick: number)
	local dx, dy = x1 - x0, y1 - y0
	frame.Position = UDim2.fromScale(0.5 + (x0 + x1) / 2, 0.5 + (y0 + y1) / 2)
	frame.Size = UDim2.fromScale(math.sqrt(dx * dx + dy * dy), thick)
	frame.Rotation = math.deg(math.atan2(dy, dx))
end

function FaceWeb:_barFrame(sideways: boolean): Frame
	local long = if sideways then LONG else HIGH
	local shown = Computed(function()
		local bar = self.Bar:get()
		return bar ~= nil and bar.Sideways == sideways
	end)
	-- A place along it, -1..1 (up is 1).
	local function along(at: number): UDim2
		return if sideways then UDim2.fromScale(0.5 + at / 2, 0.5) else UDim2.fromScale(0.5, 0.5 - at / 2)
	end
	local function ending(which: number): { Instance }
		local lit = Computed(function()
			local bar = self.Bar:get()
			return bar ~= nil and bar.End == which
		end)
		local turn = if sideways then (if which == 1 then 0 else 180) else (if which == 1 then -90 else 90)
		return {
			New("Frame")({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = along(which),
				Size = Computed(function()
					return if lit:get() then UDim2.fromOffset(30, 30) else UDim2.fromOffset(16, 16)
				end),
				Rotation = 45,
				BackgroundColor3 = Computed(function()
					return if lit:get() then GILT else INK
				end),
				BorderSizePixel = 0,
				[Children] = { New("UIStroke")({ Color = GILT, Thickness = 1.5 }) },
			}),
			label({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = along(which)
					+ (if sideways then UDim2.fromOffset(which * 40, -3) else UDim2.fromOffset(0, -which * 40)),
				Size = UDim2.fromOffset(40, 40),
				Rotation = turn,
				FontFace = TITLE_FONT,
				TextSize = 46,
				TextColor3 = Computed(function()
					return if lit:get() then GILT else FADED
				end),
				Text = "\u{203A}",
			}),
		}
	end
	return New("Frame")({
		Name = if sideways then "Sideways" else "UpAndDown",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.44),
		Size = if sideways then UDim2.fromOffset(long, WIDE) else UDim2.fromOffset(WIDE, long),
		BackgroundColor3 = INK,
		BackgroundTransparency = 0.25,
		BorderSizePixel = 0,
		Visible = shown,
		[Children] = {
			New("UIStroke")({ Color = GILT, Thickness = 1.5 }),
			ending(1),
			ending(-1),
			New("Frame")({
				Name = "Mark",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = Computed(function()
					local bar = self.Bar:get()
					return along(if bar then bar.Mark else 0)
				end),
				Size = if sideways then UDim2.fromOffset(10, WIDE + 18) else UDim2.fromOffset(WIDE + 18, 10),
				BackgroundColor3 = PARCHMENT,
				BorderSizePixel = 0,
				ZIndex = 3,
				[Children] = { New("UIStroke")({ Color = INK, Thickness = 1 }) },
			}),
		},
	}) :: Frame
end

function FaceWeb:_build()
	local gui = Players.LocalPlayer:WaitForChild("PlayerGui")
	self._film = New("Frame")({
		Name = "Film",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = SILK,
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
	}) :: Frame
	self._frame = New("Frame")({
		Name = "Threads",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromScale(1, 1),
		SizeConstraint = Enum.SizeConstraint.RelativeYY,
		BackgroundTransparency = 1,
	}) :: Frame
	for k = 1, THREADS do
		local tied = line(THREAD, 0.9, 2)
		tied.Parent = self._frame
		self._tied[k] = tied
	end
	self._veil = New("ScreenGui")({
		Name = "FaceWeb",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = -1, -- under everything that is written on the screen
		Enabled = false,
		Parent = gui,
		[Children] = { self._film, self._frame },
	}) :: ScreenGui

	local fighting = Computed(function()
		return self.Left:get() > 0 or self.Bar:get() ~= nil
	end)
	local stuck = Computed(function()
		return self.Wrapped:get() ~= nil
	end)
	self._hud = New("ScreenGui")({
		Name = "FaceWebBar",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 6,
		Enabled = Computed(function()
			return fighting:get() or stuck:get()
		end),
		Parent = gui,
		[Children] = New("Frame")({
			Name = "Fit",
			Size = Computed(function()
				return UDim2.fromScale(1 / self._fit:get(), 1 / self._fit:get())
			end),
			BackgroundTransparency = 1,
			[Children] = {
				New("UIScale")({ Scale = self._fit }),
				self:_barFrame(true),
				self:_barFrame(false),
				New("Frame")({
					Name = "Panel",
					AnchorPoint = Computed(function()
						return Vector2.new(0.5, if self._onGlass:get() then 0 else 1)
					end),
					Position = Computed(function() -- (your helmet has its instruments below)
						return if self._onGlass:get() then UDim2.new(0.5, 0, 0, 44) else UDim2.new(0.5, 0, 1, -96)
					end),
					Size = UDim2.new(1, -24, 0, 124),
					BackgroundColor3 = INK,
					BackgroundTransparency = 0.25,
					BorderSizePixel = 0,
					[Children] = {
						New("UISizeConstraint")({ MaxSize = Vector2.new(440, 124) }),
						New("UIStroke")({ Color = GILT, Thickness = 1, Transparency = 0.3 }),
						label({
							Position = UDim2.fromOffset(0, 8),
							Size = UDim2.new(1, 0, 0, 30),
							FontFace = TITLE_FONT,
							TextSize = 28,
							TextColor3 = GILT,
							Text = Computed(function()
								if stuck:get() then
									return "Wrapped in web"
								end
								local bar = self.Bar:get()
								return if bar == nil
									then "Shake them off"
									elseif bar.Sideways then "Shake left and right"
									else "Shake up and down"
							end),
						}),
						New("Frame")({ -- the shakes for this one
							AnchorPoint = Vector2.new(0.5, 0),
							Position = UDim2.new(0.5, 0, 0, 46),
							Size = UDim2.new(1, 0, 0, 16),
							BackgroundTransparency = 1,
							Visible = fighting,
							[Children] = {
								New("UIListLayout")({
									FillDirection = Enum.FillDirection.Horizontal,
									HorizontalAlignment = Enum.HorizontalAlignment.Center,
									VerticalAlignment = Enum.VerticalAlignment.Center,
									SortOrder = Enum.SortOrder.LayoutOrder,
									Padding = UDim.new(0, 12),
								}),
								Computed(function()
									local pips = {}
									for k = 1, self.Need:get() do
										table.insert(
											pips,
											New("Frame")({
												LayoutOrder = k,
												Size = UDim2.fromOffset(11, 11),
												Rotation = 45,
												BackgroundColor3 = GILT,
												BackgroundTransparency = if k <= self.Hits:get() then 0 else 1,
												BorderSizePixel = 0,
												[Children] = { New("UIStroke")({ Color = GILT, Thickness = 1 }) },
											})
										)
									end
									return pips
								end, Fusion.cleanup),
							},
						}),
						label({
							Position = UDim2.fromOffset(20, 72),
							Size = UDim2.new(1, -40, 0, 20),
							FontFace = ITALIC_FONT,
							TextSize = 18,
							TextXAlignment = Enum.TextXAlignment.Left,
							Text = Computed(function()
								local left = self.Left:get()
								return if stuck:get()
									then "You are stuck until it tears"
									elseif left == 1 then "1 spider on your face"
									elseif left > 1 then `{left} spiders on your face`
									else "They are off"
							end),
						}),
						label({
							Position = UDim2.fromOffset(20, 72),
							Size = UDim2.new(1, -40, 0, 20),
							FontFace = ITALIC_FONT,
							TextSize = 18,
							TextXAlignment = Enum.TextXAlignment.Right,
							Text = Computed(function()
								return if stuck:get() then "" else `web {math.floor(self.Share:get() * 100 + 0.5)}%`
							end),
						}),
						New("Frame")({ -- the web, or the time left in it
							Position = UDim2.fromOffset(20, 98),
							Size = UDim2.new(1, -40, 0, 10),
							BackgroundColor3 = INK,
							BorderSizePixel = 0,
							[Children] = {
								New("UIStroke")({ Color = FADED, Thickness = 1 }),
								New("Frame")({
									Size = Computed(function()
										local gone = self.Wrapped:get()
										return UDim2.fromScale(if gone then 1 - gone else self.Share:get(), 1)
									end),
									BackgroundColor3 = Computed(function()
										return if stuck:get() or self.Share:get() > NEARLY then ALARM else PARCHMENT
									end),
									BorderSizePixel = 0,
								}),
							},
						}),
					},
				}),
			},
		}),
	}) :: ScreenGui
end

-- Its threads (WebVeil's).
function FaceWeb:Strands(): { any }
	return self._strands
end

-- The screen is so many pixels high.
function FaceWeb:Fit(high: number)
	self._fit:set(math.clamp(high / TALL, 0.4, 1.8))
end

function FaceWeb:Grow(count: number): boolean
	local lines, strands = self._lines, self._strands
	for k = #lines + 1, math.min(#strands, #lines + count) do
		local s = strands[k]
		local one = line(if s.Band then SILK else THREAD, s.Alpha, 1)
		one.Parent = self._frame
		lines[k], self._parts[k] = one, 0
	end
	return #lines == #strands
end

function FaceWeb:Draw(share: number, wrapped: number, nudge: Vector2, spiders: { Vector2 }, onGlass: boolean)
	self._onGlass:set(onGlass)
	local veil, film, frame = self._veil :: ScreenGui, self._film :: Frame, self._frame :: Frame
	local on = share > 0 or wrapped > 0 or #spiders > 0
	if veil.Enabled ~= on then
		veil.Enabled = on
	end
	if not on and self._none then
		return
	end
	self._none = not on
	film.BackgroundTransparency = if onGlass then 1 else 1 - WebVeil.Film(share, wrapped)
	frame.Position = UDim2.new(0.5, 0, 0.5, 0) + UDim2.fromScale(nudge.X, nudge.Y)
	local strands, parts = self._strands, self._parts
	for k, one in self._lines do
		local s = strands[k]
		local part = if onGlass then 0 else WebVeil.Part(s, share)
		if part ~= parts[k] then
			parts[k] = part
			one.Visible = part > 0
			if part > 0 then
				lay(one, s.X0, s.Y0, s.X0 + (s.X1 - s.X0) * part, s.Y0 + (s.Y1 - s.Y0) * part, s.Thick)
			end
		end
	end
	local tips = if #spiders > 0 then WebVeil.Tips(strands, share) else {}
	for k, tied in self._tied do
		local at = spiders[k]
		local tip = if #tips > 0 then (k - 1) % (#tips // 2) * 2 + 1 else 0
		tied.Visible = at ~= nil and tip > 0
		tied.BackgroundTransparency = if onGlass then 0.72 else 0.1 -- (the room's light isn't on these)
		if at and tip > 0 then
			lay(tied, at.X - nudge.X, at.Y - nudge.Y, tips[tip], tips[tip + 1], 0.003)
		end
	end
end

function FaceWeb:Destroy()
	if self._veil then
		self._veil:Destroy()
	end
	if self._hud then
		self._hud:Destroy()
	end
end

return FaceWeb
