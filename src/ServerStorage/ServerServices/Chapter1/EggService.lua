--!strict
--[[
	EggService (server): which of the Hatchery's eggs have someone near.

	The museum's Builder makes the eggs (Models tagged Egg) and a box over their
	room (tag EggZone). On a Timer (STEP) this looks for living players in that
	box, grown by how far eggs feel (a ZoneRoot zone, kept out of Workspace), and
	sets each egg's Near attribute by Shared/EggFeel.Near: within Range, or not
	yet Leave further once it was. With nobody in the box it does nothing.

	Clients open the eggs that are Near (EggController). They only open: they do
	nothing to anyone yet.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning(key, value) for
	Range and Leave, from the "Hatchery eggs" section of the debug window.

	Patterns: Knit service; tag handlers (eggs and zones come and go with the
	level); Timer for the periodic look.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)

local STEP = 0.15 -- seconds between looks at who is near
local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor

-- What the debug window may change here, and between what (EggConfig.Sliders).
local TUNABLE: { [string]: { number } } = {}
for _, e in EggConfig.Sliders do
	if e[1] == "Range" or e[1] == "Leave" then
		TUNABLE[e[1]] = { e[2], e[3] }
	end
end

local EggService = Knit.CreateService({
	Name = "EggService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
	},
})

function EggService:KnitInit()
	self.Tuning = { Range = EggConfig.Range, Leave = EggConfig.Leave }
	self._trove = Trove.new()
	self._eggs = {} :: { [Instance]: Vector3 } -- where each stands
	self._zones = {} :: { [Instance]: any } -- EggZone part -> its Zone
	self._near = false -- some egg has someone near
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function EggService:_addEgg(model: Instance)
	local at = model:GetAttribute("At")
	if typeof(at) == "Vector3" then
		self._eggs[model] = at
	end
end

function EggService:_zoneOf(part: BasePart): any
	local grow = Vector3.one * 2 * (self.Tuning.Range + self.Tuning.Leave)
	return Zone.fromRegion(part.CFrame, part.Size + grow) -- (fromRegion keeps it out of Workspace)
end

function EggService:_addZone(part: Instance)
	if part:IsA("BasePart") and not self._zones[part] then
		self._zones[part] = self:_zoneOf(part)
	end
end

function EggService:_removeZone(part: Instance)
	local zone = self._zones[part]
	if zone then
		self._zones[part] = nil
		zone:destroy()
	end
end

-- The root part of every living player in an egg room (HatchlingService asks too).
function EggService:Roots(): { BasePart }
	local roots: { BasePart } = {}
	if next(self._zones) == nil then
		return roots
	end
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			continue
		end
		for _, zone in self._zones do
			if zone:findPoint(root.Position) == true then
				table.insert(roots, root)
				break
			end
		end
	end
	return roots
end

-- Where their feet are.
function EggService:_feet(): { Vector3 }
	local feet: { Vector3 } = {}
	for _, root in self:Roots() do
		table.insert(feet, root.Position - FEET)
	end
	return feet
end

function EggService:_step()
	local feet = self:_feet()
	if #feet == 0 and not self._near then
		return
	end
	local any = false
	for model, at in self._eggs do
		local far = math.huge
		for _, foot in feet do
			far = math.min(far, (foot - at).Magnitude)
		end
		local was = model:GetAttribute("Near") == true
		-- An egg's own Range or Leave attribute comes first (it still needs someone in the box).
		local range, leave = model:GetAttribute("Range"), model:GetAttribute("Leave")
		local settings = self.Tuning
		if typeof(range) == "number" or typeof(leave) == "number" then
			settings = {
				Range = if typeof(range) == "number" then range else settings.Range,
				Leave = if typeof(leave) == "number" then leave else settings.Leave,
			}
		end
		local near = EggFeel.Near(settings, was, far)
		if near ~= was then
			model:SetAttribute("Near", near)
		end
		any = any or near
	end
	self._near = any
end

function EggService:KnitStart()
	local trove = self._trove
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Egg), function(model)
		self:_addEgg(model)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Egg), function(model)
		self._eggs[model] = nil
	end)
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		self:_addEgg(model)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.EggZone), function(part)
		self:_addZone(part)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.EggZone), function(part)
		self:_removeZone(part)
	end)
	for _, part in CollectionService:GetTagged(Tags.EggZone) do
		self:_addZone(part)
	end
	trove:Add(function()
		for part in self._zones do
			self:_removeZone(part)
		end
	end)

	local clock = trove:Add(Timer.new(STEP))
	trove:Connect(clock.Tick, function()
		self:_step()
	end)
	clock:StartNow()

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		local range = if typeof(key) == "string" then TUNABLE[key] else nil
		if not canTune(player) or range == nil then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
			return
		end
		self.Tuning[key :: string] = value
		for part in self._zones do -- the boxes grow with it
			self:_removeZone(part)
			self:_addZone(part)
		end
	end)
end

return EggService
