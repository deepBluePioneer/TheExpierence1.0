--!strict
--[[
	MascotController (client, visual only)

	Draws the Theater's cast on this screen: a Mascot component on each root the
	museum's Builder left on the stage (Parts tagged Mascot: Museum/Cast), each
	a mechanical figure of Shared/Machines as plain parts. Where it is and what
	it plays is the server's (CastService: the root's CFrame, State, Tape and
	TapeAt), so everyone sees the same moment of it. Past MascotConfig.Far from
	the camera, or out of its view (ViewCull), they are left as they stand.

	Debug window (F4) section "Stage cast": what each of them is doing, a button
	to send all of them into each state, the numbers of what they do
	(MascotConfig.Mind, everyone's), gizmos (which way each goes, what it sees);
	and for your own screen Far, Damage (as if so much of them had burnt, to look
	at), how their shells burn and how they glow, and any tape of theirs, with
	Attack for the attack that goes with it, whatever the server says they do.

	Patterns: Knit controller; component per tagged Part (streams in and out);
	data-driven config (Tuning, a copy of MascotConfig read every frame).
]]

local CollectionService = game:GetService("CollectionService")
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
local MascotConfig = require(ReplicatedStorage.Source.Shared.MascotConfig)
local Mascot = require(script.Parent.Parent.Parent.Components.Mascot)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local MIDDLE = Vector3.new(0, 5.5, 0) -- from a figure's feet to its middle
local RADIUS = 7.5 -- studs round that which hold all of it, wings out (for ViewCull)

local ORDERS = { "Off", "Show", "Patrol", "Hunt", "Return", "Free", "Home", "One" }
local GIZMO = Color3.fromRGB(255, 200, 60)

local Tuning = TableUtil.Copy(MascotConfig, true) :: any
local DebugDraw = { Enabled = false }

local MascotController = Knit.CreateController({ Name = "MascotController" })

function MascotController:KnitInit()
	self._trove = Trove.new()
	self._mascots = {} :: { [Instance]: Mascot.Mascot }
	self._tape = nil :: string? -- a tape picked here, instead of what they do
	self._began = 0 -- the server's time at which that began
	self._attack = nil :: string? -- an attack playing over it, once
	self._attackBegan = 0
end

function MascotController:_add(root: Instance)
	if not self._mascots[root] and root:IsA("BasePart") then
		self._mascots[root] = Mascot.new(root)
	end
end

function MascotController:_remove(root: Instance)
	local mascot = self._mascots[root]
	if mascot then
		self._mascots[root] = nil
		mascot:Destroy()
	end
end

-- nil: what the server says they do.
function MascotController:_play(tape: string?)
	self._tape, self._began = tape, if tape == "show" then 0 else Workspace:GetServerTimeNow()
	self._attack = nil
end

function MascotController:_step()
	if next(self._mascots) == nil then
		return
	end
	ViewCull.Refresh()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local now = Workspace:GetServerTimeNow()
	local all, stepped = 0, 0
	for _, mascot in self._mascots do
		all += 1
		local middle = mascot.At + MIDDLE
		local near = (middle - eye).Magnitude <= Tuning.Far
		if near and not ViewCull.Sees(middle, RADIUS, ViewCull.Tuning.MascotFar) then
			continue -- as it was last drawn, until it is seen again
		end
		stepped += if near then 1 else 0
		local root = mascot.Root
		local own, at = root:GetAttribute("Tape"), root:GetAttribute("TapeAt")
		local tape = self._tape or (if typeof(own) == "string" then own else "")
		local t = now - (if self._tape then self._began elseif typeof(at) == "number" then at else 0)
		local state = root:GetAttribute("State")
		local doing = if self._tape then "Show" elseif typeof(state) == "string" then state else "Off"
		local attack = self._attack
		if attack then
			local clip = mascot.Machine.Clip(attack)
			if clip and now - self._attackBegan < clip.Len then
				tape, t, doing = attack, now - self._attackBegan, "Attack"
			end
		end
		-- Fire takes its shells off for good (FireService's Burn); it plays on.
		local burn = root:GetAttribute("Burn")
		local burnt = math.max(Tuning.Damage, if typeof(burn) == "number" then burn else 0)
		mascot:Step(Tuning, tape, math.max(0, t), near, doing, burnt, root:HasTag(Tags.Alight))
	end
	ViewCull.Count("Stage cast", stepped, all)
	self:_gizmos()
end

function MascotController:_gizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	Ceive.PushProperty("Color3", GIZMO)
	for _, mascot in self._mascots do
		local root = mascot.Root
		local at, look = root.Position + Vector3.yAxis * 5, root.CFrame.LookVector
		for _, side in { -1, 1 } do
			local way = CFrame.Angles(0, math.rad(Tuning.Mind.Wide) * side, 0):VectorToWorldSpace(look)
			Ceive.Ray:Draw(at, at + way * Tuning.Mind.See)
		end
		Ceive.Circle:Draw(CFrame.new(root.Position + Vector3.yAxis * 0.2) * CFrame.Angles(math.rad(90), 0, 0), Tuning.Mind.Strike, 24, 360)
		Ceive.Text:Draw(at + Vector3.yAxis * 7, `{root:GetAttribute("Figure")}: {root:GetAttribute("State")}, {mascot.Playing}`, 14)
	end
end

function MascotController:_drawPanel()
	local machine = nil :: any
	for _, mascot in self._mascots do
		machine = machine or mascot.Machine
		local root = mascot.Root
		Iris.Text({ `{root:GetAttribute("Figure")}: {root:GetAttribute("State") or "not awake yet"}, tape {mascot.Playing}` })
	end
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos: what they see and how far they hit (yellow)")
	Iris.SeparatorText({ "Send all of them (everyone)" })
	for k, name in ORDERS do
		Iris.PushId("order" .. k)
		if Iris.Button({ name }).clicked() then
			self:_play(nil)
			self._service.Command:Fire(name)
		end
		Iris.PopId()
	end
	Iris.SeparatorText({ "What they do (everyone)" })
	if IrisBind.Checkbox(Tuning.Mind, "Auto", "By themselves") then
		self._service.SetTuning:Fire("Auto", Tuning.Mind.Auto)
	end
	for _, e in MascotConfig.MindSliders do
		if IrisBind.Slider(Tuning.Mind, e[1], e[1], e[2], e[3], e[4]) then
			self._service.SetTuning:Fire(e[1], Tuning.Mind[e[1]])
		end
	end
	Iris.SeparatorText({ "Tuning (your screen only)" })
	for _, e in MascotConfig.Sliders do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	IrisBind.Checkbox(Tuning.Skin, "Smooth", "Smooth skins (off: plain parts)")
	for _, group in { { "Burn", MascotConfig.BurnSliders }, { "Glow", MascotConfig.GlowSliders } } :: { { any } } do
		Iris.PushId(group[1])
		Iris.SeparatorText({ group[1] })
		for _, e in group[2] do
			IrisBind.Slider(Tuning[group[1]], e[1], e[1], e[2], e[3], e[4])
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(MascotConfig, true) :: any do
			Tuning[key] = value
		end
		self:_play(nil)
		self._service.SetTuning:Fire("Auto", MascotConfig.Mind.Auto)
		for _, e in MascotConfig.MindSliders do
			self._service.SetTuning:Fire(e[1], (MascotConfig.Mind :: any)[e[1]])
		end
	end
	if not machine then
		return
	end
	Iris.SeparatorText({ "Any tape, on your screen only" })
	if Iris.Button({ "As the server has them" }).clicked() then
		self:_play(nil)
	end
	for k, tape in machine.Behaviours do
		Iris.PushId("tape" .. k)
		if Iris.Button({ tape }).clicked() then
			self:_play(tape)
		end
		Iris.PopId()
	end
	local attack = self._tape and machine.AttackOf[self._tape]
	if attack and Iris.Button({ "Attack (" .. attack .. ")" }).clicked() then
		self._attack, self._attackBegan = attack, Workspace:GetServerTimeNow()
	end
end

function MascotController:KnitStart()
	local trove = self._trove
	self._service = Knit.GetService("CastService")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Mascot), function(root)
		self:_add(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Mascot), function(root)
		self:_remove(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Mascot) do
		self:_add(root)
	end
	trove:Connect(RunService.RenderStepped, function()
		self:_step()
	end)
	trove:Add(function()
		for root in self._mascots do
			self:_remove(root)
		end
	end)
	-- What a demo can ask for (DemoConfig): a tape (nil: what they really do), or the attack that goes with it.
	local demos = Knit.GetController("DemoController")
	demos:On("Cast", function(tape: string?)
		self:_play(tape)
	end)
	demos:On("CastAttack", function(tape: string)
		self:_play(tape)
		for _, mascot in self._mascots do
			self._attack, self._attackBegan = mascot.Machine.AttackOf[tape], Workspace:GetServerTimeNow()
		end
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Stage cast", function()
		self:_drawPanel()
	end))
end

return MascotController
