--!strict
--[[
	EggController (client, visual only)

	Opens the Hatchery's eggs (Models tagged Egg, built by the museum's Builder
	from Shared/EggModel) on this screen: an Egg component each. The server says
	which have someone near (attribute Near, EggService); such an egg shivers and
	its four flaps open, with a glow inside, and closes once it is left alone
	(Shared/EggFeel, the same maths the level viewer runs). They only open: they
	do nothing to anyone yet.

	The eggs most open light the room, Lights of them at most. Their sounds come
	from each egg (SoundConfig Egg.Stir, Egg.Open, Egg.Close; silent until picked).

	Debug window (F4) section "Hatchery eggs": every slider of EggConfig, live
	(Range and Leave go to the server, the rest is your own screen), gizmos, and
	Print changes for the numbers to copy into EggConfig. Workspace attribute
	EggDebug = true switches the gizmos on without the window.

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

local function brighter(a: Egg.Egg, b: Egg.Egg): boolean
	return a.Lit > b.Lit
end
local SOUNDS = { Wake = "Egg.Stir", Open = "Egg.Open", Close = "Egg.Close" }
local SERVER = { Range = true, Leave = true } -- the sliders EggService uses

local Tuning = TableUtil.Copy(EggConfig, true) :: any
local DebugDraw = { Enabled = false, Range = true, Awake = true, Zone = false }
local GIZMO_GROUPS = {
	{ "Range", "How far eggs feel, round each player (green)" },
	{ "Awake", "Eggs: someone near yellow, still open orange" },
	{ "Zone", "Where the server looks for players (blue)" },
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

function EggController:_step(dt: number)
	if next(self._eggs) == nil then
		return
	end
	local now = time()
	ViewCull.Refresh()
	local far = ViewCull.Tuning.EggFar
	local glowing = self._glowing
	table.clear(glowing)
	local all, stepped = 0, 0
	for _, egg in self._eggs do
		all += 1
		-- Only an egg that is awake is asked about: a sleeping one does nothing anyway.
		local seen = EggFeel.Asleep(egg.State) and not (egg.Near or egg.Hatched) or ViewCull.Sees(egg.At + EGG_MIDDLE, EGG_RADIUS, far)
		if seen then
			stepped += 1
		end
		local turned = egg:Step(dt, now, seen)
		if turned and egg.Glow then
			self._audio:Play(SOUNDS[turned], egg.Glow)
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
	if DebugDraw.Awake then
		for _, egg in self._eggs do
			if egg.Near or not EggFeel.Asleep(egg.State) then
				Ceive.PushProperty("Color3", if egg.Near then Color3.fromRGB(255, 225, 60) else Color3.fromRGB(255, 140, 40))
				Ceive.Ray:Draw(egg.At, egg.At + Vector3.yAxis * 5)
			end
		end
	end
	if DebugDraw.Zone then
		Ceive.PushProperty("Color3", Color3.fromRGB(70, 150, 255))
		local grow = Vector3.one * 2 * (Tuning.Range + Tuning.Leave)
		for _, part in CollectionService:GetTagged(Tags.EggZone) do
			if part:IsA("BasePart") then
				Ceive.Box:Draw(part.CFrame, part.Size + grow, false)
			end
		end
	end
end

function EggController:_drawPanel()
	local count, near, awake = 0, 0, 0
	for _, egg in self._eggs do
		count += 1
		near += if egg.Near then 1 else 0
		awake += if EggFeel.Asleep(egg.State) then 0 else 1
	end
	Iris.Text({ string.format("%d eggs here: %d with someone near, %d awake", count, near, awake) })
	Iris.Text({ "How many and how big: EggConfig, then build the museum again" })
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning (Range and Leave: server)" })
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
	self._service = Knit.GetService("EggService")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Egg), function(model)
		self:_add(model)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Egg), function(model)
		self:_remove(model)
	end)
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		self:_add(model)
	end
	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_step(dt)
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
