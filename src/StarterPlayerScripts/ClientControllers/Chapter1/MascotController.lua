--!strict
--[[
	MascotController (client, visual only)

	Draws the Theater's cast on this screen: a Mascot component on each root the
	museum's Builder left on the stage (Parts tagged Mascot: Museum/Cast), each
	a mechanical figure of Shared/Machines as plain parts, playing its show tape
	by the server's clock (so everyone sees the same moment of it; the same
	maths the level viewer and the teardown page run). They only perform: they
	stay on their marks and do nothing to anyone. Past MascotConfig.Far from the
	camera, or out of its view (ViewCull), they are left as they stand.

	Debug window (F4) section "Stage cast": Far and Damage (each step knocks
	more of their shells off, to look at), and a button for every tape of
	theirs, with Attack for the attack that goes with the one playing (it plays
	once and they go back to what they were doing). Tapes picked here are your
	own screen only.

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
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local MascotConfig = require(ReplicatedStorage.Source.Shared.MascotConfig)
local Mascot = require(script.Parent.Parent.Parent.Components.Mascot)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local MIDDLE = Vector3.new(0, 5.5, 0) -- from a figure's feet to its middle
local RADIUS = 7.5 -- studs round that which hold all of it, wings out (for ViewCull)

local Tuning = TableUtil.Copy(MascotConfig, true) :: any

local MascotController = Knit.CreateController({ Name = "MascotController" })

function MascotController:KnitInit()
	self._trove = Trove.new()
	self._mascots = {} :: { [Instance]: Mascot.Mascot }
	self._tape = MascotConfig.Tape -- what they play
	self._began = 0 -- the server's time at which that began (0: the show, which everyone sees alike)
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

function MascotController:_play(tape: string)
	self._tape, self._began = tape, if tape == MascotConfig.Tape then 0 else Workspace:GetServerTimeNow()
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
	local damage = math.floor(Tuning.Damage)
	local all, stepped = 0, 0
	for _, mascot in self._mascots do
		all += 1
		local middle = mascot.At + MIDDLE
		local near = (middle - eye).Magnitude <= Tuning.Far
		if near and not ViewCull.Sees(middle, RADIUS, ViewCull.Tuning.MascotFar) then
			continue -- as it was last drawn, until it is seen again
		end
		stepped += if near then 1 else 0
		local tape, t = self._tape, now - self._began
		local attack = self._attack
		if attack then
			local clip = mascot.Machine.Clip(attack)
			if clip and now - self._attackBegan < clip.Len then
				tape, t = attack, now - self._attackBegan
			end
		end
		mascot:Step(tape, math.max(0, t), damage, near)
	end
	ViewCull.Count("Stage cast", stepped, all)
end

function MascotController:_drawPanel()
	local count, machine = 0, nil :: any
	for _, mascot in self._mascots do
		count += 1
		machine = machine or mascot.Machine
	end
	Iris.Text({ string.format("%d here, playing %s", count, self._attack or self._tape) })
	Iris.SeparatorText({ "Tuning (your screen only)" })
	for _, e in MascotConfig.Sliders do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(MascotConfig, true) :: any do
			Tuning[key] = value
		end
		self:_play(MascotConfig.Tape)
	end
	if not machine then
		return
	end
	Iris.SeparatorText({ "Tape" })
	for k, tape in machine.Behaviours do
		Iris.PushId("tape" .. k)
		if Iris.Button({ tape }).clicked() then
			self:_play(tape)
		end
		Iris.PopId()
	end
	local attack = machine.AttackOf[self._tape]
	if attack and Iris.Button({ "Attack (" .. attack .. ")" }).clicked() then
		self._attack, self._attackBegan = attack, Workspace:GetServerTimeNow()
	end
end

function MascotController:KnitStart()
	local trove = self._trove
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
	trove:Add(Knit.GetController("DebugPanelController"):Register("Stage cast", function()
		self:_drawPanel()
	end))
end

return MascotController
