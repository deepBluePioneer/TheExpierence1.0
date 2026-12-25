--!strict
--[[
	HatchlingController (client, visual only)

	Draws every Hatchling that is out of its egg (Parts tagged Hatchling, which
	HatchlingService moves) on this screen: a Hatchling component each, with a
	head and six legs that walk by IK over the Hatchery's eggs (Shared/
	HatchlingBody, the same maths the level viewer runs). The eggs its feet
	keep off are the Models tagged Egg that are streamed in.

	Its sounds come from its own body (SoundConfig Hatchling.Hatch,
	Hatchling.Dart, Hatchling.Step; silent until picked).

	Debug window (F4) section "Hatchlings": every slider of HatchlingConfig, live
	(all go to the server too, which uses those for what it does), gizmos, Hatch
	the nearest one, Back in their eggs, and Print changes for the numbers to
	copy into HatchlingConfig. Workspace attribute HatchlingDebug = true
	switches the gizmos on without the window.

	Patterns: Knit controller; component per tagged Part (streams in and out);
	data-driven config (Tuning, a copy of HatchlingConfig read every frame).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local HatchlingConfig = require(ReplicatedStorage.Source.Shared.HatchlingConfig)
local Hatchling = require(script.Parent.Parent.Parent.Components.Hatchling)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local SOUNDS = { Hatching = "Hatchling.Hatch", Dart = "Hatchling.Dart" }
local BODY_RADIUS = 7 -- studs round its middle that hold all of it, legs out (for ViewCull)

local Tuning = TableUtil.Copy(HatchlingConfig, true) :: any
local DebugDraw = { Enabled = false, Feet = true, Ranges = true, Server = false }
local GIZMO_GROUPS = {
	{ "Feet", "Feet: standing yellow, stepping orange" },
	{ "Ranges", "Round each player: follows at (green), darts off within (red)" },
	{ "Server", "Where the server has each (blue), to where it is drawn" },
}

local HatchlingController = Knit.CreateController({ Name = "HatchlingController" })

function HatchlingController:KnitInit()
	self._trove = Trove.new()
	self._hatchlings = {} :: { [Instance]: Hatchling.Hatchling }
	self._eggs = {} :: { [Instance]: { x: number, z: number, solid: number } }
	self._about = {} :: { any } -- the eggs, as a list
	self._stale = false -- the list has to be made again
end

function HatchlingController:_add(root: Instance)
	if not self._hatchlings[root] and root:IsA("BasePart") then
		self._hatchlings[root] = Hatchling.new(root, Tuning)
	end
end

function HatchlingController:_remove(root: Instance)
	local hatchling = self._hatchlings[root]
	if hatchling then
		self._hatchlings[root] = nil
		hatchling:Destroy()
	end
end

function HatchlingController:_addEgg(model: Instance)
	local at, size = model:GetAttribute("At"), model:GetAttribute("Size")
	if typeof(at) == "Vector3" then
		self._eggs[model] = { x = at.X, z = at.Z, solid = (if typeof(size) == "number" then size else 1) * EggConfig.Solid }
		self._stale = true
	end
end

function HatchlingController:_step(dt: number)
	if next(self._hatchlings) == nil then
		return
	end
	if self._stale then
		self._stale = false
		table.clear(self._about)
		for _, egg in self._eggs do
			table.insert(self._about, egg)
		end
	end
	ViewCull.Refresh()
	local far = ViewCull.Tuning.HatchlingFar
	local all, stepped = 0, 0
	for _, hatchling in self._hatchlings do
		local pose = hatchling.Pose
		-- Seen where it is, or where its parts were last put (so none are left standing in view).
		local drawnAt = hatchling.DrawnAt
		local seen = ViewCull.Sees(Vector3.new(pose.X, pose.Y, pose.Z), BODY_RADIUS, far)
			or (drawnAt ~= nil and ViewCull.Sees(drawnAt, BODY_RADIUS))
		all += 1
		stepped += if seen then 1 else 0
		local landed, turned = hatchling:Step(math.min(dt, 0.1), self._about, seen)
		if turned and SOUNDS[turned] then
			self._audio:Play(SOUNDS[turned], hatchling.Root)
		end
		if landed > 0 then
			self._audio:Play("Hatchling.Step", hatchling.Root)
		end
	end
	ViewCull.Count("Hatchlings", stepped, all)
end

function HatchlingController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	if DebugDraw.Feet then
		for _, hatchling in self._hatchlings do
			for _, foot in hatchling.Legs.Feet do
				Ceive.PushProperty("Color3", if foot.T < 0 then Color3.fromRGB(255, 225, 60) else Color3.fromRGB(255, 140, 40))
				Ceive.Sphere:Draw(CFrame.new(foot.X, foot.Y, foot.Z), 0.2, 8, 360)
			end
		end
	end
	if DebugDraw.Ranges and next(self._hatchlings) ~= nil then
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character.PrimaryPart
			if root then
				local feet = CFrame.new(root.Position - FEET)
				Ceive.PushProperty("Color3", Color3.fromRGB(120, 255, 110))
				Ceive.Sphere:Draw(feet, Tuning.Follow, 16, 360)
				Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 70))
				Ceive.Sphere:Draw(feet, Tuning.Scare, 16, 360)
			end
		end
	end
	if DebugDraw.Server then
		Ceive.PushProperty("Color3", Color3.fromRGB(70, 150, 255))
		for _, hatchling in self._hatchlings do
			local pose = hatchling.Pose
			Ceive.Sphere:Draw(hatchling.Root.CFrame, Tuning.Head / 2, 8, 360)
			Ceive.Ray:Draw(hatchling.Root.Position, Vector3.new(pose.X, pose.Y, pose.Z))
		end
	end
end

function HatchlingController:_drawPanel()
	local out, phases = 0, {}
	for _, hatchling in self._hatchlings do
		out += 1
		table.insert(phases, hatchling.Pose.Phase)
	end
	Iris.Text({ string.format("%d out of their eggs here%s", out, if out > 0 then ": " .. table.concat(phases, ", ") else "") })
	Iris.Text({ "Which eggs hold one: HatchlingConfig Share, then build the museum again" })
	if Iris.Button({ "Hatch the nearest one" }).clicked() then
		self._service.HatchNow:Fire()
	end
	if Iris.Button({ "Back in their eggs" }).clicked() then
		self._service.PutBack:Fire()
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning (the server gets every change too)" })
	for _, e in HatchlingConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[HatchlingConfig]\n" .. EggFeel.Changes(HatchlingConfig, Tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(HatchlingConfig, true) :: any do
			Tuning[key] = value
		end
		for _, e in HatchlingConfig.Sliders do
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
end

function HatchlingController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("HatchlingService")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Hatchling), function(root)
		self:_add(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Hatchling), function(root)
		self:_remove(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Hatchling) do
		self:_add(root)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Egg), function(model)
		self:_addEgg(model)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Egg), function(model)
		self._eggs[model] = nil
		self._stale = true
	end)
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		self:_addEgg(model)
	end
	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_step(dt)
		self:_drawGizmos()
	end)
	trove:Add(function()
		for root in self._hatchlings do
			self:_remove(root)
		end
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Hatchlings", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute HatchlingDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("HatchlingDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("HatchlingDebug"), fromAttribute)
	fromAttribute()
end

return HatchlingController
