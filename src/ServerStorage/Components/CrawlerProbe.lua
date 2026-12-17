--!strict
--[[
	CrawlerProbe (server)

	The tentacle ball feeling around. While it's idle, prowling or waiting at
	a closed door it may stop and send one limb snaking through the level:

	  Plan     thin pathfinding routes (ProbeAgentRadius) to a few random spots
	           ProbeMinLength..ProbeMaxLength away; the longest wins, floated ProbeHeight up
	  Rise     the limb lifts and sways (ProbeRiseTime)
	  Snake    the tip travels the route at ProbeSpeed
	  Hold     hovers at the end (ProbeHoldTime)
	  Retract  slides back the way it came (ProbeRetractSpeed; ProbeAbortSpeed
	           when it found someone or the brain wants to do something else)

	The ball stays still the whole time. The tip is a sensor: a player within
	ProbeSenseRadius of it, with nothing in between, is "seen" (bb.LastSeen),
	so the brain goes after them and the limb snaps back.

	Published: Probe (phase), ProbeStart (server time the tip sets off),
	ProbeSpeed, ProbeLength, ProbeRetractStart / From / Speed on the ball; the
	route on a "ProbeRoute" child (Point1..N, Count, RouteId = ProbeStart).
	Clients work out the tip from these with ProbeRoute.TipDistance, as here.
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)
local ProbeRoute = require(ReplicatedStorage.Source.Shared.ProbeRoute)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local CrawlerHide = require(script.Parent.CrawlerHide)

local CrawlerProbe = {}
CrawlerProbe.__index = CrawlerProbe

local MAX_ROUTE_POINTS = 24
local SENSE_INTERVAL = 0.1
local PLAN_TIMEOUT = 3 -- seconds before a slow route request is given up
local PLAN_TRIES = 6 -- random spots tried per probe

export type Phase = "None" | "Plan" | "Rise" | "Snake" | "Hold" | "Retract"

export type Context = {
	Position: Vector3,
	Blackboard: { [string]: any },
	RayParams: RaycastParams,
	Allowed: boolean, -- the brain is idling / prowling / waiting and can't see anyone
}

type Publish = (name: string, value: any) -> ()

type ProbeData = {
	Ball: BasePart,
	Radius: number,
	Phase: Phase,
	Route: { Vector3 },
	Tip: Vector3?,
	Found: Vector3?,
	_cumulative: { number },
	_timing: ProbeRoute.Timing,
	_tuning: { [string]: any },
	_publish: Publish,
	_publishRoute: Publish,
	_trove: any,
	_rng: Random,
	_nextCheck: number,
	_readyAt: number,
	_phaseEnd: number,
	_nextSense: number,
	_routePoints: number,
	_rolled: { [Instance]: number }, -- cabinet hider -> the probe that already tried to find them
}

export type CrawlerProbe = typeof(setmetatable({} :: ProbeData, CrawlerProbe))

function CrawlerProbe.new(ball: BasePart, radius: number, tuning: { [string]: any }, publish: Publish, publishRoute: Publish): CrawlerProbe
	local self: ProbeData = {
		Ball = ball,
		Radius = radius,
		Phase = "None",
		Route = {},
		Tip = nil,
		Found = nil,
		_cumulative = {},
		_timing = { Phase = "", Start = 0, Speed = 1, Length = 0, RetractStart = 0, RetractFrom = 0, RetractSpeed = 1 },
		_tuning = tuning,
		_publish = publish,
		_publishRoute = publishRoute,
		_trove = Trove.new(),
		_rng = Random.new(),
		_nextCheck = 0,
		_readyAt = 0,
		_phaseEnd = 0,
		_nextSense = 0,
		_routePoints = 0,
		_rolled = {},
	}
	return setmetatable(self, CrawlerProbe)
end

function CrawlerProbe.IsActive(self: CrawlerProbe): boolean
	return self.Phase ~= "None"
end

function CrawlerProbe._setPhase(self: CrawlerProbe, phase: Phase, ends: number)
	self.Phase = phase
	self._phaseEnd = ends
	local published = if phase == "None" or phase == "Plan" then "" else phase
	self._timing.Phase = published
	self._publish("Probe", published)
end

function CrawlerProbe._finish(self: CrawlerProbe, now: number, cooldown: number)
	self._trove:Clean()
	self.Tip = nil
	self._readyAt = now + cooldown
	self:_setPhase("None", 0)
end

-- A random spot to feel toward; pathfinding decides the way.
function CrawlerProbe._pickSpot(self: CrawlerProbe, from: Vector3): Vector3
	local t = self._tuning
	local angle = self._rng:NextNumber(0, math.pi * 2)
	-- Routes wind, so aim a bit short of the length (Simplify trims anything over).
	local distance = self._rng:NextNumber(t.ProbeMinLength, t.ProbeMaxLength) * 0.75
	return from + Vector3.new(math.cos(angle) * distance, -self.Radius, math.sin(angle) * distance)
end

function CrawlerProbe._plan(self: CrawlerProbe, now: number, from: Vector3)
	local t = self._tuning
	local goals = {}
	for i = 1, PLAN_TRIES do
		goals[i] = self:_pickSpot(from)
	end
	self:_setPhase("Plan", now + PLAN_TIMEOUT)
	local agentRadius = t.ProbeAgentRadius
	local wanted = t.ProbeMaxLength * 0.6
	local start = from - Vector3.new(0, self.Radius, 0)
	-- Random spots often sit in walls or outside the level: try a few and keep
	-- the longest route (stop early once one is long enough).
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local best: { PathWaypoint }? = nil
		local bestLength = 0
		for _, goal in goals do
			local path = PathfindingService:CreatePath({
				AgentRadius = agentRadius,
				AgentHeight = 2,
				AgentCanJump = false,
				WaypointSpacing = 3,
			})
			local ok = pcall(function()
				path:ComputeAsync(start, goal)
			end)
			if ok and path.Status == Enum.PathStatus.Success then
				local waypoints = path:GetWaypoints()
				local length = 0
				for i = 2, #waypoints do
					length += (waypoints[i].Position - waypoints[i - 1].Position).Magnitude
				end
				if length > bestLength then
					best, bestLength = waypoints, length
				end
				if length >= wanted then
					break
				end
			end
		end
		if best then
			resolve(best)
		else
			reject("no route")
		end
	end)
		:andThen(function(waypoints: { PathWaypoint })
			if self.Phase ~= "Plan" then
				return
			end
			self:_begin(Workspace:GetServerTimeNow(), from, waypoints)
		end)
		:catch(function()
			if self.Phase == "Plan" then
				self:_finish(Workspace:GetServerTimeNow(), t.ProbeCooldown * 0.3)
			end
		end))
end

-- A route came back: publish it and lift the limb.
function CrawlerProbe._begin(self: CrawlerProbe, now: number, from: Vector3, waypoints: { PathWaypoint })
	local t = self._tuning
	local lift = Vector3.new(0, t.ProbeHeight, 0)
	local points = { from }
	for i = 2, #waypoints do
		table.insert(points, waypoints[i].Position + lift)
	end
	local route = ProbeRoute.Simplify(points, MAX_ROUTE_POINTS, t.ProbeMaxLength)
	local cumulative = ProbeRoute.Measure(route)
	local length = cumulative[#cumulative] or 0
	if length < t.ProbeMinLength then
		self:_finish(now, t.ProbeCooldown * 0.3)
		return
	end
	self.Route = route
	self._cumulative = cumulative

	local start = now + t.ProbeRiseTime
	for i, point in route do
		self._publishRoute("Point" .. i, point)
	end
	for i = #route + 1, self._routePoints do
		self._publishRoute("Point" .. i, nil)
	end
	self._routePoints = #route
	self._publishRoute("Count", #route)
	self._publishRoute("RouteId", start)

	local timing = self._timing
	timing.Start = start
	timing.Speed = math.max(t.ProbeSpeed, 0.1)
	timing.Length = length
	self._publish("ProbeSpeed", timing.Speed)
	self._publish("ProbeLength", length)
	self._publish("ProbeStart", start)
	self:_setPhase("Rise", start)
end

-- Slide back from wherever the tip is now.
function CrawlerProbe._retract(self: CrawlerProbe, now: number, speed: number)
	local timing = self._timing
	local from = ProbeRoute.TipDistance(timing, now)
	timing.RetractStart = now
	timing.RetractFrom = from
	timing.RetractSpeed = math.max(speed, 0.1)
	self._publish("ProbeRetractFrom", from)
	self._publish("ProbeRetractSpeed", timing.RetractSpeed)
	self._publish("ProbeRetractStart", now)
	self:_setPhase("Retract", now + from / timing.RetractSpeed)
end

-- Stops probing (the brain wants something else): snaps back, or just stops if nothing is out yet.
function CrawlerProbe.Abort(self: CrawlerProbe, now: number)
	if self.Phase == "None" then
		return
	elseif self.Phase == "Plan" or self.Phase == "Rise" then
		self:_finish(now, self._tuning.ProbeCooldown * 0.5)
	elseif self.Phase ~= "Retract" then
		self:_retract(now, self._tuning.ProbeAbortSpeed)
	end
end

-- The tip feels for players: ones in the open it can see; under a table it
-- finds them; a cabinet only maybe (ProbeFindsCabinetChance, once per probe),
-- and then it wants to pry that cabinet open.
function CrawlerProbe._sense(self: CrawlerProbe, tip: Vector3, ctx: Context): Vector3?
	local t = self._tuning
	local radius = t.ProbeSenseRadius
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		if root == nil or not root:IsA("BasePart") then
			continue
		end
		local offset = root.Position - tip
		if offset.Magnitude > radius then
			continue
		end
		local id, kind = HidingSpots.StateOf(root)
		if id == "" then
			if Workspace:Raycast(tip, offset, ctx.RayParams) == nil then
				return root.Position
			end
		elseif kind == "Crawlspace" then
			return root.Position
		elseif self._rolled[root] ~= self._timing.Start then
			self._rolled[root] = self._timing.Start
			local spot = HidingSpots.ById(id)
			if spot and self._rng:NextNumber() < t.ProbeFindsCabinetChance then
				local bb = ctx.Blackboard
				bb.HideSuspect = CrawlerHide.Suspect(spot, self.Radius, bb.Now or time(), t.HideSuspectTime)
				bb.HidePryStart = nil
				return spot.Position
			end
		end
	end
	return nil
end

function CrawlerProbe.Step(self: CrawlerProbe, now: number, ctx: Context)
	local t = self._tuning
	if not t.ProbeEnabled then
		self:Abort(now)
	end

	if self.Phase == "None" then
		if not t.ProbeEnabled or not ctx.Allowed or now < self._readyAt or now < self._nextCheck then
			return
		end
		self._nextCheck = now + t.ProbeCheckInterval
		if self._rng:NextNumber() <= t.ProbeChance then
			self:_plan(now, ctx.Position)
		end
		return
	end

	if not ctx.Allowed and self.Phase ~= "Retract" then
		self:Abort(now)
		if self.Phase == "None" then
			return
		end
	end

	-- Where the tip is, and what it feels.
	if self.Phase == "Snake" or self.Phase == "Hold" or self.Phase == "Retract" then
		local tip = ProbeRoute.PointAt(self.Route, self._cumulative, ProbeRoute.TipDistance(self._timing, now))
		self.Tip = tip
		if self.Phase ~= "Retract" and now >= self._nextSense then
			self._nextSense = now + SENSE_INTERVAL
			local found = self:_sense(tip, ctx)
			if found then
				local bb = ctx.Blackboard
				self.Found = found
				bb.LastSeen = found
				bb.LastSeenTime = bb.Now or time()
				bb.LastSeenVelocity = Vector3.zero
				self:_retract(now, t.ProbeAbortSpeed)
				return
			end
		end
	end

	if now < self._phaseEnd then
		return
	end
	if self.Phase == "Plan" then
		self:_finish(now, t.ProbeCooldown * 0.3) -- the route never came
	elseif self.Phase == "Rise" then
		self:_setPhase("Snake", now + (self._timing.Length - ProbeRoute.TipDistance(self._timing, now)) / self._timing.Speed)
	elseif self.Phase == "Snake" then
		self:_setPhase("Hold", now + t.ProbeHoldTime)
	elseif self.Phase == "Hold" then
		self:_retract(now, t.ProbeRetractSpeed)
	elseif self.Phase == "Retract" then
		self:_finish(now, t.ProbeCooldown)
	end
end

function CrawlerProbe.Destroy(self: CrawlerProbe)
	self._trove:Destroy()
end

return CrawlerProbe
