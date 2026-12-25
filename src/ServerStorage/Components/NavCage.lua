--!strict
--[[
	NavCage (server): the proving-grounds ball shut in a glass box
	(NavCrawlerConfig Behavior = "Caged"). The ball stays where it is and,
	without end, grapples the inside of the box as if trying to break out:

	  Windup  one arm coils and shivers (CageWindupTime), aimed at a spot on
	          the glass: a random direction (never down at the floor, at most
	          CageMinUp below level), the best spread of CageAimTries from the
	          arms already out, cast against the parts tagged CageWall
	  Fire    it flies there (CageShotSpeed) and its tip sticks to the glass
	  Hold    each stuck arm holds CageHoldMin..Max after it lands, then lets
	          go and reels in (its own time: the arms come and go one by one)
	  Gap     CageGapMin..Max before the next arm winds up; never more than
	          CageArmsMax out at once
	Surprise: once CageLungeMin..Max seconds have passed since the last one,
	the next arm goes for a player inside the lunge zone around the box (a
	part tagged CageLungeZone holding the ball, made a ZoneRoot Zone), the
	nearest head first, instead: a short wind-up (CageLungeWindup), aimed where their head is
	heading (CageLungeLead), fired fast (CageLungeSpeed). The glass is in the
	way, so its tip slams onto the glass in line with their face and sticks
	there (CageLungeHold).
	The glass isn't broken (yet): the arms only stick to it.

	Published the way NavGrapple does, so the client's strike limbs draw it:
	Strike ("Volley" while there's glass in reach, else ""), StrikeLook (the
	spot the winding-up arm will hit), StrikeShot, StrikeShotStart, StrikeAim
	/ StrikeAimShot / StrikeAimHit (always true: it sticks) / StrikeShotTime,
	ArmTargetId 0, GrabRip<shot> = "" when that arm lets go (cleared a
	few seconds later), and CageLunge (the shot number of the latest surprise
	head shot, 0 = none yet).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)
local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

local CLEAR_AFTER = 4 -- seconds a GrabRip<shot> attribute stays (clients have read it)

export type Phase = "None" | "Windup" | "Gap"

type Arm = {
	Number: number,
	Direction: Vector3,
	ReleaseAt: number, -- server time it lets go
}

type NavCageData = {
	Ball: BasePart,
	Phase: Phase,
	Shots: number, -- arms fired over this ball's life (tests read it)
	_random: Random,
	_phaseEnd: number,
	_aim: Vector3?, -- the winding-up arm's spot on the glass
	_aimDirection: Vector3?,
	_arms: { Arm }, -- stuck (or flying) arms, not yet let go
	_toClear: { { Name: string, At: number } },
	_trove: any,
	_zones: { [Instance]: any }, -- lunge zone part -> its Zone
	_lungeAt: number, -- server time the next surprise head shot may go
	_lungeHead: BasePart?, -- the winding-up arm is going for this head
	Lunges: number, -- surprise head shots fired (tests read it)
}

local NavCage = {}
NavCage.__index = NavCage

export type NavCage = typeof(setmetatable({} :: NavCageData, NavCage))

function NavCage.new(ball: BasePart): NavCage
	local self: NavCageData = {
		Ball = ball,
		Phase = "None",
		Shots = 0,
		_random = Random.new(),
		_phaseEnd = Workspace:GetServerTimeNow() + 1,
		_aim = nil,
		_aimDirection = nil,
		_arms = {},
		_toClear = {},
		_trove = Trove.new(),
		_zones = {},
		_lungeAt = 0,
		_lungeHead = nil,
		Lunges = 0,
	}
	BallState.Set(ball, "ArmTargetId", 0)
	BallState.Set(ball, "Strike", "")
	ball:SetAttribute("CageLunge", 0)
	local object = setmetatable(self, NavCage)
	object:_nextLunge(Workspace:GetServerTimeNow())
	object:_watchZones()
	return object
end

-- Rays that only the glass stops.
local function glassParams(): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = CollectionService:GetTagged(Tags.CageWall)
	return params
end

-- A spot on the glass to hit: of CageAimTries random directions that reach
-- glass, the one furthest (in angle) from every arm already out.
function NavCage._pickSpot(self: NavCage, center: Vector3, params: RaycastParams): (Vector3?, Vector3?)
	local bestPoint, bestDirection, bestScore = nil, nil, -math.huge
	for _ = 1, math.max(1, Config.CageAimTries) do
		local direction = self._random:NextUnitVector()
		if direction.Y < Config.CageMinUp then
			direction = Vector3.new(direction.X, Config.CageMinUp + self._random:NextNumber(0, 0.3), direction.Z).Unit
		end
		local hit = Workspace:Raycast(center, direction * Config.CageRange, params)
		if hit then
			local nearest = 2 -- 1 - dot: 0 = the same way as an arm out, 2 = opposite
			for _, arm in self._arms do
				nearest = math.min(nearest, 1 - direction:Dot(arm.Direction))
			end
			if nearest > bestScore then
				bestPoint, bestDirection, bestScore = hit.Position, direction, nearest
			end
		end
	end
	return bestPoint, bestDirection
end

function NavCage._nextLunge(self: NavCage, now: number)
	self._lungeAt = now
		+ self._random:NextNumber(Config.CageLungeMin, math.max(Config.CageLungeMin, Config.CageLungeMax))
end

-- A Zone for every lunge zone part (tag pattern: parts added later or
-- streamed in count too).
function NavCage._watchZones(self: NavCage)
	local trove = self._trove
	local function added(part: Instance)
		if self._zones[part] == nil then
			self._zones[part] = Zone.new(part)
		end
	end
	local function removed(part: Instance)
		local zone = self._zones[part]
		if zone then
			self._zones[part] = nil
			zone:destroy()
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.CageLungeZone), added)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.CageLungeZone), removed)
	for _, part in CollectionService:GetTagged(Tags.CageLungeZone) do
		added(part)
	end
	trove:Add(function()
		for part in table.clone(self._zones) do
			removed(part)
		end
	end)
end

-- The nearest living head of a player in the lunge zone around this ball's box.
function NavCage._nearHead(self: NavCage, center: Vector3): BasePart?
	local best, bestDistance = nil, math.huge
	for part, zone in self._zones do
		if not (part:IsA("BasePart") and zone:findPoint(center)) then
			continue -- another box
		end
		for _, player in zone:getPlayers() do
			local character = player.Character
			local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
			local head = if character then character:FindFirstChild("Head") else nil
			if humanoid and humanoid.Health > 0 and head and head:IsA("BasePart") then
				local distance = (head.Position - center).Magnitude
				if distance < bestDistance then
					best, bestDistance = head, distance
				end
			end
		end
	end
	return best
end

-- The next arm winds up: now and then at a player's head, otherwise at a spot on the glass.
function NavCage._announce(self: NavCage, now: number, center: Vector3, params: RaycastParams): boolean
	local ball = self.Ball
	local head = if now >= self._lungeAt then self:_nearHead(center) else nil
	if head then
		self.Shots += 1
		self._lungeHead = head
		self._aim = head.Position
		self._aimDirection = (head.Position - center).Unit
		BallState.Set(ball, "StrikeLook", head.Position)
		BallState.Set(ball, "StrikeShotStart", now + Config.CageLungeWindup)
		BallState.Set(ball, "StrikeShot", self.Shots)
		self.Phase = "Windup"
		self._phaseEnd = now + Config.CageLungeWindup
		return true
	end
	local point, direction = self:_pickSpot(center, params)
	if point == nil then
		return false
	end
	self.Shots += 1
	self._aim = point
	self._aimDirection = direction
	BallState.Set(ball, "StrikeLook", point)
	BallState.Set(ball, "StrikeShotStart", now + Config.CageWindupTime)
	BallState.Set(ball, "StrikeShot", self.Shots)
	self.Phase = "Windup"
	self._phaseEnd = now + Config.CageWindupTime
	return true
end

-- A surprise head shot fires: where the head is heading, stopped by the glass in between.
function NavCage._aimAtHead(self: NavCage, head: BasePart, center: Vector3): (Vector3?, Vector3?)
	if head.Parent == nil then
		return nil, nil
	end
	local aim = head.Position
	local flight = (aim - center).Magnitude / math.max(Config.CageLungeSpeed, 1)
	aim += head.AssemblyLinearVelocity * (flight * Config.CageLungeLead)
	local offset = aim - center
	if offset.Magnitude < 1e-3 then
		return nil, nil
	end
	local hit = Workspace:Raycast(center, offset, glassParams())
	return if hit then hit.Position else aim, offset.Unit
end

-- Fires the wound-up arm at its spot; it sticks there.
function NavCage._fire(self: NavCage, now: number, center: Vector3)
	local point, direction = self._aim, self._aimDirection
	local head = self._lungeHead
	self._aim = nil
	self._aimDirection = nil
	self._lungeHead = nil
	if head then
		point, direction = self:_aimAtHead(head, center)
	end
	if point == nil or direction == nil then
		return
	end
	local speed = if head then Config.CageLungeSpeed else Config.CageShotSpeed
	local flight = (point - center).Magnitude / math.max(speed, 1)
	local ball = self.Ball
	if head then
		ball:SetAttribute("CageLunge", self.Shots) -- before the aim: clients read it with the aim
	end
	BallState.Set(ball, "StrikeShotTime", flight)
	BallState.Set(ball, "StrikeAimHit", true)
	BallState.Set(ball, "StrikeAim", point)
	BallState.Set(ball, "StrikeAimShot", self.Shots)
	local hold = if head
		then Config.CageLungeHold
		else self._random:NextNumber(Config.CageHoldMin, math.max(Config.CageHoldMin, Config.CageHoldMax))
	if head then
		self.Lunges += 1
		self:_nextLunge(now)
	end
	table.insert(self._arms, { Number = self.Shots, Direction = direction, ReleaseAt = now + flight + hold })
end

-- Arms whose time is up let go and reel in; old GrabRip attributes go.
function NavCage._release(self: NavCage, now: number)
	local ball = self.Ball
	local arms = self._arms
	local i = 1
	while i <= #arms do
		local arm = arms[i]
		if now >= arm.ReleaseAt then
			table.remove(arms, i)
			local name = "GrabRip" .. arm.Number
			BallState.Set(ball, name, "")
			table.insert(self._toClear, { Name = name, At = now + CLEAR_AFTER })
		else
			i += 1
		end
	end
	local clear = self._toClear
	while #clear > 0 and clear[1].At <= now do
		ball:SetAttribute((table.remove(clear, 1) :: { Name: string, At: number }).Name, nil)
	end
end

function NavCage.Step(self: NavCage, _feet: Vector3, center: Vector3)
	local now = Workspace:GetServerTimeNow()
	self:_release(now)
	if now < self._phaseEnd then
		return
	end
	local params = glassParams()
	if self.Phase == "Windup" then
		self:_fire(now, center)
		self.Phase = "Gap"
		self._phaseEnd = now
			+ self._random:NextNumber(Config.CageGapMin, math.max(Config.CageGapMin, Config.CageGapMax))
		return
	end
	-- None / Gap: the next arm, if there's room for one.
	if #self._arms >= Config.CageArmsMax and not (now >= self._lungeAt and self:_nearHead(center)) then
		self._phaseEnd = now + 0.1
		return
	end
	if self:_announce(now, center, params) then
		BallState.Set(self.Ball, "Strike", "Volley")
	else
		-- No glass in reach (not in the box): rest, and try again in a moment.
		if #self._arms == 0 then
			BallState.Set(self.Ball, "Strike", "")
		end
		self.Phase = "None"
		self._phaseEnd = now + 1
	end
end

function NavCage.IsEmerging(_self: NavCage): boolean
	return false
end

function NavCage.Destroy(self: NavCage)
	self._trove:Destroy()
	local ball = self.Ball
	for _, arm in self._arms do
		BallState.Set(ball, "GrabRip" .. arm.Number, nil)
	end
	for _, entry in self._toClear do
		BallState.Set(ball, entry.Name, nil)
	end
	BallState.Set(ball, "Strike", "")
end

return NavCage
