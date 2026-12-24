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
	  LegPace      steered behaviours only (Hunt): how many times faster than its
	               walking speed it goes (1 or more); the legs step that much faster
]]

local PathfindingService = game:GetService("PathfindingService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)
local SPIDER = Config.Gait == "Spider"
local CeilingWay = require(script.Parent.CeilingWay)
local ClimbRoutes = require(script.Parent.ClimbRoutes)
local LooseWay = require(script.Parent.LooseWay)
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
-- An order may also say: Accel, how sharply it speeds up and slows down, and Turn,
-- how sharply it can turn at speed (studs/s^2, see _carry; less: it swings wider);
-- Climb, a climb route's points to go by on the way; Stray, how loosely it keeps to the shortest way (LooseWay). { Pace, Accel } without a Goal only changes the speed of the walk
-- it is on, on walls and ceilings too (Pace 0: it stops there until the next one).
-- Ceilings: "Up" lifts it straight up to the ceiling over it, and "Down" lets it fall; Busy until
-- it is there. Up there OnCeiling stands for OnFloor, Feet is the floor under it, and an order with
-- Ceiling = true goes along the ceiling over the way it would walk, as far as that holds (CeilingWay).
-- Overhead() is the ceiling it could be lifted to from here, Roofed() how far the way it is on has one,
-- CanDrop() whether there is room for it to land.
-- Straight() tells how far its way goes on straight and level from here, and which way that is.
type SteerState = {
	Feet: Vector3,
	Center: Vector3,
	Heading: Vector3,
	OnFloor: boolean,
	OnCeiling: boolean,
	Moving: boolean,
	Busy: boolean,
	Straight: () -> (number, Vector3),
	Overhead: () -> Vector3?,
	Roofed: () -> number,
	CanDrop: () -> boolean,
}
type Order = {
	Goal: Vector3?,
	Pace: number,
	Accel: number?,
	Turn: number?,
	Climb: { ClimbRoutes.Point }?,
	Stray: LooseWay.Stray?,
	Ceiling: boolean?,
}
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

local function levelled(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local STEER_SLOWING = 60 -- studs/s^2: steered, it slows to a lower pace at this rate, not at once
local GRIP = 50 -- studs/s^2: steered, how fast its speed or its way can change when the order has no Accel
local SLIDES = 8 -- studs/s: only faster than this is it any worse at turning (Turn)
local PULL = 5 -- studs/s back toward its track, for every stud it is off it...
local LOOSE_PULL = 2 -- ...and with Turn: it wobbles back
local LAG = 3 -- studs off its track from which that waits for it...
local LOOSE_LAG = 6 -- ...and with Turn
local BOUNCE = 0.5 -- of the speed it runs into something with, what it is thrown back with (with Turn)
local CLING = 10 -- studs/s it closes up to its track with on walls, ceilings and edges, or is pushed off what it touches
local HOIST_ACCEL = 110 -- studs/s^2: being lifted to a ceiling...
local HOIST_SPEED = 38 -- ...and studs/s at most
local FALL_SPEED = 90 -- studs/s at most
local FALL_LOOK = 1 / 30 -- seconds between the spots of a fall that must be clear
local END_TIME = 1 -- seconds at the end of its track before it is there, even if something keeps its body off it
local LOST_TIME = 0.3 -- seconds with a wall between it and its track before it looks for a new way
-- Each end of a route must be this close to its waypoint, x the studs between the two. ClimbRoutes.Match
-- alone lets a step on the floor beside a link pass for another route near by, such as one up a door
-- frame and down its other side: it went round and round on that.
local LINK_END_TOLERANCE = 0.25
local LINK_MATCH_TOLERANCE = 4 -- studs between a link's waypoints and its route's ends

type Point = ClimbRoutes.Point
type Sample = { Position: Vector3, Normal: Vector3, S: number }
type Track = {
	Samples: { Sample },
	Steep: { number }, -- how far along each of them that is no floor is, for floorOn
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
	_accel: number?, -- steering: the rate it speeds up and slows down at, when the order gave one
	_body: Vector3, -- steering: where it is, which at speed isn't quite where its track is...
	_drift: Vector3, -- ...and how it moves, level (studs/s)
	_placed: Vector3?, -- where _carry put it last (somewhere else now: something moved it)
	_lost: number, -- seconds with a wall between it and its track
	_ended: number, -- seconds at the end of its track, its body not there yet
	_steered: Order?, -- the last order with a Goal
	_ceiling: boolean, -- it is on a ceiling, not on the floor
	_leap: { Up: boolean, To: Vector3, From: number, Speed: number }?, -- on its way up to one, or falling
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
		_accel = nil,
		_body = ball.Position,
		_drift = Vector3.zero,
		_placed = nil,
		_lost = 0,
		_ended = 0,
		_ceiling = false,
		_leap = nil,
		_steered = nil,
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
	for _, hanging in CollectionService:GetTagged(Tags.Hanging) do
		table.insert(ignore, hanging) -- it passes through what hangs from ceilings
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

-- The ceiling over a point in the air.
function NavCrawler._ceilingAt(self: NavCrawler, position: Vector3): Vector3?
	self:_updateFilter()
	local hit = Workspace:Raycast(position, Vector3.new(0, 60, 0), self._rayParams)
	return if hit and hit.Normal.Y < -0.6 then hit.Position else nil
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

-- What CeilingWay needs to know about it.
function NavCrawler._room(self: NavCrawler): any
	self:_updateFilter()
	return { Offset = self:_offset(), Radius = self.Radius, Params = self._rayParams }
end

-- Where it could be lifted to from here: its middle, up there.
function NavCrawler._perch(self: NavCrawler): Vector3?
	local room, body = self:_room(), self._align.Position
	local over = CeilingWay.Over(self:_feet(), Vector3.xAxis, room)
	if over == nil or CeilingWay.Over(self:_feet(), Vector3.zAxis, room) == nil then
		return nil
	end
	local top = over.Y - self:_offset()
	for y = body.Y + 1, top, 2.5 do
		if not CeilingWay.Clear(Vector3.new(body.X, y, body.Z), room) then
			return nil
		end
	end
	return if top > body.Y + 2 and CeilingWay.Clear(Vector3.new(body.X, top, body.Z), room)
		then Vector3.new(body.X, top, body.Z)
		else nil
end

-- How many studs of the way it is on have a ceiling to go along.
function NavCrawler._roofed(self: NavCrawler): number
	local track, room = self._track, self:_room()
	if track == nil then
		return 0
	end
	local along = 0
	while along < 40 and self._s + along < track.Length do
		local middle, normal = self:_sampleAt(track, self._s + along, true)
		if normal.Y < 0.7 or CeilingWay.Over(middle - UP * self:_offset(), nil, room) == nil then
			break
		end
		along += 4
	end
	return along
end

-- Where the ball's feet are now (its track position projected onto the surface; from a ceiling, the floor below).
function NavCrawler._feet(self: NavCrawler): Vector3
	if self._ceiling then
		return self:_floorAt(self._align.Position) or self._align.Position - UP * self:_offset()
	end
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
			if route then
				local off = (route[1].Position - a.Position).Magnitude
				local offEnd = (route[#route].Position - b.Position).Magnitude
				if math.max(off, offEnd) > (b.Position - a.Position).Magnitude * LINK_END_TOLERANCE then
					route = nil
				end
			end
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
	local up = if self._ceiling then -UP else UP
	table.insert(points, 1, { Position = self._align.Position - up * self:_offset(), Normal = up })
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

	local steep = {}
	for _, sample in samples do
		if sample.Normal.Y <= 0.7 then
			table.insert(steep, sample.S)
		end
	end

	self._track = {
		Samples = samples,
		Steep = steep,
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
		+ (Config.SpiderFloorSpeed - Config.SpiderClimbSpeed)
			* (if self._ceiling then 1 else math.clamp((normal.Y - 0.3) / 0.6, 0, 1))
	) * pace
	local steered = self._arm ~= nil and self._arm.Steer ~= nil
	local accel = self._accel
	local braking = math.sqrt(2 * (accel or Config.Accel * pace) * math.max(stopAt - self._s, 0))
	local target = math.min(cruise, braking)
	if self._speed < target then
		self._speed = math.min(self._speed + (accel or Config.SpiderAccel * pace) * dt, target)
	elseif steered then
		self._speed = math.min(math.max(self._speed - (accel or STEER_SLOWING) * dt, target), braking)
	else
		self._speed = target
	end
	local off = if steered then levelled(self._body - self:_sampleAt(track, self._s, true)).Magnitude else 0
	local lag = if self._steered and self._steered.Turn then LOOSE_LAG else LAG
	local waits = math.clamp(1 - (off - lag) / lag, 0, 1)
	self._s = math.min(self._s + (if pace > 0 then math.max(self._speed, 0.3) else self._speed) * waits * dt, stopAt)
	-- Steered, it may go much faster than it walks: the legs keep up, but the body rolls and bobs no more for it.
	local gait = self._speed
	if steered then
		gait = math.min(gait, Config.SpiderFloorSpeed * 1.5)
		local legs =
			math.max(1, math.round(math.max(self._speed, self._drift.Magnitude) / Config.SpiderFloorSpeed * 4) / 4)
		if self.Ball:GetAttribute("LegPace") ~= legs then
			self.Ball:SetAttribute("LegPace", legs)
		end
	end

	local position, surface = self:_sampleAt(track, self._s)
	local ahead = self:_sampleAt(track, math.min(self._s + 2, track.Length), true)
	self._bobClock += dt * Config.SpiderBobRate * (gait / Config.SpiderFloorSpeed) * math.pi * 2
	local bob = math.sin(self._bobClock) * Config.SpiderBob * math.clamp(self._speed / 2, 0, 1)
	self._align.Position = position + surface * bob
	local travel = ahead - position
	local axis = surface:Cross(travel)
	if axis.Magnitude > 1e-3 and Config.SpiderRoll > 0 then
		local angle = gait * dt / self.Radius * Config.SpiderRoll
		self._turn.CFrame = CFrame.fromAxisAngle(axis.Unit, angle) * self._turn.CFrame
	end
	self:_publish("Wander", surface)
	self._ended = if self._s >= stopAt - 1e-3 then self._ended + dt else 0
	if off < 1.5 or surface.Y <= 0.7 or self._ended > END_TIME then
		self:_arrive(dt, track, position, stopAt)
	end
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

-- The same on a ceiling: clear of the walls it goes over at doorways.
local function ceilingOn(track: Track, s: number): boolean
	for _, sample in track.Samples do
		if sample.Normal.Y > -0.7 and sample.S - s < 3 and s - sample.S < FOOT then
			return false
		end
	end
	return true
end

-- Is there floor at distance s of the way: somewhere it can stop or turn off? (On a ceiling: is there ceiling?)
local function floorOn(track: Track, s: number): boolean
	local before, after = false, false
	for _, at in track.Steep do
		if at - s < 1 and s - at < FOOT then
			return false
		end
		before = before or (at <= s and s - at < LEDGE)
		after = after or (at > s and at - s < LEDGE)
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
	local holds = if self._ceiling
		then normal.Y < -0.7 and ceilingOn(track, self._s)
		else normal.Y > 0.7 and floorOn(track, self._s)
	return holds, if way.Magnitude > 1e-3 then way.Unit else Vector3.zero
end

local STRAIGHT_OFF = 2 -- studs a way may stray from a line and still be straight...
local STRAIGHT_STRAY = 10 -- ...and one that drifts anyway (Stray)
local STRAIGHT_MOST = 150 -- studs it looks ahead

-- How far its way goes on straight and level from here, and the way that is.
function NavCrawler._straight(self: NavCrawler): (number, Vector3)
	local track = self._track
	if track == nil then
		return 0, Vector3.zAxis
	end
	local from = self:_sampleAt(track, self._s, true)
	local strays = self._steered ~= nil and self._steered.Stray ~= nil
	local way = levelled(self:_sampleAt(track, math.min(self._s + (if strays then 34 else 10), track.Length), true) - from)
	if way.Magnitude < 5 then
		return 0, Vector3.zAxis
	end
	way = way.Unit
	local along = 0
	for i = self._cursor, #track.Samples do
		local sample = track.Samples[i]
		local offset = sample.Position - from
		local forward = offset:Dot(way)
		if forward < along then
			continue
		end
		local off = (levelled(offset) - way * forward).Magnitude
		if off > (if strays then STRAIGHT_STRAY else STRAIGHT_OFF) or math.abs(offset.Y) > 1 or sample.Normal.Y < 0.95 or along > STRAIGHT_MOST then
			break
		end
		along = forward
	end
	return along, way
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
function NavCrawler._route(self: NavCrawler, order: Order)
	local goal, climb = order.Goal :: Vector3, order.Climb
	self._routing = true
	local function loose(points: { Point }): { Point }
		if order.Stray == nil then
			return points
		end
		return LooseWay.Bend(points, order.Stray, self:_room(), function(position)
			return self:_floorAt(position)
		end)
	end
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		if climb then
			-- To its foot, over it, and on from its other end.
			local approach = self:_path(self:_feet(), climb[1].Position)
			local on = self:_path(climb[#climb].Position, self:_floorAt(goal + UP * 3) or goal)
			if approach == nil or on == nil then
				reject("no way over it")
				return
			end
			local points = self:_pointsFrom(approach)
			for _, more in { climb, self:_pointsFrom(on) } do
				for _, point in more do
					table.insert(points, point)
				end
			end
			resolve(points)
			return
		end
		local waypoints = self:_path(self:_feet(), self:_floorAt(goal + UP * 3) or goal)
		if order.Ceiling then
			-- As it would walk, but up here; no further than the first climb.
			local floors: { Vector3 } = {}
			for _, waypoint in waypoints or {} do
				if waypoint.Label == Config.LinkLabel then
					break
				end
				table.insert(floors, waypoint.Position)
			end
			local points, whole = CeilingWay.Way(floors, self:_room())
			if whole and order.Stray and #floors >= 2 then
				local lines: { Point } = {}
				for _, floor in floors do
					table.insert(lines, { Position = floor, Normal = UP })
				end
				local bends = {}
				for _, point in loose(lines) do
					table.insert(bends, point.Position)
				end
				local others, all = CeilingWay.Way(bends, self:_room())
				if all then
					points = others
				end
			end
			if #points >= 2 then
				resolve(points)
			else
				reject("no ceiling that way")
			end
			return
		end
		if waypoints and #waypoints >= 2 then
			resolve(loose(self:_pointsFrom(waypoints)))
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
			local onFloor = self:_footing()
			if not onFloor or self._ceiling ~= (order.Ceiling == true) then
				return -- it went up a wall meanwhile: it will be asked again
			end
			local up = if self._ceiling then -1 else 1
			if order.Accel and #points > 2 and points[1].Normal.Y * up > 0.7 and points[2].Normal.Y * up > 0.7 then
				table.remove(points, 1) -- where it was when it asked: behind it by now
			end
			self:_startTrack(points, nil)
			if self._state == "Moving" then
				local _, now = self:_footing()
				-- As fast as it already goes that way: the rest it has to brake off (_carry).
				self._speed = math.max(0, self._drift:Dot(now))
				self._pace, self._accel = order.Pace, order.Accel
				self._steered, self._lost = order, 0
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

-- Its weight. The track is where it wants to be; the ball has a speed of its own,
-- which can only change by its grip. Walking, that is enough for any turn. Rushing,
-- it swings wide, runs on past a doorway, and slides along or bumps into what is
-- there (by hand: nothing here collides) until it has turned itself round. On walls
-- and ceilings it clings to its track. `rail`: where the track has it now.
function NavCrawler._carry(self: NavCrawler, dt: number, rail: Vector3, onFloor: boolean, moving: boolean): Vector3
	local body = self._body
	local off = levelled(rail - body)
	local function cling(): Vector3
		local gap = rail - body
		local left = math.max(gap.Magnitude - (self._speed + CLING) * dt, 0)
		return if left > 0.01 then rail - gap.Unit * left else rail
	end
	if not onFloor then
		self._drift = self._drift * math.exp(-dt * 8)
		return cling()
	end
	local along = Vector3.zero
	local track = self._track
	if moving and track then
		local _, heading = self:_footing()
		along = levelled(heading) * self._speed
	end
	local steered = self._steered
	local loose = steered ~= nil and steered.Turn ~= nil
	local wanted = if moving then along + off * (if loose then LOOSE_PULL else PULL) else Vector3.zero
	local most = math.max(self._speed + 1, Config.SpiderFloorSpeed)
	if wanted.Magnitude > most then
		wanted = wanted.Unit * most
	end
	-- Speeding up and slowing down is one thing, turning another.
	local change = wanted - self._drift
	local accel = self._accel or GRIP
	local turn = if self._drift.Magnitude > SLIDES and steered and steered.Turn then steered.Turn else accel
	local ahead = if self._drift.Magnitude > 1e-3 then self._drift.Unit else Vector3.zero
	local push = ahead * math.clamp(change:Dot(ahead), -accel * dt, accel * dt)
	local aside = change - ahead * change:Dot(ahead)
	if aside.Magnitude > turn * dt then
		aside = aside.Unit * turn * dt
	end
	local drift = self._drift + push + aside
	if moving and off.Magnitude < 0.6 and (wanted - drift).Magnitude < 1e-3 then
		self._drift = drift
		return rail:Lerp(Vector3.new(body.X, rail.Y, body.Z) + drift * dt, math.exp(-dt * 10)) -- on its track, as good as
	end

	-- On its own: out of whatever it runs into, and along it.
	self:_updateFilter()
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self._rayParams.FilterDescendantsInstances
	local to = body + drift * dt
	for _ = 1, 2 do
		for _, part in Workspace:GetPartBoundsInRadius(to, self.Radius, params) do
			if not part.CanCollide then
				continue
			end
			local out = to - part:GetClosestPointOnSurface(to)
			local distance = out.Magnitude
			local level = levelled(out)
			if distance < 1e-3 then
				to, drift = body, Vector3.zero -- inside it: stays where it was
			elseif distance < self.Radius and level.Magnitude > distance * 0.5 then
				local side = level.Unit
				local into = math.min(drift:Dot(side), 0)
				to += side * math.min((self.Radius - distance) * distance / level.Magnitude, (CLING - into) * dt)
				drift -= side * into * (if loose then 1 + BOUNCE else 1.2)
			end
		end
	end
	local up = if self._ceiling then -1 else 1
	local floor = if self._ceiling then self:_ceilingAt(to) else self:_floorAt(to)
	local height = body.Y - self:_offset() * up
	if floor == nil or math.abs(floor.Y - height) > 2 then
		-- An edge: it catches itself, and goes on by its track, down over it if that does.
		self._drift = Vector3.zero
		return if moving then cling() else body
	else
		height += (floor.Y - height) * (1 - math.exp(-dt * 15))
	end
	self._drift = drift
	-- Close to its track, at that one's height (it knows the stairs better).
	local own = Vector3.new(to.X, height + self:_offset() * up, to.Z)
	return if moving then own:Lerp(Vector3.new(to.X, rail.Y, to.Z), math.clamp(1.5 - off.Magnitude, 0, 1)) else own
end

function NavCrawler._canDrop(self: NavCrawler): boolean
	local floor = self:_floorAt(self._body)
	if floor == nil or not self:_clearAt(floor) then
		return false
	end
	-- All the way down too, with the way on it has: past door headers and ledges.
	local room, body, speed = self:_room(), self._body, 0
	local ground = floor.Y + self:_offset() + 0.2
	while true do
		speed = math.min(speed + Workspace.Gravity * FALL_LOOK, FALL_SPEED)
		body += self._drift * FALL_LOOK - UP * speed * FALL_LOOK
		if body.Y <= ground then
			return true
		end
		if body.Y < self._body.Y - 1 and not CeilingWay.Clear(body, room) then
			return false
		end
	end
end

-- What a steering behaviour is told.
function NavCrawler._stateNow(self: NavCrawler, holds: boolean, moving: boolean, busy: boolean): SteerState
	local _, heading = self:_footing()
	return {
		Feet = if self._ceiling or self._leap
			then self:_floorAt(self._body) or self._body
			else self._body - UP * self:_offset(),
		Center = self.Ball.Position,
		Heading = heading,
		OnFloor = holds and not self._ceiling,
		OnCeiling = holds and self._ceiling,
		Moving = moving,
		Busy = busy,
		Straight = function()
			return self:_straight()
		end,
		Overhead = function()
			return self:_perch()
		end,
		Roofed = function()
			return self:_roofed()
		end,
		CanDrop = function()
			return self:_canDrop()
		end,
	}
end

-- Lifted up to a ceiling, or falling off it with the way on it had.
function NavCrawler._fly(self: NavCrawler, dt: number)
	local leap = self._leap :: any
	local body = self._body
	if leap.Up then
		leap.Speed = math.min(leap.Speed + HOIST_ACCEL * dt, HOIST_SPEED)
		local y = body.Y + leap.Speed * dt
		if y >= leap.To.Y then
			self._body, self._ceiling, self._leap = leap.To, true, nil
		else
			self._body = Vector3.new(body.X, y, body.Z)
		end
		self:_publish("Hoist", if y > (leap.To.Y + leap.From) / 2 then -UP else UP)
	else
		leap.Speed = math.min(leap.Speed + Workspace.Gravity * dt, FALL_SPEED)
		local drift = self._drift
		if drift.Magnitude > 0.1 and Workspace:Raycast(body, drift.Unit * (self.Radius + 1), self._rayParams) then
			drift = Vector3.zero
		end
		self._drift = drift
		local to = body + drift * dt
		local floor = self:_floorAt(body)
		if floor and self:_floorAt(to) == nil then
			to = body
		end
		local ground = ((self:_floorAt(to) or floor or leap.To) :: Vector3).Y + self:_offset()
		local y = body.Y - leap.Speed * dt
		if y <= ground then
			self._body, self._drift, self._ceiling, self._leap =
				Vector3.new(to.X, ground, to.Z), drift * 0.3, false, nil
		else
			self._body = Vector3.new(to.X, y, to.Z)
		end
		self:_publish("Drop", UP)
	end
	self._align.Position, self._placed = self._body, self._body
end

function NavCrawler._steer(self: NavCrawler, dt: number, arm: any)
	if self._placed == nil or (self._align.Position - self._placed).Magnitude > 0.01 then
		self._body, self._drift = self._align.Position, Vector3.zero -- the first step, or it was moved
		self._ceiling, self._leap = false, nil
	end
	if self._leap then
		self:_fly(dt)
		arm:Steer(self:_stateNow(false, false, true), dt)
		return
	end
	local moving = self._walking and (self._state == "Moving" or self._state == "Hanging")
	local rail = self._body
	if moving then
		self:_ride(dt)
		rail = self._align.Position
		if self._state == "Idle" and not self._routing then
			moving = false
			self._walking = false
			self._pace = 1
			arm:Arrived(self._gotThere)
		end
	end
	self._body = self:_carry(dt, rail, (self:_footing()), moving)
	if not moving then
		self:_publish(Config.Behavior, if self._ceiling then -UP else UP)
	end
	local place = if not moving and arm:IsEmerging()
		then self._body + self._random:NextUnitVector() * Config.ArmShudder
		else self._body
	self._align.Position, self._placed = place, place
	-- Run past where its way turns off, with a wall in between: it looks for the way from here.
	local steered = self._steered
	if moving and steered and self:_footing() and levelled(rail - self._body).Magnitude > 2 and not self._routing then
		local blocked = Workspace:Raycast(self._body, rail - self._body, self._rayParams) ~= nil
		self._lost = if blocked or levelled(rail - self._body).Magnitude > LOOSE_LAG * 2 then self._lost + dt else 0
		if self._lost > LOST_TIME and steered.Climb == nil then
			self._lost = 0
			steered.Pace = self._pace
			self:_route(steered)
		end
	end
	local onFloor = self:_footing()
	local order = arm:Steer(self:_stateNow(onFloor, moving, self._routing), dt)
	if order == nil or self._routing then
		return
	end
	if type(order) == "table" and order.Goal == nil then
		if moving then
			self._pace, self._accel = order.Pace, order.Accel
		end
		return
	end
	if not onFloor then
		return
	end
	if order == "Up" or order == "Down" then
		local up = order == "Up"
		local to = if up then self:_perch() elseif self:_canDrop() then self:_feet() else nil
		if up ~= self._ceiling and to then
			self._leap = { Up = up, To = to, From = self._body.Y, Speed = 0 } :: any
			if up then
				self._drift = Vector3.zero
			end
			self:_rest()
			self._walking = false
		end
		return
	end
	if order == "Halt" then
		local track = self._track
		if moving and track then
			self._pace = math.max(self._pace, 1)
			local slowing = self._accel or Config.Accel * self._pace
			local stop = self._s + self._speed * self._speed / (2 * slowing) + 0.05
			if stop < track.Length and (if self._ceiling then ceilingOn else floorOn)(track, stop) then
				track.Length = stop
			end
		end
	else
		self:_route(order)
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
