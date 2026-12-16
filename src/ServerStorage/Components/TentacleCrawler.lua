--!strict
--[[
	TentacleCrawler (server)

	Moves one tentacle ball toward the nearest player by crawling over surfaces
	instead of rolling. The ball stays an unanchored physics part (so clients see
	it interpolated smoothly and the engine handles contacts), driven by a
	LinearVelocity and kept upright-ish by an AlignOrientation.

	Each Heartbeat:
	  1. pick a goal: the next path waypoint, or the player directly when close
	     and in sight (path recomputed every PathInterval, off-thread via Promise)
	  2. sense the nearest surface with a ring of rays
	  3. on a surface: slide along it toward the goal; if a wall blocks the way,
	     climb it; hug the surface with a small spring (walls, ceilings too)
	  4. no surface within reach: let gravity take it (limited air control)

	The client's worms sell this: limbs reach out, grab surfaces ahead and hold
	on while the body passes (TentacleBall component).
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local SENSE_RAYS = 18

-- Directions spread over a sphere, for sensing the nearest surface.
local SENSE_DIRECTIONS = {}
for i = 1, SENSE_RAYS do
	local y = 1 - (i - 0.5) / SENSE_RAYS * 2
	local ring = math.sqrt(math.max(0, 1 - y * y))
	local phi = i * GOLDEN_ANGLE
	table.insert(SENSE_DIRECTIONS, Vector3.new(math.cos(phi) * ring, y, math.sin(phi) * ring))
end

local TentacleCrawler = {}
TentacleCrawler.__index = TentacleCrawler

type CrawlerData = {
	Ball: BasePart,
	Radius: number,
	State: string,
	_tuning: { [string]: any },
	_trove: any,
	_velocity: LinearVelocity,
	_align: AlignOrientation,
	_rayParams: RaycastParams,
	_waypoints: { PathWaypoint },
	_waypointIndex: number,
	_nextPathTime: number,
	_pathPending: boolean,
	_facing: Vector3,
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

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	local self: CrawlerData = {
		Ball = ball,
		Radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2,
		State = "Idle",
		_tuning = tuning,
		_trove = trove,
		_velocity = velocity,
		_align = align,
		_rayParams = rayParams,
		_waypoints = {},
		_waypointIndex = 1,
		_nextPathTime = 0,
		_pathPending = false,
		_facing = ball.CFrame.LookVector,
	}
	return setmetatable(self, TentacleCrawler)
end

function TentacleCrawler._setState(self: TentacleCrawler, state: string)
	if self.State ~= state then
		self.State = state
		self.Ball:SetAttribute("CrawlState", state) -- clients and debug can read it
	end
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

-- Recompute the path off-thread; the result lands whenever it's ready.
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
		WaypointSpacing = 6,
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
			self._waypoints = waypoints
			self._waypointIndex = math.min(2, #waypoints)
		end)
		:catch(function()
			table.clear(self._waypoints) -- fall back to heading straight at the player
		end)
		:finally(function()
			self._pathPending = false
		end))
end

function TentacleCrawler._goal(self: TentacleCrawler, position: Vector3, target: BasePart): Vector3
	local t = self._tuning
	local targetPosition = target.Position

	-- Close and in plain sight: go straight for them.
	local toTarget = targetPosition - position
	if toTarget.Magnitude <= t.DirectChaseDistance then
		local hit = Workspace:Raycast(position, toTarget, self._rayParams)
		if hit == nil then
			return targetPosition
		end
	end

	-- Otherwise follow the path; skip waypoints we've reached.
	local waypoints = self._waypoints
	while self._waypointIndex <= #waypoints do
		local waypoint = waypoints[self._waypointIndex].Position + Vector3.new(0, self.Radius, 0)
		local flat = Vector3.new(waypoint.X - position.X, 0, waypoint.Z - position.Z)
		if flat.Magnitude > self.Radius + 1.5 or math.abs(waypoint.Y - position.Y) > self.Radius * 2.5 then
			return waypoint
		end
		self._waypointIndex += 1
	end
	return targetPosition
end

-- Nearest surface within reach: distance from the ball's centre and its normal.
function TentacleCrawler._sense(self: TentacleCrawler, position: Vector3, range: number): (number?, Vector3?)
	local bestDistance, bestNormal = nil, nil
	for _, direction in SENSE_DIRECTIONS do
		local hit = Workspace:Raycast(position, direction * range, self._rayParams)
		if hit and (bestDistance == nil or hit.Distance < bestDistance) then
			bestDistance, bestNormal = hit.Distance, hit.Normal
		end
	end
	return bestDistance, bestNormal
end

function TentacleCrawler.Step(self: TentacleCrawler, dt: number)
	local t = self._tuning
	local ball = self.Ball
	local position = ball.Position
	local radius = self.Radius
	local mass = ball.AssemblyMass
	local maxForce = mass * t.CrawlForce

	if not t.CrawlEnabled then
		self._velocity.MaxAxesForce = Vector3.zero
		self:_setState("Off")
		return
	end

	local target, characters = nearestTarget(position, t.AggroRange)
	table.insert(characters, ball)
	self._rayParams.FilterDescendantsInstances = characters

	local now = time()
	if target and now >= self._nextPathTime then
		self._nextPathTime = now + t.PathInterval
		self:_requestPath(position, target.Position)
	end

	local surfaceDistance, normal = self:_sense(position, radius + t.CrawlSenseRange)
	local supported = surfaceDistance ~= nil and normal ~= nil

	local desired = Vector3.zero
	if target then
		local toGoal = self:_goal(position, target) - position
		if toGoal.Magnitude > 0.5 then
			desired = toGoal.Unit
		end
	end

	local move = Vector3.zero
	local state = if target then "Crawl" else "Idle"
	if supported and normal and surfaceDistance then
		-- Slide along the surface we're on.
		local along = desired - normal * desired:Dot(normal)
		move = if along.Magnitude > 0.05 then along.Unit else desired

		-- Something in the way? Climb it.
		if desired.Magnitude > 0 then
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
				state = "Climb"
			end
		end

		-- Hug the surface: spring toward a small gap.
		local gap = surfaceDistance - (radius + t.CrawlHover)
		local stick = -normal * math.clamp(gap * t.CrawlStick, -t.CrawlSpeed, t.CrawlSpeed)
		self._velocity.VectorVelocity = move * t.CrawlSpeed + stick
		self._velocity.MaxAxesForce = Vector3.one * maxForce
	else
		-- Nothing to hold: fall, with a little steering.
		local current = ball.AssemblyLinearVelocity
		local steer = Vector3.new(desired.X, 0, desired.Z) * t.CrawlSpeed
		self._velocity.VectorVelocity = Vector3.new(steer.X, current.Y, steer.Z)
		local air = maxForce * t.AirControl
		self._velocity.MaxAxesForce = Vector3.new(air, 0, air)
		state = "Fall"
	end
	self:_setState(state)

	-- Turn to face where it's heading (slowly), with a slight creepy roll.
	local flat = Vector3.new(move.X, 0, move.Z)
	if flat.Magnitude > 0.1 then
		self._facing = self._facing:Lerp(flat.Unit, math.min(1, dt * 3))
	end
	if self._facing.Magnitude > 1e-3 then
		local wobble = CFrame.Angles(math.sin(now * 1.3) * 0.15, 0, math.sin(now * 0.9) * 0.2)
		self._align.CFrame = CFrame.lookAt(Vector3.zero, self._facing.Unit) * wobble
	end
end

function TentacleCrawler.Destroy(self: TentacleCrawler)
	self._trove:Destroy()
end

return TentacleCrawler
