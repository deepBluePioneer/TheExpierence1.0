--!strict
--[[
	TerrorDirector (server): the Terror Behavior. While it is away, the ball monster
	now and then lets someone know it is there, and no more: it never chases or
	grabs then, but for one. Numbers in HuntConfig, under "Terror". There are three kinds:

	  Show   it stands in the next room where they can see it
	  Haunt  it goes about in the next room where they can't, so near that the
	         lights flicker where they are
	  Lurk   it waits on the ceiling of the next room for someone to come in. Then
	         it drops, and is off, or goes for them after all (never in the first minutes)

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
	  Rise    (Lurk) it hauls itself up to the ceiling there
	  Crawl   along it, to where it is nearer to them, out of their sight
	  Lurk    it hangs there, and the lights stay steady. If they go far away, or
	          nobody comes, it lets go and walks on
	  Spring  someone came in under it: the lights start to flicker, and a moment later...
	  Strike  ...it drops and hunts them (NavHunt), or it scurries off. If they look its
	          way while they are that close it always scurries off, at once
	  Scurry  they looked its way for long enough to see it, or came close: it is
	          off, to the nearest spot they can't see. Anyone else who sees it or comes
	          into its sight scares it off too (Startle), whatever it was up to. If they
	          come after it, it runs on, from one such spot to the next, until nobody
	          has seen it for a moment. Off a ceiling it drops first, or (Aloft) flees along it

	What is a doorway it tells by the wall over it: they can see through at eye
	level, but not higher up. So it stands in the next room, in the doorway, or
	in the corridor behind it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local CeilingWay = require(script.Parent.CeilingWay)
local HuntSearch = require(script.Parent.HuntSearch)

local UP = Vector3.yAxis
local LINES = 90 -- it looks along these many from where they are
local HIDES = 8 -- it looks at the way to this many places to run to
local BEEN = 24 -- studs: where they have been, in squares this wide
local EYE = 4 -- studs over the floor: about its middle, and about where people look from

type TerrorData = {
	Phase: string, -- "None" | "Sneak" | "Show" | "Haunt" | "Rise" | "Crawl" | "Lurk" | "Spring" | "Strike" | "Scurry"
	Kind: string, -- "Show" | "Haunt" | "Lurk"
	Goal: Vector3?, -- where it goes now
	Player: Player?, -- to whom
	Shown: number, -- times it got to show itself...
	Seen: number, -- ...or was looked at
	Haunted: number, -- times it went about next door
	Lurked: number, -- times it waited on a ceiling...
	Sprung: number, -- ...someone came in under it...
	Struck: number, -- ...and it went for them
	Aloft: boolean, -- it scurries along the ceiling, if it is on one
	Startled: number, -- times someone it didn't want came into its sight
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
	_been: { [string]: boolean }, -- the squares someone has been in
	_first: boolean, -- it does nothing but this yet
	_fleeAt: number, -- it may think again of where to run to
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
		Lurked = 0,
		Sprung = 0,
		Struck = 0,
		Aloft = false,
		Startled = 0,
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
		_been = {},
		_first = true,
		_fleeAt = 0,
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

-- They may walk on meanwhile, up to this far. (To make their lights flicker it has to stay nearer.)
function TerrorDirector._far(self: TerrorDirector): number
	return (if self.Kind == "Haunt" then self._config.HauntFar else self._config.TerrorFar) * 1.3
end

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

-- Can anyone see this spot? (Whichever way they look.)
function TerrorDirector._exposed(self: TerrorDirector, point: Vector3): boolean
	for _, root in self._others do
		if
			root.Parent ~= nil
			and (root.Position - point).Magnitude <= self._config.ShowRange
			and self:_open(root.Position + UP, point)
		then
			return true
		end
	end
	return false
end

-- The best place near `feet` where nobody can see it: in another room rather than behind something in this one,
-- well away from them, and not past them. If there is none, the one furthest from them. The best few, best first.
function TerrorDirector._hides(self: TerrorDirector, feet: Vector3): { Vector3 }
	local config = self._config
	local all = {}
	local spots = self._search:Around(feet, 8, 50, 14, 60)
	for _, spot in self._search:Around(feet, 40, config.ScurryFar, 14, 60) do
		table.insert(spots, spot)
	end
	for _, spot in spots do
		local way = flat(spot - feet)
		local score = (if self._search:Open(feet, spot) then 40 else 0) - way.Magnitude * 0.6
		local near = math.huge
		for _, root in self._others do
			if root.Parent == nil then
				continue
			end
			local off, far = flat(root.Position - feet), flat(root.Position - spot).Magnitude
			near = math.min(near, far)
			if far < way.Magnitude * 0.7 then
				score -= 400 -- they could be there first
			end
			-- Past them, close by.
			local along = math.clamp(off:Dot(way) / math.max(way:Dot(way), 1), 0, 1)
			if (off - way * along).Magnitude < config.TerrorKeep and off.Magnitude > config.TerrorKeep * 0.5 then
				score -= 300
			end
		end
		score += math.min(near, config.ScurryOff) * 1.5
		if self:_exposed(spot + UP * EYE) then
			score += math.min(near, 200) * 2 - 1000
		elseif self._root and not self:_apart((self._root :: BasePart).Position + UP, spot) then
			score -= 150 -- only behind something: they would walk round it
		end
		table.insert(all, { Spot = spot, Score = score })
	end
	table.sort(all, function(a, b)
		return a.Score > b.Score
	end)
	local best = {}
	for k = 1, math.min(#all, HIDES) do
		table.insert(best, all[k].Spot)
	end
	return best
end

-- Can it go this way without anyone getting there first? (They are about half as fast.)
function TerrorDirector._ahead(self: TerrorDirector, points: { Vector3 }): boolean
	local gone = 0
	for k = 2, #points do
		local a, b = points[k - 1], points[k]
		local long = (b - a).Magnitude
		for step = 6, long + 6, 6 do
			local along = math.min(step, long)
			local point = a + (b - a) * (along / math.max(long, 0.01))
			for _, root in self._others do
				if root.Parent ~= nil and flat(root.Position - point).Magnitude < (gone + along) * 0.55 + 5 then
					return false
				end
			end
		end
		gone += long
	end
	return true
end

-- Picks where to run to. In its own time: it goes on as it was until then.
function TerrorDirector._pickHide(self: TerrorDirector, feet: Vector3)
	local found = self:_hides(feet)
	self._plan += 1
	local plan = self._plan
	local function try(k: number)
		local spot = found[k]
		if spot == nil then
			self.Goal = found[1] -- no way is clear: the best one, then
			return
		end
		self._search:Way(feet, spot):andThen(function(way)
			if self._plan ~= plan then
				return
			elseif way.Points and self:_ahead(way.Points) then
				self.Goal = spot
			else
				try(k + 1)
			end
		end)
	end
	try(1)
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

-- Those of them with a ceiling over them that it can lie in wait on.
function TerrorDirector._roofed(self: TerrorDirector, spots: { Vector3 }): { Vector3 }
	local config, found = self._config, {}
	local room = { Offset = config.LurkSize, Radius = config.LurkSize, Params = self._params() }
	for _, spot in spots do
		local over = CeilingWay.Over(spot, Vector3.xAxis, room)
		if
			over == nil
			or over.Y - spot.Y < config.LurkFrom
			or over.Y - spot.Y > config.CeilReach
			or CeilingWay.Over(spot, Vector3.zAxis, room) == nil
		then
			continue
		end
		-- And nothing in the way up.
		local top, clear = over.Y - config.LurkSize - 0.5, true
		for y = spot.Y + config.LurkSize + 2, top, 3 do
			clear = clear and CeilingWay.Clear(Vector3.new(spot.X, y, spot.Z), room)
		end
		if clear then
			table.insert(found, spot)
		end
	end
	return found
end

local function square(at: Vector3): string
	return math.floor(at.X / BEEN) .. "," .. math.floor(at.Z / BEEN)
end

-- Every half second, whatever it is doing: where has everyone been? They are more likely to go on to somewhere new.
function TerrorDirector.Track(self: TerrorDirector, roots: { [Player]: BasePart })
	for _, root in roots do
		self._been[square(root.Position)] = true
	end
	self._others = roots
end

-- Finds a spot for it, and a way there. In its own time: then it sneaks there.
function TerrorDirector._seek(self: TerrorDirector, feet: Vector3)
	local config, search, root = self._config, self._search, self._root :: BasePart
	local eye = root.Position + UP
	local facing = flat(root.CFrame.LookVector)
	local all, found = {}, {}
	local lurk = self.Kind == "Lurk"
	local haunt = self.Kind == "Haunt" or lurk -- out of their sight, both
	local spots = if haunt
		then self:_behind(
			eye,
			root.Position,
			config.TerrorNear,
			if lurk then config.LurkFar else config.HauntFar,
			if lurk then 40 else 24
		)
		else self:_spots(eye)
	if lurk then
		spots = self:_roofed(spots)
	end
	for _, spot in spots do
		local way = flat(spot - root.Position)
		-- Best a bit to the side of where they look: they may well catch sight of it, but not at once.
		local turn = if facing.Magnitude > 0.1 then math.deg(math.acos(math.clamp(facing.Unit:Dot(way.Unit), -1, 1))) else 90
		-- To wait for them: rather where they are heading.
		table.insert(all, { Spot = spot, Score = (if lurk then -way.Magnitude - turn * config.LurkAhead - (if self._been[square(spot)] then config.LurkNew else 0) elseif haunt then -way.Magnitude else -math.abs(turn - config.TerrorSide)) + self._random:NextNumber(0, 40) })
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
		if lurk and (pick == nil or k > 8) then
			self.Kind = "Haunt" -- no such ceiling next door: something else, then
			self:_seek(feet)
			return
		elseif pick == nil or k > 8 then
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
				elseif length <= (if lurk then config.LurkWalk else config.HauntWalk) then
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
	self._first = first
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
	self.Kind = if self._random:NextNumber() < config.LurkShare
		then "Lurk"
		elseif self._random:NextNumber() < config.HauntShare then "Haunt"
		else "Show"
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

function TerrorDirector._scurry(self: TerrorDirector, feet: Vector3)
	self.Phase, self.Goal = "Scurry", nil
	self._until = clock() + self._config.TerrorScurryMost
	self._fleeAt, self._hidden = clock() + self._config.ScurryAgain, 0
	self.Aloft = self._random:NextNumber() < self._config.LurkCling
	self:_pickHide(feet)
end

function TerrorDirector._nearest(self: TerrorDirector, point: Vector3): number
	local near = math.huge
	for _, root in self._others do
		if root.Parent ~= nil then
			near = math.min(near, flat(root.Position - point).Magnitude)
		end
	end
	return near
end

-- Would someone be there first?
function TerrorDirector._cut(self: TerrorDirector, feet: Vector3, goal: Vector3): boolean
	local far = flat(goal - feet).Magnitude
	for _, root in self._others do
		if root.Parent ~= nil and flat(root.Position - goal).Magnitude < far * 0.6 then
			return true
		end
	end
	return false
end

-- On the run: until nobody has seen it for a moment.
function TerrorDirector._flee(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, now = self._config, clock()
	-- With someone still close behind it, it runs on though they can't see it just now.
	self._hidden = if self:_exposed(center) or self:_nearest(center) < config.ScurryCalm then 0 else self._hidden + dt
	if self._hidden >= config.ScurryHidden and self.Goal == nil or now > self._until then
		self:_over()
	elseif self._hidden < config.ScurryHidden and now >= self._fleeAt and (self.Goal == nil or self:_cut(feet, self.Goal) or flat(self.Goal - feet).Magnitude < config.ScurryOn) then
		self._fleeAt = now + config.ScurryAgain
		self:_pickHide(feet)
	end
end

-- Someone is in its sight. It is off, unless it is out to show itself to them, or on its way already.
function TerrorDirector.Startle(self: TerrorDirector, feet: Vector3, player: Player, roots: { [Player]: BasePart })
	local meant = player == self.Player and self.Kind == "Show" and (self.Phase == "Sneak" or self.Phase == "Show")
	local up = self.Kind == "Lurk" and self.Phase ~= "None" and self.Phase ~= "Sneak" -- that is what it is waiting for
	if meant or up or self.Phase == "Scurry" or roots[player] == nil then
		return
	end
	self._plan += 1 -- whatever it was looking for
	self._asking = false
	self.Player, self._root, self._others = player, roots[player], roots
	self.Startled += 1
	self:_scurry(feet)
end

-- Is it any use to wait at `spot`? Out of their sight, and not too far for them to come.
function TerrorDirector._waits(self: TerrorDirector, eye: Vector3, spot: Vector3): boolean
	return flat(eye - spot).Magnitude <= self._config.LurkLeave and not self:_open(eye, spot + UP * EYE)
end

-- NavHunt: it is up on the ceiling. A bit along it, to be nearer to where they would come in.
function TerrorDirector.Risen(self: TerrorDirector, feet: Vector3)
	local config, root = self._config, self._root
	self.Goal, self._until = nil, clock() + config.LurkCrawlMost
	self.Phase = "Crawl"
	if root and root.Parent then
		local least = math.huge
		for _, spot in self:_roofed(self:_behind(root.Position + UP, feet, 8, config.LurkCrawl, 10)) do
			local far = (spot - root.Position).Magnitude
			if far < least and self._search:Open(feet, spot) then
				self.Goal, least = spot, far
			end
		end
	end
	if self.Goal == nil then
		self:_wait()
	end
end

-- NavHunt: it can't get up there.
function TerrorDirector.Failed(self: TerrorDirector, feet: Vector3)
	self:_again(feet)
end

function TerrorDirector._wait(self: TerrorDirector)
	self.Phase, self.Goal = "Lurk", nil
	self.Lurked += 1
	self._until = clock() + self._random:NextNumber(self._config.LurkMin, self._config.LurkMax)
end

-- One thought of it from when it went up.
function TerrorDirector._lurk(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, now = self._config, clock()
	if self.Phase == "Rise" then
		if now > self._until then
			self:_over()
		end
		return
	end
	-- Is someone close who looks its way, with it ahead of them rather than over their head?
	-- (How far up they look isn't known.)
	local looks = nil
	for player, root in self._others do
		local way, look = flat(center - root.Position), flat(root.CFrame.LookVector)
		if
			root.Parent ~= nil
			and way.Magnitude <= config.LurkReach
			and HidingSpots.StateOf(root) == ""
			and center.Y - root.Position.Y <= way.Magnitude * math.tan(math.rad(config.LurkSteep))
			and look.Magnitude > 0.1
			and look.Unit:Dot(way.Unit) >= math.cos(math.rad(config.TerrorLook / 2))
			and self:_open(root.Position + UP, center)
		then
			looks = player
		end
	end
	self._looked = if looks then self._looked + dt else 0
	if looks and self._looked >= config.TerrorGlimpse then
		self.Player, self._root = looks, self._others[looks]
		self.Seen += 1
		if self.Phase ~= "Spring" then
			self.Sprung += 1
		end
		self:_scurry(feet)
		return
	end
	if self.Phase == "Spring" then
		if now < self._until then
			return
		end
		if not self._first and self._random:NextNumber() < config.LurkAttack then
			self.Phase = "Strike"
			self.Struck += 1
		else
			self:_scurry(feet)
		end
		return
	end
	local least = math.huge
	for player, root in self._others do
		if root.Parent == nil or HidingSpots.StateOf(root) ~= "" then
			continue
		end
		local off = flat(root.Position - center).Magnitude
		least = math.min(least, off)
		if off <= config.LurkReach and self:_open(root.Position + UP, center) then
			self.Player, self._root = player, root
			self.Phase, self.Goal = "Spring", nil
			self.Sprung += 1
			self._until = now + config.LurkTell
			return
		end
	end
	if least > config.LurkLeave then
		self:_over() -- they went: so does it
	elseif now > self._until then
		if self.Phase == "Crawl" then
			self:_wait()
		else
			self:_over()
		end
	end
end

-- One thought of it. Where to and how: Phase and Goal.
function TerrorDirector.Think(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, now, root = self._config, clock(), self._root
	if self.Kind == "Lurk" and self.Phase ~= "Sneak" and self.Phase ~= "Scurry" then
		self:_lurk(feet, center, dt)
		return
	elseif self.Phase == "Scurry" then
		self:_flee(feet, center, dt)
		return
	end
	if root == nil or root.Parent == nil or HidingSpots.StateOf(root) ~= "" then
		self:_over() -- they are gone, or hide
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
		self:_scurry(feet)
	elseif self.Phase == "Sneak" then
		-- They may have walked on.
		local spot = self.Goal :: Vector3
		local far = (spot - root.Position).Magnitude
		local lost = far > self:_far()
			or far < config.TerrorNear * 0.7
			or self:_open(eye, spot + UP * EYE) == (self.Kind ~= "Show")
			or not self:_apart(eye, spot)
		if self.Kind == "Lurk" then
			lost = not self:_waits(eye, spot) -- where they go meanwhile doesn't matter
		end
		self._hidden = if lost then self._hidden + dt else 0
		if self._hidden > config.TerrorLost or now > self._until then
			self:_again(feet)
		end
	elseif self.Phase == "Haunt" then
		if way.Magnitude > self:_far() or now > self._until then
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
	if self.Phase == "Scurry" then
		self.Goal, self._fleeAt = nil, 0 -- there: good enough, or on
		self.Aloft = self.Aloft and ok -- or the ceiling ends here: down
		return
	end
	local config, eye = self._config, (self._root :: BasePart).Position + UP
	if self.Phase == "Haunt" then
		self.Goal = nil -- another one
	elseif self.Phase == "Crawl" then
		self:_wait() -- there, or as far as the ceiling goes
	elseif self.Kind == "Lurk" and ok and self:_waits(eye, feet) then
		self.Phase, self.Goal = "Rise", nil
		self._until = clock() + config.LurkRiseMost
	elseif
		self.Kind == "Lurk"
		or not ok
		or not self:_apart(eye, feet)
		or self:_open(eye, feet + UP * EYE) == (self.Kind ~= "Show")
		or flat(eye - feet).Magnitude > self:_far()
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
