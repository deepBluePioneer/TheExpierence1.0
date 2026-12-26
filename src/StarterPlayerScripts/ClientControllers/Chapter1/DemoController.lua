--!strict
--[[
	DemoController (client, Studio only): your eyes and feet in a demo
	(DemoService, Shared/DemoConfig). It walks you along the demo's way, keeps
	the view on what the demo is about, whatever the mouse does, says in a small
	caption what is playing, and gives you the camera back when it is over.

	  Eyes   your own camera, turned to it
	  Back   a camera ahead of you that looks back at you and what follows

	  DemoController:On(step, fn)   a feature's own step on this screen:
	                                fn(value), called when a demo comes to it
	  DemoController:Look(right, up)  turns your head so far this frame (radians)

	Keys and mouse for tests, at any time, in a demo or not (Components/DemoPad
	has the words): on this client,
	  Workspace:SetAttribute("DemoKeys", "W 2 & look 90 0 1; E; click 2")
	It is gone again once they are done; "Can't read: ..." if it couldn't. A look
	of theirs takes the view from the demo. In a demo: the step "Keys".

	Debug window (F4) section "Demos": a button for each demo, any room and any
	kind of thing in it by its tag, and a line of keys.

	Patterns: Knit controller, strategy (the views), a registry of steps.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local DemoConfig = require(ReplicatedStorage.Source.Shared.DemoConfig)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local DemoPad = require(script.Parent.Parent.Parent.Components.DemoPad)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local WALK_NAME, VIEW_NAME = "DemoWalk", "DemoView"
local PAD_NAME, TURN_NAME = "DemoPad", "DemoTurn"
local FLAT = Vector3.new(1, 0, 1)
local NEAR = 2 -- studs from a point of the way that count as there
local SWEEPS = 1.5 -- radians a second of eyes that sweep
local LATE = 2 -- seconds without its end that a demo is given up

-- What can be tried live.
local Tuning = {
	Turn = 5, -- how quickly your eyes turn to it
	Ahead = 11, -- "Back": studs the camera is ahead of you
	High = 5.5, -- and over your feet
	Fov = 75, -- its field of view
}
local TUNING = { { "Turn", 0.5, 20, 0.5 }, { "Ahead", 4, 30, 0.5 }, { "High", 1, 20, 0.5 }, { "Fov", 30, 110, 1 } }

local DemoController = Knit.CreateController({ Name = "DemoController" })

function DemoController:KnitInit()
	self._trove = Trove.new()
	self._steps = {} :: { [string]: (any) -> () }
	self._run = nil :: any -- the Trove of the demo that is on
	self._caption = Value("")
	self._low = Value(false) -- the caption
	self._any = { Room = "Atrium", Tag = "", Keys = "W 2 & look 90 0 1" }
	self._pad = nil :: any -- the emulated keys and mouse
end

function DemoController:On(step: string, fn: (any) -> ())
	self._steps[step] = fn
end

-- A feature that plays a demo itself turns your head: radians, this frame.
function DemoController:Look(right: number, up: number)
	if self._pad then
		self._pad:Look(right, up)
	end
end

local function body(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

function DemoController:_do(step: DemoConfig.Step)
	local fn = self._steps[step[2]]
	if fn then
		fn(step[3])
	end
end

-- Where the nearest thing of a tag is now (figure: only one with that attribute Figure).
local function nearest(tag: string, from: Vector3, figure: string?): Vector3?
	local best: Vector3?, least = nil, math.huge
	for _, thing in CollectionService:GetTagged(tag) do
		if figure and thing:GetAttribute("Figure") ~= figure then
			continue
		end
		if thing:IsA("BasePart") and thing:IsDescendantOf(Workspace) and (thing.Position - from).Magnitude < least then
			best, least = thing.Position, (thing.Position - from).Magnitude
		end
	end
	return best
end

---------------------------------------------------------------------------
-- The views
---------------------------------------------------------------------------
type View = { Look: Vector3?, Way: Vector3, Turn: Vector3 }

local Views: { [string]: (Camera, BasePart, View, number) -> () } = {}

-- Only turns your own camera, before it moves: first person stays as it is in the game.
function Views.Eyes(camera: Camera, _root: BasePart, view: View, dt: number)
	local eye = camera.CFrame.Position
	local want = if view.Look then view.Look - eye else view.Way
	if want.Magnitude < 0.1 then
		return
	end
	view.Turn = view.Turn:Lerp(want.Unit, 1 - math.exp(-Tuning.Turn * dt))
	camera.CFrame = CFrame.lookAlong(eye, view.Turn)
end

function Views.Back(camera: Camera, root: BasePart, view: View, dt: number)
	camera.CameraType = Enum.CameraType.Scriptable
	view.Turn = view.Turn:Lerp(view.Way, 1 - math.exp(-Tuning.Turn / 2 * dt))
	local head = root.Position + Vector3.yAxis * 1.5
	local reach = view.Turn * FLAT * Tuning.Ahead + Vector3.yAxis * (Tuning.High - 4.5)
	local params = RaycastParams.new()
	params.FilterDescendantsInstances = { root.Parent :: Instance }
	params.RespectCanCollide = true
	local hit = Workspace:Spherecast(head, 0.6, reach, params)
	local at = head + reach * (if hit then hit.Distance / reach.Magnitude else 1)
	camera.CFrame = CFrame.lookAt(at, head - view.Turn * FLAT * 6)
	camera.Focus = CFrame.new(head)
	camera.FieldOfView = Tuning.Fov
	-- First person hides your body: show it.
	for _, part in (root.Parent :: Instance):GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = 0
		end
	end
end

---------------------------------------------------------------------------
-- A demo
---------------------------------------------------------------------------
function DemoController:_start(demo: DemoConfig.Demo, look: Vector3?, points: { Vector3 })
	if self._run then
		self._run:Destroy()
	end
	self._pad:Release() -- (a script of the last one may still hold the view)
	local run = Trove.new()
	self._run = run
	local camera = Workspace.CurrentCamera :: Camera
	local kind, fov = camera.CameraType, camera.FieldOfView
	run:Add(function()
		self._caption:set("")
		self._pad:Walk(nil)
		if demo.View ~= "Eyes" then
			camera.CameraType, camera.FieldOfView = kind, fov
		end
	end)
	self._caption:set(demo.Title)
	self._low:set(demo.View == "Eyes") -- on your helmet's neck ring, clear of what else is written

	local root = body()
	local first = points[math.min(#points, 2)]
	local way = (if first and root then first - root.Position elseif root then root.CFrame.LookVector else Vector3.zAxis) * FLAT
	way = if way.Magnitude > 0.1 then way.Unit else Vector3.zAxis
	local view: View = { Look = look, Way = way, Turn = if look and root then (look - root.Position).Unit else way }
	local nextPoint, nextStep = 1, 1

	-- After the keys, before the character moves.
	RunService:BindToRenderStep(WALK_NAME, Enum.RenderPriority.Input.Value + 5, function()
		local at: number? = Workspace:GetAttribute("DemoAt")
		root = body()
		if not at or not root then
			return
		end
		local t = Workspace:GetServerTimeNow() - at
		while demo.Steps[nextStep] and demo.Steps[nextStep][1] <= t do
			local step = demo.Steps[nextStep]
			nextStep += 1
			self:_do(step)
			if step[4] then
				self._caption:set(`{demo.Title}: {step[4]}`)
			end
		end
		while points[nextPoint] and ((points[nextPoint] - root.Position) * FLAT).Magnitude < NEAR do
			nextPoint += 1
		end
		local waits = demo.Walk and demo.Walk.After or 0
		if points[nextPoint] then
			view.Way = ((points[nextPoint] - root.Position) * FLAT).Unit
		end
		self._pad:Walk(if points[nextPoint] and t >= waits then view.Way else nil)
		if t > demo.Seconds + LATE then
			self:_stop()
		end
	end)
	-- Your own eyes are turned before the camera moves; another camera takes its place after.
	local when = Enum.RenderPriority.Camera.Value + (if demo.View == "Eyes" then -1 else 1)
	RunService:BindToRenderStep(VIEW_NAME, when, function(dt: number)
		local follow = demo.Look and demo.Look.Follow
		if follow and root then
			local at = nearest(follow, root.Position, demo.Look and demo.Look.Figure)
			view.Look = if at then at + Vector3.yAxis * (demo.Look and demo.Look.Over or 0) else view.Look
		end
		local sweep, at = demo.Look and demo.Look.Sweep, Workspace:GetAttribute("DemoAt")
		if sweep and look and root and at then
			local side = ((look - root.Position) * FLAT).Unit:Cross(Vector3.yAxis)
			view.Look = look + side * sweep * math.sin((Workspace:GetServerTimeNow() - at) * SWEEPS)
		end
		if root and root.Parent and not (demo.View == "Eyes" and self._pad:Turned()) then
			Views[demo.View](camera, root, view, dt)
		end
	end)
	run:Add(function()
		RunService:UnbindFromRenderStep(WALK_NAME)
		RunService:UnbindFromRenderStep(VIEW_NAME)
	end)
	for _, step in demo.Setup do
		self:_do(step)
	end
end

function DemoController:_stop()
	if self._run then
		self._run:Destroy()
		self._run = nil
	end
end

function DemoController:_drawPanel()
	local service = Knit.GetService("DemoService")
	Iris.Text({ tostring(Workspace:GetAttribute("DemoState") or "Pick one") })
	for n, demo in DemoConfig.List do
		Iris.PushId("demo" .. n)
		if Iris.Button({ `{demo.Name}: {demo.Title}` }).clicked() then
			service.Play:Fire(demo.Name)
		end
		Iris.PopId()
	end
	Iris.SeparatorText({ "Any room, and a tag in it" })
	Iris.InputText({ "Room" }, { text = IrisBind.State(self._any, "Room") })
	Iris.InputText({ "Tag" }, { text = IrisBind.State(self._any, "Tag") })
	if Iris.Button({ "Go there" }).clicked() then
		service.Play:Fire(`{self._any.Room}, {self._any.Tag}`)
	end
	Iris.SeparatorText({ "Keys and mouse" })
	Iris.InputText({ "Keys" }, { text = IrisBind.State(self._any, "Keys") })
	if Iris.Button({ "Press them" }).clicked() then
		Workspace:SetAttribute("DemoKeys", self._any.Keys)
	end
	Iris.SeparatorText({ "The view" })
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
end

function DemoController:KnitStart()
	if not RunService:IsStudio() then
		return
	end
	local trove = self._trove
	local pad = trove:Add(DemoPad.new())
	self._pad = pad
	local function press(script: string)
		local _, bad = pad:Play(script)
		Workspace:SetAttribute("DemoKeys", if bad then "Can't read: " .. bad else script)
	end
	self:On("Keys", press)
	local pressed = "" -- what the attribute was when it was last taken
	RunService:BindToRenderStep(PAD_NAME, Enum.RenderPriority.Input.Value + 10, function(dt: number)
		local keys = Workspace:GetAttribute("DemoKeys")
		if typeof(keys) == "string" and keys ~= pressed and string.sub(keys, 1, 10) ~= "Can't read" then
			press(keys)
			keys = Workspace:GetAttribute("DemoKeys")
		elseif typeof(keys) == "string" and keys == pressed and not pad:Playing() then
			keys = nil
			Workspace:SetAttribute("DemoKeys", nil)
			if not self._run then
				pad:Release()
			end
		end
		pressed = if typeof(keys) == "string" then keys else ""
		pad:Step(dt)
	end)
	RunService:BindToRenderStep(TURN_NAME, Enum.RenderPriority.Camera.Value - 2, function()
		pad:Turn(Workspace.CurrentCamera)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(PAD_NAME)
		RunService:UnbindFromRenderStep(TURN_NAME)
	end)
	trove:Connect(Knit.GetService("DemoService").Start, function(text: string, look: Vector3?, points: { Vector3 })
		local demo = DemoConfig.Of(text)
		if demo then
			self:_start(demo, look, points)
		end
	end)
	trove:Connect(Workspace:GetAttributeChangedSignal("DemoState"), function()
		local state = Workspace:GetAttribute("DemoState")
		if state == "Done" or (typeof(state) == "string" and string.sub(state, 1, 6) == "Failed") then
			self:_stop()
		end
	end)
	trove:Add(New("ScreenGui")({
		Name = "DemoCaption",
		ResetOnSpawn = false,
		DisplayOrder = 1500,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = GiltStyle.Label({
			Name = "Caption",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = Computed(function()
				return if self._low:get() then UDim2.new(0.5, 0, 1, -54) else UDim2.new(0.5, 0, 0, 110)
			end),
			Size = UDim2.fromOffset(900, 50),
			FontFace = GiltStyle.Fonts.Title,
			TextSize = 40,
			TextStrokeTransparency = 0.5,
			TextColor3 = GiltStyle.Colors.Parchment,
			Text = self._caption,
		}),
	}))
	trove:Add(Knit.GetController("DebugPanelController"):Register("Demos", function()
		self:_drawPanel()
	end))
end

return DemoController
