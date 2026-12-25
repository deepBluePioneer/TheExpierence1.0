--!strict
--[[
	NavGrapple (server): the proving-grounds ball's grab attack
	(NavCrawlerConfig Behavior = "Grapple"). The ball stays where it is; a
	player in sight within GrabRange is attacked, one arm per hand, foot, chest and head (GrabLimbs):

	  Telegraph  the limbs facing them rear back (GrabTelegraphTime)
	  Windup     one arm coils and shivers (GrabWindupTime); announced now so
	             clients pick the limb that fires
	  Fire       it flies at one of their free parts, aimed
	             where that part is heading (GrabLead). A wall in the way stops
	             it (it sticks to the wall: a miss). When it arrives, the part
	             within GrabCatchRadius of the tip is caught: an AlignPosition
	             pins it where it is (GrabStickForce x the character's weight),
	             and the client keeps the tip on it. Not there: it goes limp.
	  Gap        a short pause (GrabIntervalMin..Max), then the next arm,
	             until every part has had one
	  Hold       caught parts stay stuck GrabHoldTime after the last catch
	             (GrabMissHold if nothing was caught)
	  Rip        one arm after another (GrabRipGapMin..Max apart; hands and
	             feet first, then the chest, the head last) tears its part off
	             the character (the part is destroyed: losing the head or chest
	             kills them) and reels in wearing it; arms stuck on walls just
	             reel in, in turn. A copy of each part (with the accessories
	             welded to it as "Attached" children, Offset attribute) goes into the ball's
	             collection, ReplicatedStorage.LiveMonster.Captured.<CapturedId>
	             (ball attribute), for as long as the ball lives: every client
	             wears every part in it on the ball's limbs, so players who
	             join later (or see the ball stream back in) see them too.
	             Then it cools down (GrabCooldown).
	The target leaving, dying or losing their character before the rip ends
	it early (everything lets go at once).

	Published the way CrawlerStrike does, so the client's strike limbs draw
	it: Strike ("Telegraph" | "Volley" | ""), StrikeLook (where the player
	is), StrikeShot (shot number, at wind-up), StrikeShotStart (server time it
	fires), StrikeAim / StrikeAimShot / StrikeAimHit / StrikeShotTime (when it
	fires). Added for the grab: ArmTargetId (the player's UserId, 0 = none),
	GrabHit<shot> (when shot <shot> arrives: the name of the part it caught,
	or "" for a miss), GrabCaught (how many parts are stuck now),
	GrabRip<shot> (set when that arm reels in: the name of the copy in the
	collection it tore off, or "" for an arm that only lets go),
	CapturedId (the collection folder's name). Each copy carries PartName
	(what it was), Order (1, 2, ... in the order taken), At (server time) and
	Victim (one per attack and player: their parts become one limb).
]]

local CollectionService = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local Tags = require(ReplicatedStorage.Source.Tags)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)

export type Phase = "None" | "Telegraph" | "Windup" | "Gap" | "Hold" | "Rip"

-- Children a torn-off copy keeps (its looks); everything else (joints, our
-- constraints, attachments, scripts) is stripped.
local KEEP_IN_COPY = { SpecialMesh = true, Decal = true, SurfaceAppearance = true, Texture = true }
-- Rip order: anything not listed first (hands, feet), then these, in order.
local RIP_LAST = { UpperTorso = 1, Torso = 1, Head = 2 }

type Shot = {
	Number: number,
	Part: BasePart,
	To: Vector3,
	ArriveAt: number,
	Blocked: boolean,
}

type NavGrappleData = {
	Ball: BasePart,
	Phase: Phase,
	Catches: number, -- parts caught over this ball's life (tests read it)
	_trove: any,
	_stick: any, -- the stuck parts' constraints (cleared on letting go)
	_random: Random,
	_phaseEnd: number,
	_readyAt: number,
	_target: Player?,
	_queue: { BasePart }, -- parts still to fire at, in order
	_aimed: BasePart?, -- the part the winding-up arm will fire at
	_shots: { Shot }, -- in flight
	_shotCount: number,
	_published: { string }, -- GrabHit<n> attributes to clear
	_caught: { [BasePart]: boolean },
	_caughtCount: number,
	_lastCatch: number,
	_lastArrive: number,
	_stuck: { { Number: number, Part: BasePart? } }, -- arms holding on (a part, or nil: a wall)
	_rips: { { Number: number, Part: BasePart?, At: number } }, -- Rip: still to go, in order
	_captured: number, -- copies made (names them)
	_volley: number, -- attacks begun (with the target's UserId, which victim a copy came from)
	_collection: Instance, -- this ball's torn-off parts, for the clients
}

-- ReplicatedStorage.LiveMonster.Captured, where every ball's collection lives
-- (outside Workspace, so the copies aren't drawn where they were taken).
local function capturedRoot(): Instance
	local live = ReplicatedStorage:FindFirstChild("LiveMonster")
	if live == nil then
		local folder = Instance.new("Folder")
		folder.Name = "LiveMonster"
		folder.Parent = ReplicatedStorage
		live = folder
	end
	local captured = (live :: Instance):FindFirstChild("Captured")
	if captured == nil then
		local folder = Instance.new("Folder")
		folder.Name = "Captured"
		folder.Parent = live
		captured = folder
	end
	return captured :: Instance
end

local NavGrapple = {}
NavGrapple.__index = NavGrapple

export type NavGrapple = typeof(setmetatable({} :: NavGrappleData, NavGrapple))

function NavGrapple.new(ball: BasePart): NavGrapple
	local trove = Trove.new()
	local self: NavGrappleData = {
		Ball = ball,
		Phase = "None",
		Catches = 0,
		_trove = trove,
		_stick = trove:Extend(),
		_random = Random.new(),
		_phaseEnd = 0,
		_readyAt = Workspace:GetServerTimeNow() + 1,
		_target = nil,
		_queue = {},
		_aimed = nil,
		_shots = {},
		_shotCount = 0,
		_published = {},
		_caught = {},
		_caughtCount = 0,
		_lastCatch = 0,
		_lastArrive = 0,
		_stuck = {},
		_rips = {},
		_captured = 0,
		_volley = 0,
		_collection = nil :: any,
	}
	local collection = trove:Add(Instance.new("Folder"))
	collection.Name = HttpService:GenerateGUID(false)
	collection.Parent = capturedRoot()
	self._collection = collection
	BallState.Set(ball, "CapturedId", collection.Name)
	BallState.Set(ball, "Strike", "")
	BallState.Set(ball, "ArmTargetId", 0)
	BallState.Set(ball, "GrabCaught", 0)
	return setmetatable(self, NavGrapple)
end

-- Rays that only walls and floors stop: not the ball, characters or climb routes.
function NavGrapple._rayParams(self: NavGrapple): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = { self.Ball }
	for _, route in CollectionService:GetTagged(Tags.ClimbRoute) do
		table.insert(ignore, route)
	end
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	return params
end

local function aliveRoot(player: Player): (BasePart?, Humanoid?)
	local character = player.Character
	if character == nil then
		return nil, nil
	end
	local root = character:FindFirstChild("HumanoidRootPart")
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
		return root, humanoid
	end
	return nil, nil
end

-- The nearest living player within GrabRange with nothing solid in between.
function NavGrapple._pickTarget(self: NavGrapple, center: Vector3, params: RaycastParams): Player?
	local best, bestDistance = nil, Config.GrabRange
	for _, player in Players:GetPlayers() do
		local root = aliveRoot(player)
		if root then
			local offset = root.Position - center
			local distance = offset.Magnitude
			if distance <= bestDistance and Workspace:Raycast(center, offset, params) == nil then
				best, bestDistance = player, distance
			end
		end
	end
	return best
end

-- The target's hands and feet (R15, else R6), shuffled.
function NavGrapple._limbsOf(self: NavGrapple, player: Player): { BasePart }
	local character = player.Character
	local parts: { BasePart } = {}
	if character == nil then
		return parts
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local names = if humanoid and humanoid.RigType == Enum.HumanoidRigType.R6
		then Config.GrabLimbsR6
		else Config.GrabLimbs
	for _, name in names do
		local part = character:FindFirstChild(name)
		if part and part:IsA("BasePart") then
			table.insert(parts, part)
		end
	end
	for i = #parts, 2, -1 do
		local j = self._random:NextInteger(1, i)
		parts[i], parts[j] = parts[j], parts[i]
	end
	return parts
end

function NavGrapple._setPhase(self: NavGrapple, phase: Phase, ends: number)
	self.Phase = phase
	self._phaseEnd = ends
end

-- Lets go of everything, reels in and cools down.
function NavGrapple._stop(self: NavGrapple, now: number)
	local ball = self.Ball
	self._stick:Clean()
	table.clear(self._caught)
	table.clear(self._shots)
	table.clear(self._queue)
	table.clear(self._stuck)
	table.clear(self._rips)
	self._caughtCount = 0
	self._aimed = nil
	self._target = nil
	for _, name in self._published do
		BallState.Set(ball, name, nil)
	end
	table.clear(self._published)
	BallState.Set(ball, "GrabCaught", 0)
	BallState.Set(ball, "ArmTargetId", 0)
	BallState.Set(ball, "Strike", "")
	self:_setPhase("None", 0)
	self._readyAt = now + Config.GrabCooldown
end

-- The next arm winds up, aimed at the next free hand / foot.
function NavGrapple._announce(self: NavGrapple, now: number): boolean
	local part: BasePart? = nil
	while #self._queue > 0 do
		local nextPart = table.remove(self._queue, 1) :: BasePart
		if nextPart.Parent ~= nil and not self._caught[nextPart] then
			part = nextPart
			break
		end
	end
	if part == nil then
		return false
	end
	local ball = self.Ball
	self._aimed = part
	self._shotCount += 1
	BallState.Set(ball, "StrikeLook", part.Position)
	BallState.Set(ball, "StrikeShotStart", now + Config.GrabWindupTime)
	BallState.Set(ball, "StrikeShot", self._shotCount)
	self:_setPhase("Windup", now + Config.GrabWindupTime)
	return true
end

-- Fires the arm that wound up at where its part is heading.
function NavGrapple._fire(self: NavGrapple, now: number, center: Vector3, params: RaycastParams)
	local part = self._aimed
	self._aimed = nil
	if part == nil or part.Parent == nil then
		return
	end
	local aim = part.Position
	local flight = (aim - center).Magnitude / math.max(Config.GrabShotSpeed, 1)
	local velocity = part.AssemblyLinearVelocity
	local lead = velocity * (flight * Config.GrabLead)
	if lead.Magnitude > Config.GrabMaxLead then
		lead = lead.Unit * Config.GrabMaxLead
	end
	aim += lead
	local offset = aim - center
	if offset.Magnitude < 1e-3 then
		return
	end
	local hit = Workspace:Raycast(center, offset, params)
	local stop = if hit then hit.Position else aim
	flight = (stop - center).Magnitude / math.max(Config.GrabShotSpeed, 1)
	local ball = self.Ball
	BallState.Set(ball, "StrikeShotTime", flight)
	BallState.Set(ball, "StrikeAimHit", true) -- the tip holds where it lands until the server says caught / missed
	BallState.Set(ball, "StrikeAim", stop)
	BallState.Set(ball, "StrikeAimShot", self._shotCount)
	self._lastArrive = math.max(self._lastArrive, now + flight)
	table.insert(self._shots, {
		Number = self._shotCount,
		Part = part,
		To = stop,
		ArriveAt = now + flight,
		Blocked = hit ~= nil,
	})
end

-- Pins `part` where it is.
function NavGrapple._pin(self: NavGrapple, part: BasePart)
	local root = (part.Parent :: Instance):FindFirstChild("HumanoidRootPart")
	local mass = if root and root:IsA("BasePart") then root.AssemblyMass else part.AssemblyMass
	local attachment = self._stick:Add(Instance.new("Attachment"))
	attachment.Name = "GrabStick"
	attachment.Parent = part
	local align = self._stick:Add(Instance.new("AlignPosition"))
	align.Name = "GrabStick"
	align.Mode = Enum.PositionAlignmentMode.OneAttachment
	align.Attachment0 = attachment
	align.Position = part.Position
	align.MaxForce = mass * Workspace.Gravity * Config.GrabStickForce
	align.Responsiveness = Config.GrabStickResponsiveness
	align.Parent = part
	self._caught[part] = true
	self._caughtCount += 1
	self.Catches += 1
end

-- Arms that have arrived: caught, or missed.
function NavGrapple._resolve(self: NavGrapple, now: number)
	local shots = self._shots
	local i = 1
	while i <= #shots do
		local shot = shots[i]
		if now < shot.ArriveAt then
			i += 1
			continue
		end
		table.remove(shots, i)
		local part = shot.Part
		local caught = not shot.Blocked
			and part.Parent ~= nil
			and not self._caught[part]
			and (part.Position - shot.To).Magnitude <= Config.GrabCatchRadius
		if caught then
			self:_pin(part)
			self._lastCatch = now
			table.insert(self._stuck, { Number = shot.Number, Part = part })
		elseif shot.Blocked then
			table.insert(self._stuck, { Number = shot.Number, Part = nil })
		end
		local name = "GrabHit" .. shot.Number
		table.insert(self._published, name)
		BallState.Set(self.Ball, name, if caught then part.Name elseif shot.Blocked then "#wall" else "")
		BallState.Set(self.Ball, "GrabCaught", self._caughtCount)
	end
end

-- Whether `handle` (an accessory's) belongs on `part`: welded to it, or (the
-- weld broke: the player died when another part came off) its attachment
-- has a match on the part (HairAttachment on the Head...).
local function attachedTo(handle: BasePart, part: BasePart): boolean
	for _, child in handle:GetChildren() do
		if child:IsA("Weld") or child:IsA("WeldConstraint") or child:IsA("Motor6D") or child:IsA("RigidConstraint") then
			local j = child :: any
			local a = if child:IsA("RigidConstraint")
				then (if j.Attachment1 then j.Attachment1.Parent else nil)
				else j.Part1
			local b = if child:IsA("RigidConstraint")
				then (if j.Attachment0 then j.Attachment0.Parent else nil)
				else j.Part0
			if a == part or b == part then
				return true
			end
		elseif child:IsA("Attachment") then
			local match = part:FindFirstChild(child.Name)
			if match and match:IsA("Attachment") then
				return true
			end
		end
	end
	return false
end

-- Tears `part` off its character (with its accessories): a copy for the
-- clients, the part itself destroyed.
function NavGrapple._tearOff(self: NavGrapple, part: BasePart): string
	self._captured += 1
	local copy = part:Clone()
	for _, child in copy:GetChildren() do
		if not KEEP_IN_COPY[child.ClassName] then
			child:Destroy()
		end
	end
	-- Everything attached to it comes too: each accessory welded to it (hats
	-- and hair on a head...) as an "Attached" child part, Offset = where it sits
	-- relative to the part. The accessories themselves are torn off with it.
	local character = part.Parent
	if character then
		for _, accessory in character:GetChildren() do
			if not accessory:IsA("Accessory") then
				continue
			end
			local handle = accessory:FindFirstChild("Handle")
			if not (handle and handle:IsA("BasePart")) or not attachedTo(handle, part) then
				continue
			end
			local extra = handle:Clone()
			for _, child in extra:GetChildren() do
				if not KEEP_IN_COPY[child.ClassName] then
					child:Destroy()
				end
			end
			extra.Name = "Attached"
			extra:SetAttribute("Offset", part.CFrame:ToObjectSpace(handle.CFrame))
			extra.Anchored = true
			extra.CanCollide = false
			extra.CanQuery = false
			extra.CanTouch = false
			extra.Parent = copy
			accessory:Destroy()
		end
	end
	copy.Name = "Captured" .. self._captured
	copy:SetAttribute("PartName", part.Name)
	copy:SetAttribute("Order", self._captured)
	-- One victim per attack: their parts make one limb on the ball (head on the end).
	local target = self._target
	copy:SetAttribute("Victim", self._volley .. ":" .. (if target then target.UserId else 0))
	copy:SetAttribute("At", Workspace:GetServerTimeNow())
	copy.Anchored = true
	copy.CanCollide = false
	copy.CanQuery = false
	copy.CanTouch = false
	copy.Parent = self._collection
	self._caught[part] = nil
	self._caughtCount = math.max(0, self._caughtCount - 1)
	part:Destroy() -- its joint and our pin go with it
	return copy.Name
end

-- Hold is over: every arm holding on takes its turn to rip and reel in.
function NavGrapple._beginRip(self: NavGrapple, now: number)
	local order = table.clone(self._stuck)
	for i = #order, 2, -1 do
		local j = self._random:NextInteger(1, i)
		order[i], order[j] = order[j], order[i]
	end
	local function rank(entry: { Number: number, Part: BasePart? }): number
		return if entry.Part then RIP_LAST[entry.Part.Name] or 0 else 0
	end
	-- Stable by rank (table.sort isn't): hands / feet / walls in their shuffled order first.
	local sorted = {}
	for level = 0, 2 do
		for _, entry in order do
			if rank(entry) == level then
				table.insert(sorted, entry)
			end
		end
	end
	local at = now
	table.clear(self._rips)
	for _, entry in sorted do
		table.insert(self._rips, { Number = entry.Number, Part = entry.Part, At = at })
		at += self._random:NextNumber(Config.GrabRipGapMin, math.max(Config.GrabRipGapMin, Config.GrabRipGapMax))
	end
	self:_setPhase("Rip", at + Config.GrabRipTail)
end

-- Rips whatever is due.
function NavGrapple._stepRip(self: NavGrapple, now: number)
	local rips = self._rips
	while #rips > 0 and rips[1].At <= now do
		local entry = table.remove(rips, 1) :: { Number: number, Part: BasePart?, At: number }
		local part = entry.Part
		local name = ""
		if part and part.Parent ~= nil then
			name = self:_tearOff(part)
		end
		local attribute = "GrabRip" .. entry.Number
		table.insert(self._published, attribute)
		BallState.Set(self.Ball, attribute, name)
		BallState.Set(self.Ball, "GrabCaught", self._caughtCount)
	end
end

function NavGrapple.Step(self: NavGrapple, _feet: Vector3, center: Vector3)
	local now = Workspace:GetServerTimeNow()
	local params = self:_rayParams()

	if self.Phase == "None" then
		if now < self._readyAt then
			return
		end
		local target = self:_pickTarget(center, params)
		if target == nil then
			return
		end
		local root = aliveRoot(target) :: BasePart
		self._target = target
		self._volley += 1
		self._queue = self:_limbsOf(target)
		self._shotCount = 0
		self._lastCatch = 0
		self._lastArrive = 0
		local ball = self.Ball
		BallState.Set(ball, "ArmTargetId", target.UserId)
		BallState.Set(ball, "StrikeLook", root.Position)
		BallState.Set(ball, "StrikeShot", 0)
		BallState.Set(ball, "StrikeAimShot", 0) -- so the last attack's aim can't be taken for this one's
		BallState.Set(ball, "Strike", "Telegraph")
		self:_setPhase("Telegraph", now + Config.GrabTelegraphTime)
		return
	end

	if self.Phase == "Rip" then
		-- Runs to the end even if tearing off the head killed them.
		self:_stepRip(now)
		if now >= self._phaseEnd and #self._rips == 0 then
			self:_stop(now)
		end
		return
	end

	local target = self._target
	if target == nil or target.Parent == nil or aliveRoot(target) == nil then
		self:_stop(now)
		return
	end

	self:_resolve(now)
	if now < self._phaseEnd then
		return
	end

	if self.Phase == "Telegraph" then
		BallState.Set(self.Ball, "Strike", "Volley")
		if not self:_announce(now) then
			self:_stop(now)
		end
	elseif self.Phase == "Windup" then
		self:_fire(now, center, params)
		local gap =
			self._random:NextNumber(Config.GrabIntervalMin, math.max(Config.GrabIntervalMin, Config.GrabIntervalMax))
		self:_setPhase("Gap", now + gap)
	elseif self.Phase == "Gap" then
		if not self:_announce(now) then
			self:_setPhase("Hold", now) -- every target part has had an arm
		end
	elseif self.Phase == "Hold" then
		if #self._shots > 0 then
			return -- still flying
		end
		local ends = if self._caughtCount > 0
			then self._lastCatch + Config.GrabHoldTime
			else self._lastArrive + Config.GrabMissHold
		if now >= ends then
			if #self._stuck > 0 then
				self:_beginRip(now)
			else
				self:_stop(now)
			end
		end
	end
end

function NavGrapple.IsEmerging(_self: NavGrapple): boolean
	return false
end

function NavGrapple.Destroy(self: NavGrapple)
	self._trove:Destroy()
	local ball = self.Ball
	for _, name in self._published do
		BallState.Set(ball, name, nil)
	end
end

return NavGrapple
