--!strict
--[[
	HatchlingService (server): where every Hatchling is.

	Some of the Hatchery's eggs hold one (the museum's generator: Museum/Eggs
	marks them, the layout is Museum/Level.Made). This runs Shared/HatchlingMind
	for each, the same maths the level viewer runs: it waits in its egg until the
	egg is open and someone has stood by it, climbs out, follows whoever is
	nearest and darts off when they come close. It does nothing to anyone yet.

	One that is out is an invisible anchored Part tagged Hatchling in
	Workspace.Monsters, which this moves every Heartbeat; clients draw its head
	and legs on it (HatchlingController). Its egg gets the attribute Hatched, and
	stays open. Who is in the room comes from EggService (its zone), looked up on
	a Timer. With nobody there and none on the move it does nothing.

	Dev only (Studio / DebugConfig.AllowedUserIds), from the "Hatchlings" section
	of the debug window: SetTuning(key, value) for any HatchlingConfig slider,
	HatchNow() (the one nearest you climbs out, if fewer than Most are out) and
	PutBack() (all back in their eggs).

	Patterns: Knit service; state machine (HatchlingMind's, one per Hatchling);
	Timer for the periodic look.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local HatchlingConfig = require(ReplicatedStorage.Source.Shared.HatchlingConfig)
local HatchlingMind = require(ReplicatedStorage.Source.Shared.HatchlingMind)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)

local LOOK = 0.15 -- seconds between looks at who is in the room, and at whether the museum is another
local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local SLOW = 0.1 -- seconds a step counts for, at most

-- What the debug window may change, and between what (HatchlingConfig.Sliders).
local TUNABLE: { [string]: { number } } = {}
for _, e in HatchlingConfig.Sliders do
	TUNABLE[e[1]] = { e[2], e[3] }
end

type Kept = {
	state: HatchlingMind.State,
	egg: Instance?, -- its egg's Model
	root: BasePart?, -- once it is out
	phase: string, -- as its root says
}
type Room = { den: HatchlingMind.Den, minds: { Kept } }

local HatchlingService = Knit.CreateService({
	Name = "HatchlingService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		HatchNow = Knit.CreateSignal(), -- (), dev only
		PutBack = Knit.CreateSignal(), -- (), dev only
	},
})

function HatchlingService:KnitInit()
	self.Tuning = TableUtil.Copy(HatchlingConfig, true) :: any
	self._trove = Trove.new()
	self._rooms = {} :: { Room }
	self._layout = nil :: any -- the museum these are of
	self._ready = false -- whether it was built, at the last look
	self._roots = {} :: { BasePart } -- the players in an egg room
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function folder(): Folder
	local existing = Workspace:FindFirstChild("Monsters")
	if existing and existing:IsA("Folder") then
		return existing
	end
	local made = Instance.new("Folder")
	made.Name = "Monsters"
	made.Parent = Workspace
	return made
end

local function place(state: HatchlingMind.State): CFrame
	return CFrame.lookAlong(Vector3.new(state.X, state.Y, state.Z), Vector3.new(math.cos(state.Face), 0, math.sin(state.Face)))
end

-- Everything back as a museum starts: no Hatchling out, no egg left open.
function HatchlingService:_clear()
	for _, room in self._rooms do
		for _, kept in room.minds do
			if kept.root then
				kept.root:Destroy()
			end
			if kept.egg and kept.egg.Parent then
				kept.egg:SetAttribute("Hatched", nil)
			end
		end
	end
	table.clear(self._rooms)
end

-- One in each egg the museum's layout says holds one.
function HatchlingService:_fill()
	self:_clear()
	local L = MuseumLevel.Made
	self._layout = L
	if not (L and L.eggs and Workspace:GetAttribute("LevelReady") == true) then
		return
	end
	-- The eggs' Models, by the tile each stands on (an egg has a tile to itself).
	local T = L.tile
	local models: { [string]: Instance } = {}
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		local at = model:GetAttribute("At")
		if typeof(at) == "Vector3" and model:IsDescendantOf(Workspace) then
			models[math.floor(at.X / T) .. "," .. math.floor(at.Z / T)] = model
		end
	end
	local names: { string }, byRoom: { [string]: { any } } = {}, {}
	for _, egg in L.eggs do
		if not byRoom[egg.room] then
			byRoom[egg.room] = {}
			table.insert(names, egg.room)
		end
		table.insert(byRoom[egg.room], egg)
	end
	for _, name in names do
		local den = HatchlingMind.Den(T, L.floors[name] or {}, byRoom[name])
		local minds: { Kept } = {}
		for _, egg in byRoom[name] do
			if egg.holds then
				table.insert(minds, {
					state = HatchlingMind.New(den, egg),
					egg = models[math.floor(egg.x / T) .. "," .. math.floor(egg.z / T)],
					root = nil,
					phase = "Inside",
				})
			end
		end
		if #minds > 0 then
			table.insert(self._rooms, { den = den, minds = minds })
		end
	end
end

-- It starts out of its egg: its root, for clients to draw it on.
function HatchlingService:_hatch(kept: Kept)
	local state = kept.state
	local egg = state.Egg
	local root = Instance.new("Part")
	root.Name = "Hatchling"
	root.Anchored = true
	root.CanCollide, root.CanQuery, root.CanTouch = false, false, false
	root.Transparency = 1
	root.CastShadow = false
	root.Size = Vector3.one * self.Tuning.Head
	root.CFrame = place(state)
	root:SetAttribute("Phase", state.Phase)
	root:SetAttribute("Egg", Vector3.new(egg.x, egg.y, egg.z))
	root:SetAttribute("EggSize", egg.size)
	root:SetAttribute("EggHigh", egg.high)
	CollectionService:AddTag(root, Tags.Hatchling)
	root.Parent = folder()
	kept.root, kept.phase = root, state.Phase
	if kept.egg and kept.egg.Parent then
		kept.egg:SetAttribute("Hatched", true)
	end
end

function HatchlingService:_step(dt: number)
	if #self._rooms == 0 then
		return
	end
	local people: { any } = {}
	for _, root in self._roots do
		if root.Parent then
			local feet = root.Position - FEET
			table.insert(people, { x = feet.X, y = feet.Y, z = feet.Z })
		end
	end
	for _, room in self._rooms do
		for _, kept in room.minds do
			local state = kept.state
			-- In its egg with the egg shut and nobody about: nothing to do.
			if state.Phase == "Inside" and #people == 0 and EggFeel.Asleep(state.Feel) then
				continue
			end
			local x, y, z, face = state.X, state.Y, state.Z, state.Face
			if HatchlingMind.Step(self.Tuning, self._eggTuning, room.den, state, people, dt) == "Hatch" then
				self:_hatch(kept)
			end
			local root = kept.root
			if not root then
				continue
			end
			if state.X ~= x or state.Y ~= y or state.Z ~= z or state.Face ~= face then
				root.CFrame = place(state)
			end
			if kept.phase ~= state.Phase then
				kept.phase = state.Phase
				root:SetAttribute("Phase", state.Phase)
			end
		end
	end
end

function HatchlingService:KnitStart()
	local trove = self._trove
	local eggs = Knit.GetService("EggService")
	-- The eggs' numbers as the server has them: Range and Leave may be tuned live (EggService).
	self._eggTuning = setmetatable({}, {
		__index = function(_, key)
			local tuned = eggs.Tuning[key]
			return if tuned ~= nil then tuned else (EggConfig :: any)[key]
		end,
	})

	local clock = trove:Add(Timer.new(LOOK))
	trove:Connect(clock.Tick, function()
		self._roots = eggs:Roots()
		-- Another museum, or this one only now ready: start over.
		local ready = Workspace:GetAttribute("LevelReady") == true
		if MuseumLevel.Made ~= self._layout or ready ~= self._ready then
			self._ready = ready
			self:_fill()
		end
	end)
	clock:StartNow()
	trove:Connect(RunService.Heartbeat, function(dt: number)
		self:_step(math.min(dt, SLOW))
	end)
	trove:Add(function()
		self:_clear()
	end)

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
	end)
	trove:Connect(self.Client.HatchNow, function(player: Player)
		local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
		if not (canTune(player) and root and root:IsA("BasePart")) then
			return
		end
		local best: Kept?, least, home: Room? = nil, math.huge, nil
		for _, room in self._rooms do
			if HatchlingMind.Out(room.den) >= self.Tuning.Most then
				continue
			end
			for _, kept in room.minds do
				local egg = kept.state.Egg
				local far = (Vector3.new(egg.x, egg.y, egg.z) - root.Position).Magnitude
				if kept.state.Phase == "Inside" and far < least then
					best, least, home = kept, far, room
				end
			end
		end
		if best and home then
			best.state.Phase, best.state.Clock, best.state.Stood = "Hatching", 0, 0
			self:_hatch(best)
		end
	end)
	trove:Connect(self.Client.PutBack, function(player: Player)
		if canTune(player) then
			self:_fill()
		end
	end)
end

return HatchlingService
