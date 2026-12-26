--!strict
--[[
	HuntDirector (server): paces the hunting ball (NavHunt). It always knows
	where every player is, and tells the ball only this much:

	  Stage     "Front" it hunts, "Away" it keeps out of the way for a while
	  Wants     it should go once it is done with what it is doing
	  Force     it has taken too long about that: go now
	  Goal      where to go while away (nil: nowhere better than here)
	  Ambushing Goal is a corner to wait at, ahead of where someone is going
	  Hint      a point somewhere near someone, never where they are

	Menace[player] (0..100) is what each player has had to bear: it rises while
	the ball is near on foot, in their view or after them, and falls otherwise.
	Full for PeakTime, or Scares chases, or a sweep that found nothing for long
	enough, and it is told to go.

	What people do teaches it moves (MoveDeck), never anyone's death.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)
local HuntSearch = require(script.Parent.HuntSearch)
local MoveDeck = require(script.Parent.MoveDeck)
local TerrorDirector = require(script.Parent.TerrorDirector)

local STEP = 0.5 -- seconds between looks at the players
local TRAVEL = 45 -- seconds it may take to get away before its time away counts anyway

type DirectorData = {
	Stage: string,
	Wants: boolean,
	Force: boolean,
	Goal: Vector3?,
	Ambushing: boolean,
	Watched: boolean, -- someone could see it now (whichever way they look)
	Hint: Vector3?,
	Menace: { [Player]: number },
	Terror: TerrorDirector.TerrorDirector, -- shows it to people while it is away
	Scares: number,
	LeftAt: number,
	_config: { [string]: any },
	_search: HuntSearch.HuntSearch,
	_params: () -> RaycastParams,
	_random: Random,
	_deck: MoveDeck.MoveDeck,
	_bornAt: number,
	_due: number,
	_peak: number, -- seconds someone's menace has been full
	_wantsAt: number,
	_until: number, -- Front: the sweep ends; Away: it may come back
	_last: number, -- Away: scaring people puts that off until this at most
	_arrived: boolean,
	_planning: boolean, -- would rather lie in ambush than rest
	_quietUntil: number, -- no hints before this
	_hintAt: number,
	_walks: { [Player]: number }, -- how far it is to walk to each
	_measuring: { [Player]: boolean },
	_hiding: { [Player]: boolean },
	_lastAt: { [Player]: Vector3 }, -- where each was last alive (they come back, and others may be there)
}

local HuntDirector = {}
HuntDirector.__index = HuntDirector
export type HuntDirector = typeof(setmetatable({} :: DirectorData, HuntDirector))

function HuntDirector.new(
	config: { [string]: any },
	search: HuntSearch.HuntSearch,
	params: () -> RaycastParams,
	random: Random,
	deck: MoveDeck.MoveDeck
): HuntDirector
	local now = Workspace:GetServerTimeNow()
	local self: DirectorData = {
		Stage = "Front",
		Wants = false,
		Force = false,
		Goal = nil,
		Ambushing = false,
		Watched = false,
		Hint = nil,
		Menace = {},
		Terror = TerrorDirector.new(config, search, params, random, deck),
		Scares = 0,
		LeftAt = 0,
		_config = config,
		_search = search,
		_params = params,
		_random = random,
		_deck = deck,
		_bornAt = now,
		_due = 0,
		_peak = 0,
		_wantsAt = 0,
		_until = now + random:NextNumber(config.SweepMin, config.SweepMax),
		_last = 0,
		_arrived = false,
		_planning = false,
		_quietUntil = now,
		_hintAt = now,
		_walks = {},
		_measuring = {},
		_hiding = {},
		_lastAt = {},
	}
	return setmetatable(self, HuntDirector)
end

local function living(): { [Player]: BasePart }
	local found = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
			found[player] = root
		end
	end
	return found
end

-- ---------------------------------------------------------------- going and coming back

function HuntDirector._nearest(self: HuntDirector, point: Vector3): number
	local least = math.huge
	for _, position in self._lastAt do
		least = math.min(least, (position - point).Magnitude)
	end
	return least
end

-- A corner ahead of where someone is going, out of their sight.
function HuntDirector._ambushSpot(self: HuntDirector, roots: { [Player]: BasePart }): Vector3?
	local config = self._config
	for _, root in roots do
		local velocity = Vector3.new(root.AssemblyLinearVelocity.X, 0, root.AssemblyLinearVelocity.Z)
		if velocity.Magnitude < config.SilentSpeed then
			continue
		end
		-- Best where they always go; else ahead of them.
		local corners = self._deck.Habits:Exits(root.Position, velocity.Unit)
		for _, lead in config.AmbushLeads do
			table.insert(corners, root.Position + velocity.Unit * lead)
		end
		for _, corner in corners do
			for _, spot in self._search:Around(corner, 0, 18, 8, 24) do
				local eye = spot + Vector3.new(0, 4, 0)
				if
					self:_nearest(spot) >= config.AmbushClear
					and self._search:IsPlace(spot)
					and Workspace:Raycast(root.Position, eye - root.Position, self._params()) ~= nil
				then
					return spot
				end
			end
		end
	end
	return nil
end

-- Somewhere at least AwayDistance from everyone (as the crow flies, so further on foot).
function HuntDirector._awaySpot(self: HuntDirector, center: Vector3): Vector3?
	local far, farthest = nil, 0
	local good = {}
	for _, spot in self._search:Around(center, 10, 230, 40, 120) do
		if self._search:IsPlace(spot) then
			local distance = self:_nearest(spot)
			if distance >= self._config.AwayDistance then
				table.insert(good, spot)
			elseif distance > farthest then
				far, farthest = spot, distance
			end
		end
	end
	if #good == 0 then
		return far
	end
	table.sort(good, function(a, b)
		return (a - center).Magnitude < (b - center).Magnitude
	end)
	return good[self._random:NextInteger(1, math.min(3, #good))]
end

-- Where to go on to while it is away: another part of the building, as far from everyone, that it hasn't looked at lately.
function HuntDirector.Prowl(self: HuntDirector, center: Vector3): { Vector3 }
	local fresh, seen, near, far = {}, {}, {}, {}
	local off = self:_nearest(center)
	local keep = math.min(self._config.AwayDistance, off * 0.9)
	for _, ring in { { 80, 260, 12, 120 }, { 25, 110, 12, 60 } } do
		for _, spot in self._search:Around(center, ring[1], ring[2], ring[3], ring[4]) do
			if self._search:IsPlace(spot) then
				local distance = self:_nearest(spot)
				local list = if distance < keep then near elseif self._search:Fresh(spot) then fresh else seen
				if off > self._config.AwayFar and distance > off - 25 then
					list = far -- it has gone too far off: nearer again
				end
				if distance >= keep or distance >= off * 0.6 then
					table.insert(list, spot)
				end
			end
		end
		if #fresh + #seen > 3 then
			break -- else near by too
		end
	end
	-- Nearer to someone, or still too far off, only if there is nothing else: better than standing about.
	for _, others in { seen, near, far } do
		for _, spot in others do
			table.insert(fresh, spot)
		end
	end
	return fresh
end

-- How much it has against someone for what they got done (or didn't), as so much menace they have yet to bear.
function HuntDirector.Owed(self: HuntDirector, player: Player): number
	return (player:GetAttribute("HuntWorth") or 0) * self._config.Grudge * 100
end

-- Is it further off than it should be?
function HuntDirector.IsFar(self: HuntDirector, center: Vector3): boolean
	return self:_nearest(center) > self._config.AwayFar
end

-- Does that way keep clear of everyone?
function HuntDirector.IsClear(self: HuntDirector, points: { Vector3 }): boolean
	local keep = math.min(self._config.AwayKeep, self:_nearest(points[1]) * 0.8)
	for _, point in points do
		if self:_nearest(point) < keep then
			return false
		end
	end
	return true
end

-- NavHunt is leaving. `rest`: no ambush this time.
function HuntDirector.Leave(self: HuntDirector, center: Vector3, rest: boolean?)
	local now = Workspace:GetServerTimeNow()
	self.Stage, self.Wants, self.Force, self.Hint = "Away", false, false, nil
	self.LeftAt = now
	self.Scares = 0
	self._peak = 0
	self._arrived = false
	self._until = now + TRAVEL
	self._last = math.huge
	self.Ambushing = false
	self.Goal = self:_awaySpot(center)
	self.Terror:Reset(rest == true)
	-- Or an ambush: it looks out for a corner on the way there (Step).
	self._planning = not rest and not self:IsGentle() and self._deck:May("Ambush")
end

-- It is there (or can't get there): `ok` false picks somewhere else.
function HuntDirector.Arrived(self: HuntDirector, center: Vector3, ok: boolean)
	if self.Stage ~= "Away" then
		return
	end
	if not ok then
		self.Ambushing = false
		self.Goal = self:_awaySpot(center)
		return
	end
	if not self._arrived then
		local config = self._config
		self._arrived = true
		self._until = Workspace:GetServerTimeNow()
			+ (
				if self.Ambushing
					then self._random:NextNumber(config.AmbushMin, config.AmbushMax)
					else self._random:NextNumber(config.AwayMin, config.AwayMax)
			)
		self._last = self._until + config.TerrorApartMin
	end
end

function HuntDirector.HasArrived(self: HuntDirector): boolean
	return self._arrived
end

-- Someone hides in there? (Asked as it is opened: then it can tell.)
function HuntDirector.IsInside(_self: HuntDirector, spot: BasePart): boolean
	local id = HidingSpots.Id(spot)
	for _, root in living() do
		if HidingSpots.StateOf(root) == id then
			return true
		end
	end
	return false
end

-- Its first minutes: only terror, no hunting, whatever they do.
function HuntDirector.IsGentle(self: HuntDirector): boolean
	return Workspace:GetServerTimeNow() - self._bornAt < self._config.TerrorFirst * 60
end

-- Is it only out to scare? Then it hunts nobody, and runs from whoever comes into its sight.
function HuntDirector.IsTerror(self: HuntDirector): boolean
	return self:IsGentle() or self.Stage == "Away" and self.Terror.Phase ~= "None"
end

-- Is there anyone to show off to? It keeps its best moves for when they can be seen.
function HuntDirector.IsShow(self: HuntDirector): boolean
	return self.Watched or self._config.ShowRange <= 0
end

function HuntDirector.Startle(self: HuntDirector, player: Player, feet: Vector3)
	self.Terror:Startle(feet, player, living())
end

-- Set alight: it is off, and out only to get away from them, for at least `rest` seconds.
function HuntDirector.Scorch(self: HuntDirector, player: Player, feet: Vector3, center: Vector3, rest: number)
	local terror = self.Terror
	if self.Stage == "Away" and terror.Phase == "Scurry" then
		return -- on its way already
	end
	self:Leave(center, true)
	self._until = math.max(self._until, Workspace:GetServerTimeNow() + rest)
	terror:Bolt(feet, player, living())
end

-- Back to hunting: its time away is over, a loud noise called it, or it was provoked.
function HuntDirector.Return(self: HuntDirector, called: boolean)
	local now = Workspace:GetServerTimeNow()
	self.Stage, self.Goal, self.Ambushing = "Front", nil, false
	self.Terror:Reset(true)
	self.Wants, self.Force = false, false
	self._peak = 0
	self._until = now + self._random:NextNumber(self._config.SweepMin, self._config.SweepMax)
	self._quietUntil = if called then now else now + self._config.Cooldown
	self._hintAt = now
end

function HuntDirector.Scare(self: HuntDirector)
	self.Scares += 1
end

-- It has a trace of someone: no need of a hint.
function HuntDirector.Trace(self: HuntDirector)
	self._hintAt = Workspace:GetServerTimeNow()
	self.Hint = nil
end

-- ---------------------------------------------------------------- every half second

function HuntDirector._measure(self: HuntDirector, player: Player, feet: Vector3, root: BasePart)
	if self._measuring[player] then
		return
	end
	self._measuring[player] = true
	self._search:WalkLength(feet, root.Position - Vector3.new(0, 3, 0)):andThen(function(length: number)
		self._measuring[player] = nil
		self._walks[player] = length
	end)
end

function HuntDirector.Step(self: HuntDirector, dt: number, feet: Vector3, center: Vector3, chasing: Player?)
	self._due += dt
	if self._due < STEP then
		return
	end
	local step = self._due
	self._due = 0
	local config = self._config
	local now = Workspace:GetServerTimeNow()
	local roots = living()
	self.Terror:Track(roots)

	self._deck:Step()

	-- Menace.
	local most, least, calmest = 0, math.huge, nil
	local watched = false
	local terror = self:IsTerror()
	for player, root in roots do
		local position = root.Position
		self._lastAt[player] = position
		local distance = (position - center).Magnitude
		local rise = 0
		local clear = distance <= math.max(config.ViewRange, config.ShowRange)
			and Workspace:Raycast(position, center - position, self._params()) == nil
		local open = clear and distance <= config.ViewRange
		if distance <= config.MenaceNearRange then
			self:_measure(player, feet, root)
			if (self._walks[player] or math.huge) <= config.MenaceNearRange then
				rise += config.MenaceNear * (if open then 1 else config.MenaceBehindWalls)
			end
		else
			self._walks[player] = nil
		end
		if open and distance > 1e-3 and root.CFrame.LookVector:Dot((center - position).Unit) > 0.5 then
			rise += config.MenaceView
		end
		if chasing == player then
			rise += config.MenaceChase
		end
		local menace =
			math.clamp((self.Menace[player] or 0) + (if rise > 0 then rise else -config.MenaceFall) * step, 0, 100)
		self.Menace[player] = menace
		most = math.max(most, menace)
		local borne = menace - self:Owed(player)
		if borne < least then
			least, calmest = borne, root
		end

		local hiding = HidingSpots.StateOf(root) ~= ""
		if hiding and not self._hiding[player] then
			self._deck:Count("CheckHiding")
		end
		self._hiding[player] = hiding
		watched = watched or clear and distance <= config.ShowRange and not hiding
		if terror and open and not hiding then
			local way = Vector3.new(center.X - position.X, 0, center.Z - position.Z)
			if way.Magnitude > 1 and root.AssemblyLinearVelocity:Dot(way.Unit) > config.ChasedSpeed then
				self.Terror:Startle(feet, player, roots) -- they come after it, though it may not see them: from behind
			end
		end
	end
	self.Watched = watched
	for player in self._lastAt do
		if player.Parent == nil then
			self._lastAt[player] = nil
		end
	end
	for player in self.Menace do
		if roots[player] == nil then
			self.Menace[player], self._walks[player], self._hiding[player] = nil, nil, nil
		end
	end

	local gentle = self:IsGentle()
	if gentle and self.Stage ~= "Away" then
		self:Leave(center)
	end
	if self.Stage == "Away" then
		if self._planning and not self._arrived then
			local corner = self:_ambushSpot(roots)
			if corner then
				self.Goal, self.Ambushing, self._planning = corner, true, false
				self._deck:Used("Ambush")
			end
		end
		if self.Terror.Phase ~= "None" then
			-- After that it goes off for a while, and lets be whom it sees at first, as when it left.
			self.LeftAt = now
			self._until = math.max(self._until, math.min(now + config.TerrorApartMin, self._last))
			return
		elseif not self.Ambushing and not self._planning and (gentle or now < self._until) then
			self.Terror:Consider(feet, roots, self.Menace, gentle)
		end
		if now >= self._until and not gentle then
			if self.Ambushing then
				self:Leave(center, true) -- nobody came: off to rest after all
			elseif most < config.AwayCalm or now >= self._until + config.AwayOver then
				self:Return(false)
			end
		end
		return
	end

	self._peak = if most >= 100 then self._peak + step else 0
	if
		not self.Wants
		and (self._peak >= config.PeakTime or self.Scares >= config.Scares or (now >= self._until and chasing == nil))
	then
		self.Wants = true
		self._wantsAt = now
	end
	self.Force = self.Wants and now - self._wantsAt >= config.WithdrawPatience

	-- A hint, somewhere round whoever has been left alone the most.
	if not self.Wants and calmest and now >= self._quietUntil and now - self._hintAt >= config.HintAfter then
		self._hintAt = now
		-- The one most in front of them: it is seen coming.
		local spots = self._search:Around(calmest.Position, config.HintMin, config.HintMax, config.HintFront, 24)
		local look, best = calmest.CFrame.LookVector, -math.huge
		for _, spot in spots do
			local front = look:Dot((spot - calmest.Position).Unit)
			if front > best then
				self.Hint, best = spot, front
			end
		end
	end
end

return HuntDirector
