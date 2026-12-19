--!strict
--[[
	NavArm (server): the proving-grounds ball's snaking arm (NavCrawlerConfig
	Behavior = "Reach"). The ball stays where it is and, over and over, sends
	one arm out of its centre along a route through the space:

	  Plan     a wandering route: 2..ArmLegs thin paths on the navigation mesh,
	           each turning up to ArmTurn from the last (they wind round
	           pillars and walls, and take PathfindingLinks where shorter), or
	           (ArmClimbChance) a path to a climb route in reach, along it over
	           the wall / across the ceiling, and a leg on beyond. The curve
	           then drifts side to side (ArmMeander) and is pulled toward walls
	           it passes near (ArmHug).
	  Rise     the arm lifts out of the ball and sways (ArmRiseTime)
	  Snake    the tip travels the route, slower into bends, surging on
	           straights, now and then stopping dead (times per point: ArmTiming)
	  Hold     it hovers at the end (ArmHoldTime)
	  Retract  it slides back, fast at first and slowing near the ball, with
	           the odd catch (ArmTiming.TipBack)
	  then a short rest (ArmRest) and the next one

	Hunting: any player in the game turns the arm on the nearest one, wherever
	they are (an arm out snaking/holding bends off toward them; otherwise a new
	one rises). Hunting has no length limit and never loses them: it follows
	until they leave or die.
	  Follow   a path from the ball to the player; every ArmFollowReplan s
	           (when they've moved) it paths on from the head, keeping the arm
	           behind the head where it is, so the body follows the head's
	           trail (a head up a wall or on a ceiling carries on over its
	           climb route first; links are cheap while hunting, ArmHuntClimbCost,
	           so it goes over walls and ceilings readily); the head may double back (turns round and takes another
	           way). With no way on from the head (off a floor, or no path) it
	           turns and backs down its own trail and tries again, and only
	           takes a fresh path from the ball once nearly home, so it never
	           cuts across to a different way through what's between; the head
	           closes in at ArmFollowSpeed to ArmStopShort short of them, or draws
	           back if they come nearer the ball. ArmTip is the head's distance
	           along the route (the client eases to it).
	  Rear     the head is within ArmRearRange of them: the client lifts the end
	           of the arm off the ground like a cobra and stares (ArmTargetId).
	           They move ArmRearLeave away: Follow again.
	  They leave or die: Retract. The arm only snakes about on its own while
	  there's no player to hunt.

	The route hugs the surfaces: the ball's centre, then the path's floor
	points and, where the path uses a link, that climb route's surface points,
	all ArmSurfaceGap out along their surface normals, smoothed into a curve
	(Catmull-Rom) and resampled every ArmSpacing studs. Each point carries its
	surface normal, so the client slithers it side to side across the surface.

	Published the way CrawlerProbe does, so the client's probing limb draws it:
	Probe (phase), ProbeStart, ProbeSpeed, ProbeLength, ProbeRetractStart /
	From / Speed on the ball; the route on a "ProbeRoute" child (Point1..N,
	Count, RouteId), Time1..N (snaking timing). RouteId changes when a hunting
	arm re-paths (same ProbeStart: same arm). ArmFromCenter = true tells the
	client to grow it from the ball's centre instead of a limb's root.
	Hunting adds ArmTip (number) and ArmTargetId (the player's UserId, 0 = none).
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)
local ProbeRoute = require(ReplicatedStorage.Source.Shared.ProbeRoute)
local ArmTiming = require(ReplicatedStorage.Source.Shared.ArmTiming)
local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local ClimbRoutes = require(script.Parent.ClimbRoutes)
local Tags = require(ReplicatedStorage.Source.Tags)

local MAX_ROUTE_POINTS = 90 -- snaking routes
local MAX_HUNT_POINTS = 240 -- hunting routes (uncapped in length: points spread out instead)
local LINK_MATCH_TOLERANCE = 4
local UP = Vector3.yAxis

export type Phase = "None" | "Plan" | "Rise" | "Snake" | "Hold" | "Follow" | "Rear" | "Retract"

local NavArm = {}
NavArm.__index = NavArm

type NavArmData = {
	Ball: BasePart,
	Phase: Phase,
	_trove: any,
	_holder: Configuration,
	_random: Random,
	_timing: ProbeRoute.Timing,
	_phaseEnd: number,
	_readyAt: number,
	_routePoints: number,
	_times: { number },
	_cumulative: { number },
	_points: { Vector3 }, -- the route now
	_normals: { Vector3 },
	_routeLength: number,
	_tip: number, -- hunting: how far along the route the head is
	_target: Player?, -- hunting: who
	_hunting: boolean, -- the arm rising now hunts (Rise -> Follow)
	_pathing: boolean, -- a path to the target is being worked out
	_replanAt: number,
	_goal: Vector3?, -- where the target was for the route now
	_drawBack: boolean, -- no way on from the head: back along the trail and try again
	_seed: number, -- this arm's sideways drift (stable across re-paths)
	_lastStep: number,
	_lastCenter: Vector3?,
	_climbed: { [BasePart]: boolean }, -- climb routes this arm has ridden (each once: no looping)
}

export type NavArm = typeof(setmetatable({} :: NavArmData, NavArm))

function NavArm.new(ball: BasePart): NavArm
	local trove = Trove.new()
	local holder = trove:Add(Instance.new("Configuration"))
	holder.Name = "ProbeRoute"
	holder.Parent = ball
	ball:SetAttribute("ArmFromCenter", true)
	local self: NavArmData = {
		Ball = ball,
		Phase = "None",
		_trove = trove,
		_holder = holder,
		_random = Random.new(),
		_timing = { Phase = "", Start = 0, Speed = 1, Length = 0, RetractStart = 0, RetractFrom = 0, RetractSpeed = 1 },
		_phaseEnd = 0,
		_readyAt = Workspace:GetServerTimeNow() + 1,
		_routePoints = 0,
		_times = {},
		_cumulative = {},
		_points = {},
		_normals = {},
		_routeLength = 0,
		_tip = 0,
		_target = nil,
		_hunting = false,
		_pathing = false,
		_replanAt = 0,
		_goal = nil,
		_drawBack = false,
		_seed = 0,
		_lastStep = Workspace:GetServerTimeNow(),
		_lastCenter = nil,
		_climbed = {},
	}
	return setmetatable(self, NavArm)
end

function NavArm._setPhase(self: NavArm, phase: Phase, ends: number)
	self.Phase = phase
	self._phaseEnd = ends
	local published = if phase == "None" or phase == "Plan" then "" else phase
	self._timing.Phase = published
	self.Ball:SetAttribute("Probe", published)
end

function NavArm._finish(self: NavArm, now: number, rest: number)
	self._readyAt = now + rest
	self._hunting = false
	self._climbed = {}
	self:_setTarget(nil)
	self:_setPhase("None", 0)
end

function NavArm._setTarget(self: NavArm, player: Player?)
	self._target = player
	self._goal = nil
	local id = if player then player.UserId else 0
	if self.Ball:GetAttribute("ArmTargetId") ~= id then
		self.Ball:SetAttribute("ArmTargetId", id)
	end
end

-- A thin path (the arm fits where the ball can't) that may use the climb links.
local function thinPath(from: Vector3, to: Vector3, linkCost: number?): { PathWaypoint }?
	local path = PathfindingService:CreatePath({
		AgentRadius = Config.ArmAgentRadius,
		AgentHeight = 2,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 3,
		Costs = { [Config.LinkLabel] = linkCost or Config.ClimbCost },
	})
	local ok = pcall(function()
		path:ComputeAsync(from, to)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		return nil
	end
	return path:GetWaypoints()
end

type Route = { Points: { Vector3 }, Normals: { Vector3 }, Length: number, Times: { number }? }

-- Path waypoints -> surface points (with normals): floor points as they are,
-- links swapped for their climb route's points.
local function surfacePoints(waypoints: { PathWaypoint }): ({ Vector3 }, { Vector3 })
	local points, normals = {}, {}
	local i = 2 -- waypoint 1 is under the ball
	while i <= #waypoints do
		local a, b = waypoints[i], waypoints[i + 1]
		local route = nil
		if b and (a.Label == Config.LinkLabel or b.Label == Config.LinkLabel) then
			route = ClimbRoutes.Match(a.Position, b.Position, LINK_MATCH_TOLERANCE)
		end
		if route then
			for _, point in route do
				table.insert(points, point.Position)
				table.insert(normals, point.Normal)
			end
			i += 2
		else
			table.insert(points, a.Position)
			table.insert(normals, UP)
			i += 1
		end
	end
	return points, normals
end

-- Catmull-Rom through the points (offset off their surfaces), resampled evenly
-- and cut at `maxLength` (ArmMaxLength unless given). Starts at the ball's centre.
local function smoothRoute(
	center: Vector3,
	points: { Vector3 },
	normals: { Vector3 },
	clearParams: RaycastParams,
	seed: number?,
	maxLength: number?,
	maxPoints: number?
): Route
	local control, controlNormals = { center }, { normals[1] or UP }
	for k, point in points do
		local position = point + normals[k] * Config.ArmSurfaceGap
		if (position - control[#control]).Magnitude > 0.3 then
			table.insert(control, position)
			table.insert(controlNormals, normals[k])
		end
	end
	-- Dense samples along the curve.
	local dense, denseNormals = { control[1] }, { controlNormals[1] }
	for k = 1, #control - 1 do
		local p0 = control[math.max(k - 1, 1)]
		local p1, p2 = control[k], control[k + 1]
		local p3 = control[math.min(k + 2, #control)]
		local steps = math.max(math.ceil((p2 - p1).Magnitude / 0.5), 1)
		for step = 1, steps do
			local t = step / steps
			local t2, t3 = t * t, t * t * t
			local point = 0.5 * ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
			local normal = controlNormals[k]:Lerp(controlNormals[k + 1], t)
			table.insert(dense, point)
			table.insert(denseNormals, if normal.Magnitude > 1e-3 then normal.Unit else UP)
		end
	end
	-- Wander sideways: a slow noise drift, and a pull toward any wall close
	-- beside it, worked out per sample, smoothed, then applied where clear.
	local driftSeed = seed or math.random() * 100
	local shifts = table.create(#dense, 0)
	local sides = table.create(#dense, Vector3.zero)
	local along = 0
	for k = 2, #dense do
		along += (dense[k] - dense[k - 1]).Magnitude
		local normal = denseNormals[k]
		local way = dense[math.min(k + 1, #dense)] - dense[k - 1]
		local side = way:Cross(normal)
		if side.Magnitude < 1e-3 then
			continue
		end
		side = side.Unit
		sides[k] = side
		local drift = math.noise(along * Config.ArmMeanderScale, driftSeed) * 2 * Config.ArmMeander
		local hug, hugWeight = 0, 0
		local best = Config.ArmHugRange
		for _, sign in { 1, -1 } do
			local hit = Workspace:Raycast(dense[k], side * sign * Config.ArmHugRange, clearParams)
			if hit and hit.Distance < best and math.abs(hit.Normal:Dot(normal)) < 0.5 then
				best = hit.Distance
				hug = sign * (hit.Distance - Config.ArmWallGap)
				hugWeight = Config.ArmHug * (1 - hit.Distance / Config.ArmHugRange * 0.5)
			end
		end
		local fade = math.clamp((along - 3) / 4, 0, 1) -- none right out of the ball
		shifts[k] = (hug * hugWeight + drift * (1 - hugWeight)) * fade
	end
	for _ = 1, 3 do -- smooth over ~4 studs so it bends, not steps
		local smoothed = table.clone(shifts)
		for k = 2, #dense - 1 do
			local sum, n = 0, 0
			for j = math.max(2, k - 4), math.min(#dense, k + 4) do
				sum += shifts[j]
				n += 1
			end
			smoothed[k] = sum / n
		end
		shifts = smoothed
	end
	for k = 2, #dense do
		local shift = shifts[k]
		local side = sides[k]
		if math.abs(shift) < 0.05 or side.Magnitude < 0.5 then
			continue
		end
		local direction = side * (if shift > 0 then 1 else -1)
		local distance = math.abs(shift)
		local hit = Workspace:Raycast(dense[k], direction * (distance + Config.ArmWallGap), clearParams)
		if hit then
			distance = math.max(0, hit.Distance - Config.ArmWallGap)
		end
		local moved = dense[k] + direction * distance
		-- Only where there's still a surface under it.
		local normal = denseNormals[k]
		if Workspace:Raycast(moved, -normal * (Config.ArmSurfaceGap + 1.5), clearParams) then
			dense[k] = moved
		end
	end

	-- The curve cuts inside corners (pillar into roof): push any sample that
	-- dips under its surface back out to ArmSurfaceGap.
	for k = 2, #dense do
		local point, normal = dense[k], denseNormals[k]
		local hit = Workspace:Raycast(point + normal * 2, -normal * (2 + Config.ArmSurfaceGap), clearParams)
		if hit then
			local wanted = hit.Position + normal * Config.ArmSurfaceGap
			if (wanted - point):Dot(normal) > 0 then
				dense[k] = wanted
			end
		end
	end

	-- Even spacing, capped in length and count.
	local cumulative = ProbeRoute.Measure(dense)
	local total = math.min(cumulative[#cumulative] or 0, maxLength or Config.ArmMaxLength)
	local spacing = math.max(Config.ArmSpacing, total / ((maxPoints or MAX_ROUTE_POINTS) - 1))
	local out, outNormals = {}, {}
	local index = 1
	local distance = 0
	while true do
		while index < #dense - 1 and cumulative[index + 1] < distance do
			index += 1
		end
		local a, b = cumulative[index], cumulative[math.min(index + 1, #dense)]
		local t = if b > a then math.clamp((distance - a) / (b - a), 0, 1) else 0
		local j = math.min(index + 1, #dense)
		table.insert(out, dense[index]:Lerp(dense[j], t))
		local normal = denseNormals[index]:Lerp(denseNormals[j], t)
		table.insert(outNormals, if normal.Magnitude > 1e-3 then normal.Unit else UP)
		if distance >= total then
			break
		end
		distance = math.min(distance + spacing, total)
	end
	return { Points = out, Normals = outNormals, Length = total }
end

-- When the tip reaches each point: slower into bends (and round onto another
-- surface), surging and slowing on its own, now and then a dead stop.
local function timesFor(points: { Vector3 }, normals: { Vector3 }, random: Random): { number }
	local count = #points
	local cumulative = ProbeRoute.Measure(points)
	local seed = random:NextNumber(0, 100)
	local speeds = table.create(count, Config.ArmSpeed)
	for i = 2, count do
		local before = points[i] - points[math.max(i - 2, 1)]
		local after = points[math.min(i + 2, count)] - points[i]
		local bend = 0
		if before.Magnitude > 1e-3 and after.Magnitude > 1e-3 then
			bend = (1 - before.Unit:Dot(after.Unit)) * 3
		end
		bend += (1 - normals[math.max(i - 1, 1)]:Dot(normals[math.min(i + 1, count)])) * 2
		bend = math.clamp(bend, 0, 1)
		local surge = 1 + Config.ArmSurge * 2 * math.noise(cumulative[i] * 0.04, seed)
		local start = math.clamp(0.4 + cumulative[i] / 6, 0.4, 1) -- eases out of the ball
		speeds[i] = Config.ArmSpeed * (1 + (Config.ArmCornerSlow - 1) * bend) * surge * start
	end
	for _ = 1, 2 do
		local smoothed = table.clone(speeds)
		for i = 2, count do
			local sum, n = 0, 0
			for j = math.max(2, i - 2), math.min(count, i + 2) do
				sum += speeds[j]
				n += 1
			end
			smoothed[i] = sum / n
		end
		speeds = smoothed
	end
	local times = table.create(count, 0)
	local total = cumulative[count] or 0
	for i = 2, count do
		local segment = cumulative[i] - cumulative[i - 1]
		times[i] = times[i - 1] + segment / math.max(speeds[i], 0.5)
		local out = cumulative[i]
		if out > 8 and out < total - 4 and random:NextNumber() < Config.ArmPauseChance * segment then
			times[i] += random:NextNumber(Config.ArmPauseMin, Config.ArmPauseMax)
		end
	end
	return times
end

-- Hits the level only (not the ball, players or the climb routes' marker parts).
function NavArm._rayParams(self: NavArm): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { self.Ball }
	for _, route in CollectionService:GetTagged(Tags.ClimbRoute) do
		table.insert(ignore, route) -- its tiny link-end parts can be queried
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	return params
end

-- Adds wandering legs from `from` (heading `heading` radians, or nil: any way)
-- until `have` reaches `target` or ArmLegs legs are down. Returns the new total.
local function wander(
	random: Random,
	from: Vector3,
	heading: number?,
	legs: number,
	have: number,
	target: number,
	points: { Vector3 },
	normals: { Vector3 }
): number
	local current = from
	local facing = heading or random:NextNumber(0, math.pi * 2)
	for _ = 1, legs do
		local placed = false
		for _ = 1, 4 do
			local angle = facing + math.rad(random:NextNumber(-Config.ArmTurn, Config.ArmTurn))
			local length = random:NextNumber(Config.ArmLegMin, Config.ArmLegMax)
			local goal = current + Vector3.new(math.cos(angle), 0, math.sin(angle)) * length
			local waypoints = thinPath(current, goal)
			if waypoints and #waypoints >= 2 then
				local legPoints, legNormals = surfacePoints(waypoints)
				local legLength = 0
				local last = current
				for k, point in legPoints do
					legLength += (point - last).Magnitude
					last = point
					table.insert(points, point)
					table.insert(normals, legNormals[k])
				end
				local endPoint = waypoints[#waypoints].Position
				local lastWay = endPoint - waypoints[math.max(#waypoints - 1, 1)].Position
				if lastWay.Magnitude > 1e-3 then
					facing = math.atan2(lastWay.Z, lastWay.X)
				end
				current = endPoint
				have += legLength
				placed = true
				break
			end
		end
		if not placed or have >= target then
			break
		end
	end
	return have
end

function NavArm._plan(self: NavArm, now: number, feet: Vector3, center: Vector3)
	self:_setPhase("Plan", now + 4)
	local random = self._random
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local params = self:_rayParams()
		local target = random:NextNumber(Config.ArmMinLength, Config.ArmMaxLength)

		-- Climb: ride a climb route on purpose (the path finder only takes a link
		-- when it's shorter): a path to the route's nearer end, then its surface
		-- points over the wall / along the ceiling, then a leg on beyond.
		local routes = ClimbRoutes.All()
		if #routes > 0 and random:NextNumber() < Config.ArmClimbChance then
			local inReach = {}
			for _, route in routes do
				local points = route.Points
				local first, last = points[1].Position, points[#points].Position
				local nearer = math.min((first - feet).Magnitude, (last - feet).Magnitude)
				if nearer < Config.ArmMaxLength * 0.5 then
					table.insert(inReach, points)
				end
			end
			if #inReach > 0 then
				local climb = inReach[random:NextInteger(1, #inReach)]
				if (climb[#climb].Position - feet).Magnitude < (climb[1].Position - feet).Magnitude then
					local reversed = {}
					for k = #climb, 1, -1 do
						table.insert(reversed, climb[k])
					end
					climb = reversed
				end
				local approach = thinPath(feet, climb[1].Position)
				if approach then
					local points, normals = surfacePoints(approach)
					for _, point in climb do
						table.insert(points, point.Position)
						table.insert(normals, point.Normal)
					end
					local finish = climb[#climb].Position
					local out = finish - climb[math.max(#climb - 1, 1)].Position
					local heading = if Vector3.new(out.X, 0, out.Z).Magnitude > 1e-3 then math.atan2(out.Z, out.X) else nil
					wander(random, finish, heading, 1, 0, math.huge, points, normals)
					local route = smoothRoute(center, points, normals, params)
					if route.Length >= Config.ArmMinLength * 0.5 then
						resolve(route)
						return
					end
				end
			end
		end

		-- Otherwise wander: legs that turn from one another, round whatever is there.
		for _ = 1, 3 do
			local points, normals = {}, {}
			wander(random, feet, nil, Config.ArmLegs, 0, target, points, normals)
			if #points >= 2 then
				local route = smoothRoute(center, points, normals, params)
				if route.Length >= Config.ArmMinLength then
					resolve(route)
					return
				end
			end
		end
		reject("no route")
	end)
		:andThen(function(route: Route)
			if self.Phase == "Plan" then
				self:_begin(Workspace:GetServerTimeNow(), route)
			end
		end)
		:catch(function()
			if self.Phase == "Plan" then
				self:_finish(Workspace:GetServerTimeNow(), 0.5)
			end
		end))
end

-- Puts a route on the holder (points, normals, snaking times) under `routeId`.
function NavArm._publishRoute(self: NavArm, route: Route, routeId: number)
	local holder = self._holder
	local points, normals = route.Points, route.Normals
	local times = timesFor(points, normals, self._random)
	self._times = times
	self._points = points
	self._normals = normals
	self._cumulative = ProbeRoute.Measure(points)
	self._routeLength = route.Length
	for i, point in points do
		holder:SetAttribute("Point" .. i, point)
		holder:SetAttribute("Normal" .. i, normals[i])
		holder:SetAttribute("Time" .. i, times[i])
	end
	for i = #points + 1, self._routePoints do
		holder:SetAttribute("Point" .. i, nil)
		holder:SetAttribute("Normal" .. i, nil)
		holder:SetAttribute("Time" .. i, nil)
	end
	self._routePoints = #points
	holder:SetAttribute("Count", #points)
	holder:SetAttribute("RouteId", routeId)
	self.Ball:SetAttribute("ProbeLength", route.Length)
end

function NavArm._begin(self: NavArm, now: number, route: Route)
	local start = now + Config.ArmRiseTime
	local length = route.Length
	self:_publishRoute(route, start)

	local timing = self._timing
	timing.Start = start
	timing.Speed = Config.ArmSpeed
	timing.Length = length
	local ball = self.Ball
	ball:SetAttribute("ProbeSpeed", timing.Speed)
	ball:SetAttribute("ProbeLength", length)
	ball:SetAttribute("ProbeStart", start)
	self:_setPhase("Rise", start)
end

function NavArm._retract(self: NavArm, now: number)
	local timing = self._timing
	local from = self:_tipNow(now)
	local duration = from / Config.ArmRetractSpeed * Config.ArmRetractTimeScale
	timing.RetractStart = now
	timing.RetractFrom = from
	timing.RetractSpeed = Config.ArmRetractSpeed
	local ball = self.Ball
	ball:SetAttribute("ProbeRetractFrom", from)
	ball:SetAttribute("ProbeRetractSpeed", timing.RetractSpeed)
	ball:SetAttribute("ArmRetractTime", duration)
	ball:SetAttribute("ProbeRetractStart", now)
	self:_setPhase("Retract", now + duration)
end

-- How far out the head is now.
function NavArm._tipNow(self: NavArm, now: number): number
	local phase = self.Phase
	if phase == "Snake" or phase == "Hold" then
		return ArmTiming.TipOut(self._times, self._cumulative, now - self._timing.Start)
	elseif phase == "Follow" or phase == "Rear" then
		return self._tip
	end
	return 0
end

function NavArm._setTip(self: NavArm, tip: number)
	self._tip = tip
	local shown = self.Ball:GetAttribute("ArmTip")
	if typeof(shown) ~= "number" or math.abs(shown - tip) > 0.1 then
		self.Ball:SetAttribute("ArmTip", tip)
	end
end

-- The nearest living player to the ball, and their root.
local function nearestPlayer(center: Vector3): (Player?, BasePart?)
	local best, bestRoot, bestDistance = nil, nil, math.huge
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			local distance = (root.Position - center).Magnitude
			if distance < bestDistance then
				best, bestRoot, bestDistance = player, root, distance
			end
		end
	end
	return best, bestRoot
end

local function rootOf(player: Player?): BasePart?
	local character = player and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root
	end
	return nil
end

-- Hunting: a way from `from` to `to` that rides a wall / ceiling climb route on
-- purpose (the path finder only takes one when it's shorter): a path to the
-- route's nearer end, the route, a path from its far end on. Taken when its
-- length is within ArmHuntClimbDetour of `direct`. Skips routes in `used`.
-- Returns surface points, normals and the route's part.
local function pathLength(from: Vector3, waypoints: { PathWaypoint }): number
	local length, last = 0, from
	for _, waypoint in waypoints do
		length += (waypoint.Position - last).Magnitude
		last = waypoint.Position
	end
	return length
end

local function climbDetour(
	from: Vector3,
	to: Vector3,
	direct: number,
	used: { [BasePart]: boolean }
): ({ Vector3 }?, { Vector3 }?, BasePart?)
	local bestPoints, bestNormals, bestPart = nil, nil, nil
	local bestLength = direct * Config.ArmHuntClimbDetour
	-- Only the few most promising by straight-line length are path-found (a
	-- level can have hundreds of routes).
	local candidates = {}
	for _, route in ClimbRoutes.All() do
		local climb = route.Points
		if used[route.Part] or #climb < 2 then
			continue
		end
		local a, b = climb[1].Position, climb[#climb].Position
		local near = math.min((a - from).Magnitude, (b - from).Magnitude)
		if near <= Config.ArmHuntClimbReach then
			local far = if (a - from).Magnitude < (b - from).Magnitude then b else a
			local roughly = near + (a - b).Magnitude + (to - far).Magnitude
			if roughly < bestLength then
				table.insert(candidates, { Route = route, Roughly = roughly })
			end
		end
	end
	table.sort(candidates, function(x, y)
		return x.Roughly < y.Roughly
	end)
	for index = 1, math.min(#candidates, 3) do
		local route = candidates[index].Route
		local climb = route.Points
		if used[route.Part] or #climb < 2 then
			continue
		end
		if (climb[#climb].Position - from).Magnitude < (climb[1].Position - from).Magnitude then
			local reversed = {}
			for k = #climb, 1, -1 do
				table.insert(reversed, climb[k])
			end
			climb = reversed
		end
		local first, last = climb[1].Position, climb[#climb].Position
		if (first - from).Magnitude > Config.ArmHuntClimbReach then
			continue
		end
		local climbLength = 0
		for k = 2, #climb do
			climbLength += (climb[k].Position - climb[k - 1].Position).Magnitude
		end
		local roughly = (first - from).Magnitude + climbLength + (to - last).Magnitude
		if roughly >= bestLength then
			continue
		end
		local approach = thinPath(from, first, Config.ArmHuntClimbCost)
		local leave = approach and thinPath(last, to, Config.ArmHuntClimbCost)
		if approach and leave then
			local length = pathLength(from, approach) + climbLength + pathLength(last, leave)
			if length < bestLength then
				local points, normals = surfacePoints(approach)
				for _, point in climb do
					table.insert(points, point.Position)
					table.insert(normals, point.Normal)
				end
				local after, afterNormals = surfacePoints(leave)
				for k, point in after do
					table.insert(points, point)
					table.insert(normals, afterNormals[k])
				end
				bestPoints, bestNormals, bestPart, bestLength = points, normals, route.Part, length
			end
		end
	end
	return bestPoints, bestNormals, bestPart
end

-- The climb route (its points) a surface point is on, and the index of its
-- nearest point; only `route` if given. Nil when none is within 3 studs.
local function nearestClimb(position: Vector3, only: { ClimbRoutes.Point }?): ({ ClimbRoutes.Point }?, number?)
	local bestRoute, bestIndex, bestDistance = nil, nil, 3
	local routes: { any } = if only then { { Points = only } } else ClimbRoutes.All()
	for _, route in routes do
		for k, point in route.Points do
			local distance = (point.Position - position).Magnitude
			if distance < bestDistance then
				bestRoute, bestIndex, bestDistance = route.Points, k, distance
			end
		end
	end
	return bestRoute, bestIndex
end

-- The route now, cut at `tip` (what's behind the head), with its normals and length.
function NavArm._behindHead(self: NavArm, tip: number): ({ Vector3 }, { Vector3 }, number)
	local points, normals, cumulative = self._points, self._normals, self._cumulative
	local keptPoints, keptNormals = {}, {}
	for i = 1, #points do
		if cumulative[i] >= tip then
			break
		end
		table.insert(keptPoints, points[i])
		table.insert(keptNormals, normals[i] or UP)
	end
	local head, _ = ProbeRoute.PointAt(points, cumulative, tip)
	table.insert(keptPoints, head)
	table.insert(keptNormals, keptNormals[#keptNormals] or UP)
	return keptPoints, keptNormals, tip
end

-- A route to the floor under `root` (async). `startNew`: a new arm rises
-- along a path from the ball. Otherwise the arm out now keeps everything
-- behind its head exactly where it is and paths on from the head (its body
-- follows the head's trail: nothing jumps); only if that trail grows too long
-- or winds too much does it take a fresh path from the ball instead.
function NavArm._pathToTarget(self: NavArm, feet: Vector3, center: Vector3, root: BasePart, startNew: boolean)
	if self._pathing then
		return
	end
	self._pathing = true
	local goal = root.Position
	local params = self:_rayParams()
	local under = Workspace:Raycast(goal, Vector3.new(0, -12, 0), params)
	local floor = if under then under.Position else goal - Vector3.new(0, 3, 0)
	local now = Workspace:GetServerTimeNow()
	local tip = if startNew then 0 else self:_tipNow(now)
	local trail, trailNormals, trailLength = {}, {}, 0
	if not startNew and #self._points >= 2 then
		trail, trailNormals, trailLength = self:_behindHead(tip)
	end
	local seed = self._seed
	local used = self._climbed
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		-- A fresh path from the ball.
		local fresh: Route? = nil
		local freshClimb: BasePart? = nil
		local onwardClimb: BasePart? = nil
		local waypoints = thinPath(feet, floor, Config.ArmHuntClimbCost)
		if waypoints and #waypoints >= 2 then
			local points, normals = surfacePoints(waypoints)
			local viaPoints, viaNormals, viaPart = climbDetour(feet, floor, pathLength(feet, waypoints), used)
			if viaPoints and viaNormals then
				points, normals = viaPoints, viaNormals
				freshClimb = viaPart
			end
			fresh = smoothRoute(center, points, normals, params, seed, math.huge, MAX_HUNT_POINTS)
		end
		-- Onward from the head. Paths run on floors (the mesh), so a head up a
		-- wall or along a ceiling first carries on over its climb route, the
		-- way it was going, to the floor at the far end, and paths on from there.
		local onward: Route? = nil
		local headNormal = trailNormals[#trailNormals]
		if #trail >= 2 and headNormal then
			local start, startNormal = trail[#trail], headNormal
			local over, overNormals = {}, {}
			if headNormal.Y <= 0.7 then
				local route, index = nearestClimb(start - headNormal * Config.ArmSurfaceGap)
				if route and index then
					local before = trail[math.max(#trail - 3, 1)]
					local _, beforeIndex = nearestClimb(before - (trailNormals[math.max(#trailNormals - 3, 1)] or UP) * Config.ArmSurfaceGap, route)
					local step = if beforeIndex and beforeIndex > index then -1 else 1
					local last = if step == 1 then #route else 1
					for k = index + step, last, step do
						table.insert(over, route[k].Position + route[k].Normal * Config.ArmSurfaceGap)
						table.insert(overNormals, route[k].Normal)
					end
					if #over > 0 then
						start, startNormal = over[#over], overNormals[#overNormals]
					end
				end
			end
			local base = start - startNormal * Config.ArmSurfaceGap
			local more = if startNormal.Y > 0.7 then thinPath(base, floor, Config.ArmHuntClimbCost) else nil
			if more and #more >= 2 then
				local points, normals = surfacePoints(more)
				local viaPoints, viaNormals, viaPart = climbDetour(base, floor, pathLength(base, more), used)
				if viaPoints and viaNormals then
					points, normals = viaPoints, viaNormals
					onwardClimb = viaPart
				end
				local tail = smoothRoute(start, points, normals, params, seed, math.huge, MAX_HUNT_POINTS)
				local joined, joinedNormals = table.clone(trail), table.clone(trailNormals)
				for k, point in over do
					table.insert(joined, point)
					table.insert(joinedNormals, overNormals[k])
				end
				for k = 2, #tail.Points do
					table.insert(joined, tail.Points[k])
					table.insert(joinedNormals, tail.Normals[k])
				end
				-- The head may double back (turn round and take another way, past
				-- a pillar the other side). No length limit: a long arm just has
				-- its oldest stretch (near the ball) thinned to stay under
				-- MAX_HUNT_POINTS, which barely moves it.
				local keep = #trail
				while #joined > MAX_HUNT_POINTS and keep > 4 do
					for k = keep - 2, 2, -2 do
						table.remove(joined, k)
						table.remove(joinedNormals, k)
						keep -= 1
						if #joined <= MAX_HUNT_POINTS then
							break
						end
					end
				end
				local measured = ProbeRoute.Measure(joined)
				onward = { Points = joined, Normals = joinedNormals, Length = measured[#measured] }
			end
		end
		-- Never swap the arm that's out onto a different way (it would cut
		-- through whatever lies between): with no way on from the head it draws
		-- back along its trail instead, until it's nearly home.
		local canSwap = startNew or #trail < 2 or trailLength < 3
		if onward then
			if onwardClimb then
				used[onwardClimb] = true
			end
			resolve(onward, true)
		elseif fresh and canSwap then
			if freshClimb then
				table.clear(used)
				used[freshClimb] = true
			end
			resolve(fresh, false)
		elseif not startNew then
			resolve(nil, false)
		else
			reject("no path to the player")
		end
	end)
		:andThen(function(route: Route?, kept: boolean)
			self._pathing = false
			if self._target == nil then
				return
			end
			if route == nil then
				self._drawBack = true
				self._replanAt = 0 -- try again as soon as it has drawn back a little
				return
			end
			self._drawBack = false
			local at = Workspace:GetServerTimeNow()
			self._goal = goal
			if startNew then
				if self.Phase == "Plan" then
					self._hunting = true
					self._tip = 0
					self:_begin(at, route)
				end
			elseif self.Phase == "Snake" or self.Phase == "Hold" or self.Phase == "Follow" or self.Phase == "Rear" then
				-- Kept trail: the head is exactly where it was (`trailLength` along).
				-- Fresh path: continue from the new route's point nearest the head.
				local newTip
				if kept then
					-- The head is the trail's last point (thinning near the ball can
					-- shorten the way to it a little).
					local measured = ProbeRoute.Measure(route.Points)
					newTip = ProbeRoute.Nearest(route.Points, measured, trail[#trail]) + math.max(0, self:_tipNow(at) - tip)
				else
					local head = ProbeRoute.PointAt(self._points, self._cumulative, self:_tipNow(at))
					newTip = ProbeRoute.Nearest(route.Points, ProbeRoute.Measure(route.Points), head)
				end
				self:_publishRoute(route, at)
				self:_setTip(math.min(newTip, route.Length))
				if self.Phase ~= "Follow" and self.Phase ~= "Rear" then
					self:_setPhase("Follow", math.huge)
				end
			end
		end)
		:catch(function()
			self._pathing = false
			if startNew and self.Phase == "Plan" then
				self:_finish(Workspace:GetServerTimeNow(), 0.5)
			end
		end))
end

-- Follow / Rear: keep the route on the player, move the head, rear when close.
function NavArm._hunt(self: NavArm, now: number, dt: number, feet: Vector3, center: Vector3)
	local root = rootOf(self._target)
	if root == nil then
		self:_setTarget(nil)
		self:_retract(now)
		return
	end
	-- Re-path when they've moved.
	local goal = self._goal
	if now >= self._replanAt and (self._drawBack or goal == nil or (root.Position - goal).Magnitude > Config.ArmFollowMoved) then
		self._replanAt = now + (if self._drawBack then 0.3 else Config.ArmFollowReplan)
		self:_pathToTarget(feet, center, root, false)
	end
	-- The head closes in (or draws back) to ArmStopShort short of them; with no
	-- way on from where it is, it backs down its own trail.
	local wanted = if self._drawBack then 0 else math.max(0, self._routeLength - Config.ArmStopShort)
	local tip = self._tip
	if tip < wanted then
		tip = math.min(wanted, tip + Config.ArmFollowSpeed * dt)
	else
		tip = math.max(wanted, tip - Config.ArmFollowBack * dt)
	end
	self:_setTip(tip)
	-- Close enough: rear up; moved off (or backing off): follow again.
	local head = ProbeRoute.PointAt(self._points, self._cumulative, tip)
	local gap = (root.Position - head).Magnitude
	if self.Phase == "Follow" and gap <= Config.ArmRearRange and tip >= wanted - 1 then
		self:_setPhase("Rear", math.huge)
	elseif self.Phase == "Rear" and (gap > Config.ArmRearLeave or self._drawBack) then
		self:_setPhase("Follow", math.huge)
	end
end

-- `feet`: the floor under the ball; `center`: the ball's centre.
function NavArm.Step(self: NavArm, feet: Vector3, center: Vector3)
	local now = Workspace:GetServerTimeNow()
	local dt = math.clamp(now - self._lastStep, 0, 0.1)
	self._lastStep = now
	-- The ball was moved (respawned, teleported): the arm out is left behind.
	local lastCenter = self._lastCenter
	self._lastCenter = center
	if lastCenter and (center - lastCenter).Magnitude > 8 and self.Phase ~= "None" then
		self:_finish(now, 0.3)
		return
	end
	local phase = self.Phase

	-- Notice a player: turn the arm on them.
	if self._target == nil and (phase == "None" or phase == "Snake" or phase == "Hold") then
		local player, root = nearestPlayer(center)
		if player and root then
			self:_setTarget(player)
			self._seed = self._random:NextNumber(0, 100)
			self._replanAt = now + Config.ArmFollowReplan
			if phase == "None" then
				self:_setPhase("Plan", now + 4)
				self:_pathToTarget(feet, center, root, true)
			else
				self:_pathToTarget(feet, center, root, false)
			end
			return
		end
	end

	if phase == "Follow" or phase == "Rear" then
		self:_hunt(now, dt, feet, center)
		return
	end
	if phase == "None" then
		if now >= self._readyAt then
			self._seed = self._random:NextNumber(0, 100)
			self:_plan(now, feet, center)
		end
		return
	end
	if now < self._phaseEnd then
		return
	end
	if phase == "Plan" then
		self:_finish(now, 0.5) -- the route never came
	elseif phase == "Rise" then
		if self._hunting then
			self:_setTip(0)
			self:_setPhase("Follow", math.huge)
		else
			self:_setPhase("Snake", self._timing.Start + (self._times[#self._times] or 0))
		end
	elseif phase == "Snake" then
		self:_setPhase("Hold", now + Config.ArmHoldTime)
	elseif phase == "Hold" then
		self:_retract(now)
	elseif phase == "Retract" then
		self:_finish(now, Config.ArmRest)
	end
end

-- True while an arm is coming out of the ball (it shudders).
function NavArm.IsEmerging(self: NavArm): boolean
	return self.Phase == "Rise"
end

function NavArm.Destroy(self: NavArm)
	self.Ball:SetAttribute("Probe", "")
	self._trove:Destroy()
end

return NavArm
