--!strict
--[[
	HeistController (client): the heist's screen and sounds (HeistService runs
	the rules).

	  - objective line and quota bar (Workspace HeistHaul / HeistQuota /
	    HeistQuotaMet), shown from the moment the elevator doors open
	  - art label: the title, artist and value of the piece you look at (or
	    carry); masterpieces in gold
	  - toasts for each delivery and gold bar (HeistService.Delivered)
	  - "Drive away": every screen fades to black (FlowState Departing), then
	    the results screen opens over it (HeistService.Results) with a "Back
	    to Hub" button
	  - a "Loading dock" marker on the van, seen through walls (ShowDockMarker)
	  - sounds from the van: Heist.Deliver, Heist.QuotaMet, Van.Door,
	    Van.Engine, Ui.Results

	Debug window (F4) section "Heist": haul and quota, live tuning sent to
	HeistService, dev buttons, gizmos of the drop zone and art values.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.HeistConfig)
local ArtValue = require(ReplicatedStorage.Source.Shared.ArtValue)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Carry = require(ReplicatedStorage.Source.Simulation.Carry)

local New, Children, OnEvent, Value, Computed, Tween = Fusion.New, Fusion.Children, Fusion.OnEvent, Fusion.Value, Fusion.Computed, Fusion.Tween

local Tuning = table.clone(Config) :: { [string]: any }
local DebugDraw = { Enabled = false, Zone = true, Values = true, Stack = true }
-- key, min, max, step (server keys are sent to HeistService; the rest are local)
local TUNING = {
	{ "QuotaBase", 0, 50000, 500, true },
	{ "QuotaPerPlayer", 0, 20000, 250, true },
	{ "GoldBarValue", 0, 2000, 10, true },
	{ "DeliverDelay", 0, 5, 0.1, true },
	{ "StackTime", 0, 3, 0.05, true },
	{ "StackGap", 0, 1, 0.01, true },
	{ "FadeTime", 0.2, 10, 0.1, true },
	{ "ResultsTime", 3, 120, 1, true },
	{ "HoverReach", 2, 30, 0.5, false },
	{ "ToastTime", 0.5, 10, 0.25, false },
}

local CREAM = Color3.fromRGB(240, 236, 226)
local GOLD = Color3.fromRGB(240, 196, 80)
local DIM = Color3.fromRGB(20, 20, 24)

local HeistController = Knit.CreateController({ Name = "HeistController" })

function HeistController:KnitInit()
	self._trove = Trove.new()
	self._ui = {
		Haul = Value(Workspace:GetAttribute("HeistHaul") or 0),
		Quota = Value(Workspace:GetAttribute("HeistQuota") or 0),
		Met = Value(Workspace:GetAttribute("HeistQuotaMet") == true),
		State = Value(Workspace:GetAttribute("FlowState") or "Gathering"),
		Hover = Value(nil :: { Title: string, Artist: string, Value: number, Master: boolean }?),
		Black = Value(1), -- 1 clear .. 0 black (BackgroundTransparency of the fade)
		Fade = Value(TweenInfo.new(Tuning.FadeTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)),
	}
	self._toastCount = 0
	self._gui = nil :: ScreenGui?
	self._toasts = nil :: Frame?
	self._results = nil :: Frame?
end

-- The van's part sounds come from (any part of the van, else nil).
local function vanPart(): BasePart?
	for _, van in CollectionService:GetTagged(Tags.GetawayVan) do
		if van:IsA("BasePart") then
			return van
		end
	end
	return nil
end

local function dropZone(): BasePart?
	for _, zone in CollectionService:GetTagged(Tags.DropZone) do
		if zone:IsA("BasePart") then
			return zone
		end
	end
	return nil
end

---------------------------------------------------------------------------
-- HUD
---------------------------------------------------------------------------
function HeistController:_buildGui()
	local ui = self._ui
	local playing = Computed(function()
		local state = ui.State:get()
		return state == "Play" or state == "Arrive"
	end)
	local share = Computed(function()
		local quota = ui.Quota:get()
		return if quota > 0 then math.clamp(ui.Haul:get() / quota, 0, 1) else 0
	end)

	local toasts = New("Frame")({
		Name = "Toasts",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -24, 0, 90),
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
		Name = "Heist",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 6,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			-- Objective and quota bar.
			New("Frame")({
				Name = "Objective",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 18),
				Size = UDim2.fromOffset(460, 64),
				BackgroundTransparency = 1,
				Visible = playing,
				[Children] = {
					New("TextLabel")({
						Name = "Line",
						Size = UDim2.new(1, 0, 0, 22),
						BackgroundTransparency = 1,
						Font = Enum.Font.GothamMedium,
						TextSize = 16,
						TextColor3 = Computed(function()
							return if ui.Met:get() then GOLD else CREAM
						end),
						TextStrokeTransparency = 0.6,
						Text = Computed(function()
							return if ui.Met:get()
								then "Quota met: drive away from the van, or keep stealing"
								else "Steal paintings and load them into the van at the Warehouse loading dock"
						end),
					}),
					New("Frame")({
						Name = "Bar",
						Position = UDim2.fromOffset(0, 30),
						Size = UDim2.new(1, 0, 0, 22),
						BackgroundColor3 = DIM,
						BackgroundTransparency = 0.35,
						[Children] = {
							New("UICorner")({ CornerRadius = UDim.new(0, 6) }),
							New("Frame")({
								Name = "Fill",
								Size = Computed(function()
									return UDim2.fromScale(share:get(), 1)
								end),
								BackgroundColor3 = Computed(function()
									return if ui.Met:get() then GOLD else Color3.fromRGB(120, 190, 130)
								end),
								[Children] = { New("UICorner")({ CornerRadius = UDim.new(0, 6) }) },
							}),
							New("TextLabel")({
								Size = UDim2.fromScale(1, 1),
								BackgroundTransparency = 1,
								Font = Enum.Font.GothamBold,
								TextSize = 15,
								TextColor3 = CREAM,
								TextStrokeTransparency = 0.4,
								Text = Computed(function()
									return ArtValue.Format(ui.Haul:get()) .. "  /  " .. ArtValue.Format(ui.Quota:get())
								end),
							}),
						},
					}),
				},
			}),
			-- The art label, under the reticle.
			New("Frame")({
				Name = "ArtLabel",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0.5, 34),
				Size = UDim2.fromOffset(320, 58),
				BackgroundColor3 = DIM,
				BackgroundTransparency = 0.4,
				Visible = Computed(function()
					return ui.Hover:get() ~= nil and playing:get()
				end),
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(0, 6) }),
					New("UIStroke")({
						Color = GOLD,
						Transparency = Computed(function()
							local hover = ui.Hover:get()
							return if hover and hover.Master then 0 else 1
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
							local hover = ui.Hover:get()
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
							local hover = ui.Hover:get()
							if not hover then
								return ""
							end
							local worth = ArtValue.Format(hover.Value)
							local tag = if hover.Master then "Masterpiece  " else ""
							return string.format('%s   <font color="#%s"><b>%s%s</b></font>', hover.Artist, if hover.Master then "f0c450" else "9fd8a8", tag, worth)
						end),
					}),
				},
			}),
			toasts,
			-- The fade to black, and the results screen opens over it.
			New("Frame")({
				Name = "Fade",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BackgroundTransparency = Tween(ui.Black, ui.Fade),
				ZIndex = 10,
			}),
		},
	}) :: ScreenGui
	self._gui = gui
	self._trove:Add(gui)
end

function HeistController:_toast(userId: number, label: string, value: number)
	local toasts = self._toasts
	if not toasts then
		return
	end
	self._toastCount += 1
	local player = Players:GetPlayerByUserId(userId)
	local who = if player then player.DisplayName else ""
	local frame = New("Frame")({
		Size = UDim2.fromOffset(320, 30),
		BackgroundColor3 = DIM,
		BackgroundTransparency = 0.35,
		LayoutOrder = -self._toastCount, -- newest on top
		Parent = toasts,
		[Children] = {
			New("UICorner")({ CornerRadius = UDim.new(0, 6) }),
			New("TextLabel")({
				Position = UDim2.fromOffset(10, 0),
				Size = UDim2.new(1, -20, 1, 0),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamMedium,
				TextSize = 14,
				TextXAlignment = Enum.TextXAlignment.Right,
				TextTruncate = Enum.TextTruncate.AtEnd,
				RichText = true,
				TextColor3 = CREAM,
				Text = string.format('<font color="#9fd8a8"><b>+%s</b></font>  %s%s', ArtValue.Format(value), label, if who ~= "" then "  ·  " .. who else ""),
			}),
		},
	})
	self._trove:AddPromise(Promise.delay(Tuning.ToastTime):andThen(function()
		frame:Destroy()
	end))
end

---------------------------------------------------------------------------
-- Results
---------------------------------------------------------------------------
function HeistController:_showResults(results: any)
	if self._results or not self._gui then
		return
	end
	local rows = {}
	for i, row in results.Players or {} do
		table.insert(rows, New("TextLabel")({
			LayoutOrder = i,
			Size = UDim2.new(1, 0, 0, 26),
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextSize = 16,
			TextXAlignment = Enum.TextXAlignment.Left,
			RichText = true,
			TextColor3 = CREAM,
			Text = string.format(
				"<b>%s</b>   %d %s, %s%s   ·   cut <font color=\"#f0c450\"><b>%s</b></font>",
				row.Name,
				row.Pieces,
				if row.Pieces == 1 then "piece" else "pieces",
				ArtValue.Format(row.Value),
				if row.Gold > 0 then " + " .. ArtValue.Format(row.Gold) .. " gold" else "",
				ArtValue.Format(row.Cut)
			),
		}))
	end
	local best = results.Best
	local minutes = math.floor((results.Seconds or 0) / 60)
	local seconds = (results.Seconds or 0) % 60
	local panel = New("Frame")({
		Name = "Results",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(560, 420),
		BackgroundTransparency = 1,
		ZIndex = 11,
		Parent = self._gui,
		[Children] = {
			New("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 8), HorizontalAlignment = Enum.HorizontalAlignment.Center }),
			New("TextLabel")({
				LayoutOrder = 1,
				Size = UDim2.new(1, 0, 0, 44),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 36,
				TextColor3 = GOLD,
				Text = "The getaway",
			}),
			New("TextLabel")({
				LayoutOrder = 2,
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamMedium,
				TextSize = 20,
				TextColor3 = CREAM,
				Text = string.format("Haul %s  ·  quota %s  ·  %d:%02d", ArtValue.Format(results.Haul or 0), ArtValue.Format(results.Quota or 0), minutes, seconds),
			}),
			New("TextLabel")({
				LayoutOrder = 3,
				Size = UDim2.new(1, 0, 0, 24),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamMedium,
				TextSize = 16,
				TextColor3 = Color3.fromRGB(200, 196, 188),
				Text = if best then string.format("Best steal: %s (%s), by %s", best.Title, ArtValue.Format(best.Value), best.Name) else "Nothing stolen",
			}),
			New("Frame")({
				LayoutOrder = 4,
				Size = UDim2.new(1, 0, 0, 220),
				BackgroundTransparency = 1,
				[Children] = {
					New("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }),
					rows,
				},
			}),
			New("TextButton")({
				LayoutOrder = 5,
				Size = UDim2.fromOffset(200, 44),
				BackgroundColor3 = Color3.fromRGB(40, 40, 46),
				Font = Enum.Font.GothamBold,
				TextSize = 18,
				TextColor3 = CREAM,
				Text = "Back to Hub",
				[OnEvent("Activated")] = function()
					Knit.GetService("HeistService").LeaveNow:Fire()
				end,
				[Children] = { New("UICorner")({ CornerRadius = UDim.new(0, 8) }) },
			}),
		},
	})
	self._results = panel
end

---------------------------------------------------------------------------
-- Every frame: the art label
---------------------------------------------------------------------------
function HeistController:_hover()
	local ui = self._ui
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local hrp = character and character:FindFirstChild("HumanoidRootPart")
	local root: BasePart? = nil
	local carrying = hrp and hrp:GetAttribute("CarryId")
	if typeof(carrying) == "string" and carrying ~= "" then
		local piece = Carry.Piece(carrying)
		root = piece and piece.Root
	elseif camera then
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Exclude
		params.FilterDescendantsInstances = if character then { character } else {}
		local hit = Workspace:Raycast(camera.CFrame.Position, camera.CFrame.LookVector * Tuning.HoverReach, params)
		local _, art = Carry.PieceOf(if hit then hit.Instance else nil)
		root = art
	end
	if root == nil or typeof(root:GetAttribute("ArtValue")) ~= "number" then
		if ui.Hover:get() ~= nil then
			ui.Hover:set(nil)
		end
		return
	end
	local title = root:GetAttribute("Title")
	local artist = root:GetAttribute("Artist")
	local current = ui.Hover:get()
	local value = root:GetAttribute("ArtValue") :: number
	local master = root:GetAttribute("Masterpiece") == true
	local name = if typeof(title) == "string" then title else "Untitled"
	if current == nil or current.Title ~= name or current.Value ~= value or current.Master ~= master then
		ui.Hover:set({ Title = name, Artist = if typeof(artist) == "string" then artist else "Unknown artist", Value = value, Master = master })
	end
end

---------------------------------------------------------------------------
-- The dock marker
---------------------------------------------------------------------------
function HeistController:_marker(van: Instance)
	if not van:IsA("BasePart") then
		return
	end
	local ui = self._ui
	local billboard = New("BillboardGui")({
		Name = "DockMarker",
		Adornee = van,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(160, 40),
		StudsOffsetWorldSpace = Vector3.new(0, 9, 0),
		LightInfluence = 0,
		Enabled = Computed(function()
			return Tuning.ShowDockMarker and ui.State:get() == "Play"
		end),
		Parent = self._gui,
		[Children] = {
			New("TextLabel")({
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 14,
				TextColor3 = Computed(function()
					return if ui.Met:get() then GOLD else CREAM
				end),
				TextStrokeTransparency = 0.4,
				Text = Computed(function()
					return if ui.Met:get() then "GETAWAY VAN\nDrive away" else "LOADING DOCK"
				end),
			}),
		},
	})
	self._trove:Add(billboard)
end

---------------------------------------------------------------------------
-- Debug window
---------------------------------------------------------------------------
function HeistController:_drawPanel()
	local ui = self._ui
	Iris.Text({ string.format("Haul %s / %s  (met: %s)  state: %s", ArtValue.Format(ui.Haul:get()), ArtValue.Format(ui.Quota:get()), tostring(ui.Met:get()), tostring(ui.State:get())) })
	local service = Knit.GetService("HeistService")
	local flow = Knit.GetService("GameFlowService")
	if Iris.Button({ "Add $1,000" }).clicked() then
		service.Command:Fire("AddCash")
	end
	Iris.SameLine()
	if Iris.Button({ "Meet quota" }).clicked() then
		service.Command:Fire("MeetQuota")
	end
	if Iris.Button({ "Deliver held piece" }).clicked() then
		service.Command:Fire("DeliverHeld")
	end
	if Iris.Button({ "Depart now" }).clicked() then
		flow.Command:Fire("Depart")
	end
	if Iris.Button({ "Reset haul" }).clicked() then
		service.Command:Fire("Reset")
	end
	Iris.End()
	Iris.SeparatorText({ "Tuning" })
	for _, e in TUNING do
		Iris.PushId(e[1])
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			if e[5] then
				service.SetTuning:Fire(e[1], Tuning[e[1]])
			end
			if e[1] == "FadeTime" then
				ui.Fade:set(TweenInfo.new(Tuning.FadeTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut))
			end
		end
		Iris.PopId()
	end
	IrisBind.Checkbox(Tuning, "ShowDockMarker", "Loading dock marker")
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Config do
			Tuning[k] = v
		end
		ui.Fade:set(TweenInfo.new(Tuning.FadeTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut))
		for _, e in TUNING do
			if e[5] then
				service.SetTuning:Fire(e[1], Tuning[e[1]])
			end
		end
	end
	Iris.SeparatorText({ "Saved data (DataService)" })
	local stats = Players.LocalPlayer:FindFirstChild("leaderstats")
	local cash = stats and stats:FindFirstChild("Cash")
	Iris.Text({ "Saved cash: " .. (if cash and cash:IsA("IntValue") then ArtValue.Format(cash.Value) else "loading") })
	if Iris.Button({ "Saved cash +$1,000" }).clicked() then
		service.Command:Fire("AddSavedCash")
	end
	if Iris.Button({ "Reset saved cash" }).clicked() then
		service.Command:Fire("ResetSavedCash")
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Zone", "Drop zone (green)")
	IrisBind.Checkbox(DebugDraw, "Values", "Art values within 30 studs (yellow)")
	IrisBind.Checkbox(DebugDraw, "Stack", "Stack piles in the truck (blue)")
end

function HeistController:_drawGizmos()
	if not DebugDraw.Enabled or Ceive.Enabled == false then
		return
	end
	if DebugDraw.Zone then
		local zone = dropZone()
		if zone then
			Ceive.PushProperty("Color3", Color3.fromRGB(90, 230, 120))
			Ceive.Box:Draw(zone.CFrame, zone.Size, false)
		end
	end
	if DebugDraw.Stack then
		local zone = dropZone()
		if zone then
			-- The two piles' tops (front and back half of the bed), as in HeistService:_stack.
			local a, b = -zone.Size.Z / 2 + 0.2, zone.Size.Z / 2 - 0.8
			local half = (b - a) / 2
			local floorY = -zone.Size.Y / 2 + 0.6
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 150, 255))
			for i, key in { "StackFront", "StackBack" } do
				local height = zone:GetAttribute(key)
				local h = if typeof(height) == "number" then height else 0
				local z = if i == 1 then a + half / 2 else b - half / 2
				local top = zone.CFrame * CFrame.new(0, floorY + h, z)
				Ceive.Box:Draw(top, Vector3.new(zone.Size.X - 1, 0.1, half - 0.4), false)
				Ceive.Text:Draw(top.Position + Vector3.new(0, 0.6, 0), string.format("%s %.1f", key, h), 12)
			end
		end
	end
	if DebugDraw.Values then
		local camera = Workspace.CurrentCamera
		if camera then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
			for _, root in CollectionService:GetTagged(Tags.Carryable) do
				if root:IsA("BasePart") and (root.Position - camera.CFrame.Position).Magnitude < 30 then
					local value = root:GetAttribute("ArtValue")
					if typeof(value) == "number" then
						Ceive.Text:Draw(root.Position + Vector3.new(0, 2, 0), ArtValue.Format(value) .. (if root:GetAttribute("Masterpiece") then " *" else ""), 14)
					end
				end
			end
		end
	end
end

function HeistController:KnitStart()
	local trove = self._trove
	local ui = self._ui
	local audio = Knit.GetController("AudioController")
	local service = Knit.GetService("HeistService")
	self:_buildGui()

	local function sync()
		ui.Haul:set(Workspace:GetAttribute("HeistHaul") or 0)
		ui.Quota:set(Workspace:GetAttribute("HeistQuota") or 0)
		local met = Workspace:GetAttribute("HeistQuotaMet") == true
		if met and not ui.Met:get() and Workspace:GetAttribute("FlowState") == "Play" then
			local van = vanPart()
			if van then
				audio:Play("Heist.QuotaMet", van)
			end
		end
		ui.Met:set(met)
	end
	for _, key in { "HeistHaul", "HeistQuota", "HeistQuotaMet" } do
		trove:Connect(Workspace:GetAttributeChangedSignal(key), sync)
	end
	sync()

	local function onState()
		local state = Workspace:GetAttribute("FlowState") or "Gathering"
		ui.State:set(state)
		if state == "Departing" or state == "Results" then
			ui.Black:set(0)
			if state == "Departing" then
				local van = vanPart()
				if van then
					audio:Play("Van.Door", van)
					audio:Play("Van.Engine", van)
				end
			end
		else
			ui.Black:set(1)
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("FlowState"), onState)
	onState()

	trove:Add(service.Delivered:Connect(function(userId: number, label: string, value: number)
		self:_toast(userId, label, value)
		local at = dropZone() or vanPart()
		if at then
			audio:Play("Heist.Deliver", at)
		end
	end))
	trove:Add(service.Results:Connect(function(results)
		self:_showResults(results)
		local van = vanPart()
		if van then
			audio:Play("Ui.Results", van)
		end
	end))

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.GetawayVan), function(van)
		self:_marker(van)
	end)
	for _, van in CollectionService:GetTagged(Tags.GetawayVan) do
		self:_marker(van)
	end

	trove:Connect(RunService.RenderStepped, function()
		self:_hover()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Heist", function()
		self:_drawPanel()
	end))
end

function HeistController:Destroy()
	self._trove:Destroy()
end

return HeistController
