--!strict
--[[
	TerrorDirector (server): the Terror Behavior. While it is away, the ball monster
	now and then lets someone know it is there, and no more: it never chases or
	grabs then, but for one. Numbers in HuntConfig, under "Terror". What it does is
	a scare: a row in HuntMoves and a file in Scares (Show tells what one is made of).

	It is a director of its own: like HuntDirector it knows where players really
	are, and picks to whom, where and when. HuntDirector decides whose turn it is:
	in the first minutes only this one's (TerrorFirst), later while it is away.

	  Sneak   it goes there by a way that keeps clear of everyone, and the lights
	          stay steady round it
	  ...     then the scare has phases of its own
	  Strike  (some of them) it hunts them after all (NavHunt)
	  Scurry  they looked its way for long enough to see it, or came close: it is
	          off, to the nearest spot they can't see. Anyone else who sees it or comes
	          into its sight scares it off too (Startle), whatever it was up to. If they
	          come after it, it runs on, from one such spot to the next, until nobody
	          has seen it for a moment. Off a ceiling it drops first, or (Aloft) flees along it

	NavHunt does as Want says. If there is nowhere to make one scare, it tries another.

	What is a doorway it tells by the wall over it: they can see through at eye
	level, but not higher up. So it stands in the next room, in the doorway, or
	in the corridor behind it.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local CeilingWay = require(script.Parent.CeilingWay)
local HuntSearch = require(script.Parent.HuntSearch)
local MoveDeck = require(script.Parent.MoveDeck)

local SCARES: { [string]: any } = {}
for _, module in script.Parent.Scares:GetChildren() do
	SCARES[module.Name] = (require :: any)(module)
end

local UP = Vector3.yAxis
local LINES = 90 -- it looks along these many from where they are
local HIDES = 8 -- it looks at the way to this many places to run to
local BEEN = 24 -- studs: where they have been, in squares this wide
local DOOR = 24 -- studs: no doorway is wider
local THICK = 5 -- studs: no wall is thicker
local EYE = 4 -- studs over the floor: about its middle, and about where people look from

type TerrorData = {
	Phase: string, -- "None" | "Sneak" | the scare's own | "Strike" | "Scurry"
	Kind: string, -- the scare: a name in HuntMoves
	Goal: Vector3?, -- where it goes now
	Player: Player?, -- to whom
	Seen: number, -- times it was looked at...
	Startled: number, -- ...someone it didn't want came into its sight...
	Sprung: number, -- ...someone came in under it...
	Struck: number, -- ...and it went for them
	Aloft: boolean, -- it scurries along the ceiling, if it is on one
	-- For the scares:
	Config: { [string]: any },
	Search: HuntSearch.HuntSearch,
	Random: Random,
	Now: () -> number,
	Root: BasePart?, -- theirs
	Others: { [Player]: BasePart }, -- everyone's
	Until: number, -- this phase
	Hidden: number, -- seconds they have been out of its sight
	Looked: number, -- seconds they have looked at it
	Spot: Vector3, -- where it was to be made from...
	About: { [any]: any }, -- ...and what the scare keeps about it
	Size: number, -- studs: half the ball...
	Lift: number, -- ...and its middle over the floor
	Gentle: boolean, -- it does nothing but this yet
	_deck: MoveDeck.MoveDeck,
	_params: () -> RaycastParams,
	_nextAt: number, -- not before this
	_often: number, -- x the time between two
	_tries: number, -- other spots it may still try
	_cant: { [string]: boolean }, -- scares it found no spot for this time
	_vain: boolean, -- it is at it, and nobody was scared yet
	_been: { [string]: boolean }, -- the squares someone has been in
	_fleeAt: number, -- it may think again of where to run to
	_plan: number, -- counts up: an answer to an older question is dropped
	_asking: boolean,
}

-- What NavHunt is to do. Go: to Goal; Rise: up to the ceiling; Drop: off it; Attack: it hunts again.
export type Want = {
	Do: string, -- "None" (as it was) | "Stand" | "Go" | "Rise" | "Drop" | "Attack" | "Feel"
	Goal: Vector3?,
	Pace: number?,
	Accel: number?,
	Look: Vector3?,
	Straight: boolean?, -- Go: without drifting off
	Points: { Vector3 }?, -- Feel: an arm goes along these, and feels about at the end for...
	Hold: number?, -- ...seconds
}

type Door = { At: Vector3, Out: Vector3, Side: Vector3, Half: number, Depth: number }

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
	random: Random,
	deck: MoveDeck.MoveDeck
): TerrorDirector
	local self: TerrorData = {
		Phase = "None",
		Kind = "Show",
		Goal = nil,
		Player = nil,
		Seen = 0,
		Startled = 0,
		Sprung = 0,
		Struck = 0,
		Aloft = false,
		Config = config,
		Search = search,
		Random = random,
		Now = clock,
		Root = nil,
		Others = {},
		Until = 0,
		Hidden = 0,
		Looked = 0,
		Spot = Vector3.zero,
		About = {},
		Size = search.Radius,
		Lift = search.Lift,
		Gentle = true,
		_deck = deck,
		_params = params,
		_nextAt = math.huge,
		_often = 1,
		_tries = 0,
		_cant = {},
		_vain = false,
		_been = {},
		_fleeAt = 0,
		_plan = 0,
		_asking = false,
	}
	return setmetatable(self, TerrorDirector)
end

-- It just went away (`rest`: and is to leave everyone alone this time), or is back to hunting (rest too).
function TerrorDirector.Reset(self: TerrorDirector, rest: boolean)
	self:Over()
	if rest then
		self._nextAt = math.huge
	else
		self._nextAt = clock() + self.Random:NextNumber(self.Config.TerrorAfterMin, self.Config.TerrorAfterMax)
	end
end

function TerrorDirector.Over(self: TerrorDirector)
	self.Phase, self.Goal, self.Player, self.Root = "None", nil, nil, nil
	self._plan += 1
	self._asking = false
	self._nextAt = clock() + self.Random:NextNumber(self.Config.TerrorApartMin, self.Config.TerrorApartMax)
		* self._often
		* (if self._vain then self.Config.TerrorVain else 1)
	self._vain = false
end

-- ---------------------------------------------------------------- where

function TerrorDirector.Open(self: TerrorDirector, from: Vector3, to: Vector3): boolean
	return Workspace:Raycast(from, to - from, self._params()) == nil
end

-- Is there a wall between them, over the doorway if they can see each other? Then they are in two rooms.
function TerrorDirector.Apart(self: TerrorDirector, eye: Vector3, spot: Vector3): boolean
	local up = UP * (self.Config.TerrorLintel - EYE)
	return not self:Open(eye + up, spot + UP * EYE + up)
end

-- Spots someone at `eye` could see it at through a doorway: out along lines all round, from the doorway on.
function TerrorDirector.Doorways(self: TerrorDirector, eye: Vector3): { Vector3 }
	local config, params = self.Config, self._params()
	local found = {}
	local turn = self.Random:NextNumber(0, math.pi * 2)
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
			local spot = self.Search:Floor(eye + way * at)
			if spot and self.Search:Clear(spot) and self:Open(eye, spot + UP * EYE) then
				table.insert(found, spot)
			end
		end
	end
	return found
end

-- Free of everything within `radius`?
function TerrorDirector.Free(self: TerrorDirector, point: Vector3, radius: number): boolean
	return CeilingWay.Clear(point, { Offset = radius, Radius = radius, Params = self._params() })
end

-- Doorways someone at `eye` can see into the next room by. At: its middle, on the floor, on their side of the wall;
-- Out: away from them; Side: along the wall; Half: half as wide as it is; Depth: how thick the wall is.
function TerrorDirector.Doors(self: TerrorDirector, eye: Vector3): { Door }
	local config, params = self.Config, self._params()
	local found: { Door } = {}
	local floor = self.Search:Floor(eye)
	if floor == nil then
		return found
	end
	local up = UP * (config.TerrorLintel - EYE)
	for k = 1, LINES do
		local angle = k * math.pi * 2 / LINES
		local way = Vector3.new(math.cos(angle), 0, math.sin(angle))
		-- Wall over it, and nothing at eye level.
		local over = Workspace:Raycast(eye + up, way * config.TerrorFar, params)
		if over == nil or math.abs(over.Normal.Y) > 0.1 or over.Distance < config.TerrorKeep then
			continue
		elseif not self:Open(eye, eye + way * (over.Distance + 5)) then
			continue
		end
		local out = -flat(over.Normal).Unit
		local side = UP:Cross(out)
		local on = over.Position - up
		-- How far to the frame on both sides?
		local function frame(sign: number): Vector3?
			local hit = Workspace:Raycast(on + out * 0.3, side * (sign * DOOR), params)
			return if hit and math.abs(hit.Normal:Dot(side)) > 0.7 then hit.Position - out * 0.3 else nil
		end
		local right, left = frame(1), frame(-1)
		if right == nil or left == nil then
			continue
		end
		-- How thick is the wall? From behind, over the doorway.
		local back = Workspace:Raycast(over.Position + out * THICK, -out * THICK, params)
		local middle = (right + left) / 2
		local known = false
		for _, door in found do
			known = known or (door.At - Vector3.new(middle.X, floor.Y, middle.Z)).Magnitude < 4
		end
		if back and not known then
			table.insert(found, {
				At = Vector3.new(middle.X, floor.Y, middle.Z),
				Out = out,
				Side = side,
				Half = (right - left).Magnitude / 2,
				Depth = THICK - back.Distance,
			})
		end
	end
	return found
end

-- Can anyone see this spot? (Whichever way they look.)
function TerrorDirector._exposed(self: TerrorDirector, point: Vector3): boolean
	for _, root in self.Others do
		if
			root.Parent ~= nil
			and (root.Position - point).Magnitude <= self.Config.ShowRange
			and self:Open(root.Position + UP, point)
		then
			return true
		end
	end
	return false
end

-- The best place near `feet` where nobody can see it: in another room rather than behind something in this one,
-- well away from them, and not past them. If there is none, the one furthest from them. The best few, best first.
function TerrorDirector._hides(self: TerrorDirector, feet: Vector3): { Vector3 }
	local config = self.Config
	local all = {}
	local spots = self.Search:Around(feet, 8, 50, 14, 60)
	for _, spot in self.Search:Around(feet, 40, config.ScurryFar, 14, 60) do
		table.insert(spots, spot)
	end
	for _, spot in spots do
		local way = flat(spot - feet)
		local score = (if self.Search:Open(feet, spot) then 40 else 0) - way.Magnitude * 0.6
		local near = math.huge
		for _, root in self.Others do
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
		elseif self.Root and not self:Apart((self.Root :: BasePart).Position + UP, spot) then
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
			for _, root in self.Others do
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
		self.Search:Way(feet, spot):andThen(function(way)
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
function TerrorDirector.Behind(self: TerrorDirector, eye: Vector3, center: Vector3, inner: number, outer: number, count: number): { Vector3 }
	local found = {}
	for _, spot in self.Search:Around(center, inner, outer, count, count * 3) do
		if
			flat(spot - eye).Magnitude >= self.Config.TerrorNear
			and not self:Open(eye, spot + UP * EYE)
			and self:Apart(eye, spot)
			and self.Search:IsPlace(spot)
		then
			table.insert(found, spot)
		end
	end
	return found
end

-- Those of them with a ceiling over them that it can lie in wait on.
function TerrorDirector.Roofed(self: TerrorDirector, spots: { Vector3 }): { Vector3 }
	local config, found = self.Config, {}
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
	self.Others = roots
end

-- Has someone been about here?
function TerrorDirector.Been(self: TerrorDirector, spot: Vector3): boolean
	return self._been[square(spot)] == true
end

-- Finds a spot for it, and a way there. In its own time: then it sneaks there.
function TerrorDirector._seek(self: TerrorDirector, feet: Vector3)
	local config, search, root = self.Config, self.Search, self.Root :: BasePart
	local eye = root.Position + UP
	local facing = flat(root.CFrame.LookVector)
	local scare = SCARES[self.Kind]
	local walk = scare.Walk and scare.Walk(config)
	local all, found = {}, {}
	self.About = {}
	for _, spot in scare.Spots(self, eye) do
		local way = flat(spot - root.Position)
		local turn = if facing.Magnitude > 0.1 then math.deg(math.acos(math.clamp(facing.Unit:Dot(way.Unit), -1, 1))) else 90
		table.insert(all, { Spot = spot, Score = scare.Score(self, turn, way.Magnitude, spot) + self.Random:NextNumber(0, 40) })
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
			-- Nowhere to do that: something else, then.
			self._cant[self.Kind], self._asking = true, false
			self:_choose(feet)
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
				self.Phase, self.Goal, self.Spot = "Sneak", pick.Spot, pick.Spot
				self.Until = clock() + way.Length / (config.TerrorPace * 8) + config.TerrorSneakMost
			end
			if walk == nil then
				sneak()
				return
			end
			search:WalkLength(pick.Spot, root.Position - UP * 3):andThen(function(length: number)
				if self._plan ~= plan then
					return
				elseif length <= walk then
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
	for _, root in self.Others do
		local keep = math.min(self.Config.TerrorKeep, (root.Position - feet).Magnitude * 0.8)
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
	local config, now = self.Config, clock()
	self.Others = roots
	self.Gentle = first
	self._often = if first then config.TerrorOften else 1
	if self.Phase ~= "None" or self._asking or now < self._nextAt then
		return
	end
	if not first and self.Random:NextNumber() >= config.TerrorChance then
		self:Over()
		return
	end
	if not first then
		-- Someone who has followed it is in for something else.
		for _, root in roots do
			local eye = root.Position + UP
			if (feet - eye).Magnitude <= config.ViewRange and self:Open(eye, feet + UP * EYE) then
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
		borne -= (player:GetAttribute("HuntWorth") or 0) * config.Grudge * 100
		if calm and borne < least and HidingSpots.StateOf(root) == "" then
			self.Player, self.Root, least = player, root, borne
		end
	end
	if self.Root == nil then
		self._nextAt = now + config.TerrorRetry
		return
	end
	self._tries = config.TerrorTries
	self._cant = {}
	self._vain = true
	self:_choose(feet)
end

-- Which scare? One that hasn't turned out to be impossible here.
function TerrorDirector._choose(self: TerrorDirector, feet: Vector3)
	local can = {}
	for name in SCARES do
		if not self._cant[name] then
			table.insert(can, name)
		end
	end
	table.sort(can)
	local pick = self._deck:Pick("Scare", can)
	if pick == nil then
		self:Over()
		self._nextAt = clock() + self.Config.TerrorRetry
		return
	end
	self.Kind = pick
	self:_seek(feet)
end

-- Another spot, if it may, or another scare if it waited in vain; else that was it.
function TerrorDirector.Again(self: TerrorDirector, feet: Vector3)
	local config = self.Config
	if self._tries <= 0 then
		self:Over()
		self._nextAt = clock() + config.TerrorRetry * 3
		return
	end
	self._tries -= 1
	local vain = self.Phase == "Poise"
	self.Phase, self.Goal, self.Looked, self.Hidden = "None", nil, 0, 0
	if vain then
		-- They never gave it the moment: rather something that needs none.
		self._cant[self.Kind] = true
		self:_choose(feet)
	else
		self:_seek(feet)
	end
end

function TerrorDirector.Scurry(self: TerrorDirector, feet: Vector3)
	self.Phase, self.Goal = "Scurry", nil
	self.Until = clock() + self.Config.TerrorScurryMost
	self._fleeAt, self.Hidden = clock() + self.Config.ScurryAgain, 0
	self.Aloft = self.Random:NextNumber() < self.Config.LurkCling
	self:_pickHide(feet)
end

function TerrorDirector._closest(self: TerrorDirector, point: Vector3): number
	local near = math.huge
	for _, root in self.Others do
		if root.Parent ~= nil then
			near = math.min(near, flat(root.Position - point).Magnitude)
		end
	end
	return near
end

-- Would someone be there first?
function TerrorDirector._cut(self: TerrorDirector, feet: Vector3, goal: Vector3): boolean
	local far = flat(goal - feet).Magnitude
	for _, root in self.Others do
		if root.Parent ~= nil and flat(root.Position - goal).Magnitude < far * 0.6 then
			return true
		end
	end
	return false
end

-- On the run: until nobody has seen it for a moment.
function TerrorDirector._flee(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, now = self.Config, clock()
	-- With someone still close behind it, it runs on though they can't see it just now.
	self.Hidden = if self:_exposed(center) or self:_closest(center) < config.ScurryCalm then 0 else self.Hidden + dt
	if self.Hidden >= config.ScurryHidden and self.Goal == nil or now > self.Until then
		self:Over()
	elseif self.Hidden < config.ScurryHidden and now >= self._fleeAt and (self.Goal == nil or self:_cut(feet, self.Goal) or flat(self.Goal - feet).Magnitude < config.ScurryOn) then
		self._fleeAt = now + config.ScurryAgain
		self:_pickHide(feet)
	end
end

-- Someone is in its sight. It is off, unless it is out to show itself to them, or on its way already.
function TerrorDirector.Startle(self: TerrorDirector, feet: Vector3, player: Player, roots: { [Player]: BasePart })
	local stays = SCARES[self.Kind].Stays
	if
		self.Phase == "Scurry"
		or roots[player] == nil
		or self.Phase ~= "None" and stays ~= nil and stays(self, player)
	then
		return
	end
	self._plan += 1 -- whatever it was looking for
	self._asking = false
	self.Player, self.Root, self.Others = player, roots[player], roots
	self.Startled += 1
	self:Scurry(feet)
end

-- Away from them at once, along the floor, whatever it was up to.
function TerrorDirector.Bolt(self: TerrorDirector, feet: Vector3, player: Player, roots: { [Player]: BasePart })
	self._plan += 1 -- whatever it was looking for
	self._asking = false
	self.Player, self.Root, self.Others = player, roots[player], roots
	self:Scurry(feet)
	self.Aloft = false
end

-- NavHunt: it is up on the ceiling.
function TerrorDirector.Risen(self: TerrorDirector, feet: Vector3)
	SCARES[self.Kind].Risen(self, feet)
end

-- NavHunt: it can't get up there.
function TerrorDirector.Failed(self: TerrorDirector, feet: Vector3)
	self:Again(feet)
end

-- ---------------------------------------------------------------- for the scares

-- It is really doing it now.
function TerrorDirector.Used(self: TerrorDirector)
	self._vain = false
	self._deck:Used(self.Kind)
end

-- Who is nearest to it, and how far. Not whoever hides.
function TerrorDirector.Nearest(self: TerrorDirector, center: Vector3): (Player?, number)
	local who, least = nil, math.huge
	for player, root in self.Others do
		if root.Parent ~= nil and HidingSpots.StateOf(root) == "" then
			local off = flat(root.Position - center).Magnitude
			if off < least then
				who, least = player, off
			end
		end
	end
	return who, least
end

-- Has the one it is there for looked at it for long enough, or come close? Then it is off: true.
function TerrorDirector.Noticed(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number): boolean
	local config, root = self.Config, self.Root :: BasePart
	local eye = root.Position + UP
	local way = center - eye
	local open = way.Magnitude <= config.ViewRange and self:Open(eye, center)
	local looks = open and root.CFrame.LookVector:Dot(way.Unit) >= math.cos(math.rad(config.TerrorLook / 2))
	self.Looked = if looks then self.Looked + dt else 0
	if self.Looked < config.TerrorGlimpse and not (open and way.Magnitude < config.TerrorKeep) then
		return false
	end
	if looks then
		self.Seen += 1
	end
	self:Scurry(feet)
	return true
end

-- Does someone face that way?
function TerrorDirector.Faces(self: TerrorDirector, root: BasePart, point: Vector3): boolean
	local way, look = flat(point - root.Position), flat(root.CFrame.LookVector)
	return way.Magnitude > 0.1
		and look.Magnitude > 0.1
		and look.Unit:Dot(way.Unit) >= math.cos(math.rad(self.Config.TerrorLook / 2))
end

function TerrorDirector.Hides(_self: TerrorDirector, root: BasePart): boolean
	return HidingSpots.StateOf(root) ~= ""
end

-- Up on a ceiling: who within `reach` looks its way, with it ahead of them rather than over their head?
-- (How far up they look isn't known.)
function TerrorDirector.Looker(self: TerrorDirector, center: Vector3, reach: number): Player?
	for player, root in self.Others do
		local way = flat(center - root.Position)
		if
			root.Parent ~= nil
			and way.Magnitude <= reach
			and HidingSpots.StateOf(root) == ""
			and center.Y - root.Position.Y <= way.Magnitude * math.tan(math.rad(self.Config.LurkSteep))
			and self:Faces(root, center)
			and self:Open(root.Position + UP, center)
		then
			return player
		end
	end
	return nil
end

-- They saw it up there (nil: they only came close). It is about them from now on.
function TerrorDirector.Spotted(self: TerrorDirector, player: Player?)
	if player then
		self.Player, self.Root = player, self.Others[player]
		self.Seen += 1
		self._deck.Habits:Notice("Up")
	end
end

-- Has someone looked at it for long enough?
function TerrorDirector.Glimpsed(self: TerrorDirector, center: Vector3, reach: number, dt: number): boolean
	local looks = self:Looker(center, reach)
	self.Looked = if looks then self.Looked + dt else 0
	if looks == nil or self.Looked < self.Config.TerrorGlimpse then
		return false
	end
	self:Spotted(looks)
	return true
end

-- ---------------------------------------------------------------- what it does

-- One thought of it: Phase and Goal, for Want.
function TerrorDirector.Think(self: TerrorDirector, feet: Vector3, center: Vector3, dt: number)
	local config, root, scare = self.Config, self.Root, SCARES[self.Kind]
	if self.Phase == "Scurry" then
		self:_flee(feet, center, dt)
		return
	elseif self.Phase == "None" or self.Phase == "Strike" then
		return
	elseif self.Phase ~= "Sneak" and scare.Risen then
		scare.Think(self, feet, center, dt) -- up there it isn't about one of them
		return
	end
	if root == nil or root.Parent == nil or HidingSpots.StateOf(root) ~= "" then
		self:Over() -- they are gone, or hide
	elseif self.Phase ~= "Sneak" then
		scare.Think(self, feet, center, dt)
	elseif self:Noticed(feet, center, dt) then
		if self.Looked > 0 and scare.Early then
			self:Used() -- they have seen it already, on its way there
		end
	else
		-- They may have walked on.
		self.Hidden = if scare.Holds(self, root.Position + UP, self.Goal :: Vector3) then 0 else self.Hidden + dt
		if self.Hidden > config.TerrorLost or clock() > self.Until then
			self:Again(feet)
		end
	end
end

-- The walk to Goal is over.
function TerrorDirector.Arrived(self: TerrorDirector, ok: boolean, feet: Vector3)
	local scare = SCARES[self.Kind]
	if self.Phase == "Scurry" then
		self.Goal, self._fleeAt = nil, 0 -- there: good enough, or on
		self.Aloft = self.Aloft and ok -- or the ceiling ends here: down
	elseif self.Phase ~= "Sneak" then
		scare.Arrived(self, ok, feet)
	elseif ok and scare.Holds(self, (self.Root :: BasePart).Position + UP, feet) then
		scare.Start(self, feet)
	else
		self:Again(feet) -- they moved on just then
	end
end

-- What to do now. `up`: it is on a ceiling.
function TerrorDirector.Want(self: TerrorDirector, up: boolean): Want
	local config, phase, goal = self.Config, self.Phase, self.Goal
	if phase == "Strike" then
		return { Do = "Attack" }
	elseif phase == "Scurry" and up and not self.Aloft then
		return { Do = "Drop" }
	elseif phase == "Scurry" then
		return { Do = if goal then "Go" else "None", Goal = goal, Pace = config.ScurryPace, Accel = config.RushAccel }
	elseif phase == "None" or phase == "Sneak" then
		return { Do = if goal then "Go" else "None", Goal = goal, Pace = config.TerrorPace }
	end
	local act, pace, more = SCARES[self.Kind].Want(self)
	local want: Want = more or {}
	want.Do, want.Goal, want.Pace = act, goal, pace
	if want.Look == nil and act == "Stand" and self.Root then
		want.Look = self.Root.Position + UP
	end
	return want
end

-- Do the lights stay steady round it? They are not to know yet.
function TerrorDirector.IsSteady(self: TerrorDirector): boolean
	return self.Phase == "None" or self.Phase == "Sneak" or SCARES[self.Kind].Steady[self.Phase] == true
end

return TerrorDirector
