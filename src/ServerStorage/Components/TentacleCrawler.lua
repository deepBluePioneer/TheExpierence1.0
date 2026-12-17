--!strict
--[[
	TentacleCrawler (server)

	Moves one tentacle ball by crawling over surfaces, steered by a behaviour
	tree that reacts to the space it's in (stairs, doorways, corridors, ledges)
	and gets itself unstuck.

	  CrawlerSenses    reads the space around it into a blackboard (ThinkRate/s)
	  CrawlerBrain     behaviour tree: picks a behaviour, writes bb.Intent
	  CrawlerRecovery  gets it out of geometry / back to a safe spot (overrides the brain)
	  CrawlerGrapple   now and then shoots a limb ahead and hauls itself along it
	  CrawlerStrike    the ranged attack: stops and fires a volley of limbs at a player
	  CrawlerProbe     idle feeling around: one limb snakes along a route and back
	  CrawlerHide      hiding players: who it can see, which spot to check, prying them out
	  this module      pathfinding + turning Intent into physics every Heartbeat

	Routing: paths come from PathfindingService's navigation mesh. Closed doors
	are solid, so a target behind one has no path; then it routes to the
	closed doorway that best lines up with the target and waits there
	(bb.DoorWait). Any door opening or closing, or the target moving
	RepathTargetMove, asks for a new path at once. No route at all sets
	bb.RouteBlocked (the brain prowls nearby instead of ramming a wall).

	The ball stays an unanchored physics part driven by a LinearVelocity and an
	AlignOrientation, so clients see it interpolated smoothly and the engine
	handles contacts. It publishes Behavior / Context / Stuck attributes (limbs
	react to these on the client) and, if PublishBrainDebug, extra attributes
	the debug panel draws.
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local CrawlerSenses = require(script.Parent.CrawlerSenses)
local CrawlerBrain = require(script.Parent.CrawlerBrain)
local CrawlerRecovery = require(script.Parent.CrawlerRecovery)
local CrawlerGrapple = require(script.Parent.CrawlerGrapple)
local CrawlerStrike = require(script.Parent.CrawlerStrike)
local CrawlerProbe = require(script.Parent.CrawlerProbe)
local CrawlerHide = require(script.Parent.CrawlerHide)
local Tags = require(ReplicatedStorage.Source.Tags)

local DETOUR_CANDIDATES = 3 -- closed doorways tried when there's no path

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local SENSE_RAYS = 18
local MAX_PUBLISHED_POINTS = 12
local MAX_DEBUG_STRING = 50
local DEBUG_HOLDER_NAME = "BrainDebug"
local ROUTE_HOLDER_NAME = "RouteDebug"
local UP = Vector3.yAxis

-- Directions spread over a sphere, for feeling for the nearest surface.
local SURFACE_DIRECTIONS = {}
for i = 1, SENSE_RAYS do
	local y = 1 - (i - 0.5) / SENSE_RAYS * 2
	local ring = math.sqrt(math.max(0, 1 - y * y))
	local phi = i * GOLDEN_ANGLE
	table.insert(SURFACE_DIRECTIONS, Vector3.new(math.cos(phi) * ring, y, math.sin(phi) * ring))
end

local TentacleCrawler = {}
TentacleCrawler.__index = TentacleCrawler

type CrawlerData = {
	Ball: BasePart,
	Radius: number,
	Blackboard: { [string]: any },
	_brain: CrawlerBrain.Brain,
	_tuning: { [string]: any },
	_trove: any,
	_pathTrove: any,
	_velocity: LinearVelocity,
	_align: AlignOrientation,
	_spin: AngularVelocity,
	_rng: Random,
	_seed: number,
	_pauseUntil: number,
	_burstUntil: number,
	_burstAfterPause: boolean,
	_rayParams: RaycastParams,
	_waypoints: { PathWaypoint },
	_waypointIndex: number,
	_nextPathTime: number,
	_pathPending: boolean,
	_pathTarget: Vector3?,
	_recovery: CrawlerRecovery.CrawlerRecovery,
	_grapple: CrawlerGrapple.CrawlerGrapple,
	_grappleContext: CrawlerGrapple.Context,
	_strike: CrawlerStrike.CrawlerStrike,
	_strikeContext: CrawlerStrike.Context,
	_probe: CrawlerProbe.CrawlerProbe,
	_probeContext: CrawlerProbe.Context,
	_hide: CrawlerHide.CrawlerHide,
	_moveScale: number,
	_debugHolders: { [string]: Configuration },
	_thinkTimer: number,
	_facing: Vector3,
	_published: { [string]: any },
}

export type TentacleCrawler = typeof(setmetatable({} :: CrawlerData, TentacleCrawler))

function TentacleCrawler.new(ball: BasePart, tuning: { [string]: any }): TentacleCrawler
	local trove = Trove.new()

	ball.Anchored = false
	ball.CanCollide = true
	ball.CustomPhysicalProperties = PhysicalProperties.new(1, 0.6, 0, 1, 1)

	local attachment = trove:Add(Instance.new("Attachment"))
	attachment.Name = "CrawlAttachment"
	attachment.Parent = ball

	local velocity = trove:Add(Instance.new("LinearVelocity"))
	velocity.Name = "CrawlVelocity"
	velocity.Attachment0 = attachment
	velocity.RelativeTo = Enum.ActuatorRelativeTo.World
	velocity.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	velocity.ForceLimitMode = Enum.ForceLimitMode.PerAxis
	velocity.MaxAxesForce = Vector3.zero
	velocity.VectorVelocity = Vector3.zero
	velocity.Parent = ball

	local align = trove:Add(Instance.new("AlignOrientation"))
	align.Name = "CrawlOrientation"
	align.Mode = Enum.OrientationAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.MaxTorque = math.huge
	align.Responsiveness = 8
	align.CFrame = ball.CFrame.Rotation
	align.Parent = ball

	-- Rolling: spins the ball like a wheel (AlignOrientation is off meanwhile).
	local spin = trove:Add(Instance.new("AngularVelocity"))
	spin.Name = "RollSpin"
	spin.Attachment0 = attachment
	spin.RelativeTo = Enum.ActuatorRelativeTo.World
	spin.MaxTorque = math.huge
	spin.AngularVelocity = Vector3.zero
	spin.Enabled = false
	spin.Parent = ball

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	local radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2
	local self: CrawlerData = {
		Ball = ball,
		Radius = radius,
		Blackboard = {
			Random = Random.new(),
			Radius = radius,
			Tuning = tuning,
			Intent = { Behavior = "Idle", SpeedScale = 0, AllowClimb = true, Stick = true, Center = 0, Erratic = 0, Roll = false },
		},
		_brain = CrawlerBrain.new(),
		_tuning = tuning,
		_trove = trove,
		_pathTrove = trove:Extend(),
		_velocity = velocity,
		_align = align,
		_spin = spin,
		_rng = Random.new(),
		_seed = math.random() * 1000,
		_pauseUntil = 0,
		_burstUntil = 0,
		_burstAfterPause = false,
		_rayParams = rayParams,
		_waypoints = {},
		_waypointIndex = 1,
		_nextPathTime = 0,
		_pathPending = false,
		_pathTarget = nil,
		_recovery = CrawlerRecovery.new(ball, radius, tuning),
		_grapple = nil :: any,
		_grappleContext = nil :: any,
		_strike = nil :: any,
		_strikeContext = nil :: any,
		_probe = nil :: any,
		_probeContext = nil :: any,
		_hide = CrawlerHide.new(radius, tuning),
		_moveScale = 1,
		_debugHolders = {},
		_thinkTimer = 0,
		_facing = ball.CFrame.LookVector,
		_published = {},
	}
	local crawler = setmetatable(self, TentacleCrawler)
	trove:Add(self._recovery)
	self._grapple = trove:Add(CrawlerGrapple.new(ball, radius, tuning, function(name: string, value: any)
		crawler:_publish(name, value)
	end))
	self._strike = trove:Add(CrawlerStrike.new(ball, radius, tuning, function(name: string, value: any)
		crawler:_publish(name, value)
	end))
	self._probe = trove:Add(CrawlerProbe.new(ball, radius, tuning, function(name: string, value: any)
		crawler:_publish(name, value)
	end, function(name: string, value: any)
		crawler:_publishDebug(name, value, "ProbeRoute")
	end))
	self._probeContext = {
		Position = ball.Position,
		Blackboard = self.Blackboard,
		RayParams = rayParams,
		Allowed = false,
	}
	self._strikeContext = {
		Position = ball.Position,
		Blackboard = self.Blackboard,
		RayParams = rayParams,
		Target = nil,
	}
	self._grappleContext = {
		Position = ball.Position,
		Blackboard = self.Blackboard,
		RayParams = rayParams,
		Waypoints = self._waypoints,
		WaypointIndex = 1,
	}

	-- A door opening or closing changes the routes: ask for a new path now.
	local function watchDoorway(marker: Instance)
		trove:Connect(marker:GetAttributeChangedSignal("DoorClosed"), function()
			self._nextPathTime = 0
		end)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Doorway), watchDoorway)
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		watchDoorway(marker)
	end
	return crawler
end

-- Attributes only change when the value does (they replicate to every client).
-- Gameplay state (Behavior, Context, Stuck, Climbing, Gait, Teleports) goes on
-- the ball, which the limbs read.
function TentacleCrawler._publish(self: TentacleCrawler, name: string, value: any)
	if self._published[name] ~= value then
		self._published[name] = value
		self.Ball:SetAttribute(name, value)
	end
end

-- Debug-window data goes on a "BrainDebug" child instead: an instance's
-- attributes may total only 1024 bytes, and a string attribute 50 characters.
-- Point lists (path, safe spots) go on a second child, "RouteDebug", so neither child fills up.
function TentacleCrawler._publishDebug(self: TentacleCrawler, name: string, value: any, holderName: string?)
	if typeof(value) == "string" and #value > MAX_DEBUG_STRING then
		value = string.sub(value, 1, MAX_DEBUG_STRING - 3) .. "..."
	end
	local holderKey = holderName or DEBUG_HOLDER_NAME
	local key = holderKey .. ":" .. name
	if self._published[key] == value then
		return
	end
	self._published[key] = value
	local holder = self._debugHolders[holderKey]
	if holder == nil then
		holder = self._trove:Add(Instance.new("Configuration"))
		holder.Name = holderKey
		holder.Parent = self.Ball
		self._debugHolders[holderKey] = holder
	end
	holder:SetAttribute(name, value)
end

local function round(v: Vector3): Vector3
	return Vector3.new(math.round(v.X * 2) / 2, math.round(v.Y * 2) / 2, math.round(v.Z * 2) / 2)
end

-- The nearest player it can perceive (hiders in cabinets can't be; crawlspace
-- hiders only up close: `revealed`).
local function nearestTarget(position: Vector3, range: number, tuning: { [string]: any }): (BasePart?, { Instance }, boolean)
	local best, bestDistance, bestRevealed = nil, range, false
	local characters = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			table.insert(characters, character)
			local root = character:FindFirstChild("HumanoidRootPart")
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
				local distance = (root.Position - position).Magnitude
				local visible, revealed = CrawlerHide.Visible(root, position, tuning)
				if visible and distance < bestDistance then
					best, bestDistance, bestRevealed = root, distance, revealed
				end
			end
		end
	end
	return best, characters, bestRevealed
end

---------------------------------------------------------------------------
-- Pathfinding
---------------------------------------------------------------------------
function TentacleCrawler._requestPath(self: TentacleCrawler, from: Vector3, to: Vector3)
	if self._pathPending then
		return
	end
	self._pathPending = true
	self._pathTarget = to
	local radius = self.Radius
	local bb = self.Blackboard
	local function newPath(): Path
		return PathfindingService:CreatePath({
			AgentRadius = radius + 0.5,
			AgentHeight = radius * 2,
			AgentCanJump = true,
			WaypointSpacing = 5,
		})
	end
	local function compute(path: Path, goal: Vector3): Enum.PathStatus
		local ok = pcall(function()
			path:ComputeAsync(from, goal)
		end)
		return if ok then path.Status else Enum.PathStatus.NoPath
	end
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local path = newPath()
		local status = compute(path, to)
		if status == Enum.PathStatus.Success then
			resolve(path, nil)
			return
		end
		if status == Enum.PathStatus.FailStartNotEmpty then
			reject(status)
			return
		end
		-- No route: try the closed doorways that line up best with the target.
		for _, door in self:_detourDoors(from, to) do
			local detour = newPath()
			if compute(detour, door.Front) == Enum.PathStatus.Success then
				resolve(detour, door)
				return
			end
		end
		reject(status)
	end)
		:andThen(function(path: Path, door: { [string]: any }?)
			self._pathTrove:Clean()
			local waypoints = path:GetWaypoints()
			self._waypoints = waypoints
			self._waypointIndex = math.min(2, #waypoints)
			bb.DoorWait = door
			bb.RouteBlocked = false
			-- Something moved into the route: get a new one right away.
			self._pathTrove:Connect(path.Blocked, function(blockedIndex: number)
				if blockedIndex >= self._waypointIndex then
					self._nextPathTime = 0
				end
			end)
			self:_publishPath()
		end)
		:catch(function(status)
			table.clear(self._waypoints)
			bb.DoorWait = nil
			if status == Enum.PathStatus.FailStartNotEmpty then
				self._recovery:FlagEmbedded() -- the navmesh thinks it's inside something
			else
				bb.RouteBlocked = true -- the brain prowls instead of ramming a wall
			end
			self:_publishPath()
		end)
		:finally(function()
			self._pathPending = false
		end))
end

-- Closed doorways ranked by how well they line up between here and the target,
-- each with the floor point just in front of it (on our side) to wait at.
function TentacleCrawler._detourDoors(self: TentacleCrawler, from: Vector3, to: Vector3): { { [string]: any } }
	local doors = {}
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		if marker:IsA("BasePart") and marker:GetAttribute("DoorClosed") == true then
			local center = marker.Position
			local through = marker.CFrame.LookVector
			local side = if (from - center):Dot(through) >= 0 then 1 else -1
			local floor = center - Vector3.new(0, marker.Size.Y / 2, 0)
			table.insert(doors, {
				Marker = marker,
				Front = floor + through * (side * self._tuning.DoorWaitDistance) + Vector3.new(0, 1, 0),
				Facing = -through * side, -- toward the door
				Score = (center - from).Magnitude + (to - center).Magnitude,
			})
		end
	end
	table.sort(doors, function(a, b)
		return a.Score < b.Score
	end)
	for i = #doors, DETOUR_CANDIDATES + 1, -1 do
		doors[i] = nil
	end
	return doors
end

function TentacleCrawler._publishPath(self: TentacleCrawler)
	if not self._tuning.PublishBrainDebug then
		return
	end
	local points = {}
	for i = self._waypointIndex, math.min(#self._waypoints, self._waypointIndex + MAX_PUBLISHED_POINTS - 1) do
		table.insert(points, self._waypoints[i].Position)
	end
	self:_publishPoints("PathPoint", points)
end

-- A point list as Name1..NameN Vector3 attributes plus NameCount (string
-- attributes are capped at 50 characters, too short for a list).
function TentacleCrawler._publishPoints(self: TentacleCrawler, name: string, points: { Vector3 })
	local count = math.min(#points, MAX_PUBLISHED_POINTS)
	for i = 1, MAX_PUBLISHED_POINTS do
		self:_publishDebug(name .. i, if i <= count then round(points[i]) else nil, ROUTE_HOLDER_NAME)
	end
	self:_publishDebug(name .. "Count", count, ROUTE_HOLDER_NAME)
end

-- Next point to aim at: skip reached waypoints, then aim at the furthest one in
-- clear view (so it doesn't hug every corner of the path into the walls).
function TentacleCrawler._pathGoal(self: TentacleCrawler, position: Vector3): Vector3?
	local waypoints = self._waypoints
	local radius = self.Radius
	local lift = Vector3.new(0, radius, 0)
	while self._waypointIndex <= #waypoints do
		local waypoint = waypoints[self._waypointIndex].Position + lift
		local flat = Vector3.new(waypoint.X - position.X, 0, waypoint.Z - position.Z)
		if flat.Magnitude > radius + 1.5 or math.abs(waypoint.Y - position.Y) > radius * 2.5 then
			break
		end
		self._waypointIndex += 1
	end
	if self._waypointIndex > #waypoints then
		return nil
	end

	local best = waypoints[self._waypointIndex].Position + lift
	local lookAhead: number = self._tuning.PathLookAhead
	for i = self._waypointIndex + 1, math.min(#waypoints, self._waypointIndex + lookAhead) do
		local candidate = waypoints[i].Position + lift
		if math.abs(candidate.Y - position.Y) > radius * 2 then
			break -- height change (stairs/ledges): take it step by step
		end
		local blocked = Workspace:Spherecast(position, radius * 0.8, candidate - position, self._rayParams)
		if blocked then
			break
		end
		best = candidate
	end
	return best
end

---------------------------------------------------------------------------
-- Movement
---------------------------------------------------------------------------
-- Nearest surface within reach: distance from the centre and its normal.
function TentacleCrawler._feelSurface(self: TentacleCrawler, position: Vector3, range: number): (number?, Vector3?)
	local bestDistance, bestNormal = nil, nil
	for _, direction in SURFACE_DIRECTIONS do
		local hit = Workspace:Raycast(position, direction * range, self._rayParams)
		if hit and (bestDistance == nil or hit.Distance < bestDistance) then
			bestDistance, bestNormal = hit.Distance, hit.Normal
		end
	end
	return bestDistance, bestNormal
end

local function noise(seed: number, x: number): number
	return math.clamp(math.noise(seed, x) * 2, -1, 1)
end

-- Erratic pace: a slowly drifting mood (sluggish <-> frantic), lurching speed,
-- sudden freezes and darts. `erratic` (0..1+) comes from the behaviour.
-- Returns a speed multiplier and publishes Gait ("Pause" / "Burst" / "").
function TentacleCrawler._gait(self: TentacleCrawler, dt: number, now: number, erratic: number): number
	local t = self._tuning
	if not t.ErraticEnabled or erratic <= 0 then
		self:_publish("Gait", "")
		return 1
	end
	local seed = self._seed
	local mood = t.MoodMin + (t.MoodMax - t.MoodMin) * (0.5 + 0.5 * noise(seed, now * t.MoodRate))
	local lurch = 1 + noise(seed + 31, now * t.LurchRate) * t.LurchAmount
	local scale = 1 + (mood * lurch - 1) * math.min(erratic, 1)

	local rng = self._rng
	if now < self._pauseUntil then
		self:_publish("Gait", "Pause")
		return 0.03 -- frozen... watching
	end
	if self._burstAfterPause then
		self._burstAfterPause = false
		self._burstUntil = now + t.BurstTime
	end
	if now < self._burstUntil then
		self:_publish("Gait", "Burst")
		return scale * t.BurstSpeedScale
	end
	if rng:NextNumber() < t.PauseChance * erratic * dt then
		self._pauseUntil = now + rng:NextNumber(t.PauseMin, t.PauseMax)
		self._burstAfterPause = rng:NextNumber() < t.BurstAfterPauseChance -- freeze, then dart
	elseif rng:NextNumber() < t.BurstChance * erratic * dt then
		self._burstUntil = now + t.BurstTime
	end
	self:_publish("Gait", "")
	return scale
end

-- Rolling: spin like a wheel along the floor; gravity does the rest.
function TentacleCrawler._roll(self: TentacleCrawler, desired: Vector3, speed: number, maxForce: number)
	local flat = Vector3.new(desired.X, 0, desired.Z)
	local velocity = if flat.Magnitude > 1e-3 then flat.Unit * speed else Vector3.zero
	self._align.Enabled = false
	self._spin.Enabled = true
	self._spin.AngularVelocity = UP:Cross(velocity) / self.Radius
	local current = self.Ball.AssemblyLinearVelocity
	self._velocity.VectorVelocity = Vector3.new(velocity.X, current.Y, velocity.Z)
	local force = maxForce * self._tuning.RollGrip
	self._velocity.MaxAxesForce = Vector3.new(force, 0, force)
	if flat.Magnitude > 1e-3 then
		self._facing = flat.Unit -- face this way when it stops rolling
	end
end

function TentacleCrawler._move(self: TentacleCrawler, dt: number, position: Vector3)
	local t = self._tuning
	local bb = self.Blackboard
	local intent = bb.Intent
	local radius = self.Radius
	local maxForce = self.Ball.AssemblyMass * t.CrawlForce

	local desired = Vector3.zero
	if intent.Direction then
		desired = intent.Direction
	elseif intent.Goal then
		local toGoal = intent.Goal - position
		if toGoal.Magnitude > 0.5 then
			desired = toGoal.Unit
		end
	end

	-- Corridor centring: drift toward the side with more room.
	if intent.Center > 0 and bb.LeftDist and bb.Right and desired.Magnitude > 0 then
		local halfWidth = math.max((bb.LeftDist + bb.RightDist) * 0.5, 1)
		local offset = math.clamp((bb.RightDist - bb.LeftDist) * 0.5 / halfWidth, -1, 1)
		local nudged = desired + bb.Right * (offset * intent.Center)
		if nudged.Magnitude > 1e-3 then
			desired = nudged.Unit
		end
	end

	local now = time()
	local erratic = intent.Erratic or 0

	-- Swerve: weave side to side instead of a straight line.
	if t.ErraticEnabled and erratic > 0 and desired.Magnitude > 0 then
		local side = desired:Cross(Vector3.yAxis)
		if side.Magnitude > 1e-3 then
			local weave = noise(self._seed + 77, now * t.WeaveRate) * t.WeaveAmount * erratic
			desired = (desired + side.Unit * weave).Unit
		end
	end

	-- Door lane: steer back onto the opening's centre line.
	local lane = intent.Lane
	if lane and desired.Magnitude > 0 then
		local lateral = Vector3.new(position.X - lane.Center.X, 0, position.Z - lane.Center.Z):Dot(lane.Across)
		local corrected = desired - lane.Across * math.clamp(lateral * t.DoorLaneGain, -1.5, 1.5)
		if corrected.Magnitude > 1e-3 then
			desired = corrected.Unit
		end
	end

	local speed = t.CrawlSpeed * intent.SpeedScale * self._moveScale
	bb.WantsToMove = speed > 0.1 and desired.Magnitude > 0
	speed *= self:_gait(dt, now, erratic)

	if intent.Roll then
		self:_roll(desired, speed, maxForce)
		return
	end
	self._spin.Enabled = false
	self._align.Enabled = true

	local surfaceDistance, normal
	if intent.FloorOnly then
		-- Hold only the floor, so door frames don't drag it sideways.
		local floor = Workspace:Raycast(position, Vector3.new(0, -(radius + t.CrawlSenseRange), 0), self._rayParams)
		if floor then
			surfaceDistance, normal = floor.Distance, floor.Normal
		end
	else
		surfaceDistance, normal = self:_feelSurface(position, radius + t.CrawlSenseRange)
	end
	local move = desired
	if intent.Stick and surfaceDistance and normal then
		-- Slide along the surface we're on.
		local along = desired - normal * desired:Dot(normal)
		if along.Magnitude > 0.05 then
			move = along.Unit
		end

		-- A wall in the way: climb it (if this behaviour allows).
		if intent.AllowClimb and desired.Magnitude > 0 then
			local blocked = Workspace:Spherecast(position, radius * 0.9, desired * (radius + t.ClimbLookAhead), self._rayParams)
			if blocked and blocked.Normal:Dot(normal) < 0.8 then
				local wall = blocked.Normal
				local climbSign = if desired.Y < -0.5 then -1 else 1
				local up = Vector3.yAxis - wall * wall.Y
				local sideways = desired - wall * desired:Dot(wall)
				local climb = sideways + up * (climbSign * t.ClimbBias)
				if climb.Magnitude > 1e-3 then
					move = climb.Unit
				end
				self:_publish("Climbing", true)
			else
				self:_publish("Climbing", false)
			end
		end

		local gap = surfaceDistance - (radius + t.CrawlHover)
		local stick = -normal * math.clamp(gap * t.CrawlStick, -t.CrawlSpeed, t.CrawlSpeed)
		self._velocity.VectorVelocity = move * speed + stick
		self._velocity.MaxAxesForce = Vector3.one * maxForce
	else
		-- Nothing to hold (or letting go on purpose): fall with a little steering.
		local current = self.Ball.AssemblyLinearVelocity
		local steer = Vector3.new(desired.X, 0, desired.Z) * speed
		self._velocity.VectorVelocity = Vector3.new(steer.X, current.Y, steer.Z)
		local air = maxForce * t.AirControl
		self._velocity.MaxAxesForce = Vector3.new(air, 0, air)
	end

	-- Face where it's heading (slowly), with a slight creepy wobble.
	local flat = Vector3.new(move.X, 0, move.Z)
	if flat.Magnitude > 0.1 then
		self._facing = self._facing:Lerp(flat.Unit, math.min(1, dt * 3))
	end
	if self._facing.Magnitude > 1e-3 then
		local wobble = CFrame.Angles(math.sin(now * 1.3) * 0.15, 0, math.sin(now * 0.9) * 0.2)
		self._align.CFrame = CFrame.lookAt(Vector3.zero, self._facing.Unit) * wobble
	end
end

---------------------------------------------------------------------------
-- Frame
---------------------------------------------------------------------------
function TentacleCrawler.Step(self: TentacleCrawler, dt: number)
	local t = self._tuning
	local bb = self.Blackboard
	local position = self.Ball.Position
	local now = time()

	if not t.CrawlEnabled then
		self._velocity.MaxAxesForce = Vector3.zero
		self:_publish("Behavior", "Off")
		return
	end

	local target, characters, revealed = nearestTarget(position, t.AggroRange, t)
	table.insert(characters, self.Ball)
	self._rayParams.FilterDescendantsInstances = characters

	-- Where the route should lead: the player, or where they were last seen.
	local intentTarget: Vector3? = bb.Intent.NavTarget
	local navTarget: Vector3? = intentTarget or (if target then target.Position else nil)
	if navTarget == nil and bb.LastSeen and now - (bb.LastSeenTime or -math.huge) < t.SearchTime then
		navTarget = bb.LastSeen
	end

	-- Recovery (inside geometry / wedged) overrides everything else.
	local command, teleported = self._recovery:Step(dt, now, bb, characters)
	if teleported then
		self._probe:Abort(Workspace:GetServerTimeNow())
		self._grapple:Cancel(now)
		self._strike:Stop(now, bb, 0.5)
		table.clear(self._waypoints)
		self._nextPathTime = 0
		self:_publish("Teleports", self._recovery.Teleports)
	end
	if t.PublishBrainDebug then
		self:_publishRecovery()
	end
	if command then
		self._probe:Abort(Workspace:GetServerTimeNow())
		self._grapple:Cancel(now)
		self._strike:Stop(now, bb, 0.5)
		self:_publish("Behavior", command.Behavior)
		self:_publish("Stuck", true)
		self:_drive(command.Target, command.Speed, position)
		return
	end

	local intent = bb.Intent
	local targetMoved = navTarget ~= nil
		and self._pathTarget ~= nil
		and (navTarget - self._pathTarget).Magnitude > t.RepathTargetMove
	if navTarget and (now >= self._nextPathTime or intent.Repath or targetMoved) then
		self._nextPathTime = now + t.PathInterval
		local from = position + (if intent.Repath and intent.RepathOffset then intent.RepathOffset else Vector3.zero)
		intent.Repath = false
		self:_requestPath(from, navTarget)
	end

	-- Think a few times a second.
	self._thinkTimer += dt
	local thinkInterval = 1 / math.max(t.ThinkRate, 1)
	if self._thinkTimer >= thinkInterval then
		local thinkDt = self._thinkTimer
		self._thinkTimer = 0
		bb.ThinkDt = thinkDt

		bb.Position = position
		bb.Now = now
		bb.PathGoal = self:_pathGoal(position)
		local aim = bb.PathGoal or navTarget
		local goalDirection = if aim and (aim - position).Magnitude > 1e-3 then (aim - position).Unit else Vector3.zero
		CrawlerSenses.Sense(bb, {
			Position = position,
			Radius = self.Radius,
			GoalDirection = goalDirection,
			Waypoints = self._waypoints,
			WaypointIndex = self._waypointIndex,
			Target = target,
			Revealed = revealed,
			RayParams = self._rayParams,
			Tuning = t,
			Now = now,
		})
		self._brain:Tick(bb, thinkDt)
		self._hide:Step(bb, now, thinkDt, position, target, revealed)

		self:_publish("Behavior", bb.Intent.Behavior)
		self:_publish("Context", bb.Context)
		self:_publish("Stuck", bb.Stuck == true)
		if t.PublishBrainDebug then
			self:_publishDebug("BrainTrace", table.concat(self._brain.Tree.Trace, " > "))
			self:_publishDebug("SenseLeft", math.round(bb.LeftDist))
			self:_publishDebug("SenseRight", math.round(bb.RightDist))
			self:_publishDebug("SenseAhead", math.round(bb.AheadDist))
			self:_publishDebug("Heading", round(bb.Heading))
			self:_publishDebug("NavGoal", if bb.Intent.Goal then round(bb.Intent.Goal) else nil)
			self:_publishDebug("LastSeen", if bb.LastSeen then round(bb.LastSeen) else nil)
			local door = bb.ActiveDoor or bb.DoorFound
			self:_publishDebug("DoorCenter", if door then round(door.Center) else nil)
			self:_publishDebug("DoorAcross", if door then door.Across * (door.Width / 2) else nil)
			self:_publishDebug("DoorNormal", if door then door.Normal else nil)
			self:_publishDebug("DoorInfo", if door then string.format("%s %.1f wide", door.Source, door.Width) else nil)
		end
	end

	-- Strike: the brain holds it still (SpeedScale 0) facing the player while
	-- the volley runs. Something more important took over: stop it.
	local strike = self._strike
	if strike:IsActive() and bb.Intent.Behavior ~= "Strike" then
		strike:Stop(now, bb, 0.5)
	end
	local strikeContext = self._strikeContext
	strikeContext.Position = position
	strikeContext.Target = target
	strike:Step(now, strikeContext)
	if t.PublishBrainDebug then
		self:_publishDebug("StrikeAim", if strike.LastAim then round(strike.LastAim) else nil)
	end
	local probe = self._probe
	local serverNow = Workspace:GetServerTimeNow()
	if strike:IsActive() or bb.StrikeRequest == true then
		probe:Abort(serverNow)
		self._grapple:Cancel(now)
		self._moveScale = 1
		self:_move(dt, position)
		return
	end

	-- Probe: while idling / prowling / waiting it may stop and feel around
	-- with one limb (it stays still until the limb is back).
	local behavior = bb.Intent.Behavior
	local base = if typeof(behavior) == "string" then string.match(behavior, "^[^:]+") else nil
	local probeContext = self._probeContext
	probeContext.Position = position
	probeContext.Allowed = (base == "Idle" or base == "Prowl" or base == "DoorWait") and bb.CanSee ~= true
	probe:Step(serverNow, probeContext)
	if probe:IsActive() then
		self._grapple:Cancel(now)
		self._moveScale = 0
		self:_move(dt, position)
		return
	end

	-- Grapple: brace while the limb flies out, then get hauled along it.
	local grappleContext = self._grappleContext
	grappleContext.Position = position
	grappleContext.Waypoints = self._waypoints -- replaced on each new path
	grappleContext.WaypointIndex = self._waypointIndex
	local grapple = self._grapple:Step(dt, now, grappleContext)
	if t.PublishBrainDebug then
		local aim = self._grapple.Aim
		self:_publishDebug("GrappleAim", if aim then round(aim) else nil)
	end
	if grapple and grapple.Pull then
		self:_publish("Climbing", false)
		self:_drive(grapple.Target, grapple.Speed, position)
		local flat = Vector3.new(grapple.Target.X - position.X, 0, grapple.Target.Z - position.Z)
		if flat.Magnitude > 0.1 then
			self._facing = flat.Unit
			self._align.CFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
		end
		return
	end
	self._moveScale = if grapple then grapple.BraceScale else 1
	self:_move(dt, position)
end

-- Straight at the target, ignoring gravity, no brain (recovery, grapple pull).
function TentacleCrawler._drive(self: TentacleCrawler, target: Vector3, speed: number, position: Vector3)
	self._spin.Enabled = false
	self._align.Enabled = true
	local offset = target - position
	local velocity = if offset.Magnitude > 0.2 then offset.Unit * math.min(speed, offset.Magnitude * 4) else Vector3.zero
	self._velocity.VectorVelocity = velocity
	self._velocity.MaxAxesForce = Vector3.one * (self.Ball.AssemblyMass * self._tuning.CrawlForce)
end

function TentacleCrawler._publishRecovery(self: TentacleCrawler)
	local recovery = self._recovery
	self:_publishPoints("SafeSpot", recovery.SafeSpots)
	self:_publishDebug("RecoverTarget", if recovery.Phase ~= "None" then recovery.Target else nil)
end

function TentacleCrawler.Destroy(self: TentacleCrawler)
	self._trove:Destroy()
end

return TentacleCrawler
