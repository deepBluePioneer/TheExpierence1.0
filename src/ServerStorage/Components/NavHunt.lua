--!strict
--[[
	NavHunt (server): the ball monster hunts (NavCrawlerConfig Behavior =
	"Hunt"; numbers in HuntConfig). After Alien: Isolation, it has two brains:

	  HuntDirector  always knows where players are and paces the hunt. It only
	                gives vague hints and says when to go away for a while.
	  NavHunt       knows what HuntSenses tells it (sight, hearing, touch) and
	                picks a job from a behaviour tree. The first that applies:

	    Grab        it has hold of someone (NavSnatch): closes in and tears
	    Leave       the director says now (Force)
	    Flank       it has been behind someone for long enough: runs by them and turns
	                on them, goes another way to wait ahead of them, or stands
	                still and lets them run (Doing: "Pass" | "Around" | "Wait" | "Pause")
	    Chase       certain of someone: after them, to where it last saw them,
	                in rushes and slow spells. On the way it darts aside, stops
	                dead, goes over walls and ceilings, and in reach it grabs at
	                them on the run, or only seems to (Doing says which);
	                (unlocked CutOff) sometimes round the side, to get ahead.
	                It grabs only from where they look, so they see it coming:
	                whoever stands still, it goes round to in front of
	    CheckHiding a hiding spot it saw someone enter, or (unlocked) one near
	                its search: pries it open
	    Stalk       a search round a noise or where it lost someone: 5 to 7
	                spots in passes that get tighter. At some it only looks, at
	                some it feels round the corner with an arm (NavFeeler)
	    Terror      while away: shows itself to someone from the next room, or makes
	                their lights flicker from there, and scurries off once they
	                look (TerrorDirector; Doing: "Sneak" | "Show" | "Haunt" |
	                "Scurry"). It never attacks then
	    Away        the director wants it gone: goes from one far part to another,
	                or (unlocked) lies in ambush
	    Hint        goes to look round where the director vaguely pointed
	    Sweep       patrols round where it came in

	While away, only a loud noise or a player right beside it brings it back.
	A noise alone never makes it attack.

	Whatever it is on its way to, down a long straight it now and then stops,
	grapples the walls ahead and hauls itself along (NavHaul).

	Now and then it hauls itself up to the ceiling, does whatever it is at from up
	there, and drops again; at rest there it may let limbs hang to just over the
	floor, and wait for a touch (NavCeiling).

	It is on the move, so NavCrawler steers it (Steer / Arrived, see there).

	Attributes (ball): Hunt = the job, HuntLook = the way it looks (Vector3), HuntQuiet = the lights stay steady round it for now (it sneaks up only to be seen). NavSnatch's while it grabs, NavFeeler's Probe set while it feels,
	NavHaul's Grapple set while it hauls.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local BT = require(ReplicatedStorage.Source.AI.BehaviorTree)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local HuntConfig = require(ReplicatedStorage.Source.Shared.HuntConfig)
local ClimbRoutes = require(script.Parent.ClimbRoutes)
local HuntDirector = require(script.Parent.HuntDirector)
local HuntSearch = require(script.Parent.HuntSearch)
local HuntSenses = require(script.Parent.HuntSenses)
local MoveDeck = require(script.Parent.MoveDeck)
local NavCeiling = require(script.Parent.NavCeiling)
local NavFeeler = require(script.Parent.NavFeeler)
local NavHaul = require(script.Parent.NavHaul)
local NavSnatch = require(script.Parent.NavSnatch)

local THERE = 3 -- studs from a goal that count as there
local TURN_RATE = math.rad(260) -- radians a second it turns its look

type Stalk = {
	Center: Vector3,
	Cause: string, -- "Noise" | "Lost" | "Hint"
	Pass: number,
	Radius: number, -- of this pass
	Inner: number, -- left out in the middle
	Left: number, -- spots still to come
	Spots: { HuntSearch.Spot },
	Spot: HuntSearch.Spot?,
	Previous: Vector3?, -- the spot before
	Pace: number,
	Via: (Vector3 | boolean)?, -- it goes there by way of this; false: it has been
	LookUntil: number?,
	Wide: number, -- x StalkPasses: round a hint it searches a bigger area
	Feels: number?, -- times it felt about with an arm
	Felt: boolean?,
}

type Flank = {
	Kind: string, -- "Pass" | "Around" | "Pause"
	Until: number,
	Contact: HuntSenses.Contact, -- whom
	Goal: Vector3?, -- Around: where...
	Via: Vector3?, -- ...and first by way of this
	Side: Vector3?, -- Pass: this far to the side of them...
	Lead: number?, -- ...and ahead
	Waits: boolean?, -- Around: it is there
}

type HuntData = {
	Ball: BasePart,
	Phase: string, -- the job
	Senses: HuntSenses.HuntSenses,
	Director: HuntDirector.HuntDirector,
	Deck: MoveDeck.MoveDeck, -- which move it makes
	Search: HuntSearch.HuntSearch,
	Feeler: NavFeeler.NavFeeler,
	Snatch: NavSnatch.NavSnatch,
	Haul: NavHaul.NavHaul,
	Ceiling: NavCeiling.NavCeiling,
	Doing: string, -- in a chase: "Rush" | "Ease" | "Freeze" | "Dart" | "Climb" | "Circle"; flanking: see there
	Config: { [string]: any },
	Stalk: Stalk?,
	Suspect: BasePart?, -- a hiding spot to check
	Target: Player?,
	Contact: HuntSenses.Contact?,
	Look: Vector3, -- never quite straight up or down
	Home: Vector3?, -- the middle of its sweep
	_tree: any,
	_random: Random,
	_due: number,
	_state: any, -- NavCrawler's, this step
	_attend: Vector3?, -- what it looks at
	_order: any,
	_goal: Vector3?,
	_result: string?, -- how the walk to _goal ended: "There" | "Failed"
	_pace: number, -- it wants to go this fast...
	_accel: number?, -- ...this sharply (a chase)
	_paceSent: number, -- what NavCrawler last heard of both
	_accelSent: number?,
	_grabbing: boolean, -- it has hold of someone
	_grabReadyAt: number,
	_faked: boolean, -- its last warning was a fake
	_spell: string, -- "Rush" | "Ease" | "Freeze"
	_spellUntil: number,
	_freezeAt: number, -- not before this; so too the next two
	_dartAt: number,
	_climbAt: number,
	_dart: { Goal: Vector3, Until: number }?,
	_climb: { Up: boolean, Until: number }?, -- on its way over something. Up: it has left the floor
	_lostSince: number?,
	_replanAt: number,
	_chaseGoal: Vector3?,
	_around: Vector3?, -- cutting off: by way of this
	_flank: Flank?,
	_flankedAt: number, -- when that was over
	_approach: string, -- how it sets off after someone it saw from afar
	_lead: any, -- ...and the way it found to ahead of them (_lookAhead)
	_trail: number, -- seconds it has been out of sight behind them...
	_trailMost: number, -- ...of these at most
	_circleAt: number, -- it goes round nobody before this
	_pulledAt: number, -- when it last pulled someone out of hiding
	_near: number, -- seconds they have stood still with it close
	_ahead: { Spot: Vector3?, Via: Vector3?, Length: number?, At: number }?, -- where to wait for them (nil: not asked; no Spot: none found yet)
	_scareAt: number,
	_pryUntil: number?,
	_checked: { [string]: number },
	_restUntil: number,
	_sweepGoal: Vector3?,
	_stray: number, -- which way it drifts off the shortest one (LooseWay's Seed)
	_seek: { Vector3 }?, -- it is finding out which of these it can walk to
	_glanceAt: number, -- away: when it looks behind it next...
	_behind: Vector3?, -- ...at this...
	_felt: { Vector3 }?, -- Terror: the way of a limb it has sent out already
	_glanceEnd: number, -- ...until then
	_prowlAt: number, -- away: no new place to walk to before this
}

local NavHunt = {}
NavHunt.__index = NavHunt
export type NavHunt = typeof(setmetatable({} :: HuntData, NavHunt))

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

local function clock(): number
	return Workspace:GetServerTimeNow()
end

-- ---------------------------------------------------------------- moving

-- Walks to `goal`: "Going", "There" or "Failed". Ask again every thought; a new goal takes over.
-- With `accel` it goes sharply, and changes pace on the way. Fast, it takes that long to turn, too.
function NavHunt._go(self: NavHunt, goal: Vector3, pace: number, accel: number?, climb: { any }?, straight: boolean?): string
	local config = self.Config
	local loose = if straight then 0 elseif accel then config.RushStray else 1
	self._pace, self._accel = pace, accel
	local current = self._goal
	if current == nil or (current - goal).Magnitude > 1 then
		if flat(self._state.Feet - goal).Magnitude <= THERE and not self._state.Moving then
			self._goal, self._result = goal, "There"
			return "There"
		end
		self._goal, self._result = goal, nil
		self._order = {
			Goal = goal,
			Pace = pace,
			Accel = accel,
			Turn = if accel then self.Config.RushTurn else nil,
			Climb = climb,
			Stray = if loose <= 0 then nil else {
				-- After someone it comes straight for the last bit, so that they can still slip past it as it grabs.
				Straight = if accel then config.RushStraight else 0,
				Off = config.StrayOff * loose,
				Length = config.StrayLength,
				Wobble = config.StrayWobble * loose,
				Corner = config.CornerOff * loose,
				Seed = self._stray + clock() / config.StrayTime,
			},
		}
	end
	if self._result == "Failed" then
		self.Search:Avoid(goal)
	end
	return self._result or "Going"
end

-- Stands still: true once it does.
function NavHunt._stand(self: NavHunt): boolean
	self._goal, self._result = nil, nil
	self._pace, self._accel = math.max(self._pace, 1), nil -- off a wall, it goes on down first
	if not self._state.Moving and not self._state.Busy then
		self._order = nil
		return true
	end
	self._order = "Halt"
	return false
end

-- NavCrawler: the walk is over.
function NavHunt.Arrived(self: NavHunt, ok: boolean)
	if self._goal and self._order == nil then
		local there = ok and self._state ~= nil and flat(self.Ball.Position - self._goal).Magnitude <= THERE * 2.5
		if not there and self._state and self._state.OnCeiling and self.Phase ~= "Terror" then
			-- The ceiling ends here, or doesn't lead there: on over the floor.
			self._goal = nil
			self.Ceiling:Drop()
			return
		end
		self._result = if there then "There" else "Failed"
	end
end

-- ---------------------------------------------------------------- what starts a search

function NavHunt._stalk(self: NavHunt, center: Vector3, cause: string, pace: number)
	local config = self.Config
	local at = self.Search:Stand(center) or center
	if cause ~= "Hint" then
		self.Search:Forget(at, config.StalkPasses[1]) -- someone is there now: what it saw before counts for nothing
	end
	local wide = if cause == "Hint" then config.HintArea else 1
	self.Stalk = {
		Center = at,
		Wide = wide,
		Cause = cause,
		Pass = 0,
		Radius = config.StalkPasses[1] * wide,
		Inner = 0,
		Left = math.round(self._random:NextInteger(config.StalkSpotsMin, config.StalkSpotsMax) * math.sqrt(wide)),
		Spots = {},
		Spot = { Position = at, Kind = "Walk" }, -- the place itself first
		Previous = nil,
		Pace = pace,
	}
end

-- Another way to `goal` than the shortest: by way of a place well off it. In its own time: stalk.Via.
function NavHunt._roundTo(self: NavHunt, stalk: Stalk, goal: Vector3)
	local config, search, feet = self.Config, self.Search, self._state.Feet
	if self._random:NextNumber() >= config.RoundChance then
		return
	end
	search:Way(feet, goal):andThen(function(direct)
		if direct.Points == nil or direct.Length < config.RoundFrom then
			return
		end
		local middle = direct.Points[math.ceil(#direct.Points / 2)]
		for _, via in search:Around(middle, config.RoundOff, direct.Length * 0.8, config.RoundTries, config.RoundTries * 5) do
			local off = math.huge
			for _, point in direct.Points do
				off = math.min(off, flat(point - via).Magnitude)
			end
			if off < config.RoundOff then
				continue
			end
			search:Way(feet, via):andThen(function(there)
				if there.Points == nil or stalk.Via ~= nil or there.Length > direct.Length * config.RoundLonger then
					return
				end
				search:Way(via, goal):andThen(function(on)
					if on.Points and stalk.Via == nil and stalk.Pass == 0 and there.Length + on.Length <= direct.Length * config.RoundLonger then
						stalk.Via = via
					end
				end)
			end)
		end
	end)
end

function NavHunt._endStalk(self: NavHunt)
	local stalk = self.Stalk
	self.Stalk = nil
	if stalk and stalk.Cause == "Lost" then
		self.Deck:Count("DoubleBack")
	elseif stalk and stalk.Cause == "Noise" then
		self.Deck:Count("Ambush")
	end
end

function NavHunt._hearNoise(self: NavHunt)
	local noise = self.Senses:TakeNoise()
	if noise == nil then
		return
	end
	local director = self.Director
	local away = director.Stage == "Away"
	if (away or director.Wants or self.Ceiling.Dangling) and not noise.Loud or director:IsTerror() then
		return
	end
	if away then
		director:Return(true)
	end
	director:Trace()
	if self.Target then
		return -- it has better to go by
	end
	local config = self.Config
	local distance = (noise.Position - self._state.Center).Magnitude
	if not noise.Loud then
		-- Steps: about there.
		noise.Position = self.Search:Around(noise.Position, 0, distance * config.HearOff, 1, 6)[1] or noise.Position
	end
	local pace = if distance > config.HurryRange then config.HurryPace else config.StalkPace
	local stalk = self.Stalk
	if stalk == nil or (noise.Position - stalk.Center).Magnitude > stalk.Radius then
		self:_stalk(noise.Position, if stalk and stalk.Cause == "Lost" then "Lost" else "Noise", pace)
	elseif (noise.Position - stalk.Center).Magnitude > 6 then
		-- Within the search: it closes in on it, a pass tighter.
		stalk.Center = self.Search:Stand(noise.Position) or stalk.Center
		stalk.Wide = 1
		stalk.Pass = math.min(stalk.Pass + 1, #config.StalkPasses - 1)
		stalk.Spots = {}
		stalk.Spot = { Position = stalk.Center, Kind = "Walk" }
		stalk.LookUntil, stalk.Felt = nil, nil
	end
end

-- Out of sight for too long: search on from where they were heading.
function NavHunt._lose(self: NavHunt)
	local contact = self.Contact
	self._lostSince, self._around, self._dart, self._flank = nil, nil, nil, nil
	if self.Target then
		self.Deck:Count("CutOff")
		if contact and contact.LastSeen then
			self.Deck.Habits:Lost(contact.LastSeen)
		end
	end
	self.Target, self.Contact = nil, nil
	if contact and contact.LastSeen then
		contact.Certain = false -- it has to see them again
		self:_stalk(contact.LastSeen + contact.Velocity * self.Config.StalkGuess, "Lost", self.Config.HurryPace)
	end
end

-- Who it is after, if anyone: whoever it sees, at once.
function NavHunt._pickTarget(self: NavHunt)
	local director, config, center, now = self.Director, self.Config, self._state.Center, clock()
	local sprung, touched = false, nil
	if self.Ceiling.Dangling then
		-- It waits for a touch, whomever it sees.
		sprung = self.Ceiling:Touched(center, function(tip)
			touched = tip
			return self.Senses:Feel(tip, config.DangleFeel)
		end)
		if not sprung then
			self.Target, self.Contact = nil, nil
			director:Trace()
			return
		end
		self.Ceiling:Gather()
	end
	if director:IsTerror() then
		self.Target, self.Contact = nil, nil -- it only wants to be seen, by the one it picked
		for player, seen in self.Senses.Contacts do
			if seen.Visible then
				director:Startle(player, self._state.Feet)
			end
		end
		return
	end
	local player, contact = self.Senses:Target(center)
	if player and contact and director.Stage == "Away" then
		-- Just gone, it lets them be, unless they come close. From then on seeing them is enough.
		local gone = now - director.LeftAt
		local close = ((contact.LastSeen :: Vector3) - center).Magnitude <= config.ProvokeRange
		local provoked = sprung
			or contact.Visible and gone >= (if close then config.ProvokeGrace else config.LeaveGrace)
		if not provoked then
			player, contact = nil, nil
		else
			director:Return(true)
		end
	end
	if player and contact then
		if self.Target == nil then
			if now - self._scareAt > 6 then
				director:Scare()
			end
			self._scareAt = now
			self.Stalk, self.Suspect, self._pryUntil = nil, nil, nil
		end
		self.Target, self.Contact = player, contact
		if sprung and self:_sees(touched, config.GrabFront) then -- they walked into it with their eyes open
			self.Snatch:Begin(player, false, true)
		end
		director:Trace()
		if contact.Visible then
			self._lostSince = nil
		else
			self._lostSince = self._lostSince or now
		end
	elseif self._flank then
		self.Target, self.Contact = nil, nil -- out of its sight: it knows where it is going
	elseif self.Target and director.Stage ~= "Away" and not self._grabbing then
		self:_lose()
	else
		self.Target, self.Contact = nil, nil
	end
end

-- ---------------------------------------------------------------- the ways it chases

function NavHunt._between(self: NavHunt, name: string): number
	return self._random:NextNumber(self.Config[name .. "Min"], self.Config[name .. "Max"])
end

-- Are they running from it? Then it wastes no time: no dead stops, and it only weaves.
function NavHunt._fleeing(self: NavHunt): boolean
	local contact = self.Contact
	local away = flat(contact.LastSeen - self._state.Feet)
	return away.Magnitude > 1 and contact.Velocity:Dot(away.Unit) > self.Config.FleeSpeed
end

-- How fast now: rushes and slow spells by turns, and (`tricks`) dead stops.
function NavHunt._tempo(self: NavHunt, tricks: boolean): number
	local config, now = self.Config, clock()
	if now >= self._spellUntil then
		local before = self._spell
		if before ~= "Rush" then
			self._spell = "Rush"
			if before == "Freeze" then
				self._dartAt = now -- off again another way, if there is one
			end
		elseif
			tricks
			and not self:_fleeing()
			and self._climb == nil
			and self.Snatch.Phase == "None"
			and now >= self._freezeAt
			and self._random:NextNumber() < config.FreezeChance
		then
			self._spell = "Freeze"
			self._freezeAt = now + config.FreezeApart
		else
			self._spell = "Ease"
		end
		self._spellUntil = now + self:_between(self._spell)
	end
	self.Doing = self._spell
	return if self._spell == "Rush" then config.RushPace elseif self._spell == "Ease" then config.EasePace else 0
end

-- Is `point` within what they see: `width` degrees of the way they look (level), and not steeply over them?
function NavHunt._sees(self: NavHunt, point: Vector3, width: number): boolean
	local contact = self.Contact
	local way = point - contact.LastSeen
	local level = flat(way)
	return level.Magnitude > math.abs(way.Y) * math.tan(math.rad(90 - self.Config.GrabSteep))
		and flat(contact.Facing).Unit:Dot(level.Unit) >= math.cos(math.rad(width / 2))
end

-- Do they see it coming? Someone who stands still where it can't get in front of them doesn't get away with that for long.
function NavHunt._mayGrab(self: NavHunt): boolean
	local config, center, near = self.Config, self._state.Center, self._near
	if near >= config.GrabAnyway or clock() - self._pulledAt < config.GrabPulled then
		return true
	end
	if near >= config.GrabTouchAfter and flat(self.Contact.LastSeen - center).Magnitude <= config.GrabTouch then
		return true
	end
	return self:_sees(center, if near >= config.GrabPatience then config.GrabBeside else config.GrabFront)
end

-- Goes for them if they are in reach and see it coming, without stopping; or only makes as if.
function NavHunt._reachFor(self: NavHunt)
	local config, contact, now = self.Config, self.Contact, clock()
	if
		self.Snatch:IsReady()
		and now >= self._grabReadyAt
		and self.Ceiling:IsFree()
		and contact.Visible
		and contact.Certain
		and (contact.LastSeen - self._state.Center).Magnitude <= config.GrabFrom
		and self:_mayGrab()
	then
		self._faked = not self._faked
			and now - self._pulledAt >= config.GrabPulled -- nor is it then
			and self._random:NextNumber() < config.FakeChance / (1 - config.FakeChance)
		self.Snatch:Begin(self.Target, self._faked)
	end
end

-- Over a wall or along a ceiling to them, by a climb route. True while it is on its way.
function NavHunt._overWalls(self: NavHunt, pace: number): boolean
	local config, state, now = self.Config, self._state, clock()
	local climb = self._climb
	if climb then
		climb.Up = climb.Up or not state.OnFloor
		local over = self._result ~= nil or now > climb.Until or (climb.Up and state.OnFloor)
		if over and state.OnFloor then
			self._climb, self._chaseGoal, self._goal, self._result = nil, nil, nil, nil
			return false
		end
		-- It holds still up there while an arm is out.
		local still = climb.Up and self.Snatch.Phase ~= "None"
		self._pace, self._accel = if still then 0 else math.max(pace, config.EasePace), config.RushAccel
		self.Doing = "Climb"
		if self._lostSince then
			self._attend = nil -- it looks down ahead of it, not back at where they were
		end
		return true
	end
	if
		now < self._climbAt
		or self.Haul.Phase ~= "None"
		or self._lostSince
		or not state.OnFloor
		or state.Busy
		or self.Snatch.Phase ~= "None"
	then
		return false
	end
	self._climbAt = now + 1
	if self._random:NextNumber() >= config.ClimbChance then
		return false
	end
	local seen, feet = self.Contact.LastSeen, state.Feet
	local direct = flat(seen - feet).Magnitude
	local best, least = nil, direct * config.ClimbLonger
	for _, route in ClimbRoutes.All() do
		local points = route.Points
		for _, step in { 1, -1 } do
			local from = if step == 1 then 1 else #points
			local way = (points[from].Position - feet).Magnitude
			if way > config.ClimbReach then
				continue
			end
			for i = from + step, if step == 1 then #points else 1, step do
				way += (points[i].Position - points[i - step].Position).Magnitude
				local off = flat(points[i].Position - seen).Magnitude
				if off <= config.ClimbNear and off < direct - 5 and way + off < least and points[i].Normal.Y < 0.7 then
					best, least = { Points = points, Step = step }, way + off
				end
			end
		end
	end
	if best == nil then
		return false
	end
	local points = {}
	for i = if best.Step == 1 then 1 else #best.Points, if best.Step == 1 then #best.Points else 1, best.Step do
		table.insert(points, best.Points[i])
	end
	self._climbAt = now + config.ClimbApart
	self._climb = { Up = false, Until = now + config.ClimbPatience }
	self._dart, self._goal = nil, nil
	self:_go(self.Search:Stand(seen) or seen, config.RushPace, config.RushAccel, points)
	self.Doing = "Climb"
	return true
end

-- A snap to the side on the way to them. True while it is at it.
function NavHunt._dartAside(self: NavHunt, pace: number): boolean
	local config, state, now = self.Config, self._state, clock()
	local dart = self._dart
	if dart then
		if self._result == nil and now < dart.Until and flat(dart.Goal - state.Feet).Magnitude > config.DartTurn then
			self:_go(dart.Goal, pace, config.RushAccel)
			self.Doing = if pace == 0 then "Freeze" else "Dart"
			return true
		end
		self._dart, self._chaseGoal, self._goal = nil, nil, nil -- in again
		self._dartAt = now + self:_between("Dart")
		return false
	end
	if
		now < self._dartAt
		or self.Haul.Phase ~= "None"
		or self._lostSince
		or not state.OnFloor
		or state.Busy
		or self._spell ~= "Rush"
	then
		return false
	end
	local toward = flat(self.Contact.LastSeen - state.Feet)
	if toward.Magnitude < config.DartFrom then
		return false
	end
	local random = self._random
	local side = if random:NextNumber() < 0.5 then -1 else 1
	local round = if random:NextNumber() < config.DartBackChance then 2 else 1
	if self:_fleeing() then
		round = config.DartWeave
	end
	for _, way in { side, -side } do
		local angle = math.rad(self:_between("DartAngle")) * way * round
		local along = CFrame.fromAxisAngle(Vector3.yAxis, angle):VectorToWorldSpace(toward.Unit)
		local floor = self.Search:Floor(state.Feet + along * self:_between("DartLength"))
		if floor and self.Search:Clear(floor) and self.Search:Open(state.Feet, floor) then
			self._dart = { Goal = floor, Until = now + 1.2 }
			self:_go(floor, pace, config.RushAccel)
			self.Doing = "Dart"
			return true
		end
	end
	self._dartAt = now + 0.3 -- no room here
	return false
end

-- ---------------------------------------------------------------- seen coming

-- Someone who stands still: round them, to in front of them. True while it is at it.
function NavHunt._circle(self: NavHunt): boolean
	local config, contact, state, now = self.Config, self.Contact, self._state, clock()
	local seen = contact.LastSeen
	local out = flat(state.Feet - seen)
	if
		self._lostSince
		or now < self._circleAt
		or not state.OnFloor
		or contact.Velocity.Magnitude > config.SilentSpeed
		or out.Magnitude > config.CircleFrom
		or out.Magnitude < 1
		or self:_sees(state.Center, config.GrabFront)
	then
		return false
	end
	self.Doing = "Circle"
	if now >= self._replanAt or self._goal == nil then
		self._replanAt = now + config.ChaseReplan
		local facing = flat(contact.Facing)
		local off = math.atan2(out:Cross(facing).Y, out:Dot(facing))
		self._chaseGoal = nil
		for _, most in { 60, 40, 20 } do -- less far round, where there is a wall
			local turn = math.clamp(off, -math.rad(most), math.rad(most))
			local spot = seen
				+ CFrame.fromAxisAngle(Vector3.yAxis, turn):VectorToWorldSpace(out.Unit) * config.CircleAt
			local floor = self.Search:Floor(spot)
			if
				floor
				and self.Search:Clear(floor)
				and Workspace:Raycast(seen, floor + Vector3.new(0, 3, 0) - seen, self.Senses:Params()) == nil
			then
				self._chaseGoal = floor
				break
			end
		end
	end
	if self._chaseGoal == nil then
		return false
	end
	if self:_go(self._chaseGoal, config.CirclePace, config.RushAccel) == "Failed" then
		self._goal, self._chaseGoal, self._circleAt = nil, nil, now + 3 -- no way round: straight at them
		return false
	end
	return true
end

-- The way they are going; standing, the way they look.
local function wayOf(contact: HuntSenses.Contact): Vector3
	local way = if contact.Velocity.Magnitude > 2 then contact.Velocity else flat(contact.Facing)
	return if way.Magnitude > 1e-3 then way.Unit else Vector3.new(0, 0, -1)
end

-- Looks for a spot ahead of them, out of their sight, and a way there that isn't past them: straight
-- there, or by way of another place (Via). In its own time: _ahead.
function NavHunt._lookAhead(self: NavHunt)
	local config, contact, search = self.Config, self.Contact, self.Search
	local seen, feet, along = contact.LastSeen, self._state.Feet, wayOf(contact)
	local ahead: any = { Spot = nil, Via = nil, At = clock() }
	self._ahead = ahead
	local function past(points: { Vector3 }): boolean
		for _, point in points do
			local off = flat(point - seen)
			if off.Magnitude < config.AroundBeside and off:Dot(along) > -2 then
				return true
			end
		end
		return false
	end
	local spots = {}
	for _, exit in self.Deck.Habits:Exits(seen, along) do
		local spot = search:Stand(exit) -- the way they always go
		if
			spot
			and (spot - seen).Magnitude >= config.AroundClear
			and Workspace:Raycast(seen, spot + Vector3.new(0, 4, 0) - seen, self.Senses:Params()) ~= nil
		then
			table.insert(spots, spot)
		end
	end
	for _, lead in config.AroundLeads do
		for _, spot in search:Around(seen + along * lead, 0, 25, config.AroundTries, 20) do
			if
				(spot - seen).Magnitude >= config.AroundClear
				and search:IsPlace(spot)
				and Workspace:Raycast(seen, spot + Vector3.new(0, 4, 0) - seen, self.Senses:Params()) ~= nil
			then
				table.insert(spots, spot)
				break
			end
		end
	end
	local function try(from: Vector3, via: Vector3?, gone: number)
		for _, spot in spots do
			search:Way(from, spot):andThen(function(way)
				local length = gone + way.Length
				if way.Points and length < (ahead.Length or config.AroundFurthest) and not past(way.Points) then
					ahead.Spot, ahead.Via, ahead.Length = spot, via, length
				end
			end)
		end
	end
	try(feet, nil, 0)
	for _, via in search:Around(seen, config.AroundClear, config.AroundWide, config.AroundVias, 20) do
		search:Way(feet, via):andThen(function(way)
			if way.Points and way.Length < config.AroundFurthest and not past(way.Points) then
				try(via, via, way.Length)
			end
		end)
	end
end

-- Is there room to run by them on one side? That side, and how far ahead.
function NavHunt._roomToPass(self: NavHunt): (Vector3?, number?)
	local config, contact, search = self.Config, self.Contact, self.Search
	local along = wayOf(contact)
	local first = if self._random:NextNumber() < 0.5 then -1 else 1
	for _, wide in config.PassSides do
		for _, way in { first, -first } do
			local side = along:Cross(Vector3.yAxis) * wide * way
			local beside = search:Floor(contact.LastSeen + side)
			if beside == nil or not search:Clear(beside) then
				continue
			end
			for _, lead in config.PassLeads do
				local ahead = search:Floor(contact.LastSeen + side + along * lead)
				if ahead and search:Clear(ahead) and search:Open(beside, ahead) then
					return side, lead
				end
			end
		end
	end
	return nil, nil
end

-- Counts how long it has been behind them, and then starts something else.
function NavHunt._trailing(self: NavHunt)
	local config, contact, now, random = self.Config, self.Contact, clock(), self._random
	local still = contact.Velocity.Magnitude <= config.SilentSpeed
	local close = (contact.LastSeen - self._state.Center).Magnitude <= config.GrabFrom
	self._near = if still and close and contact.Visible then self._near + config.ThinkTime else 0
	if still or self:_sees(self._state.Center, config.GrabFront) then
		self._trail, self._ahead = 0, nil
		return
	end
	self._trail += config.ThinkTime
	if self._ahead == nil and self._trail >= self._trailMost * 0.4 then
		self:_lookAhead()
	end
	if self._trail >= self._trailMost and self.Ceiling.Phase == "Aloft" then
		self.Ceiling:Drop() -- down first, and then something else
	end
	if
		self._trail < self._trailMost
		or self._climb
		or self.Snatch.Phase ~= "None"
		or self.Haul.Phase ~= "None"
		or not self._state.OnFloor
	then
		return
	end
	local side, lead = nil, nil
	if self._lostSince == nil then
		side, lead = self:_roomToPass()
	end
	local ahead = self._ahead and self._ahead.Spot
	local via = self._ahead and self._ahead.Via
	local can = { "Pause" }
	if side then
		table.insert(can, "Pass")
	end
	if ahead then
		table.insert(can, "OtherWay")
	end
	local move = self.Deck:Pick("Surprise", can)
	if move == nil then
		self._trail, self._ahead = 0, nil -- none it may make now: it goes on as it was for a while
		return
	end
	self.Deck:Used(move)
	local kind = if move == "OtherWay" then "Around" else move
	self._trail, self._ahead = 0, nil
	self._trailMost = self:_between("Trail")
	self._flank = {
		Kind = kind,
		Until = now + (if kind == "Pause" then self:_between("Pause") else config[kind .. "Most"]),
		Contact = contact,
		Goal = if kind == "Around" then ahead else nil,
		Via = via,
		Side = if kind == "Pass" then side else nil,
		Lead = lead,
	}
end

-- It has just seen someone from afar: how it goes for them.
function NavHunt._setOff(self: NavHunt)
	local now = clock()
	self._approach = self.Deck:Pick("Approach", { "Straight", "Aside", "Ahead" }) or "Straight"
	self.Deck:Used(self._approach)
	if self._approach == "Aside" then
		self._dartAt = now
	elseif self._approach == "Ahead" then
		self:_lookAhead()
		self._lead, self._ahead = self._ahead, nil
		self._dartAt = now -- until it has a way, and if there is none
	end
end

-- One thought of that. It is over once they see it.
function NavHunt._flankOn(self: NavHunt)
	local config, state, now = self.Config, self._state, clock()
	local flank = self._flank :: Flank
	local contact, kind = flank.Contact, flank.Kind
	local seen, known = contact.LastSeen, self.Contact ~= nil and contact.Visible
	self.Director:Trace()
	self._scareAt = now -- still the same chase
	self._attend = if kind == "Around" and not flank.Waits then nil else seen
	self.Doing = if flank.Waits then "Wait" else kind
	local met = known and self:_sees(state.Center, config.GrabFront)
	if kind == "Around" then
		met = met and flat(seen - state.Feet).Magnitude <= config.CircleFrom -- from afar they may watch it slip away
	end
	local over = now > flank.Until or met and kind ~= "Pause"
	if not over and kind == "Pause" then
		self:_go(self._goal or seen, 0, config.RushAccel)
	elseif not over and kind == "Pass" then
		over = not known and now - contact.LastSeenAt > 1
		if now >= self._replanAt then
			self._replanAt = now + config.ChaseReplan
			local along = wayOf(contact)
			local goal = self.Search:Floor(seen + flank.Side + along * flank.Lead)
			if goal and self.Search:Clear(goal) then
				self._chaseGoal = goal
			elseif self._chaseGoal == nil then
				over = true
			end
		end
		if not over and self:_go(self._chaseGoal, config.PassPace, config.RushAccel) ~= "Going" then
			over = true
		end
	elseif not over and not flank.Waits then
		if flank.Via and flat(flank.Via - state.Feet).Magnitude < 8 then
			flank.Via = nil -- past it without a stop
		end
		local result = self:_go((flank.Via or flank.Goal) :: Vector3, config.RushPace, config.RushAccel)
		if result == "There" and flank.Via then
			flank.Via = nil
		elseif result == "There" then
			flank.Waits, flank.Until = true, now + self:_between("AroundWait")
		end
		over = result == "Failed"
	elseif not over then
		self:_stand()
	end
	if over then
		self._flank, self._flankedAt = nil, now
		self._faked = true -- got in front of them: the next one is no fake
		if self.Target == nil then
			self.Contact = contact
			self:_lose()
		end
	end
end

-- ---------------------------------------------------------------- the jobs

local function isJob(
	name: string,
	test: (self: any) -> boolean,
	tick: (self: any, dt: number) -> (),
	enter: ((self: any) -> ())?,
	exit: ((self: any) -> ())?
): BT.Node
	return BT.Sequence(name .. "Branch", {
		BT.Condition(name .. "?", test),
		BT.Action(name, {
			Enter = enter,
			Tick = function(self, dt)
				tick(self, dt)
				return "Running"
			end,
			Exit = exit,
		}),
	})
end

local ROOT = BT.Selector("Hunt", {
	-- The feeler must be in before anything else can move it.
	isJob("Gather", function(self)
		return self.Feeler.Phase ~= "None" and self.Director.Terror.Phase ~= "Feel" and (self.Target ~= nil or self.Stalk == nil or self.Director.Force)
	end, function(self)
		self.Feeler:Recall(true)
		self:_stand()
		if self.Contact then
			self._attend = self.Contact.LastSeen
		end
	end),

	isJob("Grab", function(self)
		return self._grabbing
	end, function(self)
		local config, contact, state = self.Config, self.Contact, self._state
		if not state.OnFloor then
			self._pace, self._accel = 0, config.RushAccel -- hangs there
			return
		end
		if contact == nil then
			self:_stand()
			return
		end
		local seen = contact.LastSeen
		self._attend = seen
		local away = flat(state.Feet - seen)
		local near = away.Magnitude <= config.SnatchClose + 2
		local goal = if near then nil else self.Search:Stand(seen + away.Unit * config.SnatchClose)
		if near or goal == nil then
			self:_stand()
		elseif self._goal == nil or (goal - self._goal).Magnitude > 3 then
			self:_go(goal, config.RushPace, config.RushAccel)
		end
	end, function(self)
		self._goal, self._dart, self._climb = nil, nil, nil
	end),

	isJob("Leave", function(self)
		return self.Director.Force
	end, function(self)
		self._flank = nil
		self.Stalk, self.Suspect, self._pryUntil = nil, nil, nil
		self.Target, self.Contact = nil, nil
		self.Director:Leave(self._state.Center)
	end),

	isJob("Flank", function(self)
		return self._flank ~= nil
	end, function(self)
		self:_flankOn()
	end, function(self)
		self._replanAt, self._chaseGoal = 0, nil
	end, function(self)
		self._flank, self._goal, self.Doing = nil, nil, ""
	end),

	isJob("Chase", function(self)
		return self.Target ~= nil
	end, function(self)
		local config, contact, now = self.Config, self.Contact, clock()
		local seen = contact.LastSeen
		self._attend = seen
		if self._lostSince then
			-- Gone round a corner. It knows no more than where it last saw them.
			self._dart = nil
			local around = self._around
			if around then
				if self:_go(around, self:_tempo(false), config.RushAccel) ~= "Going" then
					self._around = nil
					self:_lose()
				end
				return
			end
			if now - self._lostSince >= config.ChaseMemory and (self._result ~= nil or self._goal == nil) then
				self:_lose()
				return
			end
			local ahead = contact.Velocity * config.CutOffLead
			if
				ahead.Magnitude > 20
				and self._around == nil
				and self.Deck:May("CutOff", config.ThinkTime)
			then
				local side = ahead.Unit:Cross(Vector3.yAxis) * (if self._random:NextNumber() < 0.5 then -1 else 1)
				local exit = self.Deck.Habits:Exits(seen, ahead.Unit)[1] -- they go that way again
				self._around = self.Search:Stand(exit or seen + ahead + side * config.CutOffSide)
				if self._around then
					self.Deck:Used("CutOff")
				end
			end
		else
			self._around = nil
			self:_reachFor()
		end
		self:_trailing()
		if self._approach == "Ahead" and self._flank == nil then
			-- Off, to come from ahead of them, as soon as it knows a way.
			local ahead = self._lead
			if ahead.Spot and self.Snatch.Phase == "None" and self.Haul.Phase == "None" and self._state.OnFloor then
				self._approach = ""
				self._flank = {
					Kind = "Around",
					Until = now + config.AroundMost,
					Contact = contact,
					Goal = ahead.Spot,
					Via = ahead.Via,
				}
				return
			elseif now - ahead.At > 0.5 then
				self._approach = ""
			end
		end
		if self._climb == nil and self._dart == nil and self:_circle() then
			return
		end
		local pace = self:_tempo(self._lostSince == nil)
		if self:_overWalls(pace) or self:_dartAside(pace) then
			return
		end
		if now >= self._replanAt or self._goal == nil then
			self._replanAt = now + config.ChaseReplan
			-- To just short of them: in reach of its arms, not on top of them.
			local away = flat(self._state.Feet - seen)
			local short = math.min(away.Magnitude, config.SnatchClose)
			local goal = if self._lostSince or short < 1 then nil else self.Search:Stand(seen + away.Unit * short)
			goal = goal or self.Search:Stand(seen) or seen
			if self._goal == nil or (goal - self._goal).Magnitude > config.ChaseMoved then
				self._chaseGoal = goal
			end
		end
		if
			self:_go(self._chaseGoal or seen, pace, config.RushAccel) == "Failed"
			and now >= self._replanAt - config.ThinkTime
		then
			self._goal = nil -- no way to them from here: tries again
		end
	end, function(self)
		self._replanAt, self._chaseGoal, self._goal = 0, nil, nil
		self._dart, self._climb = nil, nil
		-- First of all at them, or nearly.
		self._spell, self._spellUntil = "Rush", clock() + self:_between("Rush")
		self._trail, self._near, self._ahead = 0, 0, nil
		self._dartAt = clock() + self:_between("Dart")
		self._approach = ""
		if
			clock() - self._flankedAt > 3 -- not when it comes back from one of those
			and self._state.OnFloor
			and (self.Contact.LastSeen - self._state.Center).Magnitude > self.Config.ApproachFrom
		then
			self:_setOff()
		end
	end, function(self)
		self.Snatch:Cancel()
		self.Doing = ""
	end),

	isJob("CheckHiding", function(self)
		return self.Suspect ~= nil
	end, function(self)
		local config, spot, now = self.Config, self.Suspect, clock()
		if spot.Parent == nil then
			self.Suspect = nil
			return
		end
		self._attend = spot.Position
		self.Director:Trace()
		if self._pryUntil then
			if now >= self._pryUntil then
				if self.Director:IsInside(spot) then
					self.Deck.Habits:Notice("Hide")
				end
				HidingSpots.Flush(spot)
				self._pulledAt = now
				self._checked[HidingSpots.Id(spot)] = now
				self.Suspect, self._pryUntil = nil, nil
			end
			return
		end
		local front = HidingSpots.Front(spot, self.Ball.Size.X / 2)
		local goal = self.Search:Stand(front - Vector3.new(0, self.Ball.Size.X / 2 - 1, 0)) or front
		local result = self:_go(goal, config.StalkPace)
		if result == "There" then
			self._pryUntil = now + config.PryTime
			HidingSpots.Pry(spot)
		elseif result == "Failed" then
			self._checked[HidingSpots.Id(spot)] = now
			self.Suspect = nil
		end
	end, function(self)
		self._pryUntil, self._goal = nil, nil
	end),

	isJob("Stalk", function(self)
		return self.Stalk ~= nil
	end, function(self)
		self:_stalkOn()
	end, function(self)
		self._goal = nil
	end),

	isJob("Terror", function(self)
		return self.Director.Stage == "Away" and self.Director.Terror.Phase ~= "None"
	end, function(self)
		local config, terror, state = self.Config, self.Director.Terror, self._state
		terror:Think(state.Feet, state.Center, config.ThinkTime)
		local want = terror:Want(state.OnCeiling)
		self.Doing = terror.Phase
		self._attend = want.Look or self._attend
		if want.Do == "Feel" then
			if self:_stand() and self.Feeler.Phase == "None" then
				if self._felt == want.Points then
					terror:Over() -- it was out, and is in again
				else
					self._felt = want.Points
					self.Feeler:Trace(want.Points, want.Hold)
				end
			end
		elseif want.Do == "Attack" then
			self.Ceiling:Drop() -- down, and after them
			self.Director:Return(true)
		elseif want.Do == "Rise" then
			if state.OnCeiling then
				terror:Risen(state.Feet)
			elseif self:_stand() and not self.Ceiling:Rise(state) then
				terror:Failed(state.Feet)
			end
		elseif want.Do == "Drop" then
			self.Ceiling:Drop() -- first of all down
			self:_stand()
		elseif want.Do == "Stand" then
			self:_stand()
		elseif want.Do == "Go" then
			local result = self:_go(want.Goal, want.Pace, want.Accel, nil, want.Straight)
			if result ~= "Going" then
				terror:Arrived(result == "There", state.Feet)
			end
		end
	end, function(self)
		self._goal = nil
	end, function(self)
		self.Ceiling:Release()
		self._goal, self.Doing = nil, ""
	end),

	isJob("Away", function(self)
		return self.Director.Stage == "Away" or self.Director.Wants
	end, function(self)
		local director, config, center = self.Director, self.Config, self._state.Center
		if director.Stage ~= "Away" then
			director:Leave(center)
		end
		local time = clock()
		if time >= self._glanceAt then
			-- On its way, over its shoulder.
			self._behind = if self._state.Moving and self._state.OnFloor then center - flat(self.Look).Unit * 20 else nil
			self._glanceAt = time + self:_between("Glance")
			self._glanceEnd = time + config.GlanceTime
		elseif self._behind and time < self._glanceEnd then
			self._attend = self._behind
		end
		local goal = director.Goal
		if goal == nil or director:HasArrived() then
			director:Arrived(center, true)
			if director.Ambushing then
				self:_stand() -- lies in wait
				return
			end
			-- On to somewhere else, and on again, far from everyone. (It doesn't dangle: there is nobody to walk into it.)
			local now, walk = clock(), self._sweepGoal
			if walk == nil and self._seek == nil and now >= self._prowlAt then
				self._prowlAt = now + 0.5
				self:_seekOf(director:Prowl(self._state.Feet), true)
				walk = self._sweepGoal
			end
			if walk and self:_go(walk, if director:IsFar(center) then config.TerrorPace else config.AwayPace) ~= "Going" then
				self._sweepGoal, self._goal = nil, nil
			end
			return
		end
		local result = self:_go(goal, config.WithdrawPace)
		if result == "There" then
			director:Arrived(center, true)
		elseif result == "Failed" then
			director:Arrived(center, false)
			self._goal = nil
		end
	end, function(self)
		self._goal, self._sweepGoal, self._seek, self._prowlAt = nil, nil, nil, 0
	end, function(self)
		self.Home, self._sweepGoal, self._seek = nil, nil, nil
	end),

	isJob("Hint", function(self)
		return self.Director.Hint ~= nil
	end, function(self)
		local hint = self.Director.Hint
		self.Director:Trace()
		self.Home = hint -- it sweeps round there from now on
		self:_stalk(hint, "Hint", self.Config.HurryPace)
		self:_roundTo(self.Stalk, hint)
	end),

	isJob("Sweep", function()
		return true
	end, function(self)
		local config, now, feet = self.Config, clock(), self._state.Feet
		self.Home = self.Home or feet
		if self.Ceiling.Dangling then
			return
		elseif now < self._restUntil then
			-- It stopped to look at what it hasn't seen yet, and goes on once there is nothing left.
			self._attend = if self._state.OnFloor then self.Search:Unseen(feet, self.Look) else nil
			if self._attend then
				return
			end
			self._restUntil = 0
		end
		local goal = self._sweepGoal
		if goal == nil then
			if self._seek then
				return
			end
			local spots = self:_sweepSpots(self.Home, 0, config.SweepRadius)
			if #spots == 0 then
				-- It has looked at all of that: on to somewhere else.
				spots = self:_sweepSpots(feet, config.SweepRadius * 0.5, config.SweepRadius * 2.5)
				if #spots == 0 then
					spots = self:_sweepSpots(feet, 15, config.SweepRadius * 2.5, true)
				end
				self.Home = spots[1]
			end
			self:_seekOf(spots)
			goal = self._sweepGoal
			if goal == nil then
				return
			end
		end
		if self:_go(goal, config.SweepPace) ~= "Going" then
			self._sweepGoal, self._goal = nil, nil
			self._restUntil = now + self._random:NextNumber(config.SweepRestMin, config.SweepRestMax)
			if self._state.OnCeiling and self.Deck:May("Dangle") then
				self.Ceiling:Dangle(self._state)
			end
		end
	end, function(self)
		self._sweepGoal, self._seek, self._goal, self._restUntil = nil, nil, nil, 0
	end),
})

-- Places to patrol to that it hasn't looked at lately (`any`: or that it has).
function NavHunt._sweepSpots(self: NavHunt, center: Vector3, inner: number, outer: number, any: boolean?): { Vector3 }
	local feet, search = self._state.Feet, self.Search
	local spots = {}
	for _, spot in search:Around(center, inner, outer, 12, 40) do
		if #spots < 4 and (spot - feet).Magnitude > 12 and (any or search:Fresh(spot)) and search:IsPlace(spot) then
			table.insert(spots, spot)
		end
	end
	return spots
end

-- It walks to the first of `spots` that there is a way to (`clear`: and one that keeps clear of everyone, unless it is the last).
-- In its own time: _sweepGoal.
function NavHunt._seekOf(self: NavHunt, spots: { Vector3 }, clear: boolean?)
	local spot = table.remove(spots, 1)
	self._seek = if spot then spots else nil
	if spot == nil then
		self.Home = nil -- none: it looks round where it is
		return
	end
	self.Search:Way(self._state.Feet, spot):andThen(function(way)
		if self._seek ~= spots then
			return -- it has something else to do by now
		elseif way.Points and clear and #spots > 0 and not self.Director:IsClear(way.Points) then
			self:_seekOf(spots, true)
		elseif way.Points then
			self._sweepGoal, self._seek = spot, nil
		else
			self.Search:Avoid(spot)
			self:_seekOf(spots, clear)
		end
	end)
end

-- The next pass of a search, tighter than the last. False: it has looked enough.
function NavHunt._nextPass(self: NavHunt, stalk: Stalk): boolean
	local config, random = self.Config, self._random
	local passes = config.StalkPasses
	if stalk.Left <= 0 or stalk.Pass >= #passes or self.Director.Wants and stalk.Cause == "Hint" then
		return false
	end
	stalk.Pass += 1
	stalk.Radius = passes[stalk.Pass] * stalk.Wide
	stalk.Inner = if random:NextNumber() < config.StalkRingChance then stalk.Radius * 0.5 else 0
	local count = if stalk.Pass == #passes
		then stalk.Left
		else math.min(stalk.Left, math.ceil(stalk.Left / (#passes - stalk.Pass + 1)))
	stalk.Spots = self.Search:Spots(stalk.Center, stalk.Inner, stalk.Radius, count, self._state.Feet)

	-- A cabinet near by may be worth a look.
	if self.Deck:May("CheckHiding") then
		local now = clock()
		local best, bestDistance = nil, config.CheckRange
		for spot in HidingSpots.All() do
			local distance = (spot.Position - stalk.Center).Magnitude
			if
				spot.Parent
				and distance < bestDistance
				and now - (self._checked[HidingSpots.Id(spot)] or -math.huge) > config.CheckAgain
			then
				best, bestDistance = spot, distance
			end
		end
		self.Suspect = best
		if best then
			self.Deck:Used("CheckHiding")
		end
	end
	return true
end

function NavHunt._stalkOn(self: NavHunt)
	local config, random, now = self.Config, self._random, clock()
	local stalk = self.Stalk :: Stalk
	local feeler = self.Feeler
	self.Director:Trace() -- no hints while it has something to go by
	local spot = stalk.Spot
	if spot == nil then
		if #stalk.Spots == 0 and not self:_nextPass(stalk) then
			self:_endStalk()
			return
		end
		local following = table.remove(stalk.Spots, 1)
		if following and not self.Search:Fresh(following.Position) then
			stalk.Left -= 1 -- it has seen that one from here or on its way
			return
		end
		stalk.Spot = following
		stalk.LookUntil, stalk.Felt = nil, nil
		return
	end

	-- Feeling about: the ball stays, its tip looks for it.
	if feeler.Phase ~= "None" then
		local tip = feeler:Tip()
		if tip then
			self._attend = tip
			if self.Senses:Feel(tip, config.FeelRange) then
				feeler:Recall(true)
			end
		end
		return
	end

	if stalk.LookUntil == nil then
		local reached = false
		if spot.Kind == "Look" or spot.Kind == "Feel" then
			self._attend = spot.Position + Vector3.new(0, 3, 0)
			reached = self:_stand()
		else
			local via = stalk.Via
			if via then
				-- Past there first, without a stop.
				if flat(via - self._state.Feet).Magnitude < 8 or self:_go(via, stalk.Pace) ~= "Going" then
					stalk.Via = false
				end
				return
			end
			local result = self:_go(spot.Position, stalk.Pace)
			if result == "Failed" then
				stalk.Spot = nil
				return
			end
			reached = result == "There"
		end
		if not reached then
			return
		end
		stalk.Pace = config.StalkPace -- it hurries to the place, not round it
		if spot.Kind == "Feel" and not stalk.Felt and self._state.OnFloor and (stalk.Feels or 0) < config.StalkFeels then
			stalk.Felt = true
			stalk.Feels = (stalk.Feels or 0) + 1
			if (spot.Position - self._state.Feet).Magnitude < config.FeelMaxLength * 0.8 then
				feeler:Send(self._state.Feet, self._state.Center, spot.Position)
				return
			end
		end
		stalk.LookUntil = now + config.LookTime * random:NextNumber(0.8, 1.3)
	elseif spot.Kind == "Look" then
		self._attend = spot.Position + Vector3.new(0, 3, 0)
	else
		-- Round to what it hasn't seen yet, and on once there is nothing left.
		self._attend = if self._state.OnFloor then self.Search:Unseen(self._state.Feet, self.Look) else nil
		if self._attend == nil then
			stalk.LookUntil = now
		end
	end
	if now >= (stalk.LookUntil :: number) then
		local before = stalk.Previous
		stalk.Previous = spot.Position
		stalk.Left -= 1
		stalk.Spot = nil
		if before and stalk.Cause == "Lost" and self.Deck:May("DoubleBack") then
			table.insert(stalk.Spots, 1, { Position = before, Kind = "Walk" })
			stalk.Previous = nil -- only once
			self.Deck:Used("DoubleBack")
			stalk.Left += 1
		end
	end
end

-- ---------------------------------------------------------------- lifecycle

function NavHunt.new(ball: BasePart): NavHunt
	local config = HuntConfig.For()
	local random = Random.new()
	local senses = HuntSenses.new(ball, config)
	local params = function()
		return senses:Params()
	end
	local search = HuntSearch.new(ball, config, params, random)
	local deck = MoveDeck.new(config, random)
	local now = clock()
	ball:SetAttribute("LegCount", config.Legs)
	local self: HuntData = {
		Ball = ball,
		Phase = "Sweep",
		Senses = senses,
		Deck = deck,
		Director = HuntDirector.new(config, search, params, random, deck),
		Search = search,
		Feeler = NavFeeler.new(ball, config, params),
		Snatch = NavSnatch.new(ball, config),
		Haul = NavHaul.new(ball, config, params, random, deck),
		Ceiling = NavCeiling.new(ball, config, params, random, deck),
		Doing = "",
		Config = config,
		Stalk = nil,
		Suspect = nil,
		Target = nil,
		Contact = nil,
		Look = Vector3.new(0, 0, -1),
		Home = nil,
		_tree = BT.new(ROOT),
		_random = random,
		_due = 0,
		_state = nil,
		_attend = nil,
		_order = nil,
		_goal = nil,
		_result = nil,
		_pace = 1,
		_accel = nil,
		_paceSent = 1,
		_accelSent = nil,
		_grabbing = false,
		_grabReadyAt = now + 1,
		_faked = false,
		_spell = "Rush",
		_spellUntil = 0,
		_freezeAt = 0,
		_dartAt = 0,
		_climbAt = 0,
		_dart = nil,
		_climb = nil,
		_lostSince = nil,
		_replanAt = 0,
		_chaseGoal = nil,
		_around = nil,
		_flank = nil,
		_flankedAt = -math.huge,
		_lead = nil,
		_approach = "",
		_trail = 0,
		_trailMost = random:NextNumber(config.TrailMin, config.TrailMax),
		_circleAt = 0,
		_pulledAt = -math.huge,
		_near = 0,
		_ahead = nil,
		_scareAt = -math.huge,
		_pryUntil = nil,
		_checked = {},
		_restUntil = 0,
		_sweepGoal = nil,
		_stray = random:NextNumber(0, 1000),
		_prowlAt = 0,
		_glanceAt = 0,
		_behind = nil,
		_felt = nil,
		_glanceEnd = 0,
	}
	return setmetatable(self, NavHunt)
end

-- Turns its look: to what it attends to or the way it walks. With neither it only looks
-- slowly up and down. From a wall or ceiling it looks down.
function NavHunt._turnLook(self: NavHunt, dt: number)
	local state, attend, config = self._state, self._attend, self.Config
	local facing = flat(self.Look).Unit
	local wanted, lift = facing, 0
	local function toward(way: Vector3)
		local level = flat(way)
		if level.Magnitude > 0.1 then
			wanted = level.Unit
		end
		lift = math.atan2(way.Y, level.Magnitude)
	end
	if attend then
		toward(attend - state.Center)
	elseif not state.OnFloor then
		toward(flat(state.Heading))
		lift = config.LookClimb
	elseif state.Moving then
		toward(state.Heading)
	else
		lift = math.sin(clock() * 0.6) * config.LookSweep
	end
	lift = math.clamp(lift, -config.LookLimit, config.LookLimit)
	local most = TURN_RATE * dt
	local angle = math.atan2(facing:Cross(wanted).Y, facing:Dot(wanted))
	local now = math.asin(math.clamp(self.Look.Y, -1, 1))
	facing = flat(CFrame.fromAxisAngle(Vector3.yAxis, math.clamp(angle, -most, most)):VectorToWorldSpace(facing)).Unit
	local pitch = now + math.clamp(lift - now, -most, most)
	self.Look = facing * math.cos(pitch) + Vector3.yAxis * math.sin(pitch)
end

-- Down a long straight, by the walls: its pace is NavHaul's then.
function NavHunt._haulOn(self: NavHunt)
	local config, haul, contact = self.Config, self.Haul, self.Contact
	if self._climb or self._grabbing or self.Director.Terror.Phase == "Scurry" or self.Snatch.Phase ~= "None" or self.Feeler.Phase ~= "None" then
		haul:End() -- it needs its arms
		return
	end
	local far = contact == nil or (contact.LastSeen - self._state.Center).Magnitude > config.HaulClear
	local pace, accel = haul:Step(
		self._state,
		far and self._dart == nil and self._goal ~= nil and self._order ~= "Halt" and self.Phase ~= "Terror" and self.Director:IsShow(),
		if contact then config.HaulPace else config.HaulCalmPace
	)
	if pace then
		self._pace, self._accel = pace, accel
	end
end

-- Up to a ceiling, down again, and still while its limbs hang. True: that has the ball now; and
-- what NavCrawler is to do.
function NavHunt._ceilingOn(self: NavHunt): (boolean, any)
	local config, ceiling, state, contact = self.Config, self.Ceiling, self._state, self.Contact
	local free = self._climb == nil
		and self._dart == nil
		and self.Snatch.Phase == "None"
		and self.Feeler.Phase == "None"
		and self.Haul.Phase == "None"
		and self.Suspect == nil
		and self.Phase ~= "Terror"
		and self.Director.Terror.Phase == "None"
	local flatly = if contact then flat(contact.LastSeen - state.Center).Magnitude else math.huge
	local order = ceiling:Step(
		state,
		free and flatly > config.HaulClear and self.Director:IsShow(),
		self.Suspect ~= nil
			or contact ~= nil
				and self.Snatch.Phase == "None"
				and flatly < config.CeilOver
				and state.Center.Y - contact.LastSeen.Y > config.GrabFrom,
		self.Phase == "Sweep" and contact == nil
	)
	if ceiling.Dangling and type(self._order) == "table" then
		ceiling:Gather() -- it has somewhere to go
	end
	if ceiling.Stuck and not state.Busy and self._order == nil then
		-- No room to drop: over to where there is.
		local floor = self.Search:Stand(state.Feet)
		if floor == nil or flat(floor - state.Feet).Magnitude <= 1 then
			floor = self.Search:Around(state.Feet, 6, 40, 1, 30)[1]
		end
		if floor then
			return true, { Goal = floor, Pace = 1, Ceiling = true }
		end
	end
	return order ~= nil or not ceiling:IsFree(), order
end

function NavHunt.Steer(self: NavHunt, state: any, dt: number): any
	self._state = state
	self:_turnLook(dt)
	self.Feeler:Step()
	self.Director:Step(dt, state.Feet, state.Center, self.Target)
	self.Snatch:Step(state.Feet, state.Center) -- on its own clock

	self._due += dt
	local think = self.Config.ThinkTime
	if self._due >= think then
		self.Senses:Step(self._due, state.Center, self.Look)
		self.Search:Look(state.Feet, state.Center, self.Look)
		self._due = 0
		self:_pickTarget()
		local held = self._grabbing
		self._grabbing = self.Snatch:IsHolding()
		if held and not self._grabbing and self.Target == nil then
			self.Stalk = nil
			self.Director:Leave(state.Center, true) -- it got them: it goes off with what it took
		end
		self:_hearNoise()
		local hidden = self.Senses:TakeHidden()
		if hidden and self.Director.Stage ~= "Away" then
			self.Suspect = hidden
			self.Deck.Habits:Notice("Hide")
			self.Target, self.Contact, self.Stalk, self._lostSince, self._flank = nil, nil, nil, nil, nil
			self.Senses:Forget()
		end
		self._attend = nil
		if self.Ceiling:IsFree() then
			self._tree:Tick(self, think)
		elseif self.Contact then
			self._attend = self.Contact.LastSeen
		end
		local job = self._tree.Active or "Sweep"
		if job ~= self.Phase then
			self.Phase = job
			self.Ball:SetAttribute("Hunt", job)
		end
		local quiet = job == "Terror" and self.Director.Terror:IsSteady()
		if quiet ~= (self.Ball:GetAttribute("HuntQuiet") == true) then
			self.Ball:SetAttribute("HuntQuiet", if quiet then true else nil)
		end
		local terror = self.Director:IsTerror()
		if terror ~= (self.Ball:GetAttribute("HuntTerror") == true) then
			self.Ball:SetAttribute("HuntTerror", if terror then true else nil) -- to tell by its colour
		end
		local shown = self.Ball:GetAttribute("HuntLook")
		if typeof(shown) ~= "Vector3" or shown:Dot(self.Look) < 0.996 then
			self.Ball:SetAttribute("HuntLook", self.Look)
		end
	end

	local taken, move = self:_ceilingOn()
	if taken then
		self._goal, self._result, self._order = nil, nil, nil -- it asks for its way again after
		return move
	end
	self:_haulOn()
	if state.Busy then
		return nil
	end
	local order = self._order
	if order and (state.OnFloor or state.OnCeiling) then
		self._order = nil
		if order ~= "Halt" then
			order.Pace = self._pace
			order.Ceiling = state.OnCeiling
			self._paceSent, self._accelSent = order.Pace, order.Accel
		end
		return order
	end
	-- Only faster or slower: in a chase, and off the floor, where it can't turn off.
	if
		state.Moving
		and (self._accel or self._accelSent or not state.OnFloor)
		and (self._pace ~= self._paceSent or self._accel ~= self._accelSent)
	then
		self._paceSent, self._accelSent = self._pace, self._accel
		return { Pace = self._pace, Accel = self._accel }
	end
	return nil
end

-- Set alight by somebody (FireService; the viewer's burning.mjs): it lets go of whatever it has or was after, and runs
-- from them.
function NavHunt.Scorch(self: NavHunt, player: Player, rest: number)
	local state = self._state
	if state == nil then
		return
	end
	if self.Snatch.Phase ~= "None" then
		self.Snatch:End(rest)
		self._grabbing = false
	end
	self.Target, self.Contact, self.Stalk, self.Suspect = nil, nil, nil, nil
	self._flank, self._dart, self._around, self._lostSince, self._pryUntil = nil, nil, nil, nil, nil
	self.Senses:Forget()
	self.Director:Scorch(player, state.Feet, state.Center, rest)
end

-- NavCrawler's other behaviours are stepped with this; Hunt is steered.
function NavHunt.Step(_self: NavHunt, _feet: Vector3, _center: Vector3) end

function NavHunt.IsEmerging(self: NavHunt): boolean
	return self.Feeler.Phase == "Rise"
end

function NavHunt.Destroy(self: NavHunt)
	self.Feeler:Destroy()
	self.Snatch:Destroy()
	self.Haul:Destroy()
	self.Ceiling:Destroy()
	self.Ball:SetAttribute("Hunt", nil)
	self.Ball:SetAttribute("HuntLook", nil)
	self.Ball:SetAttribute("HuntQuiet", nil)
	self.Ball:SetAttribute("LegCount", nil)
end

return NavHunt
