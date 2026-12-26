--!strict
--[[
	CastService (server): the Theater's cast, alive. What each of them does is
	Shared/CastMind over Museum/WalkMap, the same as the level viewer runs: off,
	performing, patrolling the museum, attacking. This gives it the players
	(where they are, whether they hide), the doors that are shut, who of them is
	on fire (FireService) and the time of the night; and moves their roots (Parts
	tagged Mascot, which the museum's Builder left on the stage), which every
	client draws the figures on (MascotController).

	On a root:
	  CFrame              its feet, facing the way it does
	  attribute State     one of CastMind.States
	  attribute Tape      what its machine plays ("": switched off)
	  attribute TapeAt    the server's time at which that began

	An attack takes MascotConfig.Mind.Hurts of a player's health and throws them
	back; dying is LivesService's.

	By themselves they set off only while the night is on (FlowState "Play").

	Dev only (Studio / DebugConfig.AllowedUserIds), from the debug window's
	"Stage cast" section: SetTuning(key, value) for MascotConfig.MindSliders,
	Command(name): a state all of them go into until told otherwise, "Free" (by
	themselves again), "Home" (back on the stage at once) or "One" (as if the
	night were well on: one sets off now).

	Patterns: Knit service; state machine (CastMind's); Timer for the looks at the doors.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local CastMind = require(ReplicatedStorage.Source.Shared.CastMind)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local MascotConfig = require(ReplicatedStorage.Source.Shared.MascotConfig)
local CrawlMap = require(ServerStorage.Source.Museum.CrawlMap)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)
local MuseumWays = require(ServerStorage.Source.Museum.MuseumWays)
local WalkMap = require(ServerStorage.Source.Museum.WalkMap)

local LOOK = 0.25 -- seconds between looks at the doors, and at whether the museum is another
local BEAT = 1 / 20 -- seconds between two steps of theirs (clients smooth it)
local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local EYE = Vector3.new(0, 1.5, 0)
local SLOW = 0.15 -- seconds a step counts for, at most

local CastService = Knit.CreateService({
	Name = "CastService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		Command = Knit.CreateSignal(), -- (name), dev only
	},
})

function CastService:KnitInit()
	self.Tuning = TableUtil.Copy(MascotConfig.Mind, true) :: any
	self._trove = Trove.new()
	self._layout = nil :: any
	self._ready = false
	self._making = nil :: any
	self._map = nil :: any
	self._walk = nil :: any
	self._cast = nil :: CastMind.Cast?
	self._roots = {} :: { BasePart } -- by their place in the cast
	self._orders = {} :: { [string]: string } -- figure -> what it was told, before there was a cast
	self._since = 0
end

---------------------------------------------------------------------------
-- The museum
---------------------------------------------------------------------------
-- All of them on their marks, off.
function CastService:_home()
	self._cast = nil
	local L, map, walk = self._layout, self._map, self._walk
	if not (L and map and walk) then
		return
	end
	local cast = CastMind.New(CrawlMap, WalkMap, map, walk, L.cast, L.seed or 1)
	table.clear(self._roots)
	local all = CollectionService:GetTagged(Tags.Mascot)
	for n, c in L.cast do
		for _, root in all do
			if root:IsA("BasePart") and root:GetAttribute("Cast") == n and root:IsDescendantOf(Workspace) then
				self._roots[n] = root
			end
		end
		assert(self._roots[n], "no root for the cast's " .. c.figure)
	end
	self._cast = cast
	self:_doors()
	self:_place()
end

function CastService:_look()
	local L, ready = MuseumLevel.Made, Workspace:GetAttribute("LevelReady") == true
	if L == self._layout and ready == self._ready then
		self:_doors()
		return
	end
	self._layout, self._ready = L, ready
	if self._making then
		self._making:cancel()
		self._making = nil
	end
	self._map, self._walk = nil, nil
	self:_home()
	if not (L and ready and L.cast and #L.cast > 0) then
		return
	end
	self._making = MuseumWays.Of(L)
		:andThen(function(map)
			self._making = nil
			self._map, self._walk = map, WalkMap.Of(L, CrawlMap, map)
			self:_home()
		end)
		:catch(warn)
end

function CastService:_doors()
	local cast = self._cast
	if not cast then
		return
	end
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		local k = marker:GetAttribute("Opening")
		if typeof(k) == "number" then
			cast.Closed[k] = if marker:GetAttribute("DoorClosed") == true then true else nil :: any
		end
	end
end

---------------------------------------------------------------------------
-- Every step
---------------------------------------------------------------------------
type Person = { id: number, x: number, y: number, z: number, hx: number, hy: number, hz: number, hidden: boolean, Root: BasePart, Humanoid: Humanoid }

local function people(): { Person }
	local list = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if character and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			local feet, face = root.Position - FEET, root.Position + EYE
			table.insert(list, {
				id = player.UserId,
				x = feet.X,
				y = feet.Y,
				z = feet.Z,
				hx = face.X,
				hy = face.Y,
				hz = face.Z,
				hidden = HidingSpots.StateOf(root) ~= "",
				Root = root,
				Humanoid = humanoid,
			})
		end
	end
	return list
end

-- What has changed of them, for the clients.
function CastService:_place()
	local cast: CastMind.Cast? = self._cast
	if not cast then
		return
	end
	for n, m in cast.Members do
		local root = self._roots[n]
		if not root.Parent then
			continue
		end
		local at = Vector3.new(m.X, m.Y, m.Z)
		local way = Vector3.new(math.cos(m.Face), 0, math.sin(m.Face))
		if (root.Position - at).Magnitude > 0.005 or root.CFrame.LookVector:Dot(way) < 0.99999 then
			root.CFrame = CFrame.lookAlong(at, way)
		end
		if root:GetAttribute("State") ~= m.State then
			root:SetAttribute("State", m.State)
			root:SetAttribute("TapeAt", if m.State == "Show" then 0 else Workspace:GetServerTimeNow()) -- (the show: they all play the same moment of it)
		end
		if root:GetAttribute("Tape") ~= m.Tape then
			root:SetAttribute("Tape", m.Tape)
		end
	end
end

function CastService:_step(dt: number)
	local cast: CastMind.Cast? = self._cast
	if not cast then
		return
	end
	for n, m in cast.Members do
		m.Alight = self._roots[n]:HasTag(Tags.Alight)
	end
	local crew = people()
	CastMind.Step(cast, self.Tuning, crew, dt, Workspace:GetAttribute("FlowState") == "Play")
	for _, event in cast.Events do
		if event[1] ~= "Struck" then
			continue
		end
		local m = event[2]
		for _, person in crew do
			if person.id == event[3] and person.Humanoid.Health > 0 then
				local away = Vector3.new(person.x - m.X, 0, person.z - m.Z)
				away = if away.Magnitude > 0.1 then away.Unit else Vector3.new(math.cos(m.Face), 0, math.sin(m.Face))
				person.Root.AssemblyLinearVelocity += (away + Vector3.yAxis * 0.3) * self.Tuning.Knock
				person.Humanoid:TakeDamage(self.Tuning.Hurts)
			end
		end
	end
	self:_place()
end

---------------------------------------------------------------------------
-- Dev tools and demos
---------------------------------------------------------------------------
-- figure: "" for all of them. state: one of CastMind.States; "Free": by itself again.
function CastService:Order(figure: string, state: string)
	local cast: CastMind.Cast? = self._cast
	if not cast then
		return
	end
	for _, m in cast.Members do
		if figure == "" or m.Name == figure then
			CastMind.Order(cast, m, if state == "Free" then nil else state)
		end
	end
end

local ORDERS = { Off = true, Show = true, Patrol = true, Search = true, Hunt = true, Return = true, Free = true }

function CastService:_command(name: string)
	local cast: CastMind.Cast? = self._cast
	if ORDERS[name] then
		self:Order("", name)
	elseif name == "Home" then
		self:_home()
	elseif name == "One" and cast then
		cast.Woken, cast.Night, cast.NextOut = true, math.max(cast.Night, self.Tuning.Grace + 1), 0
		for _, m in cast.Members do
			m.Since += self.Tuning.ShowFor
		end
	end
end

function CastService:KnitStart()
	local trove = self._trove
	local clock = trove:Add(Timer.new(LOOK))
	trove:Connect(clock.Tick, function()
		self:_look()
	end)
	clock:StartNow()
	trove:Connect(RunService.Heartbeat, function(dt: number)
		self._since += dt
		if self._since >= BEAT then
			self:_step(math.min(self._since, SLOW))
			self._since = 0
		end
	end)

	-- What a demo can ask for (DemoConfig): "CastHome", and "CastOrder" with "Dodo Hunt" or "Hunt" (all of them).
	local demos = Knit.GetService("DemoService")
	demos:On("CastHome", function()
		self:_home()
	end)
	demos:On("CastOrder", function(_player: Player, text: any)
		local words = string.split(tostring(text), " ")
		self:Order(if words[2] then words[1] else "", words[2] or words[1])
	end)

	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not DevAccess.Allowed(player) then
			return
		end
		if key == "Auto" and typeof(value) == "boolean" then
			self.Tuning.Auto = value
		elseif typeof(value) == "number" and value == value then
			for _, e in MascotConfig.MindSliders do
				if e[1] == key and value >= e[2] and value <= e[3] then
					self.Tuning[key] = value
				end
			end
		end
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if DevAccess.Allowed(player) and typeof(name) == "string" then
			self:_command(name)
		end
	end)
end

return CastService
