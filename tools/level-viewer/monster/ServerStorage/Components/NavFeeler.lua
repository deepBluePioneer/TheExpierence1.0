--!strict
--[[
	NavFeeler (server): the arm the hunting ball (NavHunt) feels round corners
	with. Unlike Reach (NavArm) it knows nothing of players: it goes to a given
	point and comes back; NavHunt asks HuntSenses whether its tip found someone.

	  Rise     lifts out of the ball (NavCrawlerConfig.ArmRiseTime)
	  Snake    the tip runs along the way there, slower in bends
	  Hold     feels about at the end (HuntConfig.FeelHold)
	  Retract  back in (Recall(true): fast)

	The ball must stay where it is until Phase is "None" again. The way is a thin
	path on the navigation mesh, ArmSurfaceGap off the floor. It is published as
	NavArm's is (Probe, ProbeStart, ProbeRoute child...), so the client draws it
	the same.
]]

local PathfindingService = game:GetService("PathfindingService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)
local ArmTiming = require(ReplicatedStorage.Source.Shared.ArmTiming)
local ProbeRoute = require(ReplicatedStorage.Source.Shared.ProbeRoute)
local MoveConfig = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)

local UP = Vector3.yAxis
local MAX_POINTS = 60

export type Phase = "None" | "Plan" | "Rise" | "Snake" | "Hold" | "Retract"

type FeelerData = {
	Ball: BasePart,
	Phase: Phase,
	_config: { [string]: any },
	_trove: any,
	_holder: Configuration,
	_params: () -> RaycastParams,
	_ends: number, -- when this phase is over
	_start: number,
	_points: { Vector3 },
	_cumulative: { number },
	_times: { number },
	_count: number, -- points on the holder now
	_hold: number?, -- seconds at the end (nil: FeelHold)
}

local NavFeeler = {}
NavFeeler.__index = NavFeeler
export type NavFeeler = typeof(setmetatable({} :: FeelerData, NavFeeler))

function NavFeeler.new(ball: BasePart, config: { [string]: any }, params: () -> RaycastParams): NavFeeler
	local trove = Trove.new()
	local holder = trove:Add(Instance.new("Configuration"))
	holder.Name = "ProbeRoute"
	holder.Parent = ball
	ball:SetAttribute("ArmFromCenter", true)
	local self: FeelerData = {
		Ball = ball,
		Phase = "None",
		_config = config,
		_trove = trove,
		_holder = holder,
		_params = params,
		_ends = 0,
		_start = 0,
		_points = {},
		_cumulative = {},
		_times = {},
		_count = 0,
		_hold = nil,
	}
	return setmetatable(self, NavFeeler)
end

function NavFeeler._setPhase(self: NavFeeler, phase: Phase, ends: number)
	self.Phase = phase
	self._ends = ends
	self.Ball:SetAttribute("Probe", if phase == "None" or phase == "Plan" then "" else phase)
end

-- Floor waypoints as an even, smooth line from the ball's middle, clear of the floor.
function NavFeeler._smooth(self: NavFeeler, center: Vector3, waypoints: { PathWaypoint }): { Vector3 }
	local gap = MoveConfig.ArmSurfaceGap
	local control = { center }
	for i = 2, #waypoints do
		table.insert(control, waypoints[i].Position + UP * gap)
	end
	local dense = { center }
	for k = 1, #control - 1 do
		local p0, p1 = control[math.max(k - 1, 1)], control[k]
		local p2, p3 = control[k + 1], control[math.min(k + 2, #control)]
		local steps = math.max(1, math.ceil((p2 - p1).Magnitude))
		for step = 1, steps do
			local t = step / steps
			local t2, t3 = t * t, t * t * t
			local point = 0.5
				* ((2 * p1) + (-p0 + p2) * t + (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2 + (-p0 + 3 * p1 - 3 * p2 + p3) * t3)
			local hit = Workspace:Raycast(point + UP * 2, UP * -(2 + gap), self._params())
			table.insert(dense, if hit then hit.Position + UP * gap else point)
		end
	end
	local cumulative = ProbeRoute.Measure(dense)
	local total = math.min(cumulative[#cumulative], self._config.FeelMaxLength)
	local count = math.clamp(math.ceil(total / MoveConfig.ArmSpacing) + 1, 2, MAX_POINTS)
	local points = {}
	for k = 0, count - 1 do
		local point = ProbeRoute.PointAt(dense, cumulative, total * k / (count - 1))
		table.insert(points, point)
	end
	return points
end

function NavFeeler._begin(self: NavFeeler, points: { Vector3 })
	local ball, holder = self.Ball, self._holder
	local cumulative = ProbeRoute.Measure(points)
	local speed = self._config.FeelSpeed
	local times = { 0 }
	for i = 2, #points do
		local before = points[i] - points[math.max(i - 2, 1)]
		local after = points[math.min(i + 2, #points)] - points[i]
		local bend = 0
		if before.Magnitude > 1e-3 and after.Magnitude > 1e-3 then
			bend = math.clamp((1 - before.Unit:Dot(after.Unit)) * 3, 0, 1)
		end
		local ease = math.clamp(0.4 + cumulative[i] / 6, 0.4, 1)
		times[i] = times[i - 1]
			+ (cumulative[i] - cumulative[i - 1]) / (speed * ease * (1 + (MoveConfig.ArmCornerSlow - 1) * bend))
	end
	for i, point in points do
		holder:SetAttribute("Point" .. i, point)
		holder:SetAttribute("Normal" .. i, UP)
		holder:SetAttribute("Time" .. i, times[i])
	end
	for i = #points + 1, self._count do
		holder:SetAttribute("Point" .. i, nil)
		holder:SetAttribute("Normal" .. i, nil)
		holder:SetAttribute("Time" .. i, nil)
	end
	self._points, self._cumulative, self._times, self._count = points, cumulative, times, #points
	self._start = Workspace:GetServerTimeNow() + MoveConfig.ArmRiseTime
	holder:SetAttribute("Count", #points)
	holder:SetAttribute("RouteId", self._start)
	ball:SetAttribute("ProbeSpeed", speed)
	ball:SetAttribute("ProbeLength", cumulative[#cumulative])
	ball:SetAttribute("ProbeStart", self._start)
	self:_setPhase("Rise", self._start)
end

-- Along these points, the first the ball's middle, wherever they go. It feels about at the end for `hold` seconds.
function NavFeeler.Trace(self: NavFeeler, points: { Vector3 }, hold: number)
	if self.Phase ~= "None" then
		return
	end
	local cumulative = ProbeRoute.Measure(points)
	local total = cumulative[#cumulative]
	local count = math.clamp(math.ceil(total / 0.75) + 1, 2, MAX_POINTS)
	local even = {}
	for k = 0, count - 1 do
		table.insert(even, (ProbeRoute.PointAt(points, cumulative, total * k / (count - 1))))
	end
	self:_begin(even)
	self._hold = hold
end

-- Off to `goal`, from the floor under the ball.
function NavFeeler.Send(self: NavFeeler, feet: Vector3, center: Vector3, goal: Vector3)
	if self.Phase ~= "None" then
		return
	end
	self._hold = nil
	self:_setPhase("Plan", Workspace:GetServerTimeNow() + 4)
	self._trove:AddPromise(Promise.new(function(resolve, reject)
		local path = PathfindingService:CreatePath({
			AgentRadius = MoveConfig.ArmAgentRadius,
			AgentHeight = 2,
			AgentCanJump = false,
			AgentCanClimb = false,
			WaypointSpacing = 3,
			Costs = { [MoveConfig.LinkLabel] = math.huge }, -- along the floor only
		})
		local ok = pcall(function()
			path:ComputeAsync(feet, goal)
		end)
		if not ok or path.Status ~= Enum.PathStatus.Success then
			reject("no way there")
			return
		end
		local waypoints = path:GetWaypoints()
		for _, waypoint in waypoints do
			if waypoint.Label == MoveConfig.LinkLabel then
				reject("only over a wall")
				return
			end
		end
		if #waypoints < 2 then
			reject("it is there")
			return
		end
		resolve(self:_smooth(center, waypoints))
	end)
		:andThen(function(points: { Vector3 })
			if self.Phase == "Plan" then
				self:_begin(points)
			end
		end)
		:catch(function()
			if self.Phase == "Plan" then
				self:_setPhase("None", 0)
			end
		end))
end

function NavFeeler._out(self: NavFeeler): number
	if self.Phase == "Snake" or self.Phase == "Hold" then
		return ArmTiming.TipOut(self._times, self._cumulative, Workspace:GetServerTimeNow() - self._start)
	end
	return 0
end

-- Where its tip is, while it is feeling about (nil: it isn't).
function NavFeeler.Tip(self: NavFeeler): Vector3?
	if self.Phase == "Snake" or self.Phase == "Hold" then
		return (ProbeRoute.PointAt(self._points, self._cumulative, self:_out()))
	end
	return nil
end

function NavFeeler.Recall(self: NavFeeler, fast: boolean)
	if self.Phase == "Plan" then
		self:_setPhase("None", 0)
	elseif self.Phase == "Rise" or self.Phase == "Snake" or self.Phase == "Hold" then
		local now = Workspace:GetServerTimeNow()
		local out = self:_out()
		local speed = if fast then self._config.FeelAlarm else self._config.FeelRetract
		local duration = out / speed * MoveConfig.ArmRetractTimeScale
		local ball = self.Ball
		ball:SetAttribute("ProbeRetractFrom", out)
		ball:SetAttribute("ProbeRetractSpeed", speed)
		ball:SetAttribute("ArmRetractTime", duration)
		ball:SetAttribute("ProbeRetractStart", now)
		self:_setPhase("Retract", now + duration)
	end
end

function NavFeeler.Step(self: NavFeeler)
	local now = Workspace:GetServerTimeNow()
	if self.Phase == "None" or now < self._ends then
		return
	end
	if self.Phase == "Rise" then
		self:_setPhase("Snake", self._start + self._times[#self._times])
	elseif self.Phase == "Snake" then
		self:_setPhase("Hold", now + (self._hold or self._config.FeelHold))
	elseif self.Phase == "Hold" then
		self:Recall(false)
	else
		self:_setPhase("None", 0)
	end
end

function NavFeeler.Destroy(self: NavFeeler)
	self.Ball:SetAttribute("Probe", "")
	self._trove:Destroy()
end

return NavFeeler
