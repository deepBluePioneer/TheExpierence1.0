--!strict
--[[
	NavHaul (server): now and then, with a long straight ahead, the hunting ball
	stops, shoots arms at the walls on both sides further along, and hauls itself
	down it, hand over hand, much faster than it runs. NavHunt says when it may, and
	gives NavCrawler the pace this answers with; the ball stays on the way it was
	walking. Numbers in HuntConfig (Haul...).

	  Brace   brakes, and stands a moment: the warning
	  Shoot   the arms fly (from the second time on it keeps rolling meanwhile)
	  Pull    they hold, and it goes; before it is level with the first of them it
	          shoots again, if there is enough of the straight left

	Publishes what CrawlerGrapple does (Grapple = "Shoot" | "Pull" | "", GrappleAnchor,
	GrappleStart, GrappleShootTime), and GrappleAnchor2, the spot on the other wall
	(nil: only one), so clients draw it with the same limbs.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MoveDeck = require(script.Parent.MoveDeck)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

local ANGLES = { 12, 17, 23, 30, 38, 47 } -- degrees off the way it goes at which it looks for a wall, the furthest spot first
local LIFTS = { 9, 3 } -- degrees up
local STOPPED = 1.5 -- studs/s that count as standing
local LONGEST = 2.5 -- seconds a brace or a pull lasts at most

type NavHaulData = {
	Ball: BasePart,
	Phase: string, -- "None" | "Brace" | "Shoot" | "Pull"
	_config: { [string]: any },
	_params: () -> RaycastParams,
	_random: Random,
	_deck: MoveDeck.MoveDeck,
	_readyAt: number,
	_askAt: number,
	_phaseEnd: number,
	_way: Vector3, -- level: down the straight
	_near: Vector3?, -- the nearer anchor
	_shots: number,
	_pace: number,
}

local NavHaul = {}
NavHaul.__index = NavHaul
export type NavHaul = typeof(setmetatable({} :: NavHaulData, NavHaul))

function NavHaul.new(ball: BasePart, config: { [string]: any }, params: () -> RaycastParams, random: Random, deck: MoveDeck.MoveDeck): NavHaul
	local now = Workspace:GetServerTimeNow()
	local self: NavHaulData = {
		Ball = ball,
		Phase = "None",
		_config = config,
		_params = params,
		_random = random,
		_deck = deck,
		_readyAt = now + random:NextNumber(0, config.HaulApartMin),
		_askAt = 0,
		_phaseEnd = 0,
		_way = Vector3.zAxis,
		_near = nil,
		_shots = 0,
		_pace = 1,
	}
	return setmetatable(self, NavHaul)
end

function NavHaul.Destroy(self: NavHaul)
	for _, name in { "Grapple", "GrappleAnchor", "GrappleAnchor2", "GrappleStart", "GrappleShootTime" } do
		BallState.Set(self.Ball, name, nil)
	end
end

-- Lets go of the walls.
function NavHaul.End(self: NavHaul)
	if self.Phase == "None" then
		return
	end
	local config = self._config
	self.Phase = "None"
	self._readyAt = Workspace:GetServerTimeNow() + self._random:NextNumber(config.HaulApartMin, config.HaulApartMax)
	BallState.Set(self.Ball, "Grapple", "")
end

-- A spot to hold on to on the wall to one side (1 | -1) ahead, no further along than `along`.
function NavHaul._wall(self: NavHaul, center: Vector3, way: Vector3, side: number, along: number): Vector3?
	local config, params = self._config, self._params()
	for _, angle in ANGLES do
		local flat = CFrame.fromAxisAngle(Vector3.yAxis, math.rad(angle) * side):VectorToWorldSpace(way)
		for _, lift in LIFTS do
			local toward = (flat + Vector3.yAxis * math.tan(math.rad(lift))).Unit
			local hit = Workspace:Raycast(center, toward * config.HaulReach, params)
			if hit == nil or math.abs(hit.Normal.Y) > 0.3 or math.abs(hit.Normal:Dot(way)) > 0.7 then
				continue -- nothing there, a floor or ceiling, or something across the way
			end
			local forward = (hit.Position - center):Dot(way)
			if forward >= config.HaulNear and forward <= along then
				return hit.Position + hit.Normal * 0.15
			end
		end
	end
	return nil
end

function NavHaul._shoot(self: NavHaul, center: Vector3, along: number): boolean
	local way = self._way
	local right, left = self:_wall(center, way, 1, along), self:_wall(center, way, -1, along)
	local first, second = right or left, if right then left else nil
	if first == nil then
		return false
	end
	local now = Workspace:GetServerTimeNow()
	local near, far = first, (first - center).Magnitude
	if second then
		far = math.max(far, (second - center).Magnitude)
		if (second - center):Dot(way) < (first - center):Dot(way) then
			near = second
		end
	end
	local flight = far / self._config.HaulShotSpeed
	local ball = self.Ball
	BallState.Set(ball, "GrappleAnchor", first)
	BallState.Set(ball, "GrappleAnchor2", second)
	BallState.Set(ball, "GrappleShootTime", flight)
	BallState.Set(ball, "GrappleStart", now)
	BallState.Set(ball, "Grapple", "Shoot")
	self._near = near
	self._shots += 1
	self.Phase = "Shoot"
	self._phaseEnd = now + flight + self._config.HaulGrip
	return true
end

-- Every step. `may`: nothing speaks against starting now; `pace`: what it would haul
-- itself at. Answers with the pace and how sharply to get there, or nil: as usual.
function NavHaul.Step(self: NavHaul, state: any, may: boolean, pace: number): (number?, number?)
	local config, now, center = self._config, Workspace:GetServerTimeNow(), state.Center
	if self.Phase == "None" then
		if
			not may
			or now < self._readyAt
			or now < self._askAt
			or not state.Moving
			or not state.OnFloor
			or state.Busy
		then
			return nil, nil
		end
		self._askAt = now + 0.5
		local along, way = state.Straight()
		if along < config.HaulFrom or not self._deck:May("Haul") then
			return nil, nil
		end
		if not (self:_wall(center, way, 1, along) or self:_wall(center, way, -1, along)) then
			return nil, nil
		end
		self.Phase, self._way, self._pace, self._shots = "Brace", way, pace, 0
		self._deck:Used("Haul")
		self._phaseEnd = now + config.HaulBrace
	end

	if not state.Moving or not state.OnFloor or state.Heading:Dot(self._way) < 0.8 then
		self:End() -- it turned off, or is there
		return nil, nil
	end
	local phase = self.Phase
	if phase == "Brace" then
		local speed = self.Ball.AssemblyLinearVelocity.Magnitude
		if now >= self._phaseEnd and (speed <= STOPPED or now >= self._phaseEnd + LONGEST) then
			local along, way = state.Straight()
			self._way = way
			if along < config.HaulAgain or not self:_shoot(center, along) then
				self:End()
				return nil, nil
			end
		end
		return 0, config.HaulBrake
	end
	if phase == "Shoot" then
		if now >= self._phaseEnd then
			self.Phase = "Pull"
			self._phaseEnd = now + LONGEST
			BallState.Set(self.Ball, "Grapple", "Pull")
		end
		return if self._shots > 1 then self._pace else 0, config.HaulAccel
	end
	-- Pull
	local left = ((self._near :: Vector3) - center):Dot(self._way)
	local along, way = state.Straight()
	if along < config.HaulStop or now >= self._phaseEnd then
		self:End() -- time to brake for the end of it
		return nil, nil
	end
	if left < config.HaulRelease then
		self._way = way
		if self._shots >= config.HaulMost or along < config.HaulAgain or not self:_shoot(center, along) then
			self:End()
			return nil, nil
		end
	end
	return self._pace, config.HaulAccel
end

return NavHaul
