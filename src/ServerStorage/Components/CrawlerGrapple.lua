--!strict
--[[
	CrawlerGrapple (server)

	Grapple-pull locomotion for the tentacle ball. Now and then, instead of
	crawling, it shoots one limb ahead along its route; the tip sticks to
	whatever it hits and the ball is hauled along the line to it.

	  None   crawling. Every GrappleCheckInterval it may aim: the furthest
	         route waypoint it can see (or the brain's goal), a ray from the
	         body that way. It fires only if the hit is far enough
	         (GrappleMinDistance), on something that won't move (not a door)
	         and the body fits along the line.
	  Shoot  the limb is flying out (distance / GrappleShootSpeed seconds);
	         the ball braces, crawling at GrappleBraceScale.
	  Pull   driven straight at the anchor, speeding up to GrapplePullSpeed.
	         (one radius off the surface). Lets go GrappleRelease from there, on a timeout, when the line gets
	         blocked or when it stops making progress; then cools down.

	Only for travelling behaviours (chase, search, prowl, corridor), never in
	doorways or while stuck. Recovery always wins (Cancel).

	Published for the clients (the limb animation): Grapple ("Shoot" | "Pull"
	| ""), GrappleAnchor, GrappleStart (server time the shot left) and
	GrappleShootTime.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

local CrawlerGrapple = {}
CrawlerGrapple.__index = CrawlerGrapple

local AIM_LOOKAHEAD = 12 -- route waypoints considered when aiming
local LINE_CHECK_INTERVAL = 0.15 -- seconds between blocked-line checks while pulling
local STALL_SPEED = 2 -- slower than this while pulling = not getting anywhere
local STALL_TIME = 0.4

-- Behaviours (before any ":") that may grapple.
local TRAVELLING = { Chase = true, Search = true, Prowl = true, Corridor = true }

export type State = "None" | "Shoot" | "Pull"

-- What the crawler should do this frame.
export type Command = {
	Pull: boolean, -- true: drive at Target at Speed; false: crawl at BraceScale
	Target: Vector3,
	Speed: number,
	BraceScale: number,
}

export type Context = {
	Position: Vector3,
	Blackboard: { [string]: any },
	RayParams: RaycastParams,
	Waypoints: { PathWaypoint },
	WaypointIndex: number,
}

type Publish = (name: string, value: any) -> ()

type GrappleData = {
	Ball: BasePart,
	Radius: number,
	State: State,
	Anchor: Vector3?, -- where the tip sticks
	PullTarget: Vector3?, -- where the body is hauled to
	Aim: Vector3?, -- last point it aimed at (debug)
	_tuning: { [string]: any },
	_publish: Publish,
	_rng: Random,
	_nextCheck: number,
	_readyAt: number,
	_stateStart: number,
	_shootTime: number,
	_timeout: number,
	_speed: number,
	_nextLineCheck: number,
	_stallTime: number,
}

export type CrawlerGrapple = typeof(setmetatable({} :: GrappleData, CrawlerGrapple))

function CrawlerGrapple.new(ball: BasePart, radius: number, tuning: { [string]: any }, publish: Publish): CrawlerGrapple
	local self: GrappleData = {
		Ball = ball,
		Radius = radius,
		State = "None",
		Anchor = nil,
		PullTarget = nil,
		Aim = nil,
		_tuning = tuning,
		_publish = publish,
		_rng = Random.new(),
		_nextCheck = 0,
		_readyAt = 0,
		_stateStart = 0,
		_shootTime = 0,
		_timeout = 0,
		_speed = 0,
		_nextLineCheck = 0,
		_stallTime = 0,
	}
	return setmetatable(self, CrawlerGrapple)
end

local function isMoving(part: Instance): boolean
	local node: Instance? = part
	while node and node ~= Workspace do
		if CollectionService:HasTag(node, Tags.Door) then
			return true
		end
		node = node.Parent
	end
	return false
end

-- Is this behaviour / space somewhere it may grapple?
local function allowed(bb: { [string]: any }): boolean
	local behavior = bb.Intent.Behavior
	local base = if typeof(behavior) == "string" then string.match(behavior, "^[^:]+") else nil
	return base ~= nil
		and TRAVELLING[base] == true
		and bb.Context ~= "Doorway"
		and bb.Context ~= "Stairs"
		and bb.Stuck ~= true
		and bb.WantsToMove == true
end

-- Where along the route to aim: the furthest waypoint it can see, in range.
function CrawlerGrapple._aimPoint(self: CrawlerGrapple, ctx: Context): Vector3?
	local t = self._tuning
	local position = ctx.Position
	local lift = Vector3.new(0, self.Radius * 0.5, 0)
	local waypoints = ctx.Waypoints
	local last = math.min(#waypoints, ctx.WaypointIndex + AIM_LOOKAHEAD)
	for i = last, ctx.WaypointIndex, -1 do
		local point = waypoints[i].Position + lift
		local offset = point - position
		local distance = offset.Magnitude
		if distance >= t.GrappleMinDistance and distance <= t.GrappleRange then
			if Workspace:Raycast(position, offset, ctx.RayParams) == nil then
				return point
			end
		end
	end
	local goal = ctx.Blackboard.Intent.Goal
	if typeof(goal) == "Vector3" and (goal - position).Magnitude >= t.GrappleMinDistance then
		return goal
	end
	return nil
end

-- Looks for something to shoot at. Returns where the tip sticks and where
-- the body is hauled to (one radius off the surface, so a floor anchor doesn't
-- drag it into the floor), and the shot's length.
function CrawlerGrapple._findAnchor(self: CrawlerGrapple, ctx: Context): (Vector3?, Vector3?, number)
	local t = self._tuning
	local aim = self:_aimPoint(ctx)
	self.Aim = aim
	if aim == nil then
		return nil, nil, 0
	end
	local position = ctx.Position
	-- First a little up (walls, ceilings ahead); if that finds nothing in
	-- range (a long straight corridor), the floor under the aim point.
	local ground = aim - Vector3.new(0, self.Radius, 0)
	local candidates = {
		(aim - position).Unit + Vector3.new(0, t.GrappleUpBias, 0) + self._rng:NextUnitVector() * t.GrappleSpread,
		ground - position,
	}
	for _, direction in candidates do
		if direction.Magnitude < 1e-3 then
			continue
		end
		direction = direction.Unit
		local hit = Workspace:Raycast(position, direction * t.GrappleRange, ctx.RayParams)
		if hit == nil or hit.Distance < t.GrappleMinDistance or isMoving(hit.Instance) then
			continue
		end
		local target = hit.Position + hit.Normal * self.Radius
		if self:_lineBlocked(position, target, ctx.RayParams) then
			continue
		end
		return hit.Position, target, hit.Distance
	end
	return nil, nil, 0
end

-- Does the body fit along the line to the pull target (up to where it lets go)?
function CrawlerGrapple._lineBlocked(self: CrawlerGrapple, from: Vector3, target: Vector3, rayParams: RaycastParams): boolean
	local offset = target - from
	local travel = offset.Magnitude - self._tuning.GrappleRelease
	if travel <= 0.5 then
		return false
	end
	return Workspace:Spherecast(from, self.Radius * 0.7, offset.Unit * travel, rayParams) ~= nil
end

function CrawlerGrapple._setState(self: CrawlerGrapple, state: State, now: number)
	self.State = state
	self._stateStart = now
	self._publish("Grapple", if state == "None" then "" else state)
end

-- Lets go (or gives up): back to crawling after the cooldown.
function CrawlerGrapple.Cancel(self: CrawlerGrapple, now: number)
	if self.State == "None" then
		return
	end
	self.Anchor = nil
	self.PullTarget = nil
	self._readyAt = now + self._tuning.GrappleCooldown
	self:_setState("None", now)
end

function CrawlerGrapple._start(self: CrawlerGrapple, anchor: Vector3, target: Vector3, distance: number, now: number)
	local t = self._tuning
	self.Anchor = anchor
	self.PullTarget = target
	self._shootTime = distance / math.max(t.GrappleShootSpeed, 1)
	self._timeout = distance / math.max(t.GrapplePullSpeed, 1) * 2 + 1
	self._speed = 0
	self._stallTime = 0
	self._publish("GrappleAnchor", anchor)
	self._publish("GrappleStart", Workspace:GetServerTimeNow())
	self._publish("GrappleShootTime", self._shootTime)
	self:_setState("Shoot", now)
end

function CrawlerGrapple.Step(self: CrawlerGrapple, dt: number, now: number, ctx: Context): Command?
	local t = self._tuning
	local bb = ctx.Blackboard
	if not t.GrappleEnabled then
		self:Cancel(now)
		return nil
	end

	if self.State == "None" then
		if now < self._readyAt or now < self._nextCheck then
			return nil
		end
		self._nextCheck = now + t.GrappleCheckInterval
		if not allowed(bb) or self._rng:NextNumber() > t.GrappleChance then
			return nil
		end
		local anchor, target, distance = self:_findAnchor(ctx)
		if anchor == nil or target == nil then
			return nil
		end
		self:_start(anchor, target, distance, now)
	end

	local anchor = self.PullTarget :: Vector3
	if self.State == "Shoot" then
		if now - self._stateStart >= self._shootTime then
			self:_setState("Pull", now)
			self._speed = Vector3.new(self.Ball.AssemblyLinearVelocity.X, 0, self.Ball.AssemblyLinearVelocity.Z).Magnitude
			self._nextLineCheck = now + LINE_CHECK_INTERVAL
		else
			return { Pull = false, Target = anchor, Speed = 0, BraceScale = t.GrappleBraceScale }
		end
	end

	-- Pull
	local remaining = (anchor - ctx.Position).Magnitude
	if remaining <= t.GrappleRelease or now - self._stateStart > self._timeout then
		self:Cancel(now)
		return nil
	end
	if now >= self._nextLineCheck then
		self._nextLineCheck = now + LINE_CHECK_INTERVAL
		if self:_lineBlocked(ctx.Position, anchor, ctx.RayParams) then
			self:Cancel(now)
			return nil
		end
	end
	if now - self._stateStart > STALL_TIME and self.Ball.AssemblyLinearVelocity.Magnitude < STALL_SPEED then
		self._stallTime += dt
		if self._stallTime > STALL_TIME then
			self:Cancel(now)
			return nil
		end
	else
		self._stallTime = 0
	end
	self._speed = math.min(t.GrapplePullSpeed, self._speed + t.GrapplePullAccel * dt)
	return { Pull = true, Target = anchor, Speed = self._speed, BraceScale = 1 }
end

function CrawlerGrapple.Destroy(self: CrawlerGrapple)
	self.Anchor = nil
end

return CrawlerGrapple
