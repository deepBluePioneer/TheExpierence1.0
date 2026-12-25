--!strict
--[[
	NavCeiling (server): the hunting ball's time on ceilings. NavHunt says when it may
	go up and when it must come down; up there it does its jobs as on the floor, over
	the same ways (NavCrawler, CeilingWay). Numbers in HuntConfig (Ceil..., Dangle...).

	  Brace   on the floor, under enough ceiling: it stops
	  Shoot   arms fly up to the ceiling
	  Up      they hold, and haul it up
	  Aloft   it is up there, for a while, or until the ceiling ends
	  Down    lets go, and falls
	  Land    a moment on the floor to gather itself

	Sent up (Rise), it goes at once, by itself, and stays up there until it is let go (Release) or told to Drop.

	Aloft it may Dangle: it hangs still and lets a few limbs down to just over the
	floor, and waits for someone to walk into them (DangleTips; Touched).

	Publishes CrawlerGrapple's attributes for the arms, and DangleStart (server time;
	nil: none), DangleFloor (its height) and DangleLimbs.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local DangleTips = require(ReplicatedStorage.Source.Shared.DangleTips)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)
local MoveDeck = require(script.Parent.MoveDeck)

local ASIDE = 3.5 -- studs to both sides of its middle: where the arms hold on
local LONGEST = 5 -- seconds a phase that waits for the ball lasts at most

type NavCeilingData = {
	Ball: BasePart,
	Phase: string, -- "None" | "Brace" | "Shoot" | "Up" | "Aloft" | "Down" | "Land"
	Dangling: boolean,
	Stuck: boolean, -- it wants down, but there is no room below
	_config: { [string]: any },
	_params: () -> RaycastParams,
	_random: Random,
	_deck: MoveDeck.MoveDeck,
	_readyAt: number,
	_askAt: number,
	_phaseEnd: number,
	_downAt: number,
	_sent: boolean, -- up there because it was sent
	_hung: boolean, -- it has dangled this time up, or decided not to
	_dangle: { Start: number, Until: number, Floor: number, Count: number }?,
}

local NavCeiling = {}
NavCeiling.__index = NavCeiling
export type NavCeiling = typeof(setmetatable({} :: NavCeilingData, NavCeiling))

local function clock(): number
	return Workspace:GetServerTimeNow()
end

function NavCeiling.new(
	ball: BasePart,
	config: { [string]: any },
	params: () -> RaycastParams,
	random: Random,
	deck: MoveDeck.MoveDeck
): NavCeiling
	local self: NavCeilingData = {
		Ball = ball,
		Phase = "None",
		Dangling = false,
		Stuck = false,
		_config = config,
		_params = params,
		_random = random,
		_deck = deck,
		_readyAt = clock() + random:NextNumber(0, config.CeilApartMin),
		_askAt = 0,
		_phaseEnd = 0,
		_downAt = 0,
		_sent = false,
		_hung = false,
		_dangle = nil,
	}
	return setmetatable(self, NavCeiling)
end

function NavCeiling.Destroy(self: NavCeiling)
	self:Gather()
end

-- Is it at none of its own moves, so that the ball is free for a job?
function NavCeiling.IsFree(self: NavCeiling): boolean
	return self.Phase == "None" or self.Phase == "Aloft"
end

function NavCeiling._between(self: NavCeiling, name: string): number
	return self._random:NextNumber(self._config[name .. "Min"], self._config[name .. "Max"])
end

function NavCeiling._setPhase(self: NavCeiling, phase: string, seconds: number)
	self.Phase = phase
	self._phaseEnd = clock() + seconds
end

function NavCeiling._end(self: NavCeiling, rest: number)
	self:Gather()
	if self.Phase == "Shoot" or self.Phase == "Up" then
		BallState.Set(self.Ball, "Grapple", "")
	end
	self.Phase, self.Stuck, self._sent = "None", false, false
	self._readyAt = clock() + rest
end

-- Down again, as soon as there is room below.
function NavCeiling.Drop(self: NavCeiling)
	self._downAt, self._sent = 0, false
	self:Gather()
end

-- Up from here, whatever the way ahead is like. False: there is no ceiling in reach. Ask again until it is up.
function NavCeiling.Rise(self: NavCeiling, state: any): boolean
	if self.Phase ~= "None" or not state.OnFloor or state.Busy then
		return true
	end
	local perch = state.Overhead()
	if perch == nil or perch.Y - state.Center.Y > self._config.CeilReach then
		return false
	end
	self._sent = true
	self:_setPhase("Brace", self._config.CeilBrace)
	return true
end

-- Nothing holds it up there any more: down as soon as it can, if it was sent.
function NavCeiling.Release(self: NavCeiling)
	if self._sent then
		self:Drop()
	end
end

-- ---------------------------------------------------------------- dangling

-- Lets its limbs down, if the floor is in their reach. False: not here.
function NavCeiling.Dangle(self: NavCeiling, state: any): boolean
	local config = self._config
	local height = state.Center.Y - state.Feet.Y
	if self.Phase ~= "Aloft" or not state.OnCeiling or height < config.DangleFrom or height > config.DangleReach then
		return false
	end
	local now = clock()
	local dangle = {
		Start = now,
		Until = now + self:_between("Dangle"),
		Floor = state.Feet.Y,
		Count = self._random:NextInteger(config.DangleLimbsMin, config.DangleLimbsMax),
	}
	self._dangle, self.Dangling, self._hung = dangle, true, true
	self._deck:Used("Dangle")
	self._downAt = math.max(self._downAt, dangle.Until + 2)
	BallState.Set(self.Ball, "DangleFloor", dangle.Floor)
	BallState.Set(self.Ball, "DangleLimbs", dangle.Count)
	BallState.Set(self.Ball, "DangleStart", now)
	return true
end

-- Pulls them in.
function NavCeiling.Gather(self: NavCeiling)
	if self.Dangling then
		self._dangle, self.Dangling = nil, false
		BallState.Set(self.Ball, "DangleStart", nil)
	end
end

-- Did anyone walk into one? `feel` says whether someone is at a spot.
function NavCeiling.Touched(self: NavCeiling, center: Vector3, feel: (Vector3) -> boolean): boolean
	local dangle = self._dangle
	local since = if dangle then clock() - dangle.Start else 0
	if dangle == nil or since < self._config.DangleShoot then
		return false
	end
	for index = 1, dangle.Count do
		if feel(DangleTips.At(center, dangle.Floor, index, dangle.Count, since, self._params())) then
			return true
		end
	end
	return false
end

-- ---------------------------------------------------------------- up and down

function NavCeiling._shoot(self: NavCeiling, center: Vector3, perch: Vector3)
	local ball, params, now = self.Ball, self._params(), clock()
	local up = Vector3.new(0, perch.Y - center.Y + ball.Size.X * 2, 0)
	local angle = self._random:NextNumber(0, math.pi)
	local aside = Vector3.new(math.cos(angle), 0, math.sin(angle)) * ASIDE
	local spots = {}
	for _, side in { aside, -aside, Vector3.zero } do
		local hit = Workspace:Raycast(center + side, up, params)
		if hit and #spots < 2 then
			table.insert(spots, hit.Position + hit.Normal * 0.15)
		end
	end
	local flight = up.Y / self._config.CeilShotSpeed
	BallState.Set(ball, "GrappleAnchor", spots[1] or perch)
	BallState.Set(ball, "GrappleAnchor2", spots[2])
	BallState.Set(ball, "GrappleShootTime", flight)
	BallState.Set(ball, "GrappleStart", now)
	BallState.Set(ball, "Grapple", "Shoot")
	self:_setPhase("Shoot", flight + self._config.CeilGrip)
end

-- Every step. `may`: nothing speaks against going up; `leave`: something needs it on the floor;
-- `calm`: nothing is up, so before it drops it may dangle.
-- Answers with what NavCrawler is to do ("Halt" | "Up" | "Down"), if anything.
function NavCeiling.Step(self: NavCeiling, state: any, may: boolean, leave: boolean, calm: boolean): string?
	local config, now, phase = self._config, clock(), self.Phase
	local up = state.OnCeiling
	may = may or self._sent
	if phase == "None" then
		if
			not may
			or now < self._readyAt
			or now < self._askAt
			or not state.Moving
			or not state.OnFloor
			or state.Busy
		then
			return nil
		end
		self._askAt = now + 1
		if not self._deck:May("Climb") then
			return nil
		end
		local perch = state.Overhead()
		if perch == nil or perch.Y - state.Center.Y > config.CeilReach or state.Roofed() < config.CeilFrom then
			return nil
		end
		self:_setPhase("Brace", config.CeilBrace)
		self._deck:Used("Climb")
		return "Halt"
	elseif phase == "Brace" then
		if not may or now > self._phaseEnd + LONGEST then
			self:_end(2)
		elseif state.Moving or state.Busy or now < self._phaseEnd then
			if state.Moving and now >= self._askAt then
				self._askAt = now + 0.1
				return "Halt"
			end
		else
			local perch = state.Overhead()
			if perch and perch.Y - state.Center.Y <= config.CeilReach then
				self:_shoot(state.Center, perch)
			else
				self:_end(2) -- it slid on to where it can't
			end
		end
	elseif phase == "Shoot" then
		if now >= self._phaseEnd then
			BallState.Set(self.Ball, "Grapple", "Pull")
			self:_setPhase("Up", LONGEST)
			return "Up"
		end
	elseif phase == "Up" then
		if up then
			BallState.Set(self.Ball, "Grapple", "")
			self:_setPhase("Aloft", 0)
			self._downAt = if self._sent then math.huge else now + self:_between("Ceil")
			self._hung = false
		elseif state.OnFloor and not state.Busy or now > self._phaseEnd then
			self:_end(2) -- something came in between
		end
	elseif phase == "Aloft" then
		if state.OnFloor then
			self:_end(self:_between("CeilApart")) -- it was put there
			return nil
		end
		local dangle = self._dangle
		if dangle and now >= dangle.Until then
			self:Gather()
		end
		self.Stuck = false
		if up and not state.Busy and (leave or now >= self._downAt) then
			if calm and not self._hung then
				self._hung = true
				if self._deck:May("Dangle") and self:Dangle(state) then
					return "Halt"
				end
			end
			if state.CanDrop() then
				self:Gather()
				self:_setPhase("Down", LONGEST)
				return "Down"
			end
			self.Stuck = not state.Moving
		end
	elseif phase == "Down" then
		if state.OnFloor then
			self:_setPhase("Land", config.CeilLand)
		elseif up and not state.Busy then
			self:_setPhase("Aloft", 0) -- it could not
		end
	elseif phase == "Land" and now >= self._phaseEnd then
		self:_end(self:_between("CeilApart"))
	end
	return nil
end

return NavCeiling
