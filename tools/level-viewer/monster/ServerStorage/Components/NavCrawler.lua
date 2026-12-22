--!strict
--[[
	NavCrawler (server): the proving grounds' ball monster. Wander is its only
	behaviour.

	Every leg of movement is one TRACK: a smooth line of samples, each a
	position for the ball's centre and the normal of the surface under it.
	  Floors:  waypoints from PathfindingService (the navigation mesh).
	  Walls and ceilings: climb routes (ClimbRoutes). A route's two ends are
	      joined by a PathfindingLink (Label = Config.LinkLabel), so a path can
	      use it; where it does, the link's two waypoints are replaced by the
	      route's points.
	The points are offset by the ball's radius along their normals, smoothed
	with a Hermite (Catmull-Rom style) spline and resampled evenly. The ball
	then rides the track at a speed that eases in and out: an AlignPosition
	holds it on the track (gravity included, so it can hang from a ceiling)
	and an AlignOrientation keeps its top on the surface normal, facing the
	way it goes. It has no collisions, so it never snags on a corner.

	Gait (Config.Gait): "Spider" holds the body SpiderLift above the surface and
	walks at a steady speed. The body is never turned upright to the surface:
	it keeps its own orientation, rolling slowly (SpiderRoll) as it goes, and
	the client uses whichever limbs face the surface as IK legs (attributes
	SpiderLegs, SurfaceNormal), so coming off a wall it just walks on new limbs. "Stroke" is described next.

	Stroke gait: it moves in strokes (StrokeReach + StrokePull seconds). While
	reaching the body nearly stops and the client plants hands on the track
	ahead (PlantAt); while pulling it surges toward them, leans in and turns
	(from its facing at the stroke's start to the track's direction at the
	plant point), so turns look hauled round by the hands. Speed over a stroke
	averages the cruise speed.

	Behaviour (Config.Behavior): "Reach" keeps it where it is and sends a
	snaking arm out along the navigation mesh and climb links (NavArm).
	"Grapple" keeps it where it is and fires arms at a player's hands and
	feet, sticking the ones it catches (NavGrapple). "Caged" keeps it where it
	is and grapples the inside of its glass box (NavCage). "CageCrack" hammers
	one pane of the box at a time, cracking it (NavCageCrack); "CageBreak"
	does that until a pane is cracked enough, then shatters it (NavCageBreak). "Wander" is below.

	Wander: rest (IdleMin..IdleMax s), then either walk to a random spot on the
	floor or take a random climb route over a wall or ceiling, sometimes
	stopping partway to hang there (HangChance).

	Attributes it publishes on the ball (the client limbs react to them):
	  Behavior  "Wander" | "Idle" | "Hang"
	  Context   "Floor" | "Wall" | "Ceiling"
	  Climbing  true on walls and ceilings (limbs use the climb grab profile)
	  Gait      "Pause" while resting or hanging
	  Stuck     always false (kept for the client's debug readout)
	  Stroking     true while it moves in strokes (false when resting or hanging)
	  StrokeStart  server time (workspace:GetServerTimeNow) the current stroke began
	  StrokeReach, StrokePull  that stroke's phase lengths (s)
	  PlantAt, PlantNormal     the surface point on the track ahead where the
	               hands plant this stroke, and the surface normal there
	  StrokeTurn   radians this stroke turns about the surface normal (+ = left)
	  SpiderLegs   true with the spider gait: the client walks the bottom limbs as legs
	  SpiderLift   that gait's body height above the surface, past the radius (studs)
	  SurfaceNormal  the normal of the surface it is on (the ball's own up is not)
]]

local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local SPIDER = Config.Gait == "Spider"
local ClimbRoutes = require(script.Parent.ClimbRoutes)
local NavArm = require(script.Parent.NavArm)
local NavGrapple = require(script.Parent.NavGrapple)
local NavCage = require(script.Parent.NavCage)
local NavCageCrack = require(script.Parent.NavCageCrack)
local NavCageBreak = require(script.Parent.NavCageBreak)
local NavCageEscape = require(script.Parent.NavCageEscape)
local NavHunt = require(script.Parent.NavHunt)

-- Behaviours that keep the ball where it is and act from there. Each has
-- new(ball), Step(feet, center), IsEmerging() and Destroy(). Anything else
-- (Wander) is NavCrawler's own walking.
-- A stay behaviour may also ask to be walked somewhere (CageEscape): its
-- optional WalkTo() returns the points to walk through (rough positions;
-- each is put on the floor under it) and the place to end up. NavCrawler
-- walks it there with its Wander walking (a nav-mesh path from the last
-- point to the goal, or straight there if there is none), then calls its
-- optional Arrived() and keeps it in place again.
--
-- A behaviour that is on the move most of the time (Hunt) has Steer instead:
-- called every step, walking or not, it may answer with an order. { Goal, Pace }
-- walks there along the navigation mesh; "Halt" brakes to a stop. An order also
-- cuts short the walk it is on, without a stop, but only on a floor: State says
-- OnFloor, and Busy while the way is still being worked out (no orders then).
-- Arrived(true) follows at the goal or after a halt, Arrived(false) when there
-- is no way or it got stuck. It never cuts straight through walls.
type SteerState = { Feet: Vector3, Center: Vector3, Heading: Vector3, OnFloor: boolean, Moving: boolean, Busy: boolean }
type Order = { Goal: Vector3, Pace: number }
type StayBehavior = {
	Steer: ((self: any, state: SteerState, dt: number) -> any)?,
	Step: (self: any, feet: Vector3, center: Vector3) -> (),
	IsEmerging: (self: any) -> boolean,
	Destroy: (self: any) -> (),
	WalkTo: ((self: any) -> ({ Vector3 }?, Vector3?))?,
	WalkSpeed: ((self: any) -> number)?, -- optional: how much faster than Wander it walks (1 = the same)
	Arrived: ((self: any, ok: boolean?) -> ())?,
}
local STAY_BEHAVIORS: { [string]: { new: (ball: BasePart) -> any } } = {
	Reach = NavArm, -- the snaking / hunting arm
	Grapple = NavGrapple, -- the grab attack at a player's hands and feet
	Caged = NavCage, -- shut in the glass box, grappling the glass all round
	CageCrack = NavCageCrack, -- shut in the glass box, hammering one pane at a time and cracking it
	CageBreak = NavCageBreak, -- CageCrack until a pane is cracked enough, then it smashes it out
	Hunt = NavHunt, -- looks for players, chases, searches, withdraws
	CageEscape = NavCageEscape, -- CageBreak, then it walks out through the hole and stops in front
}
local STAY = STAY_BEHAVIORS[Config.Behavior]

local UP = Vector3.yAxis
local LINK_MATCH_TOLERANCE = 4 -- studs between a link's waypoints and its route's ends

type Point = ClimbRoutes.Point
type Sample = { Position: Vector3, Normal: Vector3, S: number }
type Track = {
	Samples: { Sample },
	Length: number,
	HangAt: number?, -- distance along the track where it stops to hang
	HangTime: number,
}
type State = "Idle" | "Planning" | "Moving" | "Hanging"

local NavCrawler = {}
NavCrawler.__index = NavCrawler

type NavCrawlerData = {
	Ball: BasePart,
	Radius: number,
	_trove: any,
	_random: Random,
	_rayParams: RaycastParams,
	_align: AlignPosition,
	_turn: AlignOrientation,
	_state: State,
	_wait: number,
	_track: Track?,
	_s: number,
	_speed: number,
	_cursor: number,
	_facing: Vector3,
	_offTrack: number,
	_strokeT: number?, -- seconds into the current stroke (nil: not stroking)
	_turnFrom: Vector3, -- facing at the start of this stroke
	_turnTo: Vector3, -- facing it turns to during this stroke's pull
	_turnAngle: number, -- radians from _turnFrom to _turnTo about the surface normal
	_bobClock: number, -- spider gait: phase of the walking bob
	_arm: StayBehavior?, -- a behaviour that keeps it in place (STAY_BEHAVIORS)
	_reachAt: Vector3?, -- where it holds still while reaching
	_walking: boolean, -- a stay behaviour asked to be walked somewhere (WalkTo) and it is on its way
	_routing: boolean, -- steering: the way to a new goal is being worked out
	_gotThere: boolean, -- the last track was ridden to its end (false: it got stuck)
	_pace: number, -- walking speed scale: 1 for Wander, the stay behaviour's WalkSpeed on its walk
}
export type NavCrawler = typeof(setmetatable({} :: NavCrawlerData, NavCrawler))

-- ---------------------------------------------------------------- helpers

local function hermite(p1: Vector3, p2: Vector3, m1: Vector3, m2: Vector3, t: number): Vector3
	local t2, t3 = t * t, t * t * t
	return p1 * (2 * t3 - 3 * t2 + 1) + m1 * (t3 - 2 * t2 + t) + p2 * (-2 * t3 + 3 * t2) + m2 * (t3 - t2)
end

-- Tangent at p1 between neighbours p0 and p2, scaled to the segment so it never overshoots.
local function tangent(p0: Vector3, p2: Vector3, length: number): Vector3
	local across = p2 - p0
	if across.Magnitude < 1e-4 then
		return Vector3.zero
	end
	return across.Unit * length * 0.5
end

local function blendNormal(a: Vector3, b: Vector3, t: number): Vector3
	local n = a:Lerp(b, t)
	return if n.Magnitude > 1e-3 then n.Unit else b
end

-- Centres (points pushed out by the ball's size) smoothed and resampled every `spacing` studs.
local function buildSamples(points: { Point }, offset: number, spacing: number): { Sample }
	local centres: { Vector3 } = {}
	local normals: { Vector3 } = {}
	for _, point in points do
		local centre = point.Position + point.Normal * offset
		local last = centres[#centres]
		if last == nil or (centre - last).Magnitude > 0.1 then
			table.insert(centres, centre)
			table.insert(normals, point.Normal)
		end
	end

	local samples: { Sample } = {}
	local count = #centres
	if count == 0 then
		return samples
	end
	local s = 0
	local previous: Vector3? = nil
	local function add(position: Vector3, normal: Vector3)
		if previous then
			s += (position - previous).Magnitude
		end
		previous = position
		table.insert(samples, { Position = position, Normal = normal, S = s })
	end
	for i = 1, count - 1 do
		local p0 = centres[math.max(i - 1, 1)]
		local p1, p2 = centres[i], centres[i + 1]
		local p3 = centres[math.min(i + 2, count)]
		local length = (p2 - p1).Magnitude
		local m1 = tangent(p0, p2, length)
		local m2 = tangent(p1, p3, length)
		local steps = math.max(1, math.ceil(length / spacing))
		for k = 0, steps - 1 do
			local t = k / steps
			add(hermite(p1, p2, m1, m2, t), blendNormal(normals[i], normals[i + 1], t))
		end
	end
	add(centres[count], normals[count])
	return samples
end

local function contextOf(normal: Vector3): string
	if normal.Y > 0.7 then
		return "Floor"
	elseif normal.Y < -0.7 then
		return "Ceiling"
	end
	return "Wall"
end

-- ---------------------------------------------------------------- lifecycle

function NavCrawler.new(ball: BasePart, _tuning: any?): NavCrawler
	local trove = Trove.new()

	ball.Anchored = false
	ball.CanCollide = false -- the track is clear by construction; no snagging on corners
	ball.CanTouch = true
	if ball:CanSetNetworkOwnership() then
		ball:SetNetworkOwner(nil)
	end

	local attachment = trove:Add(Instance.new("Attachment"))
	attachment.Name = "NavAttachment"
	attachment.Parent = ball

	local align = trove:Add(Instance.new("AlignPosition"))
	align.Name = "NavPosition"
	align.Mode = Enum.PositionAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.ApplyAtCenterOfMass = true
	align.Responsiveness = Config.MoveResponsiveness
	align.MaxForce = ball.AssemblyMass * Workspace.Gravity * Config.ForceScale
	align.Position = ball.Position
	align.Parent = ball

	local turn = trove:Add(Instance.new("AlignOrientation"))
	turn.Name = "NavOrientation"
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.Responsiveness = Config.TurnResponsiveness
	turn.MaxTorque = math.huge
	turn.CFrame = if SPIDER then ball.CFrame.Rotation else CFrame.new() -- spider: keep the orientation it has
	turn.Parent = ball

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local self: NavCrawlerData = {
		Ball = ball,
		Radius = ball.Size.X / 2,
		_trove = trove,
		_random = Random.new(),
		_rayParams = rayParams,
		_align = align,
		_turn = turn,
		_state = "Idle",
		_wait = 0.5,
		_track = nil,
		_s = 0,
		_speed = 0,
		_cursor = 1,
		_facing = Vector3.new(0, 0, -1),
		_offTrack = 0,
		_strokeT = nil,
		_turnFrom = Vector3.new(0, 0, -1),
		_turnTo = Vector3.new(0, 0, -1),
		_turnAngle = 0,
		_bobClock = 0,
		_arm = nil,
		_walking = false,
		_routing = false,
		_gotThere = false,
		_pace = 1,
	}
	local object = setmetatable(self, NavCrawler)

	-- Settle onto the floor under it before the first wander.
	local floor = object:_floorAt(ball.Position + UP * 2)
	if floor then
		align.Position = floor + UP * object:_offset()
	end
	if STAY then
		object._arm = trove:Add(STAY.new(ball))
	end
	ball:SetAttribute("SpiderLegs", SPIDER)
	ball:SetAttribute("SpiderLift", if SPIDER then Config.SpiderLift else 0)
	object:_publish("Idle", UP)
	return object
end

function NavCrawler.Destroy(self: NavCrawler)
	self._trove:Destroy()
end

-- ---------------------------------------------------------------- queries

function NavCrawler._offset(self: NavCrawler): number
	return self.Radius + (if SPIDER then Config.SpiderLift else Config.SurfaceGap)
end

function NavCrawler._updateFilter(self: NavCrawler)
	local ignore: { Instance } = { self.Ball }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	self._rayParams.FilterDescendantsInstances = ignore
end

-- The walkable floor point under `position` (nil if none, or too steep).
function NavCrawler._floorAt(self: NavCrawler, position: Vector3): Vector3?
	self:_updateFilter()
	local hit = Workspace:Raycast(position, Vector3.new(0, -200, 0), self._rayParams)
	if hit and hit.Normal.Y > 0.7 then
		return hit.Position
	end
	return nil
end

-- Room for the ball standing at this floor point?
function NavCrawler._clearAt(self: NavCrawler, floor: Vector3): boolean
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self._rayParams.FilterDescendantsInstances
	local parts = Workspace:GetPartBoundsInRadius(floor + UP * (self:_offset() + 0.2), self.Radius, params)
	for _, part in parts do
		if part.CanCollide then
			return false
		end
	end
	return true
end

-- Where the ball's feet are now (its track position projected onto the surface).
function NavCrawler._feet(self: NavCrawler): Vector3
	return self._align.Position - UP * self:_offset()
end

-- Floor waypoints from `from` to `to`, or nil if there is no path. Yields.
function NavCrawler._path(self: NavCrawler, from: Vector3, to: Vector3): { PathWaypoint }?
	local path = PathfindingService:CreatePath({
		AgentRadius = self.Radius + Config.AgentPadding,
		AgentHeight = self.Radius * 2 + Config.SurfaceGap,
		AgentCanJump = false,
		AgentCanClimb = false,
		WaypointSpacing = 4,
		Costs = { [Config.LinkLabel] = Config.ClimbCost },
	})
	local ok = pcall(function()
		path:ComputeAsync(from, to)
	end)
	if not ok or path.Status ~= Enum.PathStatus.Success then
		return nil
	end
	return path:GetWaypoints()
end

-- Waypoints to surface points: where the path uses a climb link, its two
-- waypoints are replaced by that route's points.
function NavCrawler._pointsFrom(self: NavCrawler, waypoints: { PathWaypoint }): { Point }
	local points: { Point } = {}
	local i = 1
	while i <= #waypoints do
		local a = waypoints[i]
		local b = waypoints[i + 1]
		local route = nil
		if b and (a.Label == Config.LinkLabel or b.Label == Config.LinkLabel) then
			route = ClimbRoutes.Match(a.Position, b.Position, LINK_MATCH_TOLERANCE)
		end
		if route then
			for _, point in route do
				table.insert(points, point)
			end
			i += 2
		else
			table.insert(points, { Position = a.Position, Normal = UP })
			i += 1
		end
	end
	return points
end

-- ---------------------------------------------------------------- wander

-- One leg: a floor walk to a random clear spot, or a climb route (maybe with a hang).
function NavCrawler._planLeg(self: NavCrawler): any
	local start = self:_feet()
	local random = self._random

	return Promise.new(function(resolve, reject)
		local routes = ClimbRoutes.All()
		if #routes > 0 and random:NextNumber() < Config.ClimbChance then
			-- Take a route: walk to its nearer end, then ride it to the far end.
			local route = routes[random:NextInteger(1, #routes)].Points
			local first, last = route[1].Position, route[#route].Position
			if (last - start).Magnitude < (first - start).Magnitude then
				local reversed = table.clone(route)
				for k = 1, #reversed // 2 do
					local j = #reversed - k + 1
					reversed[k], reversed[j] = reversed[j], reversed[k]
				end
				route = reversed
			end
			local approach = self:_path(start, route[1].Position)
			if approach then
				local points = self:_pointsFrom(approach)
				local climbStart = #points
				for _, point in route do
					table.insert(points, point)
				end
				resolve(points, climbStart)
				return
			end
		end

		-- Floor walk.
		for _ = 1, Config.PickAttempts do
			local angle = random:NextNumber() * math.pi * 2
			local distance = random:NextNumber(10, Config.WanderRadius)
			local probe = start + Vector3.new(math.cos(angle) * distance, 40, math.sin(angle) * distance)
			local floor = self:_floorAt(probe)
			if floor and self:_clearAt(floor) then
				local waypoints = self:_path(start, floor)
				if waypoints then
					resolve(self:_pointsFrom(waypoints), nil)
					return
				end
			end
		end
		reject("no reachable spot to wander to")
	end)
end

-- Turn a leg's points into a track and start riding it.
function NavCrawler._startTrack(self: NavCrawler, points: { Point }, climbStart: number?)
	-- Begin exactly where the ball is, so it never jumps.
	table.insert(points, 1, { Position = self:_feet(), Normal = UP })
	local samples = buildSamples(points, self:_offset(), Config.SampleSpacing)
	if #samples < 2 then
		self:_rest()
		return
	end
	local length = samples[#samples].S

	local hangAt: number? = nil
	if climbStart and self._random:NextNumber() < Config.HangChance then
		-- Somewhere on the wall/ceiling part of the route (not its floor ends).
		local candidates = {}
		for _, sample in samples do
			if sample.Normal.Y < 0.7 then
				table.insert(candidates, sample.S)
			end
		end
		if #candidates > 0 then
			hangAt = candidates[self._random:NextInteger(1, #candidates)]
		end
	end

	self._track = {
		Samples = samples,
		Length = length,
		HangAt = hangAt,
		HangTime = self._random:NextNumber(Config.HangMin, Config.HangMax),
	}
	self._s = 0
	self._speed = 0
	self._cursor = 1
	self._offTrack = 0
	self._state = "Moving"
end

function NavCrawler._rest(self: NavCrawler)
	self:_endStrokes()
	self._track = nil
	self._speed = 0
	self._state = "Idle"
	self._wait = self._random:NextNumber(Config.IdleMin, Config.IdleMax)
end

function NavCrawler._plan(self: NavCrawler)
	self._state = "Planning"
	self._trove:AddPromise(self:_planLeg()
		:andThen(function(points: { Point }, climbStart: number?)
			self:_startTrack(points, climbStart)
		end)
		:catch(function()
			self:_rest()
		end))
end

-- ---------------------------------------------------------------- riding

-- The track sample at distance s (interpolated). The search starts at the
-- cursor (s only grows); `peek` looks ahead without moving it.
function NavCrawler._sampleAt(self: NavCrawler, track: Track, s: number, peek: boolean?): (Vector3, Vector3)
	local samples = track.Samples
	local i = self._cursor
	while i < #samples - 1 and samples[i + 1].S < s do
		i += 1
	end
	if not peek then
		self._cursor = i
	end
	local a, b = samples[i], samples[math.min(i + 1, #samples)]
	local span = b.S - a.S
	local t = if span > 1e-4 then math.clamp((s - a.S) / span, 0, 1) else 1
	return a.Position:Lerp(b.Position, t), blendNormal(a.Normal, b.Normal, t)
end

function NavCrawler._face(self: NavCrawler, position: Vector3, normal: Vector3, direction: Vector3, lean: number?)
	local along = direction - normal * direction:Dot(normal)
	if along.Magnitude > 1e-3 then
		self._facing = along.Unit
	else
		-- Keep the old facing, flattened onto this surface.
		local flat = self._facing - normal * self._facing:Dot(normal)
		self._facing = if flat.Magnitude > 1e-3 then flat.Unit else normal:Cross(Vector3.xAxis).Unit
	end
	local right = self._facing:Cross(normal).Unit
	-- Positive lean tips the top forward (into the pull).
	self._turn.CFrame = CFrame.fromMatrix(Vector3.zero, right, normal) * CFrame.Angles(-(lean or 0), 0, 0)
end

-- Body speed at this point of a stroke, as a fraction of cruise (averages 1).
local function strokeFactor(t: number): number
	local reach, pull = Config.StrokeReach, Config.StrokePull
	if t < reach then
		return Config.StrokeReachSpeed
	end
	-- Pull: a sine bump whose area makes the stroke's average speed 1.
	local pullAverage = ((reach + pull) - Config.StrokeReachSpeed * reach) / pull
	local u = math.clamp((t - reach) / pull, 0, 1)
	return pullAverage * (math.pi / 2) * math.sin(math.pi * u)
end

-- Lean (radians) at this point of a stroke: back a little while reaching, into the pull.
local function strokeLean(t: number): number
	local reach, pull = Config.StrokeReach, Config.StrokePull
	local angle = math.rad(Config.LeanAngle)
	if t < reach then
		return -0.5 * angle * math.sin(math.pi * t / reach)
	end
	return angle * math.sin(math.pi * math.clamp((t - reach) / pull, 0, 1))
end

-- A new stroke: tell the client when it began and where to plant the hands
-- (the track point the body reaches by the end of the pull, plus a margin).
function NavCrawler._beginStroke(self: NavCrawler, track: Track, cruise: number, stopAt: number)
	local ball = self.Ball
	local travel = cruise * (Config.StrokeReach + Config.StrokePull)
	local plantS = math.min(self._s + travel + Config.PlantMargin, stopAt)
	local centre, normal = self:_sampleAt(track, plantS, true)

	-- The turn: from the facing now to the track's direction at the plant point.
	local beyond = self:_sampleAt(track, math.min(plantS + 1.5, track.Length), true)
	local towards = beyond - centre
	if towards.Magnitude < 1e-3 then
		towards = centre - self._align.Position
	end
	local _, here = self:_sampleAt(track, self._s, true)
	local flatTo = towards - here * towards:Dot(here)
	self._turnFrom = self._facing
	self._turnTo = if flatTo.Magnitude > 1e-3 then flatTo.Unit else self._facing
	local from = self._turnFrom
	local turn = math.atan2(here:Dot(from:Cross(self._turnTo)), from:Dot(self._turnTo))
	local limit = math.rad(Config.MaxStrokeTurn)
	turn = math.clamp(turn, -limit, limit) -- the rest of a big turn comes in the next strokes
	self._turnAngle = turn

	ball:SetAttribute("StrokeTurn", turn)
	ball:SetAttribute("StrokeStart", Workspace:GetServerTimeNow() - (self._strokeT or 0))
	ball:SetAttribute("StrokeReach", Config.StrokeReach)
	ball:SetAttribute("StrokePull", Config.StrokePull)
	ball:SetAttribute("PlantAt", centre - normal * self:_offset())
	ball:SetAttribute("PlantNormal", normal)
	if ball:GetAttribute("Stroking") ~= true then
		ball:SetAttribute("Stroking", true)
	end
end

function NavCrawler._endStrokes(self: NavCrawler)
	self._strokeT = nil
	if self.Ball:GetAttribute("Stroking") ~= false then
		self.Ball:SetAttribute("Stroking", false)
	end
end

function NavCrawler._publish(self: NavCrawler, behavior: string, normal: Vector3)
	local ball = self.Ball
	local context = contextOf(normal)
	if ball:GetAttribute("Behavior") ~= behavior then
		ball:SetAttribute("Behavior", behavior)
	end
	if ball:GetAttribute("Context") ~= context then
		ball:SetAttribute("Context", context)
	end
	local climbing = context ~= "Floor"
	if ball:GetAttribute("Climbing") ~= climbing then
		ball:SetAttribute("Climbing", climbing)
	end
	local gait = if behavior == "Wander" then "Walk" else "Pause"
	if ball:GetAttribute("Gait") ~= gait then
		ball:SetAttribute("Gait", gait)
	end
	if ball:GetAttribute("Stuck") ~= false then
		ball:SetAttribute("Stuck", false)
	end
	local shown = ball:GetAttribute("SurfaceNormal")
	if typeof(shown) ~= "Vector3" or (shown - normal).Magnitude > 0.02 then
		ball:SetAttribute("SurfaceNormal", normal)
	end
end

function NavCrawler._ride(self: NavCrawler, dt: number)
	local track = self._track
	if not track then
		self:_rest()
		return
	end

	if self._state == "Hanging" then
		self._wait -= dt
		local _, normal = self:_sampleAt(track, self._s)
		self:_publish("Hang", normal)
		if self._wait <= 0 then
			self._state = "Moving"
		end
		return
	end

	-- Where it must stop next: the hang point, else the end of the track.
	local stopAt = track.Length
	if track.HangAt and self._s < track.HangAt then
		stopAt = track.HangAt
	end

	local _, normal = self:_sampleAt(track, self._s)
	if SPIDER then
		self:_walk(dt, track, normal, stopAt)
		return
	end
	local cruise = (
		Config.ClimbSpeed + (Config.FloorSpeed - Config.ClimbSpeed) * math.clamp((normal.Y - 0.3) / 0.6, 0, 1)
	) * self._pace

	-- Stroke clock: a new stroke starts when the last one ends (or on the first step).
	local period = Config.StrokeReach + Config.StrokePull
	local strokeT = self._strokeT
	if strokeT == nil then
		self._strokeT = 0
		self:_beginStroke(track, cruise, stopAt)
	else
		strokeT += dt
		if strokeT >= period then
			self._strokeT = strokeT - period
			self:_beginStroke(track, cruise, stopAt)
		else
			self._strokeT = strokeT
		end
	end
	local t = self._strokeT :: number

	local braking = math.sqrt(2 * Config.Accel * math.max(stopAt - self._s, 0))
	self._speed = math.min(cruise * strokeFactor(t), braking)
	self._s = math.min(self._s + math.max(self._speed, 0.5) * dt, stopAt)

	local position, surface = self:_sampleAt(track, self._s)
	self._align.Position = position
	-- Facing holds while reaching and swings round during the pull.
	local turnT = math.clamp((t - Config.StrokeReach) / Config.StrokePull, 0, 1)
	turnT = turnT * turnT * (3 - 2 * turnT)
	-- Rotate the stroke's starting facing about this surface's normal (works for U-turns too).
	local from = self._turnFrom - surface * self._turnFrom:Dot(surface)
	local facing = if from.Magnitude > 1e-3
		then CFrame.fromAxisAngle(surface, self._turnAngle * turnT):VectorToWorldSpace(from.Unit)
		else self._turnTo
	self:_face(position, surface, facing, strokeLean(t))
	self:_publish("Wander", surface)

	self:_arrive(dt, track, position, stopAt)
end

-- After a step along the track: give up if held back, hang or finish at stops.
function NavCrawler._arrive(self: NavCrawler, dt: number, track: Track, position: Vector3, stopAt: number)
	-- Held back by something (it shouldn't be): give up on this leg.
	if (self.Ball.Position - position).Magnitude > Config.StuckDistance then
		self._offTrack += dt
		if self._offTrack > Config.StuckTime then
			self._align.Position = self.Ball.Position
			self._gotThere = false
			self:_rest()
			return
		end
	else
		self._offTrack = 0
	end

	if self._s >= stopAt - 1e-3 then
		if track.HangAt and stopAt == track.HangAt then
			track.HangAt = nil
			self._speed = 0
			self:_endStrokes()
			self._state = "Hanging"
			self._wait = track.HangTime
		elseif self._s >= track.Length - 1e-3 then
			self._gotThere = true
			self:_rest()
		end
	end
end

-- Spider gait: a steady walk along the track, eased in and out, with a small
-- bob and a slow roll the way it goes (never turned upright: the client picks
-- its legs from whichever limbs face the surface).
function NavCrawler._walk(self: NavCrawler, dt: number, track: Track, normal: Vector3, stopAt: number)
	local pace = self._pace
	local cruise = (
		Config.SpiderClimbSpeed
		+ (Config.SpiderFloorSpeed - Config.SpiderClimbSpeed) * math.clamp((normal.Y - 0.3) / 0.6, 0, 1)
	) * pace
	local braking = math.sqrt(2 * Config.Accel * pace * math.max(stopAt - self._s, 0))
	local target = math.min(cruise, braking)
	if self._speed < target then
		self._speed = math.min(self._speed + Config.SpiderAccel * pace * dt, target)
	else
		self._speed = target
	end
	self._s = math.min(self._s + math.max(self._speed, 0.3) * dt, stopAt)

	local position, surface = self:_sampleAt(track, self._s)
	local ahead = self:_sampleAt(track, math.min(self._s + 2, track.Length), true)
	self._bobClock += dt * Config.SpiderBobRate * (self._speed / Config.SpiderFloorSpeed) * math.pi * 2
	local bob = math.sin(self._bobClock) * Config.SpiderBob * math.clamp(self._speed / 2, 0, 1)
	self._align.Position = position + surface * bob
	local travel = ahead - position
	local axis = surface:Cross(travel)
	if axis.Magnitude > 1e-3 and Config.SpiderRoll > 0 then
		local angle = self._speed * dt / self.Radius * Config.SpiderRoll
		self._turn.CFrame = CFrame.fromAxisAngle(axis.Unit, angle) * self._turn.CFrame
	end
	self:_publish("Wander", surface)
	self:_arrive(dt, track, position, stopAt)
end

-- A stay behaviour's walk (WalkTo): its points on the floor, then a path on to its goal.
function NavCrawler._walkFor(self: NavCrawler, through: { Vector3 }, goal: Vector3, pace: number)
	self._walking = true
	self._pace = pace
	self._state = "Planning"
	self._trove:AddPromise(Promise.new(function(resolve)
		local points: { Point } = {}
		local last = self:_feet()
		for _, rough in through do
			local floor = self:_floorAt(rough + UP * 6) or rough
			table.insert(points, { Position = floor, Normal = UP })
			last = floor
		end
		local finish = self:_floorAt(goal + UP * 6) or goal
		local waypoints = self:_path(last, finish)
		if waypoints then
			for _, point in self:_pointsFrom(waypoints) do
				table.insert(points, point)
			end
		else
			table.insert(points, { Position = finish, Normal = UP })
		end
		resolve(points)
	end):andThen(function(points: { Point })
		self:_startTrack(points, nil)
	end))
end

local LEDGE = 8 -- studs: a level stretch with a climb this close behind and ahead is only a wall's top

local FOOT = 7 -- studs past the foot of a climb before its body is clear of the wall again

-- Is there floor at distance s of the way: somewhere it can stop or turn off?
local function floorOn(track: Track, s: number): boolean
	local before, after = false, false
	for _, sample in track.Samples do
		if sample.Normal.Y <= 0.7 then
			if sample.S - s < 1 and s - sample.S < FOOT then
				return false
			end
			before = before or (sample.S <= s and s - sample.S < LEDGE)
			after = after or (sample.S > s and sample.S - s < LEDGE)
		end
	end
	return not (before and after)
end

-- Is it on a floor now? And which way is it going?
function NavCrawler._footing(self: NavCrawler): (boolean, Vector3)
	local track = self._track
	if track == nil then
		return true, Vector3.zero
	end
	local here, normal = self:_sampleAt(track, self._s, true)
	local way = self:_sampleAt(track, math.min(self._s + 1, track.Length), true) - here
	return normal.Y > 0.7 and floorOn(track, self._s), if way.Magnitude > 1e-3 then way.Unit else Vector3.zero
end

-- Left on top of something narrow, with no way off along the mesh: the floor beside it.
function NavCrawler._below(self: NavCrawler): Vector3?
	local feet = self:_feet()
	for k = 0, 7 do
		local angle = k * math.pi / 4
		local floor = self:_floorAt(feet + Vector3.new(math.cos(angle) * 6, 3, math.sin(angle) * 6))
		if floor and floor.Y < feet.Y - 3 and self:_clearAt(floor) then
			return floor
		end
	end
	return nil
end

-- Steering: a way to `goal`, taken up at the speed it already has. Until it is
-- found the ball keeps going the way it was.
function NavCrawler._route(self: NavCrawler, goal: Vector3, pace: number)
	self._routing = true
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local waypoints = self:_path(self:_feet(), self:_floorAt(goal + UP * 3) or goal)
		if waypoints and #waypoints >= 2 then
			resolve(self:_pointsFrom(waypoints))
			return
		end
		local below = if self._track == nil then self:_below() else nil
		if below then
			resolve({ { Position = below, Normal = UP } }) -- lets itself down first
		else
			reject("no way there")
		end
	end)
		:andThen(function(points: { Point })
			self._routing = false
			local onFloor, heading = self:_footing()
			if not onFloor then
				return -- it went up a wall meanwhile: it will be asked again
			end
			local speed = self._speed
			self:_startTrack(points, nil)
			if self._state == "Moving" then
				local _, now = self:_footing()
				self._speed = speed * math.max(0, heading:Dot(now)) -- none left after turning right round
				self._pace = pace
				self._walking = true
			elseif self._arm and self._arm.Arrived then
				self._walking = false
				self._arm:Arrived(true) -- it is there already
			end
		end)
		:catch(function()
			self._routing = false
			if self._arm and self._arm.Arrived then
				self._arm:Arrived(false)
			end
		end))
end

function NavCrawler._steer(self: NavCrawler, dt: number, arm: any)
	local moving = self._walking and (self._state == "Moving" or self._state == "Hanging")
	if moving then
		self:_ride(dt)
		if self._state == "Idle" and not self._routing then
			moving = false
			self._walking = false
			self._pace = 1
			self._reachAt = self._align.Position
			arm:Arrived(self._gotThere)
		end
	end
	if not moving then
		self:_publish(Config.Behavior, UP)
		local at = self._reachAt
		if at == nil or (self._align.Position - at).Magnitude > 2 then
			at = self._align.Position -- first step, or it was moved (a respawn)
		end
		self._reachAt = at
		self._align.Position = if arm:IsEmerging() then at + self._random:NextUnitVector() * Config.ArmShudder else at
	end
	local onFloor, heading = self:_footing()
	local order = arm:Steer({
		Feet = (if moving then self._align.Position else self._reachAt :: Vector3) - UP * self:_offset(),
		Center = self.Ball.Position,
		Heading = heading,
		OnFloor = onFloor,
		Moving = moving,
		Busy = self._routing,
	}, dt)
	if order == nil or not onFloor or self._routing then
		return
	end
	if order == "Halt" then
		local track = self._track
		if moving and track then
			local stop = self._s + self._speed * self._speed / (2 * Config.Accel * self._pace) + 0.05
			if stop < track.Length and floorOn(track, stop) then
				track.Length = stop
			end
		end
	else
		self:_route(order.Goal, order.Pace)
	end
end

function NavCrawler.Step(self: NavCrawler, dt: number)
	local arm = self._arm
	if arm and arm.Steer then
		self:_steer(dt, arm)
		return
	end
	if arm and self._walking then
		-- Walking where the stay behaviour asked (Wander walking), then back to staying.
		if self._state == "Moving" or self._state == "Hanging" then
			self:_ride(dt)
		end
		if self._state == "Idle" then
			self._walking = false
			self._pace = 1
			self._reachAt = self._align.Position
			if arm.Arrived then
				arm:Arrived()
			end
		end
		return
	end
	if arm and arm.WalkTo then
		local through, goal = arm:WalkTo()
		if through and goal then
			self:_walkFor(through, goal, if arm.WalkSpeed then arm:WalkSpeed() else 1)
			return
		end
	end
	if arm then
		-- Reach / Grapple: it stays put and acts from there.
		self:_publish(Config.Behavior, UP)
		local at = self._reachAt
		if at == nil or (self._align.Position - at).Magnitude > 2 then
			at = self._align.Position -- first step, or it was moved (a respawn)
		end
		self._reachAt = at
		-- It shudders while an arm forces its way out.
		self._align.Position = if arm:IsEmerging() then at + self._random:NextUnitVector() * Config.ArmShudder else at
		arm:Step(at - UP * self:_offset(), self.Ball.Position)
		return
	end
	local state = self._state
	if state == "Idle" then
		self._wait -= dt
		self:_publish("Idle", UP)
		if self._wait <= 0 then
			self:_plan()
		end
	elseif state == "Moving" or state == "Hanging" then
		self:_ride(dt)
	end
end

return NavCrawler
