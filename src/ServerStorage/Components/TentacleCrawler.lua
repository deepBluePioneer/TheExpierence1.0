--!strict
--[[
	TentacleCrawler (server)

	Moves one tentacle ball by crawling over surfaces, steered by a behaviour
	tree that reacts to the space it's in (stairs, doorways, corridors, ledges)
	and gets itself unstuck.

	  CrawlerSenses  reads the space around it into a blackboard (ThinkRate/s)
	  CrawlerBrain   behaviour tree: picks a behaviour, writes bb.Intent
	  this module    pathfinding + turning Intent into physics every Heartbeat

	The ball stays an unanchored physics part driven by a LinearVelocity and an
	AlignOrientation, so clients see it interpolated smoothly and the engine
	handles contacts. It publishes Behavior / Context / Stuck attributes (limbs
	react to these on the client) and, if PublishBrainDebug, extra attributes
	the debug panel draws.
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local CrawlerSenses = require(script.Parent.CrawlerSenses)
local CrawlerBrain = require(script.Parent.CrawlerBrain)

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local SENSE_RAYS = 18
local MAX_PUBLISHED_POINTS = 12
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
		_thinkTimer = 0,
		_facing = ball.CFrame.LookVector,
		_published = {},
	}
	return setmetatable(self, TentacleCrawler)
end

-- Attributes only change when the value does (they replicate to every client).
function TentacleCrawler._publish(self: TentacleCrawler, name: string, value: any)
	if self._published[name] ~= value then
		self._published[name] = value
		self.Ball:SetAttribute(name, value)
	end
end

local function round(v: Vector3): Vector3
	return Vector3.new(math.round(v.X * 2) / 2, math.round(v.Y * 2) / 2, math.round(v.Z * 2) / 2)
end

local function nearestTarget(position: Vector3, range: number): (BasePart?, { Instance })
	local best, bestDistance = nil, range
	local characters = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		if character then
			table.insert(characters, character)
			local root = character:FindFirstChild("HumanoidRootPart")
			local humanoid = character:FindFirstChildOfClass("Humanoid")
			if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
				local distance = (root.Position - position).Magnitude
				if distance < bestDistance then
					best, bestDistance = root, distance
				end
			end
		end
	end
	return best, characters
end

---------------------------------------------------------------------------
-- Pathfinding
---------------------------------------------------------------------------
function TentacleCrawler._requestPath(self: TentacleCrawler, from: Vector3, to: Vector3)
	if self._pathPending then
		return
	end
	self._pathPending = true
	local radius = self.Radius
	local path = PathfindingService:CreatePath({
		AgentRadius = radius + 0.5,
		AgentHeight = radius * 2,
		AgentCanJump = true,
		WaypointSpacing = 5,
	})
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local ok, err = pcall(function()
			path:ComputeAsync(from, to)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			resolve(path:GetWaypoints())
		else
			reject(err or path.Status)
		end
	end)
		:andThen(function(waypoints)
			self._pathTrove:Clean()
			self._waypoints = waypoints
			self._waypointIndex = math.min(2, #waypoints)
			-- Something moved into the route: get a new one right away.
			self._pathTrove:Connect(path.Blocked, function(blockedIndex: number)
				if blockedIndex >= self._waypointIndex then
					self._nextPathTime = 0
				end
			end)
			self:_publishPath()
		end)
		:catch(function()
			table.clear(self._waypoints) -- head straight at the target instead
			self:_publishPath()
		end)
		:finally(function()
			self._pathPending = false
		end))
end

function TentacleCrawler._publishPath(self: TentacleCrawler)
	if not self._tuning.PublishBrainDebug then
		return
	end
	local parts = {}
	for i = self._waypointIndex, math.min(#self._waypoints, self._waypointIndex + MAX_PUBLISHED_POINTS - 1) do
		local p = self._waypoints[i].Position
		table.insert(parts, string.format("%.1f,%.1f,%.1f", p.X, p.Y, p.Z))
	end
	self:_publish("PathPoints", table.concat(parts, ";"))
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

	local speed = t.CrawlSpeed * intent.SpeedScale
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

	local target, characters = nearestTarget(position, t.AggroRange)
	table.insert(characters, self.Ball)
	self._rayParams.FilterDescendantsInstances = characters

	-- Where the route should lead: the player, or where they were last seen.
	local intentTarget: Vector3? = bb.Intent.NavTarget
	local navTarget: Vector3? = intentTarget or (if target then target.Position else nil)
	if navTarget == nil and bb.LastSeen and now - (bb.LastSeenTime or -math.huge) < t.SearchTime then
		navTarget = bb.LastSeen
	end

	local intent = bb.Intent
	if navTarget and (now >= self._nextPathTime or intent.Repath) then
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
			RayParams = self._rayParams,
			Tuning = t,
			Now = now,
		})
		self._brain:Tick(bb, thinkDt)

		self:_publish("Behavior", bb.Intent.Behavior)
		self:_publish("Context", bb.Context)
		self:_publish("Stuck", bb.Stuck == true)
		if t.PublishBrainDebug then
			self:_publish("BrainTrace", table.concat(self._brain.Tree.Trace, " > "))
			self:_publish("SenseLeft", math.round(bb.LeftDist))
			self:_publish("SenseRight", math.round(bb.RightDist))
			self:_publish("SenseAhead", math.round(bb.AheadDist))
			self:_publish("Heading", round(bb.Heading))
			self:_publish("NavGoal", if bb.Intent.Goal then round(bb.Intent.Goal) else nil)
			self:_publish("LastSeen", if bb.LastSeen then round(bb.LastSeen) else nil)
			local door = bb.ActiveDoor or bb.DoorFound
			self:_publish("DoorCenter", if door then round(door.Center) else nil)
			self:_publish("DoorAcross", if door then door.Across * (door.Width / 2) else nil)
			self:_publish("DoorNormal", if door then door.Normal else nil)
			self:_publish("DoorInfo", if door then string.format("%s %.1f wide", door.Source, door.Width) else nil)
		end
	end

	self:_move(dt, position)
end

function TentacleCrawler.Destroy(self: TentacleCrawler)
	self._trove:Destroy()
end

return TentacleCrawler
