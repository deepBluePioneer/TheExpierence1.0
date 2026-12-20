--!strict
--[[
	LeaderboardController (client, Hub): draws the best-restoration leaderboard on
	every part tagged Tags.Leaderboard (its Front face), in the museum-gilt
	style (Shared/GiltStyle): the top rows from LeaderboardService.Top, then
	your own best night (leaderstats "Best Night"). When the server couldn't
	read the store (Live = false) a footnote says it's showing this server's
	players only.

	Debug window (F4) section "Leaderboard": status, "Refresh now", the
	refresh interval (sent to LeaderboardService) and a gizmo outlining each
	board.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.LeaderboardConfig)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local New, Children, Value, Computed, ForPairs = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed, Fusion.ForPairs
local Colors, Fonts, Label, Rule = GiltStyle.Colors, GiltStyle.Fonts, GiltStyle.Label, GiltStyle.Rule

local PIXELS_PER_STUD = 40
local ROMAN = { "I", "II", "III", "IV", "V", "VI", "VII", "VIII", "IX", "X", "XI", "XII", "XIII", "XIV", "XV" }

local Tuning = table.clone(Config) :: { [string]: any }
local DebugDraw = { Enabled = false, Board = true }

type Row = { Rank: number, UserId: number, Name: string, Best: number }
type Top = { Rows: { Row }, Live: boolean, At: number }

local function countText(restored: number): string
	return string.format("%d %s", restored, if restored == 1 then "painting" else "paintings")
end

local LeaderboardController = Knit.CreateController({ Name = "LeaderboardController" })

function LeaderboardController:KnitInit()
	self._trove = Trove.new()
	self._boards = {} :: { [Instance]: any }
	self._top = Value({ Rows = {}, Live = false, At = 0 } :: Top)
	self._mine = Value(0)
end

-- One board: a SurfaceGui on the part's Front face.
function LeaderboardController:_onAdded(part: Instance)
	if not part:IsA("BasePart") or self._boards[part] then
		return
	end
	local trove = Trove.new()
	self._boards[part] = trove
	local top, mine = self._top, self._mine
	local rows = Computed(function()
		return (top:get() :: Top).Rows
	end)
	local width = part.Size.X * PIXELS_PER_STUD
	trove:Add(New("SurfaceGui")({
		Name = "LeaderboardGui",
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud,
		PixelsPerStud = PIXELS_PER_STUD,
		LightInfluence = 0.15,
		Brightness = 1.4,
		Adornee = part,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			New("Frame")({
				Position = UDim2.fromOffset(34, 26),
				Size = UDim2.new(1, -68, 1, -52),
				BackgroundTransparency = 1,
				[Children] = {
					New("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4), HorizontalAlignment = Enum.HorizontalAlignment.Center }),
					Label({ LayoutOrder = 1, Size = UDim2.new(1, 0, 0, 18), FontFace = Fonts.Title, TextSize = 16, TextColor3 = Colors.Gilt, Text = "S T R I N G   B E A N   M U S E U M" }),
					Label({ LayoutOrder = 2, Size = UDim2.new(1, 0, 0, 46), FontFace = Fonts.Title, TextSize = 44, TextColor3 = Colors.Gilt, Text = Tuning.Title }),
					Label({ LayoutOrder = 3, Size = UDim2.new(1, 0, 0, 24), FontFace = Fonts.Italic, TextSize = 22, TextColor3 = Colors.Faded, Text = Tuning.Subtitle }),
					Rule(4, math.floor(width * 0.45)),
					New("Frame")({
						LayoutOrder = 5,
						Size = UDim2.new(1, 0, 0, 30 * Tuning.Rows),
						BackgroundTransparency = 1,
						[Children] = {
							New("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 2) }),
							Label({
								LayoutOrder = 0,
								Size = UDim2.new(1, 0, 0, 28),
								FontFace = Fonts.Italic,
								TextSize = 22,
								TextColor3 = Colors.Faded,
								Visible = Computed(function()
									return #rows:get() == 0
								end),
								Text = "No crew has restored a painting yet.",
							}),
							ForPairs(rows, function(i: number, row: Row)
								local me = row.UserId == Players.LocalPlayer.UserId
								return i, New("Frame")({
									LayoutOrder = i,
									Size = UDim2.new(1, 0, 0, 28),
									BackgroundColor3 = Colors.Gilt,
									BackgroundTransparency = if me then 0.85 else 1,
									BorderSizePixel = 0,
									[Children] = {
										Label({ Size = UDim2.new(0, 56, 1, 0), FontFace = Fonts.Title, TextSize = 22, TextColor3 = Colors.Gilt, TextXAlignment = Enum.TextXAlignment.Right, Text = (ROMAN[row.Rank] or tostring(row.Rank)) .. "." }),
										Label({ Position = UDim2.fromOffset(72, 0), Size = UDim2.new(0.6, -72, 1, 0), FontFace = Fonts.Title, TextSize = 24, TextXAlignment = Enum.TextXAlignment.Left, TextTruncate = Enum.TextTruncate.AtEnd, Text = row.Name }),
										Label({ AnchorPoint = Vector2.new(1, 0), Position = UDim2.fromScale(1, 0), Size = UDim2.fromScale(0.4, 1), TextSize = 24, TextXAlignment = Enum.TextXAlignment.Right, Text = countText(row.Best) }),
										New("Frame")({ AnchorPoint = Vector2.new(0, 1), Position = UDim2.fromScale(0, 1), Size = UDim2.new(1, 0, 0, 1), BackgroundColor3 = Colors.Gilt, BackgroundTransparency = 0.82, BorderSizePixel = 0 }),
									},
								})
							end, Fusion.cleanup),
						},
					}),
					Rule(6, math.floor(width * 0.3)),
					Label({
						LayoutOrder = 7,
						Size = UDim2.new(1, 0, 0, 28),
						FontFace = Fonts.Italic,
						TextSize = 24,
						RichText = true,
						Text = Computed(function()
							local best = mine:get()
							return if best > 0
								then string.format('Your finest night:  <font color="#d6b262">%s</font>', countText(best))
								else "Your name isn't on the wall yet."
						end),
					}),
					Label({
						LayoutOrder = 8,
						Size = UDim2.new(1, 0, 0, 20),
						FontFace = Fonts.Italic,
						TextSize = 17,
						TextColor3 = Colors.Faded,
						Visible = Computed(function()
							return not (top:get() :: Top).Live
						end),
						Text = "The ledger is closed tonight: showing this hall's visitors only.",
					}),
				},
			}),
		},
	}))
end

function LeaderboardController:_onRemoved(part: Instance)
	local trove = self._boards[part]
	if trove then
		self._boards[part] = nil
		trove:Destroy()
	end
end

-- Your own best, from leaderstats "Best Night" (DataService), as it appears.
function LeaderboardController:_watchMine()
	local player = Players.LocalPlayer
	local function onStat(stat: Instance)
		if stat.Name == "Best Night" and stat:IsA("IntValue") then
			self._mine:set(stat.Value)
			self._trove:Connect(stat.Changed, function(value: number)
				self._mine:set(value)
			end)
		end
	end
	local function onStats(folder: Instance)
		if folder.Name ~= "leaderstats" then
			return
		end
		self._trove:Connect(folder.ChildAdded, onStat)
		for _, child in folder:GetChildren() do
			onStat(child)
		end
	end
	self._trove:Connect(player.ChildAdded, onStats)
	for _, child in player:GetChildren() do
		onStats(child)
	end
end

function LeaderboardController:_drawPanel()
	local service = Knit.GetService("LeaderboardService")
	local top = self._top:get() :: Top
	Iris.Text({ string.format("%d rows  live: %s  your best: %s", #top.Rows, tostring(top.Live), countText(self._mine:get())) })
	if Iris.Button({ "Refresh now" }).clicked() then
		service.Command:Fire("Refresh")
	end
	Iris.SeparatorText({ "Tuning" })
	if IrisBind.Slider(Tuning, "RefreshTime", "RefreshTime (s)", 5, 600, 5) then
		service.SetTuning:Fire("RefreshTime", Tuning.RefreshTime)
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		Tuning.RefreshTime = Config.RefreshTime
		service.SetTuning:Fire("RefreshTime", Tuning.RefreshTime)
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Board", "Board outline (gold)")
end

function LeaderboardController:_drawGizmos()
	if not DebugDraw.Enabled or not DebugDraw.Board then
		return
	end
	Ceive.PushProperty("Color3", Color3.fromRGB(240, 196, 80))
	for part in self._boards do
		if part:IsA("BasePart") then
			Ceive.Box:Draw(part.CFrame, part.Size + Vector3.one * 0.2, false)
			Ceive.Ray:Draw(part.Position, part.Position + part.CFrame.LookVector * 3)
		end
	end
end

function LeaderboardController:KnitStart()
	local trove = self._trove
	local service = Knit.GetService("LeaderboardService")
	trove:Add(service.Top:Observe(function(top: Top)
		self._top:set(top)
	end))
	self:_watchMine()

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Leaderboard), function(part)
		self:_onAdded(part)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Leaderboard), function(part)
		self:_onRemoved(part)
	end)
	for _, part in CollectionService:GetTagged(Tags.Leaderboard) do
		self:_onAdded(part)
	end
	trove:Add(function()
		for part in self._boards do
			self:_onRemoved(part)
		end
	end)

	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Leaderboard", function()
		self:_drawPanel()
	end))
end

return LeaderboardController
