--!strict
--[[
	BurnController (client, visual only): what has caught fire, on this screen.
	FireService says what burns (Tags.Alight) and how much of it has gone (Tags
	Scorched, attribute Burn).

	  fires      a BurnFire on every painting, mascot and ball that is alight, and
	             on the nearest spiders the fire has got (HatchlingController
	             calls Spider each frame for those)
	  paintings  its colours turn to char as it burns, then the canvas burns
	             through; what is left is a black frame
	(The cast losing its shells is MascotController's.)

	Debug window (F4) section "Fire": how things catch and burn (the server's),
	how the fires look (your screen only), Douse (everything is out and the cast
	is whole), and gizmos of what a flame has to touch.

	Patterns: Knit controller; object pool (the fires); component state per tagged instance (streams in and out);
	data-driven config (Tuning, a copy of BurnConfig read every frame).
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
local BurnConfig = require(ReplicatedStorage.Source.Shared.BurnConfig)
local BurnFeel = require(ReplicatedStorage.Source.Shared.BurnFeel)
local BurnFire = require(script.Parent.Parent.Parent.Components.BurnFire)

local CATCH_UP = 1.5 -- a second: how fast what is shown follows the server's Burn (it comes in steps)
local GIZMO = Color3.fromRGB(255, 120, 30)

type Fire = BurnFire.BurnFire
type Scorched = {
	Root: BasePart,
	Shown: number,
	Drawn: number, -- the burn its colours are of
	Parts: { [BasePart]: Color3 }, -- the colours it has when whole
}

local Tuning = TableUtil.Copy(BurnConfig, true) :: any
local DebugDraw = { Enabled = false }

local BurnController = Knit.CreateController({ Name = "BurnController", Tuning = Tuning })

function BurnController:KnitInit()
	self._trove = Trove.new()
	self._fires = {} :: { [Instance]: Fire }
	self._spiders = {} :: { [number]: Fire }
	self._wanted = {} :: { [number]: Vector3 } -- this frame's burning spiders
	self._free = {} :: { Fire }
	self._all = {} :: { Fire }
	self._scorched = {} :: { [Instance]: Scorched }
	self._folder = self._trove:Add(Instance.new("Folder"))
	self._folder.Name = "Fires"
	self._folder.Parent = Workspace
end

function BurnController:_light(kind: string): Fire
	local fire = table.remove(self._free) :: Fire?
	if not fire then
		fire = BurnFire.new(Tuning, self._folder)
		table.insert(self._all, fire :: Fire)
	end
	(fire :: Fire):Begin(kind)
	return fire :: Fire
end

function BurnController:_giveBack(fire: Fire)
	fire:Quit()
	table.insert(self._free, fire)
end

-- A dead spider burns here this frame.
function BurnController:Spider(id: number, at: Vector3)
	self._wanted[id] = at
end

local function kindOf(root: Instance): string
	return if root:HasTag(Tags.Mascot) then "Mascot" elseif root:HasTag(Tags.TentacleBall) then "Ball" else "Painting"
end

-- The box a fire on it fills.
local function boxOf(root: BasePart, kind: string): (CFrame, Vector3)
	local fire = Tuning.Fires[kind]
	if kind == "Painting" then
		-- Up the front of the canvas, the way up it is.
		local size = root.Size
		return root.CFrame * CFrame.new(0, 0, -(size.Z + fire.Box.Z) / 2), Vector3.new(size.X * 0.9, size.Y * 0.8, fire.Box.Z)
	end
	local _, yaw = root.CFrame:ToOrientation()
	return CFrame.new(root.Position + Vector3.yAxis * fire.High) * CFrame.Angles(0, if kind == "Ball" then 0 else yaw, 0), fire.Box
end

function BurnController:_drawFires(dt: number, eye: Vector3)
	local fires = self._fires
	for _, root in CollectionService:GetTagged(Tags.Alight) do
		if not fires[root] and root:IsA("BasePart") and root:IsDescendantOf(Workspace) and (root.Position - eye).Magnitude < Tuning.Far then
			fires[root] = self:_light(kindOf(root))
		end
	end
	for root, fire in fires do
		local there = root:IsDescendantOf(Workspace) and ((root :: BasePart).Position - eye).Magnitude < Tuning.Far * 1.1
		if not there or root:GetAttribute("Web") == "Burnt" then
			-- (Its root is under the floor by now: what flies already goes on by itself.)
			fires[root] = nil
			self:_giveBack(fire)
			continue
		end
		local at, size = boxOf(root :: BasePart, fire.Kind)
		fire:Update(dt, at, size, root:HasTag(Tags.Alight))
		if fire.Much <= 0 then
			fires[root] = nil
			self:_giveBack(fire)
		end
	end
	local spiders, wanted = self._spiders, self._wanted
	for id, at in wanted do
		if not spiders[id] then
			spiders[id] = self:_light("Spider")
		end
	end
	local box = Tuning.Fires.Spider
	for id, fire in spiders do
		local at = wanted[id]
		if at then
			fire:Update(dt, CFrame.new(at + Vector3.yAxis * box.High), box.Box, true)
		else
			spiders[id] = nil
			self:_giveBack(fire)
		end
	end
	table.clear(wanted)
end

-- ---------------------------------------------------------------- charred paintings

function BurnController:_addScorched(root: Instance)
	if root:IsA("BasePart") and not root:HasTag(Tags.Mascot) and not self._scorched[root] then
		self._scorched[root] = { Root = root, Shown = 0, Drawn = 0, Parts = {} }
	end
end

function BurnController:_char(one: Scorched)
	local root = one.Root
	local model = root.Parent
	if not model then
		return
	end
	local dark, through = BurnFeel.Look(Tuning, one.Shown)
	local char = Color3.new(Tuning.Char[1], Tuning.Char[2], Tuning.Char[3])
	local gone = root:GetAttribute("Web") == "Burnt"
	for _, part in model:GetDescendants() do
		if not part:IsA("BasePart") or part:HasTag(Tags.PaintingSpot) then
			continue
		end
		local whole = one.Parts[part]
		if not whole then
			whole = part.Color
			one.Parts[part] = whole
		end
		part.Color = whole:Lerp(char, dark)
		if part == root then
			part.Transparency = if gone then 1 else through
			for _, child in part:GetChildren() do
				if child:IsA("Decal") then -- the picture, and the web over it
					child.Color3 = Color3.new(1, 1, 1):Lerp(char, dark)
					child.Transparency = if gone then 1 else through
				end
			end
		end
	end
	one.Drawn = one.Shown
end

function BurnController:_drawScorched(dt: number)
	for _, one in self._scorched do
		local burn = one.Root:GetAttribute("Burn")
		if typeof(burn) ~= "number" then
			continue
		end
		one.Shown = if burn >= 1 then 1 else math.min(burn, one.Shown + dt * CATCH_UP * math.max(burn - one.Shown, 0.02))
		if math.abs(one.Shown - one.Drawn) > 0.004 or (one.Shown >= 1 and one.Drawn < 1) then
			self:_char(one)
		end
	end
end

-- ---------------------------------------------------------------- debug

function BurnController:_gizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	Ceive.PushProperty("Color3", GIZMO)
	for kind, tag in { Mascot = Tags.Mascot, Ball = Tags.TentacleBall } do
		for _, root in CollectionService:GetTagged(tag) do
			if root:IsA("BasePart") and root:IsDescendantOf(Workspace) then
				local at = boxOf(root, kind)
				Ceive.Sphere:Draw(CFrame.new(at.Position), Tuning.Kinds[kind].Radius, 16, 360)
			end
		end
	end
end

function BurnController:_drawPanel()
	local count, spiders = 0, 0
	for _ in self._fires do
		count += 1
	end
	for _ in self._spiders do
		spiders += 1
	end
	Iris.Text({ string.format("%d things and %d spiders burn near you", count, spiders) })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos: what a flame must touch (orange)")
	if Iris.Button({ "Douse" }).clicked() then
		self._service.Command:Fire("Douse")
	end
	for kind, rules in Tuning.Kinds do
		Iris.PushId("kind" .. kind)
		Iris.SeparatorText({ kind .. " (everyone)" })
		for _, e in BurnConfig.KindSliders do
			if IrisBind.Slider(rules, e[1], e[1], e[2], e[3], e[4]) then
				self._service.SetTuning:Fire(kind, e[1], rules[e[1]])
			end
		end
		Iris.PopId()
	end
	Iris.SeparatorText({ "Flee is everyone's, the rest your screen's" })
	for _, e in BurnConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) and e[1] == "Flee" then
			self._service.SetTuning:Fire("", e[1], Tuning[e[1]])
		end
	end
	local changed = false
	for kind, fire in Tuning.Fires do
		Iris.PushId("fire" .. kind)
		Iris.SeparatorText({ "Fire on: " .. kind })
		for _, e in BurnConfig.FireSliders do
			changed = IrisBind.Slider(fire, e[1], e[1], e[2], e[3], e[4]) or changed
		end
		Iris.PopId()
	end
	Knit.GetController("ScorchController"):DrawPanel()
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(BurnConfig, true) :: any do
			Tuning[key] = value
		end
		for kind, rules in BurnConfig.Kinds do
			for key, value in rules :: any do
				self._service.SetTuning:Fire(kind, key, value)
			end
		end
		self._service.SetTuning:Fire("", "Flee", BurnConfig.Flee)
		changed = true
	end
	if changed then
		for _, fire in self._all do
			fire:Apply()
		end
	end
end

function BurnController:KnitStart()
	local trove = self._trove
	self._service = Knit.GetService("FireService")
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Scorched), function(root: Instance)
		self:_addScorched(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Scorched), function(root: Instance)
		self._scorched[root] = nil
	end)
	for _, root in CollectionService:GetTagged(Tags.Scorched) do
		self:_addScorched(root)
	end
	-- After HatchlingController's own step, which says which spiders burn.
	trove:BindToRenderStep("BurnFires", Enum.RenderPriority.Last.Value, function(dt: number)
		local camera = Workspace.CurrentCamera
		self:_drawFires(dt, if camera then camera.CFrame.Position else Vector3.zero)
		self:_drawScorched(dt)
		self:_gizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Fire", function()
		self:_drawPanel()
	end))
end

return BurnController
