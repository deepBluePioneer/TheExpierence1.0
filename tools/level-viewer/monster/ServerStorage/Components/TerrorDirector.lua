--!strict
--[[
	TerrorDirector (server): the Terror Behavior. While it is away, the ball monster
	now and then lets someone know it is there, and no more: it never chases or
	grabs then. Numbers in HuntConfig, under "Terror". There are two kinds:

	  Show   it stands in the next room where they can see it
	  Haunt  it goes about in the next room where they can't, so near that the
	         lights flicker where they are

	It is a director of its own: like HuntDirector it knows where players really
	are, and picks to whom, where and when. HuntDirector decides whose turn it is:
	in the first minutes only this one's (TerrorFirst), later while it is away.

	  Sneak   it goes there by a way that keeps clear of everyone, and the lights
	          stay steady round it. To show itself: to a spot with a clear line to
	          them through a doorway, rather to the side of where they look than
	          behind their back
	  Show    it stands there and stares at them. If they never look, or walk out
	          of its sight, it tries another spot, a few times
	  Haunt   it paces there for a while, and goes
	  Scurry  they looked its way for long enough to see it, or came close: it is
	          off, to the nearest spot they can't see

	What is a doorway it tells by the wall over it: they can see through at eye
	level, but not higher up. So it stands in the next room, in the doorway, or
	in the corridor behind it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local HuntSearch = require(script.Parent.HuntSearch)

local UP = Vector3.yAxis
local LINES = 90 -- it looks along these many from where they are
local EYE = 4 -- studs over the floor: about its middle, and about where people look from

type TerrorData = {
	Phase: string, -- "None" | "Sneak" | "Show" | "Haunt" | "Scurry"
	Kind: string, -- "Show" | "Haunt"
	Goal: Vector3?, -- where it goes now
	Player: Player?, -- to whom
	Shown: number, -- times it got to show itself...
	Seen: number, -- ...or was looked at
	Haunted: number, -- times it went about next door
	_root: BasePart?,
	_others: { [Player]: BasePart },
	_config: { [string]: any },
	_search: HuntSearch.HuntSearch,
	_params: () -> RaycastParams,
	_random: Random,
	_nextAt: number, -- not before this
	_until: number, -- this phase
	_looked: number, -- seconds they have looked at it
	_hidden: number, -- seconds they have been out of its sight
	_often: number, -- x the time between two
	_tries: number, -- other spots it may still try
	_plan: number, -- counts up: an answer to an older question is dropped
	_asking: boolean,
}

local TerrorDirector = {}
TerrorDirector.__index = TerrorDirector
export type TerrorDirector = typeof(setmetatable({} :: TerrorData, TerrorDirector))

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function clock(): number
	return Workspace:GetServerTimeNow()
end

function TerrorDirector.new(
	config: { [string]: any },
	search: HuntSearch.HuntSearch,
	params: () -> RaycastParams,
	random: Random
): TerrorDirector
	local self: TerrorData = {
		Phase = "None",
		Kind = "Show",
		Goal = nil,
		Player = nil,
		Shown = 0,
		Seen = 0,
		Haunted = 0,
		_root = nil,
		_others = {},
		_config = config,
		_search = search,
		_params = params,
		_random = random,
		_nextAt = math.huge,
		_until = 0,
		_looked = 0,
		_hidden = 0,
		_often = 1,
		_tries = 0,
		_plan = 0,
		_asking = false,
	}
	return setmetatable(self, TerrorDirector)
end

-- It just went away (`rest`: and is to leave everyone alone this time), or is back to hunting (rest too).
function TerrorDirector.Reset(self: TerrorDirector, rest: boolean)
	self:_over()
	if rest then
		self._nextAt = math.huge
	else
		self._nextAt = clock() + self._random:NextNumber(self._config.TerrorAfterMin, self._config.TerrorAfterMax)
	end
end

function TerrorDirector._over(self: TerrorDirector)
	self.Phase, self.Goal, self.Player, self._root = "None", nil, nil, nil
	self._plan += 1
	self._asking = false
	self._nextAt = clock() + self._random:NextNumber(self._config.TerrorApartMin, self._config.TerrorApartMax) * self._often
end

-- ---------------------------------------------------------------- where

function TerrorDirector._open(self: TerrorDirector, from: Vector3, to: Vector3): boolean
	return Workspace:Raycast(from, to - from, self._params()) == nil
end

-- Is there a wall between them, over the doorway if they can see each other? Then they are in two rooms.
function TerrorDirector._apart(self: TerrorDirector, eye: Vector3, spot: Vector3): boolean
	local up = UP * (self._config.TerrorLintel - EYE)
	return not self:_open(eye + up, spot + UP * EYE + up)
end

-- Spots someone at `eye` could see it at through a doorway: out along lines all round, from the doorway on.
function TerrorDirector._spots(self: TerrorDirector, eye: Vector3): { Vector3 }
	local config, params = self._config, self._params()
	local found = {}
	local turn = self._random:NextNumber(0, math.pi * 2)
	for k = 1, LINES do
		local angle = turn + k * math.pi * 2 / LINES
		local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local hit = Workspace:Raycast(eye, way * (config.TerrorFar + 4), params)
		local far = (if hit then hit.Distance else config.TerrorFar + 4) - 4
		if far < config.TerrorNear then
			continue
		end
		-- Open at eye level but not over it: the wall over a doorway.
		local over = Workspace:Raycast(eye + UP * (config.TerrorLintel - EYE), way * far, params)
		if over == nil then
			continue
		end
		for at = math.max(config.TerrorNear, over.Distance), far, 5 do
			local spot = self._search:Floor(eye + way * at)
			if spot and self._search:Clear(spot) and self:_open(eye, spot + UP * EYE) then
				table.insert(found, spot)
			end
		end
	end
	return found
end

-- The best place near `feet` where they can't see it: straight there rather than round a corner, and not nearer to them.
function TerrorDirector._hide(self: TerrorDirector, feet: Vector3): Vector3?
	local root = self._root :: BasePart
	local eye, off = root.Position + UP, flat(root.Position - feet).Magnitude
	local best, most = nil, -math.huge
	for _, spot in self._search:Around(feet, 8, 50, 14, 60) do
		local far = flat(root.Position - spot).Magnitude
		if far >= off - 4 and not self:_open(eye, spot + UP * EYE) then
			local score = (if self._search:Open(feet, spot) then 40 else 0) - (spot - feet).Magnitude
			if score > most then
				best, most = spot, score
			end
		end
	end
	return best
end

-- Spots round `center` where nobody at `eye` can see it, with a wall between.
function TerrorDirector._behind(self: TerrorDirector, eye: Vector3, center: Vector3, inner: number, outer: number, count: number): { Vector3 }
	local found = {}
	for _, spot in self._search:Around(center, inner, outer, count, count * 3) do
		if
			flat(spot - eye).Magnitude >= self._config.TerrorNear
			and not self:_open(eye, spot + UP * EYE)
			and self:_apart(eye, spot)
			and self._search:IsPlace(spot)
		then
			table.insert(found, spot)
		end
	end
	return found
end

-- Finds a spot for it, and a way there. In its own time: then it sneaks there.
function TerrorDirector._seek(self: TerrorDirector, feet: Vector3)
	local config, search, root = self._config, self._search, self._root :: BasePart
	local eye = root.Position + UP
	local facing = flat(root.CFrame.LookVector)
	local all, found = {}, {}
	local haunt = self.Kind == "Haunt"
	local spots = if haunt
		then self:_behind(eye, root.Position, config.TerrorNear, config.HauntFar, 24)
		else self:_spots(eye)
	for _, spot in spots do
		local way = flat(spot - root.Position)
		-- Best a bit to the side of where they look: they may well catch sight of it, but not at once.
		local turn = if facing.Magnitude > 0.1 then math.deg(math.acos(math.clamp(facing.Unit:Dot(way.Unit), -1, 1))) else 90
		table.insert(all, { Spot = spot, Score = (if haunt then -way.Magnitude else -math.abs(turn - config.TerrorSide)) + self._random:NextNumber(0, 40) })
	end
	table.sort(all, function(a, b)
		return a.Score > b.Score
	end)
	-- Well apart, so that no way to one doesn't mean no way to any.
	for _, one in all do
		local apart = true
		for _, other in found do
			if (other.Spot - one.Spot).Magnitude < 12 then
				apart = false
				break
			end
		end
		if apart then
			table.insert(found, one)
		end
	end

	self._plan += 1
	self._asking = true
	local plan = self._plan
	local function try(k: number)
		local pick = found[k]
		if pick == nil or k > 8 then
			self:_over()
			self._nextAt = clock() + config.TerrorRetry
			return
		end
		search:Way(feet, pick.Spot):andThen(function(way)
			if self._plan ~= plan then
				return
			elseif not way.Points or way.Length > config.TerrorWalk or not self:_clear(way.Points, feet) then
				try(k + 1)
				return
			end
			local function sneak()
				self._asking = false
				self.Phase, self.Goal = "Sneak", pick.Spot
				self._until = clock() + way.Length / (config.TerrorPace * 8) + config.TerrorSneakMost
			end
			if not haunt then
				sneak()
				return
			end
			-- Only next door to them, not just near through a wall.
			search:WalkLength(pick.Spot, root.Position - UP * 3):andThen(function(length: number)
				if self._plan ~= plan then
					return
				elseif length <= config.HauntWalk then
					sneak()
				else
					try(k + 1)
				end
			end)
		end)
	end
	try(1)
end

-- Does the way keep clear of everyone?
function TerrorDirector._clear(self: TerrorDirector, points: { Vector3 }, feet: Vector3): boolean
	for _, root in self._others do
		local keep = math.min(self._config.TerrorKeep, (root.Position - feet).Magnitude * 0.8)
		for _, point in points do
			if (root.Position - point).Magnitude < keep then
				return false
			end
		end
	end
	return true
end

-- ---------------------------------------------------------------- when

-- Every half second while it is away: is it time, and is there someone who can bear it? `first`: it does nothing else yet.
function TerrorDirector.Consider(
	self: TerrorDirector,
	feet: Vector3,
	roots: { [Player]: BasePart },
	menace: { [Player]: number },
	first: boolean
)
	local config, now = self._config, clock()
	self._others = roots
	self._often = if first then config.TerrorOften else 1
	if self.Phase ~= "None" or self._asking or now < self._nextAt then
		return
	end
	if not first and self._random:NextNumber() >= config.TerrorChance then
		self:_over()
		return
	end
	if not first then
		-- Someone who has followed it is in for something else.
		for _, root in roots do
			local eye = root.Position + UP
			if (feet - eye).Magnitude <= config.ViewRange and self:_open(eye, feet + UP * EYE) then
				self._nextAt = now + config.TerrorRetry
				return
			end
		end
	end
	local least = math.huge
	for player, root in roots do
		local borne = menace[player] or 0
		local calm = borne < config.TerrorCalm
		if flat(root.AssemblyLinearVelocity).Magnitude > config.SilentSpeed then
			borne += 100 -- on the move, they will be gone by the time it is there
		end
		if calm and borne < least and HidingSpots.StateOf(root) == "" then
			self.Player, self._root, least = player, root, borne
		end
	end
	if self._root == nil then
		self._nextAt = now + config.TerrorRetry
		return
	end
	self._tries = config.TerrorTries
	self.Kind = if self._random:NextNumber() < config.HauntShare then "Haunt" else "Show"
	self:_seek(feet)
end

-- Another spot, if it may; else that was it.
function TerrorDirector._again(self: TerrorDirector, feet: Vector3)
	local config = self._config
	if self._tries <= 0 then
		self:_over()
		self._nextAt = clock() + config.TerrorRetry * 3
		return
	end
	self._tries -= 1
	self.Phase, self.Goal, self._looked, self._hidden = "None", nil, 0, 0
	self:_seek(feet)
end

-- One thought of it. Where to and how: Phase and Goal.
function TerrorDirector.Think(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, now, root = self._config, clock(), self._root
	if root == nil or root.Parent == nil or HidingSpots.StateOf(root) ~= "" then
		self:_over() -- they are gone, or hide
		return
	end
	if self.Phase == "Scurry" then
		if now > self._until then
			self:_over()
		end
		return
	end
	local eye = root.Position + UP
	local way = center - eye
	local open = way.Magnitude <= config.ViewRange and self:_open(eye, center)
	local looks = open and root.CFrame.LookVector:Dot(way.Unit) >= math.cos(math.rad(config.TerrorLook / 2))
	self._looked = if looks then self._looked + dt else 0
	if self._looked >= config.TerrorGlimpse or open and way.Magnitude < config.TerrorKeep then
		if looks then
			self.Seen += 1
			if self.Phase == "Sneak" then
				self.Shown += 1 -- on its way there already
			end
		end
		self.Phase, self.Goal = "Scurry", self:_hide(feet)
		self._until = now + config.TerrorScurryMost
		if self.Goal == nil then
			self:_over() -- nowhere to hide: it just goes
		end
	elseif self.Phase == "Sneak" then
		-- They may have walked on.
		local spot = self.Goal :: Vector3
		local far = (spot - root.Position).Magnitude
		local lost = far > config.TerrorFar * 1.3
			or far < config.TerrorNear * 0.7
			or self:_open(eye, spot + UP * EYE) == (self.Kind == "Haunt")
			or not self:_apart(eye, spot)
		self._hidden = if lost then self._hidden + dt else 0
		if self._hidden > config.TerrorLost or now > self._until then
			self:_again(feet)
		end
	elseif self.Phase == "Haunt" then
		if way.Magnitude > config.TerrorFar * 1.3 or now > self._until then
			self:_over() -- they went, or that was enough
		elseif self.Goal == nil then
			-- To and fro in there, never where they could see it.
			for _, spot in self:_behind(eye, feet, 8, 26, 6) do
				if self._search:Open(feet, spot) then
					self.Goal = spot
					break
				end
			end
		end
	else
		self._hidden = if open then 0 else self._hidden + dt
		if self._hidden > config.TerrorLost or now > self._until then
			self:_again(feet)
		end
	end
end

-- The walk to Goal is over.
function TerrorDirector.Arrived(self: TerrorDirector, ok: boolean, feet: Vector3)
	local config, eye = self._config, (self._root :: BasePart).Position + UP
	if self.Phase == "Scurry" then
		self:_over()
	elseif self.Phase == "Haunt" then
		self.Goal = nil -- another one
	elseif
		not ok
		or not self:_apart(eye, feet)
		or self:_open(eye, feet + UP * EYE) == (self.Kind == "Haunt")
		or flat(eye - feet).Magnitude > config.TerrorFar * 1.3
	then
		self:_again(feet) -- they moved on just then
	elseif self.Kind == "Haunt" then
		self.Phase, self.Goal = "Haunt", nil
		self.Haunted += 1
		self._until = clock() + self._random:NextNumber(config.HauntMin, config.HauntMax)
	else
		self.Phase, self._hidden = "Show", 0
		self.Shown += 1
		self._until = clock() + self._random:NextNumber(config.TerrorShowMin, config.TerrorShowMax)
	end
end

-- What it stares at.
function TerrorDirector.Face(self: TerrorDirector): Vector3?
	return if self._root then self._root.Position + UP else nil
end

return TerrorDirector
