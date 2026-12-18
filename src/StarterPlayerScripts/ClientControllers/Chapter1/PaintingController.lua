--!strict
--[[
	PaintingController (client, cosmetics + debug only)

	PaintingService owns paintings, nooks and gold; this controller only:
	  - makes gold bars glint (their PointLight pulses)
	  - shows a "+N gold" toast when this player takes a bar
	  - plays optional drop / collect sounds (PaintingConfig sound ids)
	  - draws the "Paintings" section of the debug window (F4) and its gizmos
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local Promise = require(ReplicatedStorage.Packages.promise)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local PaintingConfig = require(ReplicatedStorage.Source.Shared.PaintingConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

-- Mirror of the server's tuning, for the panel (changes are sent to PaintingService).
local Tuning = table.clone(PaintingConfig)
local TUNING = {
	{ "PullHoldDuration", 0, 5, 0.05 },
	{ "TakeHoldDuration", 0, 5, 0.05 },
	{ "MaxActivationDistance", 2, 30, 0.5 },
	{ "GoldPerBar", 0, 1000, 1 },
	{ "DropOutSpeed", 0, 40, 0.5 },
	{ "DropSpin", 0, 20, 0.25 },
}

local DebugDraw = {
	Enabled = false,
	Hiding = true,
	Plain = false,
	Bars = true,
}
local GIZMO_GROUPS = {
	{ "Hiding", "Hiding paintings (gold) / dropped (grey)" },
	{ "Plain", "Plain paintings (white)" },
	{ "Bars", "Gold bars: locked (red) / takeable (green)" },
}

local PaintingController = Knit.CreateController({ Name = "PaintingController" })

function PaintingController:KnitInit()
	self._trove = Trove.new()
end

-- "+N gold" message that rises and fades (Fusion: a tweened 0 -> 1 progress drives it).
function PaintingController:_toast(amount: number)
	local playerGui = Players.LocalPlayer:FindFirstChildOfClass("PlayerGui")
	if not playerGui then
		return
	end
	local New, Children, Value, Computed, Tween = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed, Fusion.Tween
	local goal = Value(0)
	local progress = Tween(goal, TweenInfo.new(Tuning.ToastTime, Enum.EasingStyle.Quad, Enum.EasingDirection.In))
	local gui = New("ScreenGui")({
		Name = "GoldToast",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		Parent = playerGui,
		[Children] = {
			New("TextLabel")({
				AnchorPoint = Vector2.new(0.5, 0.5),
				Size = UDim2.fromOffset(320, 48),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamBold,
				TextSize = 30,
				TextColor3 = Color3.fromRGB(255, 205, 70),
				Text = string.format("+%d gold", amount),
				Position = Computed(function()
					return UDim2.fromScale(0.5, 0.62 - 0.1 * progress:get())
				end),
				TextTransparency = progress,
				TextStrokeTransparency = Computed(function()
					return 0.4 + 0.6 * progress:get()
				end),
			}),
		},
	})
	goal:set(1)
	self._trove:AddPromise(Promise.delay(Tuning.ToastTime):andThen(function()
		gui:Destroy()
	end))
end

function PaintingController:_render(now: number)
	-- Glint: each bar's light pulses a little, out of step with its neighbours.
	for _, bar in CollectionService:GetTagged(Tags.GoldBar) do
		local light = bar:FindFirstChildOfClass("PointLight")
		if light and bar:IsA("BasePart") then
			light.Brightness = 0.6 + 0.4 * math.sin(now * 2.2 + bar.Position.X * 0.7 + bar.Position.Z * 0.3)
		end
	end

	if not DebugDraw.Enabled then
		return
	end
	for _, frame in CollectionService:GetTagged(Tags.Painting) do
		if not frame:IsA("BasePart") then
			continue
		end
		local hides = frame:GetAttribute("HidesNook") == true
		if hides and DebugDraw.Hiding then
			local dropped = frame:GetAttribute("Dropped") == true
			Ceive.PushProperty("Color3", if dropped then Color3.fromRGB(140, 140, 140) else Color3.fromRGB(255, 200, 60))
			Ceive.Box:Draw(frame.CFrame, frame.Size + Vector3.one * 0.2, false)
			Ceive.Text:Draw(frame.Position + Vector3.new(0, frame.Size.Y / 2 + 1, 0), tostring(frame:GetAttribute("NookId")) .. (if dropped then " (dropped)" else ""), 14)
		elseif not hides and DebugDraw.Plain then
			Ceive.PushProperty("Color3", Color3.fromRGB(230, 230, 230))
			Ceive.Box:Draw(frame.CFrame, frame.Size + Vector3.one * 0.2, false)
		end
	end
	if DebugDraw.Bars then
		for _, bar in CollectionService:GetTagged(Tags.GoldBar) do
			if bar:IsA("BasePart") then
				local prompt = PromptLocation.Prompt(bar)
				local open = prompt ~= nil and prompt.Enabled
				Ceive.PushProperty("Color3", if open then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(255, 70, 60))
				Ceive.Box:Draw(bar.CFrame, bar.Size + Vector3.one * 0.15, false)
			end
		end
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string)
	Iris.PushId(key)
	local state = Iris.State(target[key])
	if state:get() ~= target[key] then
		state:set(target[key])
	end
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
	end
	Iris.PopId()
end

function PaintingController:_drawPanel()
	local service = Knit.GetService("PaintingService")
	local total, hiding, dropped = 0, 0, 0
	for _, frame in CollectionService:GetTagged(Tags.Painting) do
		total += 1
		if frame:GetAttribute("HidesNook") == true then
			hiding += 1
			if frame:GetAttribute("Dropped") == true then
				dropped += 1
			end
		end
	end
	Iris.Text({ string.format("%d paintings  %d hide nooks (%d dropped)  %d gold bars left", total, hiding, dropped, #CollectionService:GetTagged(Tags.GoldBar)) })

	Iris.SameLine()
	if Iris.Button({ "Drop all hiding" }).clicked() then
		service.DropAll:Fire()
	end
	if Iris.Button({ "Reset all" }).clicked() then
		service.ResetAll:Fire()
	end
	if Iris.Button({ "+100 gold" }).clicked() then
		service.GiveGold:Fire(100)
	end
	if Iris.Button({ "Clear my gold" }).clicked() then
		service.GiveGold:Fire(-1)
	end
	Iris.End()

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Tuning (server)" })
	for _, entry in TUNING do
		local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
		Iris.PushId(key)
		local state = Iris.State(Tuning[key])
		if state:get() ~= Tuning[key] then
			state:set(Tuning[key])
		end
		if Iris.SliderNum({ key, increment, min, max }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
			service.SetTuning:Fire(key, Tuning[key])
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, entry in TUNING do
			Tuning[entry[1]] = PaintingConfig[entry[1]]
			service.SetTuning:Fire(entry[1], Tuning[entry[1]])
		end
	end
end

function PaintingController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	local service = Knit.GetService("PaintingService")

	trove:Connect(service.Collected, function(amount: number, position: Vector3)
		self:_toast(amount)
		self._audio:Play("Gold.Pickup", position)
		self._audio:Play("Ui.GoldToast", position) -- 3D, from where the gold was
	end)
	trove:Connect(service.Dropped, function(frame: BasePart)
		if frame then
			self._audio:Play("Painting.Drop", frame)
		end
	end)

	trove:Connect(RunService.RenderStepped, function()
		self:_render(time())
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Paintings", function()
		self:_drawPanel()
	end))
end

function PaintingController:Destroy()
	self._trove:Destroy()
end

return PaintingController
