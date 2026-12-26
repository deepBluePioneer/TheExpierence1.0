--!strict
--[[
	FlamethrowerController (client)

	Draws the fire of every flamethrower in a hand (Tools tagged Flamethrower,
	FlamethrowerService), yours and everyone else's: a FlameEmitters each, fed
	from the Firing attribute of whoever holds it (Simulation/Flame), and its
	sounds from its nozzle. The fire touches nothing yet.

	Your own fire leaves the nozzle where you see it (HoldController's drawn
	arm) and crosses the middle of your screen AimAt studs ahead. While you fire
	the tool trembles and glows in your hand, your view shakes a little and its
	edges glow; as the fire catches it kicks and your view widens for a moment.
	Others' goes where their tool points. The nozzle of each heats up as it
	fires. On touch there is a Fire button.

	Debug window (F4) section "Flamethrower": every number of FlameConfig, live
	on your own screen, Keep firing to look at it while you tune, and Print
	changes for the numbers to copy into FlameConfig.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Shake = require(ReplicatedStorage.Packages.Shake)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlameConfig = require(ReplicatedStorage.Source.Shared.FlameConfig)
local FlameFeel = require(ReplicatedStorage.Source.Shared.FlameFeel)
local FlameEmitters = require(script.Parent.Parent.Parent.Components.FlameEmitters)

local New, Children, Computed, Value, OnEvent =
	Fusion.New, Fusion.Children, Fusion.Computed, Fusion.Value, Fusion.OnEvent

local STEP_NAME = "Flamethrowers"
local LOOP_FADE = 0.15 -- seconds the roar takes to come and go

local Tuning = TableUtil.Copy(FlameConfig, true) :: any
local Try = { Fire = false } -- keep your own firing, on your screen only
local DebugDraw = { Aim = false }

type Flame = {
	Fire: FlameEmitters.FlameEmitters,
	Trove: any,
	Firing: boolean,
	Held: boolean,
	Roar: any,
	Hiss: any,
	Shown: number, -- the heat its nozzle is coloured for
}

local FlamethrowerController = Knit.CreateController({ Name = "FlamethrowerController" })

function FlamethrowerController:KnitInit()
	self._trove = Trove.new()
	self._flames = {} :: { [Tool]: Flame }
	self._shake = nil :: any
	self._widened = 0 -- degrees your view is wider now than it would be
	self._ui = { Held = Value(false), Edge = Value(0), Input = Value(UserInputService.PreferredInput) }
end

function FlamethrowerController:_add(tool: Instance)
	if not tool:IsA("Tool") or self._flames[tool] then
		return
	end
	local trove = Trove.new()
	self._flames[tool] = {
		Fire = trove:Add(FlameEmitters.new(Tuning)),
		Trove = trove,
		Firing = false,
		Held = false,
		Roar = nil,
		Hiss = nil,
		Shown = 0,
	}
end

function FlamethrowerController:_remove(tool: Instance)
	local flame = self._flames[tool :: Tool]
	if flame then
		self._flames[tool :: Tool] = nil
		self:_sound(flame, nil, false, false)
		flame.Trove:Destroy()
	end
end

-- The hiss of the pilot flame while it is in a hand, the roar while it fires, and a whoosh and a puff at its ends.
function FlamethrowerController:_sound(flame: Flame, handle: BasePart?, held: boolean, firing: boolean)
	local audio = self._audio
	if held ~= flame.Held then
		flame.Held = held
		if flame.Hiss then
			flame.Hiss:Stop(LOOP_FADE)
		end
		flame.Hiss = if held and handle then audio:Loop("Flame.Pilot", handle) else nil
	end
	if firing ~= flame.Firing then
		flame.Firing = firing
		if handle then
			audio:Play(if firing then "Flame.Ignite" else "Flame.Stop", handle)
		end
		if flame.Roar then
			flame.Roar:Stop(LOOP_FADE)
		end
		flame.Roar = if firing and handle then audio:Loop("Flame.Loop", handle) else nil
	end
end

local function tintAt(tints: { FlameConfig.Tint }, at: number): Color3
	for k = 2, #tints do
		local from, to = tints[k - 1], tints[k]
		if at <= to.At then
			return from.Color:Lerp(to.Color, (at - from.At) / (to.At - from.At))
		end
	end
	return tints[#tints].Color
end

-- A hot nozzle glows, on your screen only. (HeldView copies it to the tool you see in your own hand.)
function FlamethrowerController:_heat(tool: Tool, flame: Flame)
	local heat = flame.Fire.State.Heat
	if heat == flame.Shown then
		return
	end
	flame.Shown = heat
	for _, name in Tuning.HotParts do
		local part = tool:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			part.Color = tintAt(Tuning.HotColors, heat)
			part.Material = if heat > 0 then Enum.Material.Neon else Enum.Material.Plastic
		end
	end
end

-- Makes your view this many degrees wider than whatever else decides how wide it is.
function FlamethrowerController:_widen(degrees: number)
	local camera = Workspace.CurrentCamera
	if camera and degrees ~= self._widened then
		camera.FieldOfView += degrees - self._widened
		self._widened = degrees
	end
end

-- Your view trembles as long as you fire.
function FlamethrowerController:_rumble(flame: Flame?)
	local firing = flame ~= nil and flame.Firing
	if firing == (self._shake ~= nil) then
		return
	end
	if not (flame and firing) then
		self._shake:StopSustain() -- it unbinds itself when it has faded out
		self._shake = nil
		return
	end
	local state = flame.Fire.State
	local shake = Shake.new()
	shake.Amplitude = 2 -- its noise is half as strong
	shake.Frequency = 1 / math.max(Tuning.ShakeSpeed, 0.1) -- the package's is seconds a time
	shake.FadeInTime = Tuning.BuildTime
	shake.FadeOutTime = Tuning.FadeTime
	shake.Sustain = true
	shake.PositionInfluence = Vector3.zero
	shake.RotationInfluence = Vector3.new(1, 1, 0.5)
	shake:Start()
	shake:BindToRenderStep(
		Shake.NextRenderName(),
		Enum.RenderPriority.Camera.Value + 1,
		function(_: Vector3, turn: Vector3)
			local camera = Workspace.CurrentCamera
			if camera then
				turn *= math.rad(FlameFeel.Shake(Tuning, state))
				camera.CFrame *= CFrame.Angles(turn.X, turn.Y, turn.Z)
			end
		end
	)
	self._shake = shake
end

function FlamethrowerController:_step(dt: number)
	local mine = Players.LocalPlayer.Character
	local own: Flame? = nil
	local now = time()
	for tool, flame in self._flames do
		local character = tool.Parent
		local handle = tool:FindFirstChild("Handle")
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local held = root ~= nil and handle ~= nil and character ~= nil and character:IsDescendantOf(Workspace)
		if not (held and root and handle and handle:IsA("BasePart") and character) then
			self:_sound(flame, nil, false, false)
			flame.Fire:Update(dt, now, false, false, CFrame.identity, CFrame.identity, {}, Vector3.zero)
			self:_heat(tool, flame)
			continue
		end
		local isMine = character == mine
		local firing = root:GetAttribute("Firing") == true or (isMine and Try.Fire)
		local at = handle.CFrame
		local eye, drawn
		if isMine then
			own = flame
			eye, drawn = self._hold:DrawnHandle()
			at = drawn or at
		end
		local nozzle = at * CFrame.new(Tuning.Nozzle)
		if eye then
			nozzle = CFrame.lookAt(nozzle.Position, eye.Position + eye.LookVector * Tuning.AimAt)
		end
		self:_sound(flame, handle, true, firing)
		flame.Fire:Update(dt, now, true, firing, nozzle, at * CFrame.new(Tuning.PilotAt), { character }, root.AssemblyLinearVelocity)
		self:_heat(tool, flame)
		if DebugDraw.Aim then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 60))
			Ceive.Ray:Draw(nozzle.Position, nozzle.Position + nozzle.LookVector * Tuning.AimAt)
			Ceive.Sphere:Draw(nozzle, 0.1, 8, 360)
		end
	end

	self._ui.Held:set(own ~= nil)
	self:_rumble(own)
	if not own then
		self:_widen(0)
		self._ui.Edge:set(0)
		self._hold:SetFeel(CFrame.identity, Vector3.zero)
		return
	end
	local state = own.Fire.State
	local much = FlameFeel.Light(Tuning, state, now)
	local color = Tuning.LightColor
	self:_widen(if state.Bang > 0.001 then Tuning.BangWiden * state.Bang else 0)
	self._ui.Edge:set(math.min(Tuning.Edge * much, 1))
	self._hold:SetFeel(FlameFeel.Nudge(Tuning, state, now), Vector3.new(color.R, color.G, color.B) * much * Tuning.ArmGlow)
end

local function press(down: boolean)
	local context = Players.LocalPlayer:FindFirstChild("GameplayContext")
	local action = context and context:FindFirstChild("FlameAction")
	local binding = action and action:FindFirstChild("Scriptable")
	if binding and binding:IsA("InputBinding") then
		binding:Fire(down)
	end
end

local function isPress(input: InputObject): boolean
	return input.UserInputType == Enum.UserInputType.Touch or input.UserInputType == Enum.UserInputType.MouseButton1
end

-- The edges of your view glow with the fire: one frame for left and right, one for top and bottom.
function FlamethrowerController:_buildEdge()
	local ui = self._ui
	local function glow(turn: number)
		return New("Frame")({
			Size = UDim2.fromScale(1, 1),
			BackgroundColor3 = Tuning.LightColor,
			BackgroundTransparency = Computed(function()
				return 1 - ui.Edge:get()
			end),
			BorderSizePixel = 0,
			[Children] = New("UIGradient")({
				Rotation = turn,
				Transparency = NumberSequence.new({
					NumberSequenceKeypoint.new(0, 0),
					NumberSequenceKeypoint.new(0.3, 1),
					NumberSequenceKeypoint.new(0.7, 1),
					NumberSequenceKeypoint.new(1, 0),
				}),
			}),
		})
	end
	self._trove:Add(New("ScreenGui")({
		Name = "FlameEdge",
		ResetOnSpawn = false,
		DisplayOrder = -9, -- over your arm (HeldView), under everything else
		ScreenInsets = Enum.ScreenInsets.None,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		Enabled = Computed(function()
			return ui.Edge:get() > 0
		end),
		[Children] = { glow(0), glow(90) },
	}))
end

-- Touch has no button to hold down: this is it.
function FlamethrowerController:_buildGui()
	local ui = self._ui
	self._trove:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), function()
		ui.Input:set(UserInputService.PreferredInput)
	end)
	self._trove:Add(New("ScreenGui")({
		Name = "Flamethrower",
		ResetOnSpawn = false,
		DisplayOrder = 5,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		Enabled = Computed(function()
			return ui.Held:get() and ui.Input:get() == Enum.PreferredInput.Touch
		end),
		[Children] = New("TextButton")({
			Name = "FireButton",
			AnchorPoint = Vector2.new(1, 1),
			Position = UDim2.new(1, -160, 1, -60),
			Size = UDim2.fromOffset(80, 80),
			BackgroundColor3 = Color3.fromRGB(20, 20, 24),
			BackgroundTransparency = 0.25,
			TextColor3 = Color3.fromRGB(240, 236, 226),
			Font = Enum.Font.GothamBold,
			TextSize = 18,
			Text = "Fire",
			[OnEvent("InputBegan")] = function(input: InputObject)
				if isPress(input) then
					press(true)
				end
			end,
			[OnEvent("InputEnded")] = function(input: InputObject)
				if isPress(input) then
					press(false)
				end
			end,
			[Children] = {
				New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
				New("UIStroke")({
					Color = Color3.fromRGB(240, 236, 226),
					Transparency = 0.5,
					ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
				}),
			},
		}),
	}))
	-- Put away with a finger still on it: let go, or it fires by itself the next time it is taken out.
	self._trove:Add(Fusion.Observer(ui.Held):onChange(function()
		if not ui.Held:get() then
			press(false)
		end
	end))
end

function FlamethrowerController:_drawPanel()
	local count = 0
	for _, flame in self._flames do
		count += if flame.Held then 1 else 0
	end
	Iris.Text({ string.format("%d in a hand; yours %s", count, if self._ui.Held:get() then "is" else "is not") })
	IrisBind.Checkbox(Try, "Fire", "Keep firing (your screen only)")
	IrisBind.Checkbox(DebugDraw, "Aim", "Where the fire goes (orange)")
	local changed = false
	local function sliders(target: any, list: any)
		for _, e in list do
			changed = IrisBind.Slider(target, e[1], e[1], e[2], e[3], e[4]) or changed
		end
	end
	sliders(Tuning, FlameConfig.Sliders)
	for _, name in FlameConfig.Order do
		IrisBind.Push(name)
		Iris.Tree({ name })
		sliders(Tuning.Layers[name], FlameConfig.LayerSliders)
		Iris.End()
		IrisBind.Pop()
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[FlameConfig]\n" .. FlameFeel.Changes(FlameConfig, Tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(FlameConfig, true) :: any do
			Tuning[key] = value
		end
		changed = true
	end
	if changed then
		for _, flame in self._flames do
			flame.Fire:Apply()
		end
	end
end

function FlamethrowerController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._hold = Knit.GetController("HoldController")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Flamethrower), function(tool)
		self:_add(tool)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Flamethrower), function(tool)
		self:_remove(tool)
	end)
	for _, tool in CollectionService:GetTagged(Tags.Flamethrower) do
		self:_add(tool)
	end
	self:_buildEdge()
	self:_buildGui()
	-- After the arm that holds it (HoldController).
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 4, function(dt: number)
		self:_step(dt)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
		self:_rumble(nil)
		self:_widen(0)
		for tool in self._flames do
			self:_remove(tool)
		end
	end)
	Knit.GetController("DemoController"):On("Fire", press) -- what a demo can ask for (DemoConfig)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Flamethrower", function()
		self:_drawPanel()
	end))
end

return FlamethrowerController
