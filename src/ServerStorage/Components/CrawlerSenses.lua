--!strict
--[[
	CrawlerSenses (server)

	Reads the space around a crawling enemy and writes what it finds into the
	brain's blackboard. Runs a few times a second, not every frame.

	Writes:
	  Heading, Right            flat direction it wants to go, and its right side
	  LeftDist, RightDist, Width   free space to each side (corridor test)
	  AheadDist                 free space straight ahead
	  CeilingDist               free space above
	  DropAhead, DropDepth      floor falls away just ahead
	  DoorAhead, DoorFound      a doorway on the route ahead (CrawlerDoorway.Door)
	  StairsAhead               the route ahead steps up or down
	  Context                   "Stairs" | "Doorway" | "Corridor" | "Room"
	  Target, TargetPos, TargetDist, CanSee, LastSeen, LastSeenTime
	  Stuck                     barely moved for StuckWindow while trying to
]]

local Workspace = game:GetService("Workspace")

local CrawlerDoorway = require(script.Parent.CrawlerDoorway)

local CrawlerSenses = {}

export type SenseInput = {
	Position: Vector3,
	Radius: number,
	GoalDirection: Vector3, -- where it is heading (unit or zero)
	Waypoints: { PathWaypoint },
	WaypointIndex: number,
	Target: BasePart?,
	Revealed: boolean?, -- a crawlspace hider close enough to see under the table
	RayParams: RaycastParams,
	Tuning: { [string]: any },
	Now: number,
}

local function rayDistance(origin: Vector3, direction: Vector3, params: RaycastParams): number
	local hit = Workspace:Raycast(origin, direction, params)
	return if hit then hit.Distance else direction.Magnitude
end

-- Does the route ahead step up or down several times (stairs)?
local function stairsOnRoute(input: SenseInput): boolean
	local waypoints = input.Waypoints
	local start = input.WaypointIndex
	local steps = 0
	for i = math.max(start, 2), math.min(start + 5, #waypoints) do
		local rise = math.abs(waypoints[i].Position.Y - waypoints[i - 1].Position.Y)
		if rise > 0.5 and rise < 4 then
			steps += 1
		end
	end
	return steps >= 2
end

-- Do floor heights just ahead climb or fall in a staircase pattern?
local function stairsUnderfoot(position: Vector3, heading: Vector3, radius: number, params: RaycastParams): boolean
	local heights = {}
	for i = 1, 3 do
		local probe = position + heading * (radius + i * 1.6) + Vector3.new(0, radius, 0)
		local hit = Workspace:Raycast(probe, Vector3.new(0, -(radius * 3 + 4), 0), params)
		if hit == nil then
			return false
		end
		heights[i] = hit.Position.Y
	end
	local a, b = heights[2] - heights[1], heights[3] - heights[2]
	return math.abs(a) > 0.4 and math.abs(b) > 0.4 and (a > 0) == (b > 0)
end

function CrawlerSenses.Sense(bb: { [string]: any }, input: SenseInput)
	local t = input.Tuning
	local params = input.RayParams
	local position = input.Position
	local radius = input.Radius
	local now = input.Now

	-- Heading: flat direction it wants to go (fall back to the previous one).
	local flat = Vector3.new(input.GoalDirection.X, 0, input.GoalDirection.Z)
	local heading: Vector3 = if flat.Magnitude > 1e-3 then flat.Unit else (bb.Heading or Vector3.zAxis)
	local right = heading:Cross(Vector3.yAxis).Unit
	bb.Heading, bb.Right = heading, right

	-- Space around.
	local side = t.SenseSideRange
	bb.LeftDist = rayDistance(position, -right * side, params)
	bb.RightDist = rayDistance(position, right * side, params)
	bb.Width = bb.LeftDist + bb.RightDist
	bb.AheadDist = rayDistance(position, heading * t.SenseAheadRange, params)
	bb.CeilingDist = rayDistance(position, Vector3.new(0, 40, 0), params)

	-- Ledge just ahead?
	local edgeProbe = position + heading * (radius + 2.5)
	local down = Workspace:Raycast(edgeProbe, Vector3.new(0, -(radius + t.DropHeight + 6), 0), params)
	local floorBelow = Workspace:Raycast(position, Vector3.new(0, -(radius + 6), 0), params)
	local hereY = if floorBelow then floorBelow.Position.Y else position.Y - radius
	local depth = if down then hereY - down.Position.Y else math.huge
	bb.DropDepth = depth
	bb.DropAhead = depth > t.DropHeight

	-- Doorway on the route ahead: true centre, facing and width (see CrawlerDoorway).
	-- Skip the one we just came through, and openings too narrow for the body.
	local door = CrawlerDoorway.Find(position, heading, t, params)
	if door then
		local justPassed = bb.LastDoorCenter ~= nil and (door.Center - bb.LastDoorCenter).Magnitude < 3 and now < (bb.DoorCooldownUntil or 0)
		local fits = door.Width >= radius * 2 + t.DoorMinClearance
		if justPassed or not fits then
			door = nil
		end
	end
	bb.DoorFound = door
	bb.DoorAhead = door ~= nil

	bb.StairsAhead = stairsOnRoute(input) or stairsUnderfoot(position, heading, radius, params)

	if bb.StairsAhead then
		bb.Context = "Stairs"
	elseif bb.DoorAhead then
		bb.Context = "Doorway"
	elseif bb.Width < t.CorridorWidth then
		bb.Context = "Corridor"
	else
		bb.Context = "Room"
	end

	-- Player.
	local target = input.Target
	bb.Target = target
	if target then
		local toTarget = target.Position - position
		bb.TargetPos = target.Position
		bb.TargetDist = toTarget.Magnitude
		local blocker = Workspace:Raycast(position, toTarget, params)
		bb.CanSee = input.Revealed == true or blocker == nil or blocker.Instance:IsDescendantOf(target.Parent :: Instance)
		if bb.CanSee then
			bb.LastSeenRoot = target
			bb.LastSeen = target.Position
			bb.LastSeenTime = now
			local v = target.AssemblyLinearVelocity
			bb.LastSeenVelocity = Vector3.new(v.X, 0, v.Z) -- to guess where they went
		end
		-- Is the player facing it? (their character's facing: the server can't see cameras)
		local back = Vector3.new(-toTarget.X, 0, -toTarget.Z)
		local look = target.CFrame.LookVector
		local facing = Vector3.new(look.X, 0, look.Z)
		bb.TargetFacing = if back.Magnitude > 1e-3 and facing.Magnitude > 1e-3 then facing.Unit:Dot(back.Unit) else -1
	else
		bb.TargetFacing = -1
		bb.TargetPos = nil
		bb.TargetDist = math.huge
		bb.CanSee = false
	end

	-- Stuck: barely moved over a window while trying to move.
	if bb.StuckSampleTime == nil then
		bb.StuckSampleTime, bb.StuckSamplePos = now, position
	elseif now - bb.StuckSampleTime >= t.StuckWindow then
		local moved = (position - bb.StuckSamplePos).Magnitude
		bb.Stuck = bb.WantsToMove == true and moved < t.StuckDistance
		bb.StuckSampleTime, bb.StuckSamplePos = now, position
	end
end

return CrawlerSenses
