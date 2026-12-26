--!strict
--[[
	HatchlingService (server): the Hatchery's eggs and the swarm that comes out
	of them.

	Someone comes near an egg and it bursts; its spiders hunt whoever is nearest
	through the whole museum, over floors, walls and ceilings. What they do is
	Shared/SwarmMind over Museum/CrawlMap, the same as the level viewer runs.
	This gives it the players (where they are, whether they hide, the fire they
	make), the doors that are shut, and time. They take no health: fire kills
	them and a shut door stops them. Those on a face spin a web over it, until
	they are shaken off or you are stuck in it for a while (Shared/WebStruggle).

	What clients are told:
	  the swarm     Shared/SwarmWire's packets over the unreliable signal Swarm, ten times a second, to everyone
	                within SendRange of a spider. No instance is made for one. Every packet says all there is to say
	                of a spider, so whoever joins late needs nothing more
	  a web         attributes on the Player whose face it is on: WebShare (0..1), WebOn (spiders on it), WebAsk and
	                WebHits (which shake is asked for, and how many are done), WebWrapped (stuck in it). None: no web.
	                Their client tells of each shake (Shake); too many a second don't count
	  an egg        attribute Hatch on its Model: the server's time as it began to burst. It stays open

	Workspace attributes, once a second, for the debug window and tests: SwarmAlive; SwarmStep and SwarmWorst
	(milliseconds a frame spent on the swarm, on average and at worst); SwarmSent (kilobytes sent in that second to
	whoever was sent the most).

	The CrawlMap is made when the museum stands (spread over frames). With no
	eggs, or before that, nothing is done.

	Dev only (Studio / DebugConfig.AllowedUserIds), from the debug window's
	"Hatchlings" and "Hatchery eggs" sections: SetTuning(key, value) for the
	sliders of HatchlingConfig and EggConfig, Burst(all) (the nearest egg, or all
	of them), Kill() (the nearest spider), Clear() (every spider is gone) and
	PutBack() (every egg is whole again).

	Patterns: Knit service; state machine (SwarmMind's); Timer for the periodic looks.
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
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)
local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local HatchlingConfig = require(ReplicatedStorage.Source.Shared.HatchlingConfig)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local SwarmMind = require(ReplicatedStorage.Source.Shared.SwarmMind)
local SwarmWire = require(ReplicatedStorage.Source.Shared.SwarmWire)
local CrawlMap = require(ServerStorage.Source.Museum.CrawlMap)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)
local MuseumWays = require(ServerStorage.Source.Museum.MuseumWays)

local LOOK = 0.15 -- seconds between looks at the doors, and at whether the museum is another
local FEET = Vector3.new(0, 3, 0) -- from the middle of a character down to the floor
local SLOW = 0.1 -- seconds a frame counts for, at most
local WEB = { "WebShare", "WebOn", "WebAsk", "WebHits", "WebWrapped" }
local EYE = Vector3.new(0, 1.5, 0) -- from the middle of a character to its eyes

-- What the debug window may change, between what, and whose number it is.
local TUNABLE: { [string]: { any } } = {}
for whose, config in { Swarm = HatchlingConfig :: any, Eggs = EggConfig :: any } do
	for _, e in config.Sliders do
		if e[1] ~= "Damage" then -- each screen's own
			TUNABLE[e[1]] = { e[2], e[3], whose }
		end
	end
end

local HatchlingService = Knit.CreateService({
	Name = "HatchlingService",
	Client = {
		Swarm = Knit.CreateUnreliableSignal(), -- (packet): SwarmWire's
		Shake = Knit.CreateSignal(), -- (ask): my head went from one end of the bar to the other
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		Burst = Knit.CreateSignal(), -- (all: boolean), dev only
		Kill = Knit.CreateSignal(), -- (), dev only
		Clear = Knit.CreateSignal(), -- (), dev only
		PutBack = Knit.CreateSignal(), -- (), dev only
	},
})

function HatchlingService:KnitInit()
	self.Tuning = { Swarm = TableUtil.Copy(HatchlingConfig, true) :: any, Eggs = TableUtil.Copy(EggConfig, true) :: any }
	self._trove = Trove.new()
	self._layout = nil :: any -- the museum this swarm is of
	self._ready = false -- whether it was built, at the last look
	self._making = nil :: any -- the promise of its CrawlMap
	self._map = nil :: any
	self._swarm = nil :: SwarmMind.Swarm?
	self._models = {} :: { [number]: Instance } -- the eggs' Models, by the tile each stands on
	self._beat, self._sinceBeat = 0, 0
	self._sent = {} :: { [Player]: number } -- bytes, this second
	self._spent, self._worst, self._frames = 0, 0, 0
end

---------------------------------------------------------------------------
-- The museum
---------------------------------------------------------------------------
-- All eggs whole, no spider anywhere.
function HatchlingService:_fill()
	for _, model in self._models do
		if model.Parent then
			model:SetAttribute("Hatch", nil)
		end
	end
	table.clear(self._models)
	self._swarm = nil
	self:_tellWebs()
	local L, map = self._layout, self._map
	if not (L and map) then
		return
	end
	local T = L.tile
	for _, model in CollectionService:GetTagged(Tags.Egg) do
		local at = model:GetAttribute("At")
		if typeof(at) == "Vector3" and model:IsDescendantOf(Workspace) then
			self._models[at.X // T * 4096 + at.Z // T] = model
		end
	end
	self._swarm = SwarmMind.New(CrawlMap, map, L.eggs, L.seed or 1)
	self:_doors()
end

-- Another museum, or this one only now ready: makes its CrawlMap, then its swarm.
function HatchlingService:_look()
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
	self._map = nil
	self:_fill()
	if not (L and ready and L.eggs and #L.eggs > 0) then
		return
	end
	self._making = MuseumWays.Of(L)
		:andThen(function(map)
			self._making = nil
			self._map = map
			self:_fill()
		end)
		:catch(warn)
end

-- Which openings are shut (DoorService keeps DoorClosed on their markers).
function HatchlingService:_doors()
	local swarm = self._swarm
	if not swarm then
		return
	end
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		local k = marker:GetAttribute("Opening")
		if typeof(k) == "number" then
			swarm.Closed[k] = if marker:GetAttribute("DoorClosed") == true then true else nil :: any
		end
	end
end

---------------------------------------------------------------------------
-- The players
---------------------------------------------------------------------------
function HatchlingService:_people(): { any }
	local people = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (character and root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			continue
		end
		local feet, head = root.Position - FEET, character:FindFirstChild("Head")
		local fire = self._fire
		local _, way = fire:EyesOf(player, root)
		local face = if head and head:IsA("BasePart") then head.Position else root.Position + EYE
		table.insert(people, {
			id = player.UserId,
			x = feet.X,
			y = feet.Y,
			z = feet.Z,
			hx = face.X,
			hy = face.Y,
			hz = face.Z,
			lx = way.X,
			ly = way.Y,
			lz = way.Z,
			hidden = HidingSpots.StateOf(root) ~= "",
			fire = fire:FireOf(player, root),
		})
	end
	return people
end

-- From where somebody sees the museum: their body, or whoever they watch once they are out (LivesService).
local function placeOf(player: Player): Vector3?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") then
		return root.Position
	end
	local focus = player.ReplicationFocus
	return if focus and focus:IsA("BasePart") then focus.Position else nil
end

---------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------
function HatchlingService:_send(swarm: SwarmMind.Swarm)
	self._beat += 1
	if #swarm.Spiders == 0 then
		return
	end
	local range = self.Tuning.Swarm.SendRange
	for _, player in Players:GetPlayers() do
		local at = placeOf(player)
		if not at then
			continue
		end
		for _, packet in SwarmWire.For(swarm.Clock, swarm.Spiders, at.X, at.Y, at.Z, range, self._beat) do
			self.Client.Swarm:Fire(player, packet)
			self._sent[player] = (self._sent[player] or 0) + buffer.len(packet)
		end
	end
end

-- Everybody's web, for the clients: their own to shake off, the others' to see.
function HatchlingService:_tellWebs()
	local swarm: SwarmMind.Swarm? = self._swarm
	for _, player in Players:GetPlayers() do
		local web = if swarm then SwarmMind.Web(swarm, player.UserId) else nil
		local there = web ~= nil and (web.Web > 0 or web.On > 0)
		local function tell(name: string, value: any)
			if player:GetAttribute(name) ~= value then
				player:SetAttribute(name, value)
			end
		end
		if web and there then
			tell("WebAsk", web.Ask)
			tell("WebHits", web.Hits)
			tell("WebOn", web.On)
			tell("WebWrapped", web.Phase == "Wrapped")
			tell("WebShare", math.floor(web.Web * 100 + 0.5) / 100)
		else
			for _, name in WEB do
				tell(name, nil)
			end
		end
	end
end

-- Stuck: as the monster's pull out of a hiding spot leaves you (Simulation/Hiding lets go again).
function HatchlingService:_wrap(id: number)
	local player = Players:GetPlayerByUserId(id)
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid then
		HidingSpots.Stun(root, humanoid, time() + self.Tuning.Swarm.WrapFor)
	end
end

function HatchlingService:_step(dt: number)
	local swarm: SwarmMind.Swarm? = self._swarm
	if not swarm then
		return
	end
	local from = os.clock()
	SwarmMind.Step(swarm, self.Tuning.Swarm, self.Tuning.Eggs, self:_people(), dt)
	for _, event in swarm.Events do
		if event[1] == "Burst" then
			local egg = swarm.Nests[event[5]].Egg
			local model = self._models[egg.x // self._layout.tile * 4096 + egg.z // self._layout.tile]
			if model and model.Parent then
				model:SetAttribute("Hatch", Workspace:GetServerTimeNow())
			end
		elseif event[1] == "Wrapped" then
			self:_wrap(event[5])
		end
	end
	self._sinceBeat += dt
	if self._sinceBeat >= SwarmWire.Beat then
		self:_tellWebs()
		self._sinceBeat %= SwarmWire.Beat
		self:_send(swarm)
	end
	local spent = (os.clock() - from) * 1000
	self._spent += spent
	self._worst = math.max(self._worst, spent)
	self._frames += 1
end

-- What it costs, for the debug window and tests.
function HatchlingService:_report()
	local most = 0
	for _, bytes in self._sent do
		most = math.max(most, bytes)
	end
	table.clear(self._sent)
	local swarm: SwarmMind.Swarm? = self._swarm
	Workspace:SetAttribute("SwarmAlive", if swarm then swarm.Alive else 0)
	Workspace:SetAttribute("SwarmStep", math.round(self._spent / math.max(1, self._frames) * 100) / 100)
	Workspace:SetAttribute("SwarmWorst", math.round(self._worst * 100) / 100)
	Workspace:SetAttribute("SwarmSent", math.round(most / 100) / 10)
	self._spent, self._worst, self._frames = 0, 0, 0
end

---------------------------------------------------------------------------
-- Dev tools
---------------------------------------------------------------------------
-- The one of `list` nearest a player; at(one): where it is, nil to leave it out.
local function nearestTo<T>(player: Player, list: { T }, at: (T) -> Vector3?): T?
	local from = placeOf(player)
	if not from then
		return nil
	end
	local best: T?, least = nil, math.huge
	for _, one in list do
		local where = at(one)
		local far = if where then (where - from).Magnitude else math.huge
		if far < least then
			best, least = one, far
		end
	end
	return best
end

function HatchlingService:_burst(player: Player, all: boolean)
	local swarm: SwarmMind.Swarm? = self._swarm
	if not swarm then
		return
	end
	local shut = {}
	for _, nest in swarm.Nests do
		if nest.Feel.Phase == "Asleep" or nest.Feel.Phase == "Waiting" then
			table.insert(shut, nest)
		end
	end
	if not all then
		shut = { nearestTo(player, shut, function(nest: SwarmMind.Nest): Vector3?
			return Vector3.new(nest.Egg.x, nest.Egg.y, nest.Egg.z)
		end) }
	end
	for _, nest in shut do
		SwarmMind.Burst(swarm, nest)
		local egg = nest.Egg
		local model = self._models[egg.x // self._layout.tile * 4096 + egg.z // self._layout.tile]
		if model then -- (the swarm's events are cleared before the next step)
			model:SetAttribute("Hatch", Workspace:GetServerTimeNow())
		end
	end
end

function HatchlingService:KnitStart()
	self._fire = Knit.GetService("FireService")
	local trove = self._trove
	local clock = trove:Add(Timer.new(LOOK))
	trove:Connect(clock.Tick, function()
		self:_look()
	end)
	clock:StartNow()
	local second = trove:Add(Timer.new(1))
	trove:Connect(second.Tick, function()
		self:_report()
	end)
	second:Start()
	trove:Connect(RunService.Heartbeat, function(dt: number)
		self:_step(math.min(dt, SLOW))
	end)
	trove:Connect(Players.PlayerRemoving, function(player: Player)
		self._sent[player] = nil
	end)

	-- What a demo can ask for (DemoConfig).
	local demos = Knit.GetService("DemoService")
	demos:On("EggsWhole", function()
		self:_fill()
	end)
	demos:On("EggsBurst", function(player: Player, all: any)
		self:_burst(player, all == true)
	end)

	trove:Connect(self.Client.Shake, function(player: Player, ask: unknown)
		local swarm: SwarmMind.Swarm? = self._swarm
		if swarm and typeof(ask) == "number" then
			SwarmMind.Shake(swarm, self.Tuning.Swarm, player.UserId, ask)
		end
	end)

	-- Dev tools: validate everything, the client may send anything.
	local allowed = DevAccess.Allowed
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		local range = if typeof(key) == "string" then TUNABLE[key] else nil
		if not allowed(player) or range == nil then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
			return
		end
		self.Tuning[range[3]][key :: string] = value
	end)
	trove:Connect(self.Client.Burst, function(player: Player, all: unknown)
		if allowed(player) then
			self:_burst(player, all == true)
		end
	end)
	trove:Connect(self.Client.Kill, function(player: Player)
		local swarm: SwarmMind.Swarm? = self._swarm
		if not allowed(player) or not swarm then
			return
		end
		local spider = nearestTo(player, swarm.Spiders, function(s: SwarmMind.Spider): Vector3?
			return if s.Phase == "Dead" then nil else Vector3.new(s.X, s.Y, s.Z)
		end)
		if spider then
			SwarmMind.Kill(swarm, self.Tuning.Swarm, spider)
		end
	end)
	trove:Connect(self.Client.Clear, function(player: Player)
		if allowed(player) and self._swarm then
			SwarmMind.Clear(self._swarm)
		end
	end)
	trove:Connect(self.Client.PutBack, function(player: Player)
		if allowed(player) then
			self:_fill()
		end
	end)
end

return HatchlingService
