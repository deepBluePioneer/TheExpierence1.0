--!strict
--[[
	HidingController (client, cosmetics + debug only)

	Hiding itself is the Hiding simulation group. Input: a ProximityPrompt
	"Hide" on each free spot in reach (at its exit point), and while hidden a
	"Leave" button at the bottom centre of the screen (Fusion). Both fire the
	HideAction's Scriptable InputBinding, which the simulation reads. Also:
	  - while hidden: the view from inside (camera at the spot's Eye, a little
	    look-around with the mouse, your own body hidden), dark screen edges
	    that pulse faster the closer the tentacle ball is (Fusion UI)
	  - cabinet doors: rattle while the ball pries them (PryStart), fly open
	    when it pulls someone out (FlushAt), then swing shut
	  - the "Hiding" section of the debug window (F4) and its gizmos
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)
local HidingConfig = require(ReplicatedStorage.Source.Shared.HidingConfig)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

local Tuning = HidingSpots.Tuning
local PRY_RATTLE_MAX = 6 -- seconds a pry can rattle without a flush (the ball gave up)
local DOOR_OPEN_ANGLE = math.rad(105)

-- Simulation settings (also sent to HidingService) and client-only settings.
local SIM_TUNING = {
	{ "Reach", 1, 30, 0.25 },
	{ "StunTime", 0, 10, 0.1 },
	{ "FlushPush", 0, 200, 1 },
	{ "FlushLift", 0, 100, 1 },
}
local CLIENT_TUNING = {
	{ "LookYaw", 0, 90, 1 },
	{ "LookPitch", 0, 60, 1 },
	{ "LookSensitivity", 0.0005, 0.02, 0.0005 },
	{ "VignetteAlpha", 0, 1, 0.05 },
	{ "HeartbeatRange", 5, 200, 1 },
	{ "RattleAmount", 0, 1, 0.01 },
	{ "DoorSwingTime", 0.05, 2, 0.05 },
	{ "DoorOpenHold", 0, 10, 0.1 },
}

local DebugDraw = {
	Enabled = false,
	Spots = true,
	Exits = true,
	State = true,
}
local GIZMO_GROUPS = {
	{ "Spots", "Spots: cabinet (blue) / crawlspace (orange), occupied (red)" },
	{ "Exits", "Exit pose + reach (green)" },
	{ "State", "Your hiding state over your head (white)" },
}

type Door = { Part: BasePart, Base: CFrame, Hinge: number } -- Hinge: -1 left edge, +1 right edge
type SpotVisual = { Spot: BasePart, Doors: { Door }, Prompt: ProximityPrompt, Trove: any }

local New, Children, OnEvent, Value = Fusion.New, Fusion.Children, Fusion.OnEvent, Fusion.Value

-- Drives the HideAction's Scriptable binding (made by the Simulation entry module).
local function fireHide(state: boolean)
	local context = Players.LocalPlayer:FindFirstChild("GameplayContext")
	local action = context and context:FindFirstChild("HideAction")
	local binding = action and action:FindFirstChild("Scriptable")
	if binding and binding:IsA("InputBinding") then
		binding:Fire(state)
	end
end

local HidingController = Knit.CreateController({ Name = "HidingController" })

function HidingController:KnitInit()
	self._trove = Trove.new()
	self._visuals = {} :: { [BasePart]: SpotVisual }
	self._hiddenCamera = false
	self._spot = nil :: BasePart? -- the hiding spot you're in (its sounds come from it)
	self._look = Vector2.zero -- hidden look-around, -1..1 each axis
	self._hiddenParts = {} :: { BasePart }
	self._pressing = false -- a Leave press is being held for PRESS_TIME
	-- Fusion UI state, written by _renderView each frame.
	self._ui = {
		Enabled = Value(false),
		EdgeAlpha = Value(1),
		Label = Value(""),
		Hidden = Value(false), -- shows the Leave button
	}
end

---------------------------------------------------------------------------
-- Cabinet doors
---------------------------------------------------------------------------
function HidingController:_onSpotAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._visuals[instance] then
		return
	end
	local doors = {}
	local model = instance.Parent
	if model then
		for _, child in model:GetChildren() do
			if child:IsA("BasePart") and (child.Name == "DoorL" or child.Name == "DoorR") then
				table.insert(doors, { Part = child, Base = child.CFrame, Hinge = if child.Name == "DoorL" then -1 else 1 })
			end
		end
	end
	-- The prompt sits on the model's PromptLocation part if it has one, else at
	-- the spot's exit point. The simulation measures Reach from the exit point
	-- either way, so a PromptLocation must stay within Reach of it.
	local trove = Trove.new()
	local location = PromptLocation.Find(instance)
	local attachment: Attachment? = nil
	if not location then
		local point = trove:Add(Instance.new("Attachment"))
		point.Name = "HidePromptPoint"
		point.CFrame = instance.CFrame:ToObjectSpace(HidingSpots.Exit(instance))
		attachment = point
	end
	local prompt = trove:Add(Instance.new("ProximityPrompt"))
	prompt.ActionText = "Hide"
	prompt.ObjectText = if HidingSpots.Type(instance) == "Cabinet" then "Cabinet" else "Under the table"
	prompt.KeyboardKeyCode = Enum.KeyCode.F
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonX
	prompt.HoldDuration = 0
	prompt.RequiresLineOfSight = false -- you're inside it when leaving
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.MaxActivationDistance = Tuning.Reach
	prompt.Enabled = false
	trove:Connect(prompt.Triggered, function()
		fireHide(true)
	end)
	trove:Connect(prompt.TriggerEnded, function()
		fireHide(false)
	end)
	-- A prompt can vanish mid-press (you're moved into the spot, it turns into
	-- "Leave", it goes out of range). TriggerEnded doesn't fire then, and a
	-- stuck "pressed" state would block every later press: release it here too.
	trove:Connect(prompt.PromptHidden, function()
		fireHide(false)
	end)
	if attachment then
		prompt.Parent = attachment
		attachment.Parent = instance
	else
		prompt.Parent = location :: BasePart
	end
	self._visuals[instance] = { Spot = instance, Doors = doors, Prompt = prompt, Trove = trove }
end

function HidingController:_onSpotRemoved(instance: Instance)
	local visual = self._visuals[instance :: BasePart]
	if visual then
		self._visuals[instance :: BasePart] = nil
		visual.Trove:Destroy()
	end
end

-- Prompt state each frame: "Hide" on free spots while you're out, off otherwise.
function HidingController:_updatePrompts(myId: string, stunned: boolean)
	local occupied = HidingSpots.Occupants()
	for spot, visual in self._visuals do
		local id = HidingSpots.Id(spot)
		local prompt = visual.Prompt
		local enabled = Tuning.Enabled and myId == "" and not stunned and occupied[id] == nil
		if prompt.Enabled ~= enabled then
			prompt.Enabled = enabled
		end
		if prompt.MaxActivationDistance ~= Tuning.Reach then
			prompt.MaxActivationDistance = Tuning.Reach
		end
	end
end

local function doorCFrame(door: Door, angle: number, shake: Vector3): CFrame
	local half = door.Part.Size.X / 2
	local hinge = door.Base * CFrame.new(door.Hinge * half, 0, 0)
	-- Left door turns +angle, right door -angle: both swing out (toward LookVector).
	return hinge * CFrame.Angles(0, -door.Hinge * angle, 0) * CFrame.new(-door.Hinge * half, 0, 0) + shake
end

function HidingController:_renderDoors(now: number)
	for spot, visual in self._visuals do
		if spot.Parent == nil or #visual.Doors == 0 then
			continue
		end
		local flushAt = HidingSpots.Number(spot, "FlushAt")
		local pryStart = HidingSpots.Number(spot, "PryStart")
		local angle = 0
		local sinceFlush = now - flushAt
		local swing = math.max(Tuning.DoorSwingTime, 1e-3)
		if sinceFlush >= 0 and sinceFlush < Tuning.DoorOpenHold + swing then
			local opening = math.clamp(sinceFlush / swing, 0, 1)
			local closing = math.clamp((sinceFlush - Tuning.DoorOpenHold) / swing, 0, 1)
			angle = DOOR_OPEN_ANGLE * (1 - (1 - opening) ^ 3) * (1 - closing)
		end
		local rattling = pryStart > flushAt and now - pryStart >= 0 and now - pryStart < PRY_RATTLE_MAX
		for i, door in visual.Doors do
			local shake = Vector3.zero
			if rattling then
				local wobble = math.sin(now * 47 + i * 2.1) + math.sin(now * 31 + i)
				shake = door.Base.LookVector * (wobble * 0.5 * Tuning.RattleAmount)
			end
			local target = doorCFrame(door, angle + (if rattling then math.abs(math.sin(now * 23 + i)) * 0.05 else 0), shake)
			if door.Part.CFrame ~= target then
				door.Part.CFrame = target
			end
		end
	end
end

---------------------------------------------------------------------------
-- Hidden view
---------------------------------------------------------------------------
-- One press of the HideAction: held briefly so the fixed-rate simulation sees it.
local PRESS_TIME = 0.15
function HidingController:_pressHide()
	if self._pressing then
		return
	end
	self._pressing = true
	fireHide(true)
	self._trove:AddPromise(Promise.delay(PRESS_TIME):finally(function()
		fireHide(false)
		self._pressing = false
	end))
end

function HidingController:_buildGui()
	local ui = self._ui
	-- Four edge strips that fade toward the middle: size, position, gradient rotation.
	local edges = {
		{ UDim2.new(1, 0, 0.35, 0), UDim2.fromScale(0, 0), 90 },
		{ UDim2.new(1, 0, 0.35, 0), UDim2.fromScale(0, 0.65), -90 },
		{ UDim2.new(0.3, 0, 1, 0), UDim2.fromScale(0, 0), 0 },
		{ UDim2.new(0.3, 0, 1, 0), UDim2.fromScale(0.7, 0), 180 },
	}
	local edgeFrames = {}
	for _, spec in edges do
		table.insert(edgeFrames, New("Frame")({
			Size = spec[1],
			Position = spec[2],
			BackgroundColor3 = Color3.new(0, 0, 0),
			BackgroundTransparency = ui.EdgeAlpha,
			BorderSizePixel = 0,
			[Children] = {
				New("UIGradient")({ Rotation = spec[3], Transparency = NumberSequence.new(0, 1) }),
			},
		}))
	end
	local gui = New("ScreenGui")({
		Name = "HidingView",
		IgnoreGuiInset = true,
		ResetOnSpawn = false,
		DisplayOrder = 5,
		Enabled = ui.Enabled,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui", 10),
		[Children] = {
			edgeFrames,
			New("TextLabel")({
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -76), -- above the Leave button
				Size = UDim2.fromOffset(300, 30),
				Font = Enum.Font.GothamMedium,
				TextSize = 18,
				TextColor3 = Color3.fromRGB(220, 220, 220),
				TextStrokeTransparency = 0.5,
				Text = ui.Label,
			}),
			New("TextButton")({
				Name = "Leave",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -24),
				Size = UDim2.fromOffset(180, 44),
				BackgroundColor3 = Color3.fromRGB(20, 20, 24),
				BackgroundTransparency = 0.15,
				TextColor3 = Color3.fromRGB(235, 235, 235),
				Font = Enum.Font.GothamBold,
				TextSize = 20,
				Text = "Leave",
				Visible = ui.Hidden,
				[OnEvent("Activated")] = function()
					local spot = self._spot
					if spot and spot.Parent then
						self._audio:Play("Ui.Click", spot) -- from the hiding spot you're in
					end
					self:_pressHide()
				end,
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(0, 8) }),
					New("UIStroke")({ Color = Color3.fromRGB(235, 235, 235), Transparency = 0.6, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				},
			}),
		},
	})
	self._trove:Add(gui)
end

local function nearestBallDistance(position: Vector3): number
	local best = math.huge
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") then
			best = math.min(best, (ball.Position - position).Magnitude)
		end
	end
	return best
end

function HidingController:_setBodyHidden(character: Model?, hidden: boolean)
	for _, part in self._hiddenParts do
		part.LocalTransparencyModifier = 0
	end
	table.clear(self._hiddenParts)
	if hidden and character then
		for _, part in character:GetDescendants() do
			if part:IsA("BasePart") then
				part.LocalTransparencyModifier = 1
				table.insert(self._hiddenParts, part)
			end
		end
	end
end

function HidingController:_stopHideSounds()
	self._audio:SetMuffle(0)
	if self._heartbeat then
		self._heartbeat:Stop(0.6)
		self._heartbeat = nil
	end
	if self._breath then
		self._breath:Stop(0.6)
		self._breath = nil
	end
end

function HidingController:_renderView(now: number)
	local ui = self._ui
	local camera = Workspace.CurrentCamera
	local character = Players.LocalPlayer.Character
	local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
	local id = if root then HidingSpots.StateOf(root) else ""
	local spot = if id ~= "" then HidingSpots.ById(id) else nil

	if spot and root and root:IsA("BasePart") then
		-- Inside: look out from the spot's Eye, with a little mouse look-around.
		if not self._hiddenCamera then
			self._hiddenCamera = true
			self._look = Vector2.zero
			camera.CameraType = Enum.CameraType.Scriptable
			self:_setBodyHidden(character, true)
			-- Sound: creak in, muffled world, heartbeat and breath.
			self._audio:Play("Hide.Enter", root)
			self._audio:SetMuffle(1)
			-- From the hiding spot itself (you're inside it), not from the listener.
			self._spot = spot
			self._heartbeat = self._audio:Loop("Hide.Heartbeat", spot, 1)
			self._breath = self._audio:Loop("Hide.Breath", spot, 1)
		end
		-- The chapter is first person, so the mouse is locked to the centre: look
		-- around by mouse movement (accumulated, clamped to LookYaw / LookPitch).
		local delta = UserInputService:GetMouseDelta()
		local look = (self._look or Vector2.zero) + delta * Tuning.LookSensitivity
		look = Vector2.new(math.clamp(look.X, -1, 1), math.clamp(look.Y, -1, 1))
		self._look = look
		local nx, ny = look.X, look.Y
		camera.CFrame = HidingSpots.Eye(spot) * CFrame.Angles(0, -nx * math.rad(Tuning.LookYaw), 0) * CFrame.Angles(-ny * math.rad(Tuning.LookPitch), 0, 0)

		-- Heartbeat: edges pulse faster and darker as the ball closes in.
		local closeness = math.clamp(1 - nearestBallDistance(root.Position) / math.max(Tuning.HeartbeatRange, 1), 0, 1)
		local rate = 1 + closeness * 2.2
		if self._heartbeat then
			self._heartbeat:SetPitch(1 + closeness * 0.6)
			self._heartbeat:SetVolume(0.6 + closeness * 0.6, 0.2)
		end
		local beat = math.max(0, math.sin(now * rate * math.pi * 2)) ^ 6
		local alpha = math.clamp(Tuning.VignetteAlpha - beat * 0.25 * (0.3 + closeness), 0, 1)
		ui.EdgeAlpha:set(alpha)
		ui.Label:set(if HidingSpots.Type(spot) == "Cabinet" then "Hiding in a cabinet" else "Under the table")
		ui.Enabled:set(true)
		ui.Hidden:set(true)
		self:_updatePrompts(id, false)
		return
	end

	if self._hiddenCamera then
		self._hiddenCamera = false
		camera.CameraType = Enum.CameraType.Custom
		self:_setBodyHidden(character, false)
		self:_stopHideSounds()
		if root then
			self._audio:Play("Hide.Exit", root)
		end
	end
	ui.EdgeAlpha:set(1)

	-- Outside: prompts on free spots (none while stunned).
	local stunned = root ~= nil and (tonumber(root:GetAttribute("StunUntil")) or 0) > now
	ui.Hidden:set(false)
	self:_updatePrompts("", stunned or root == nil)
	ui.Label:set(if stunned then "Pulled out!" else "")
	ui.Enabled:set(stunned)
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
function HidingController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	local occupied = HidingSpots.Occupants()
	for spot in HidingSpots.All() do
		if spot.Parent == nil then
			continue
		end
		local id = HidingSpots.Id(spot)
		if DebugDraw.Spots then
			local color = if occupied[id] then Color3.fromRGB(255, 70, 60)
				elseif HidingSpots.Type(spot) == "Cabinet" then Color3.fromRGB(80, 150, 255)
				else Color3.fromRGB(255, 160, 50)
			Ceive.PushProperty("Color3", color)
			Ceive.Box:Draw(spot.CFrame, Vector3.new(2, 2, 1), false)
			Ceive.Text:Draw(spot.Position + Vector3.new(0, 3.5, 0), id .. (if occupied[id] then " (" .. occupied[id].Name .. ")" else ""), 13)
		end
		if DebugDraw.Exits then
			local exit = HidingSpots.Exit(spot)
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
			Ceive.Arrow:Draw(exit.Position, exit.Position + exit.LookVector * 3, 0.3, 0.6, 9)
			Ceive.Circle:Draw(CFrame.new(exit.Position - Vector3.new(0, 2.9, 0)) * CFrame.Angles(math.pi / 2, 0, 0), Tuning.Reach, 24, 360)
		end
	end
	if DebugDraw.State then
		local character = Players.LocalPlayer.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root and root:IsA("BasePart") then
			local id, kind, since = HidingSpots.StateOf(root)
			Ceive.PushProperty("Color3", Color3.new(1, 1, 1))
			local stun = (tonumber(root:GetAttribute("StunUntil")) or 0) - time()
			Ceive.Text:Draw(root.Position + Vector3.new(0, 4, 0), if id ~= ""
				then string.format("hidden: %s %s (%.0fs)", tostring(kind), id, time() - since)
				elseif stun > 0 then string.format("stunned %.1fs", stun)
				else "not hidden", 14)
		end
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

local function slider(entry: { any }): boolean
	local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
	local changed = false
	Iris.PushId(key)
	local state = IrisBind.State(Tuning, key)
	if Iris.SliderNum({ key, increment, min, max }, { number = state }).numberChanged() then
		Tuning[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

function HidingController:_drawPanel()
	local service = Knit.GetService("HidingService")
	local spots, cabinets, hidden = 0, 0, 0
	for spot in HidingSpots.All() do
		spots += 1
		if HidingSpots.Type(spot) == "Cabinet" then
			cabinets += 1
		end
	end
	for _ in HidingSpots.Occupants() do
		hidden += 1
	end
	Iris.Text({ string.format("%d spots (%d cabinets, %d crawlspaces), %d hiding", spots, cabinets, spots - cabinets, hidden) })
	Iris.Text({ "Ball-side settings: Tentacle ball > Hiding players (server)" })
	if Iris.Button({ "Pull everyone out" }).clicked() then
		service.FlushAll:Fire()
	end

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Simulation (server + client)" })
	if checkbox(Tuning, "Enabled", "Hiding enabled") then
		service.SetTuning:Fire("Enabled", Tuning.Enabled)
	end
	for _, entry in SIM_TUNING do
		if slider(entry) then
			service.SetTuning:Fire(entry[1], Tuning[entry[1]])
		end
	end
	Iris.SeparatorText({ "View (client)" })
	for _, entry in CLIENT_TUNING do
		slider(entry)
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in HidingConfig do
			Tuning[key] = value
		end
		service.SetTuning:Fire("Enabled", Tuning.Enabled)
		for _, entry in SIM_TUNING do
			service.SetTuning:Fire(entry[1], Tuning[entry[1]])
		end
	end
end

function HidingController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	trove:Add(function()
		self:_stopHideSounds()
	end)
	HidingSpots.Watch()
	self:_buildGui()

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.HidingSpot), function(instance)
		self:_onSpotAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.HidingSpot), function(instance)
		self:_onSpotRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.HidingSpot) do
		self:_onSpotAdded(instance)
	end

	trove:Connect(RunService.RenderStepped, function()
		local now = time()
		self:_renderDoors(now)
		self:_renderView(now)
		self:_drawGizmos()
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Hiding", function()
		self:_drawPanel()
	end))
end

function HidingController:Destroy()
	self._trove:Destroy()
end

return HidingController
