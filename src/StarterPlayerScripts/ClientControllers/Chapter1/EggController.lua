--!strict
--[[
	EggController (client, visual only)

	Opens the Hatchery's eggs (Models tagged Egg, built by the museum's Builder
	from Shared/EggModel) on this screen: an Egg component each. Someone comes
	near one, the server says it bursts (attribute Hatch, HatchlingService): it
	shivers, its four petals fly open, and it lets out its spiders
	(HatchlingController). It stays open and dark (its tapes, played by
	Shared/EggFeel: the same maths the level viewer runs).

	The brightest light the room, Lights of them at most. Their sound comes from
	each egg (SoundConfig Egg.Burst; silent until picked).

	Debug window (F4) section "Hatchery eggs": every slider of EggConfig, live
	(Range and Wave go to the server, the rest is your own screen; Damage knocks
	parts off every egg, to look at), gizmos, Burst the nearest, Burst all, All
	whole again, and Print changes for the numbers to copy into EggConfig.
	Workspace attribute EggDebug = true switches the gizmos on without the window.

	Patterns: Knit controller; component per tagged Model (streams in and out);
	data-driven config (Tuning, a copy of EggConfig read every frame).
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
local Egg = require(script.Parent.Parent.Parent.Components.Egg)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local EGG_MIDDLE = Vector3.new(0, 1.5, 0) -- from an egg's foot to its middle
local EGG_RADIUS = 4 -- studs round its middle that hold all of it, flaps open (for ViewCull)

local DRESS = 3 -- eggs that get their smooth shell in one frame, at most

local function brighter(a: Egg.Egg, b: Egg.Egg): boolean
	return a.Lit > b.Lit
end
local SERVER = { Range = true, Wave = true } -- the sliders HatchlingService uses

local Tuning = TableUtil.Copy(EggConfig, true) :: any
local DebugDraw = { Enabled = false, Range = true, State = true }
local GIZMO_GROUPS = {
	{ "Range", "How near they burst, round each player (green)" },
	{ "State", "Eggs: bursting (yellow), empty (orange)" },
}

local EggController = Knit.CreateController({ Name = "EggController" })

function EggController:KnitInit()
	self._trove = Trove.new()
	self._eggs = {} :: { [Instance]: Egg.Egg }
	self._lit = {} :: { [Egg.Egg]: boolean } -- the ones that light the room now
	self._wasLit = {} :: { [Egg.Egg]: boolean } -- last frame's (the two swap)
	self._glowing = {} :: { Egg.Egg }
end

function EggController:_add(model: Instance)
	if self._eggs[model] or not model:IsA("Model") then
		return
	end
	self._eggs[model] = Egg.new(model, Tuning)
end

function EggController:_remove(model: Instance)
	local egg = self._eggs[model]
	if egg then
		self._eggs[model] = nil
		egg:Destroy()
	end
end

function EggController:_step()
	if next(self._eggs) == nil then
		return
	end
	ViewCull.Refresh()
	local far = ViewCull.Tuning.EggFar
	local glowing = self._glowing
	table.clear(glowing)
	local all, stepped, dressed = 0, 0, 0
	for _, egg in self._eggs do
		all += 1
		if dressed < DRESS and egg:Dress() then
			dressed += 1
		end
		-- Only an egg that has burst is asked about: a whole one does nothing anyway.
		local seen = not egg.Hatch or ViewCull.Sees(egg.At + EGG_MIDDLE, EGG_RADIUS, far)
		if seen then
			stepped += 1
		end
		if egg:Step(seen) and egg.Glow then
			self._audio:Play("Egg.Burst", egg.Glow)
		end
		if egg.Lit > 0.02 then
			table.insert(glowing, egg)
		end
	end
	ViewCull.Count("Eggs", stepped, all)
	-- The brightest light the room.
	local most = math.floor(Tuning.Lights)
	if #glowing > most then
		table.sort(glowing, brighter)
	end
	local before, lit = self._lit, self._wasLit
	self._lit, self._wasLit = lit, before -- swap, so no table is made each frame
	table.clear(lit)
	for n = 1, math.min(#glowing, most) do
		local egg = glowing[n]
		egg:Light(true)
		lit[egg] = true
	end
	for egg in before do
		if not lit[egg] then
			egg:Light(false)
		end
	end
end

function EggController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	if DebugDraw.Range then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 255, 110))
		for _, player in Players:GetPlayers() do
			local root = player.Character and player.Character.PrimaryPart
			if root then
				Ceive.Sphere:Draw(CFrame.new(root.Position - FEET), Tuning.Range, 16, 360)
			end
		end
	end
	if DebugDraw.State then
		for _, egg in self._eggs do
			if egg.Hatch then
				local empty = egg.State.Phase == "Empty"
				Ceive.PushProperty("Color3", if empty then Color3.fromRGB(255, 140, 40) else Color3.fromRGB(255, 225, 60))
				Ceive.Ray:Draw(egg.At, egg.At + Vector3.yAxis * 5)
			end
		end
	end
end

function EggController:_drawPanel()
	local count, burst = 0, 0
	for _, egg in self._eggs do
		count += 1
		burst += if egg.Hatch then 1 else 0
	end
	Iris.Text({ string.format("%d eggs here, %d have burst", count, burst) })
	Iris.Text({ "How many and how big: EggConfig, then build the museum again" })
	if Iris.Button({ "Burst the nearest egg" }).clicked() then
		self._service.Burst:Fire(false)
	end
	if Iris.Button({ "Burst all" }).clicked() then
		self._service.Burst:Fire(true)
	end
	if Iris.Button({ "All whole again" }).clicked() then
		self._service.PutBack:Fire()
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning (Range and Wave: server)" })
	IrisBind.Checkbox(Tuning.Skin, "Smooth", "Smooth shells (off: plain plates)")
	for _, e in EggConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) and SERVER[e[1]] then
			self._service.SetTuning:Fire(e[1], Tuning[e[1]])
		end
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[EggConfig]\n" .. EggFeel.Changes(EggConfig, Tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(EggConfig, true) :: any do
			Tuning[key] = value
		end
		for key in SERVER do
			self._service.SetTuning:Fire(key, Tuning[key])
		end
	end
end

function EggController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("HatchlingService")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Egg), function(model)
		self:_add(model)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Egg), function(model)
		self:_remove(model)
	end)
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		self:_add(model)
	end
	trove:Connect(RunService.RenderStepped, function()
		self:_step()
		self:_drawGizmos()
	end)
	trove:Add(function()
		for model in self._eggs do
			self:_remove(model)
		end
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Hatchery eggs", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute EggDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("EggDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("EggDebug"), fromAttribute)
	fromAttribute()
end

return EggController
