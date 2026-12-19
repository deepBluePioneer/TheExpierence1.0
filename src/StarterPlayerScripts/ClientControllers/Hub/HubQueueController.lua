--!strict
--[[
	HubQueueController (Hub Place only; client UI + debug)

	Game UI is Fusion (0.2), clocked by a Timer (HubConfig.StepInterval):
	  - while the local player is queued (Player attribute QueueZone): a panel
	    with the place, "2/4 · starting in 12" and a "Leave queue" button
	    (HubQueueService.Leave), hidden while the group is leaving
	  - a short toast for HubQueueService notices
	  - each queue zone's sign: the "Status" TextLabel inside the zone Model's
	    "Sign" is hydrated with the live status from the zone's attributes
	    (QueueCount / MaxPlayers / QueueEndsAt / QueueState)
	Debug window (F4) section "Hub queues" (Iris): queue states, Force start,
	countdown tuning (sent to the server) and zone gizmos (imgizmo).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local HubConfig = require(ReplicatedStorage.Source.Shared.HubConfig)

local New, Hydrate, Children, OnEvent = Fusion.New, Fusion.Hydrate, Fusion.Children, Fusion.OnEvent
local Value, Computed = Fusion.Value, Fusion.Computed

local TOAST_TIME = 3.5
local TEXT = Color3.fromRGB(235, 225, 200)
local PANEL = Color3.fromRGB(12, 12, 16)

-- Mirror of the server's tuning, for the panel (changes are sent to HubQueueService).
local Tuning = table.clone(HubConfig)
local TUNING = {
	{ "QueueTime", 1, 120, 1 },
	{ "FullQueueTime", 0, 60, 0.5 },
	{ "RejoinCooldown", 0, 10, 0.25 },
	{ "RetryTime", 1, 60, 1 },
}

local DebugDraw = { Enabled = false, Zones = true, Exits = true }
local GIZMO_GROUPS = {
	{ "Zones", "Zone: green empty / yellow counting / red full / magenta leaving" },
	{ "Exits", "Leave spot (cyan arrow)" },
}

local function number(instance: Instance, name: string, default: number): number
	local value = instance:GetAttribute(name)
	return if typeof(value) == "number" then value else default
end

-- "2/4 · starting in 12" etc.
local function statusText(zone: Instance, serverNow: number): string
	local count = number(zone, "QueueCount", 0)
	local max = number(zone, "MaxPlayers", 1)
	local state = zone:GetAttribute("QueueState")
	if state == "Teleporting" then
		return "Leaving..."
	elseif state == "Countdown" then
		local left = math.max(0, math.ceil(number(zone, "QueueEndsAt", 0) - serverNow))
		return string.format("%d/%d  ·  starting in %d", count, max, left)
	end
	return string.format("%d/%d", count, max)
end

local function findZone(name: unknown): BasePart?
	if typeof(name) ~= "string" then
		return nil
	end
	for _, zone in CollectionService:GetTagged(Tags.TeleportQueue) do
		if zone.Name == name and zone:IsA("BasePart") then
			return zone
		end
	end
	return nil
end

local HubQueueController = Knit.CreateController({ Name = "HubQueueController" })

function HubQueueController:KnitInit()
	self._trove = Trove.new()
	-- Fusion state. Clock ticks on a Timer; zone attributes are read when it does.
	self._clock = Value(Workspace:GetServerTimeNow())
	self._myZone = Value(nil :: BasePart?)
	self._toastText = Value("")
	self._toastUntil = Value(0)
end

function HubQueueController:_buildUi()
	local service = Knit.GetService("HubQueueService")
	local clock, myZone = self._clock, self._myZone

	local status = Computed(function()
		local zone = myZone:get()
		if zone == nil then
			return ""
		end
		local place = Places.Get(tostring(zone:GetAttribute("Place")))
		return (if place then place.Name else "?") .. "\n" .. statusText(zone, clock:get())
	end)
	local leaving = Computed(function()
		clock:get()
		local zone = myZone:get()
		return zone ~= nil and zone:GetAttribute("QueueState") == "Teleporting"
	end)

	local gui = New("ScreenGui")({
		Name = "HubQueue",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			New("TextLabel")({
				Name = "Toast",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0.12, 0),
				Size = UDim2.fromOffset(520, 40),
				BackgroundColor3 = PANEL,
				BackgroundTransparency = 0.25,
				TextColor3 = TEXT,
				Font = Enum.Font.GothamMedium,
				TextSize = 18,
				Text = self._toastText,
				Visible = Computed(function()
					return clock:get() < self._toastUntil:get()
				end),
				[Children] = { New("UICorner")({}) },
			}),
			New("Frame")({
				Name = "Queue",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -28),
				Size = UDim2.fromOffset(340, 104),
				BackgroundColor3 = PANEL,
				BackgroundTransparency = 0.2,
				Visible = Computed(function()
					return myZone:get() ~= nil
				end),
				[Children] = {
					New("UICorner")({}),
					New("TextLabel")({
						Name = "Status",
						BackgroundTransparency = 1,
						Position = UDim2.fromOffset(12, 8),
						Size = UDim2.new(1, -24, 0, 40),
						TextColor3 = TEXT,
						Font = Enum.Font.GothamMedium,
						TextSize = 18,
						TextWrapped = true,
						Text = status,
					}),
					New("TextButton")({
						Name = "Leave",
						AnchorPoint = Vector2.new(0.5, 1),
						Position = UDim2.new(0.5, 0, 1, -10),
						Size = UDim2.fromOffset(200, 40),
						BackgroundColor3 = Color3.fromRGB(150, 36, 36),
						TextColor3 = Color3.new(1, 1, 1),
						Font = Enum.Font.GothamBold,
						TextSize = 18,
						Text = "Leave queue",
						Visible = Computed(function()
							return not leaving:get()
						end),
						[OnEvent("Activated")] = function()
							service.Leave:Fire()
						end,
						[Children] = { New("UICorner")({}) },
					}),
				},
			}),
		},
	})
	self._trove:Add(gui)
end

-- Hydrates a zone's sign "Status" label with its live status (tag pattern: streams in/out).
function HubQueueController:_watchSigns()
	local trove = self._trove
	local clock = self._clock
	local function onAdded(zone: Instance)
		local sign = zone.Parent and zone.Parent:FindFirstChild("Sign")
		local label = sign and sign:FindFirstChild("Status", true)
		if label and label:IsA("TextLabel") then
			Hydrate(label)({
				Text = Computed(function()
					return statusText(zone, clock:get())
				end),
			})
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TeleportQueue), onAdded)
	for _, zone in CollectionService:GetTagged(Tags.TeleportQueue) do
		onAdded(zone)
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	local changed = false
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

function HubQueueController:_drawPanel()
	local service = Knit.GetService("HubQueueService")
	local serverNow = Workspace:GetServerTimeNow()
	Iris.Text({ "Place: " .. tostring(Places.Current()) .. "   you: " .. tostring(Players.LocalPlayer:GetAttribute("QueueZone") or "not queued") })
	for _, zone in CollectionService:GetTagged(Tags.TeleportQueue) do
		local place = Places.Get(tostring(zone:GetAttribute("Place")))
		Iris.PushId(zone:GetFullName())
		Iris.SameLine({})
		Iris.Text({ string.format("%s -> %s  %s", zone.Name, if place then place.Name else "?", statusText(zone, serverNow)) })
		if Iris.Button({ "Force start" }).clicked() then
			service.ForceStart:Fire(zone)
		end
		Iris.End()
		Iris.PopId()
	end
	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning (server)" })
	for _, e in TUNING do
		local key = e[1] :: string
		Iris.PushId(key)
		local state = IrisBind.State(Tuning, key)
		if Iris.SliderNum({ key, e[4], e[2], e[3] }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
			service.SetTuning:Fire(key, Tuning[key])
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, e in TUNING do
			local key = e[1] :: string
			Tuning[key] = (HubConfig :: any)[key]
			service.SetTuning:Fire(key, Tuning[key])
		end
	end
end

function HubQueueController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	local serverNow = Workspace:GetServerTimeNow()
	for _, zone in CollectionService:GetTagged(Tags.TeleportQueue) do
		if not zone:IsA("BasePart") then
			continue
		end
		if DebugDraw.Zones then
			local state = zone:GetAttribute("QueueState")
			local full = number(zone, "QueueCount", 0) >= number(zone, "MaxPlayers", 1)
			Ceive.PushProperty("Color3", if state == "Teleporting"
				then Color3.fromRGB(255, 80, 220)
				elseif full then Color3.fromRGB(255, 70, 60)
				elseif state == "Countdown" then Color3.fromRGB(255, 220, 60)
				else Color3.fromRGB(80, 255, 120))
			Ceive.Box:Draw(zone.CFrame, zone.Size, false)
			Ceive.Text:Draw(zone.Position + Vector3.new(0, zone.Size.Y / 2 + 1, 0), statusText(zone, serverNow), 16)
		end
		local exit = zone:GetAttribute("Exit")
		if DebugDraw.Exits and typeof(exit) == "CFrame" then
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
			Ceive.Arrow:Draw(exit.Position, exit.Position + exit.LookVector * 4, 0.3, 0.8, 9)
		end
	end
end

function HubQueueController:KnitStart()
	local trove = self._trove
	local service = Knit.GetService("HubQueueService")
	local player = Players.LocalPlayer

	self:_buildUi()
	self:_watchSigns()

	-- The cursor is free while queued, for the "Leave queue" button.
	local cursor = Knit.GetController("CursorController")
	local release: (() -> ())? = nil
	local function syncCursor()
		local queued = player:GetAttribute("QueueZone") ~= nil
		if queued and not release then
			release = cursor:Free("Queue")
		elseif not queued and release then
			release()
			release = nil
		end
	end
	trove:Connect(player:GetAttributeChangedSignal("QueueZone"), syncCursor)
	syncCursor()
	trove:Add(function()
		if release then
			release()
		end
	end)

	-- UI clock: a Timer on server time drives every Computed above.
	local clockTimer = trove:Add(Timer.new(HubConfig.StepInterval))
	clockTimer.TimeFunction = function()
		return Workspace:GetServerTimeNow()
	end
	trove:Connect(clockTimer.Tick, function()
		self._clock:set(Workspace:GetServerTimeNow())
		local zone = findZone(player:GetAttribute("QueueZone"))
		if self._myZone:get() ~= zone then
			self._myZone:set(zone)
		end
	end)
	clockTimer:StartNow()

	trove:Connect(service.Notice, function(text: string)
		self._toastText:set(text)
		self._toastUntil:set(Workspace:GetServerTimeNow() + TOAST_TIME)
	end)
	-- Gizmos draw every frame (imgizmo is immediate-mode).
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Hub queues", function()
		self:_drawPanel()
	end))
end

function HubQueueController:Destroy()
	self._trove:Destroy()
end

return HubQueueController
