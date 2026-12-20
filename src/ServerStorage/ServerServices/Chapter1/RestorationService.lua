--!strict
--[[
	RestorationService (server, Chapter 1): the night's work.

	Every painting (Tags.Carryable, its frame part) starts under spider webs.
	A player lifts one off the wall (Simulation/Carry), throws or drops it at an
	easel (Tags.Easel), wipes the web off, and throws it back at its place. Only a
	clean painting on its own spot counts. The goal is every painting in the
	museum; nothing carries over to the next night. The crew leaves with the
	"Leave for the night" prompt in the elevator whenever it likes
	(GameFlowService: Depart -> Departing -> Results), or by itself
	AllDonePause after the last painting goes up.

	Cleaning: Client.Wipe sends short polylines of (u, v) points; the server
	checks them (is this player at that easel, how fast was it), wipes its own
	WebMask and publishes it, so nobody can clean faster than WipeSpeed. An
	easel takes one player at a time: until they step back, nobody else can
	clean or lift what stands on it. Walking StepAway studs from where you
	started, dying or hiding steps you back; the painting keeps its progress.
	Once CleanShare is gone the painting is clean: it shines on the easel for
	CleanPause (RestorationController), then goes into the hands of whoever
	cleaned it. If they stepped away it waits on the easel.

	Catching: every easel has a ZoneRoot Zone round it (Shared/EaselZone). A
	webbed painting somebody let go of is tracked as a zone item for CatchTime:
	entering an empty easel's zone, with any part of it, it lands there (and whoever threw it from EaselReach starts
	cleaning); a clean one passing within WallCatch of its own place, on the
	room's side of the wall, hangs itself back.

	State (attributes):
	  painting root     Web "Webbed" | "Clean" | "Restored", WebMask (text, see
	                    WebMask), HomeCFrame (root's place on the wall),
	                    HomeRoom, Fee, EaselId ("" = not on one), Cleaning
	  Easel part        ArtId (the CarryId on it, "" = empty)
	  HumanoidRootPart  Restoring = the EaselId this player is cleaning at ("" = none)
	  Workspace         RestoredCount, RestoreTotal, RestoreFees
	  ReplicatedStorage.RestorationRooms   one attribute per room: paintings left
	A taken-down painting has a PaintingSpot part at its place (ArtId). Clicking
	a webbed painting that stands on an easel cleans it instead of lifting it
	(RestorationController sends Clean; the Carry simulation leaves it alone).

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning, Command
	("CleanMine", "RestoreMine", "RestoreTen", "AddSavedCash",
	"ResetSavedCash"), from the "Restoration" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)
local TeleportQueueService = require(ReplicatedStorage.CustomPackages.TeleportQueue.TeleportQueueService)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.RestorationConfig)
local ArtFee = require(ReplicatedStorage.Source.Shared.ArtFee)
local WebMask = require(ReplicatedStorage.Source.Shared.WebMask)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local EaselZone = require(ReplicatedStorage.Source.Shared.EaselZone)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local Carry = require(ReplicatedStorage.Source.Simulation.Carry)

local STEP = 0.2 -- seconds between checks of who stepped away and what fell out of the world
local MAX_POINTS = 24 -- numbers in one Wipe message (12 points)
local FALL = 60 -- studs below its place on the wall: a lost painting goes back up (still webbed)

type Painting = {
	Root: BasePart,
	Canvas: BasePart,
	Id: string,
	Title: string,
	Room: string,
	Home: CFrame, -- the root's
	Offsets: { [BasePart]: CFrame }, -- every part, from the root
	Body: BasePart, -- its largest part (the canvas, or a one-piece frame): what the easels' zones track
	Drop: number, -- studs from the canvas's middle down to the frame's bottom edge
	Mask: buffer,
	Span: Vector2,
	Fee: number,
	Wipers: { [number]: boolean }, -- UserIds who cleaned some of it
	Easel: BasePart?,
	Spot: BasePart?,
	Trove: any,
}
type Session = { Easel: BasePart, Painting: Painting, From: Vector3, Budget: number, At: number }
type Loose = { UserId: number, Last: Vector3, Until: number, Zone: any? } -- Zone: the one tracking it
type Tally = { Hung: number, Cleaned: number, Fees: number }

local RestorationService = Knit.CreateService({
	Name = "RestorationService",
	Client = {
		Wipe = Knit.CreateSignal(), -- client -> server: ({ u, v, u, v, ... })
		Clean = Knit.CreateSignal(), -- client -> server: (CarryId) clean the painting on that easel
		StepBack = Knit.CreateSignal(), -- client -> server: stop cleaning
		Restored = Knit.CreateSignal(), -- (userId, title, fee, place on the wall)
		Results = Knit.CreateSignal(), -- (results table)
		LeaveNow = Knit.CreateSignal(), -- client -> server: back to the Hub from the results screen
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
		Command = Knit.CreateSignal(), -- dev: (name)
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function playing(): boolean
	return Workspace:GetAttribute("FlowState") == "Play"
end

local function rootOf(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then root else nil
end

function RestorationService:KnitInit()
	self.Tuning = table.clone(Config) :: { [string]: any }
	self._trove = Trove.new()
	self._paintings = {} :: { [string]: Painting }
	self._sessions = {} :: { [Player]: Session }
	self._easels = {} :: { [BasePart]: { Part: BasePart, Zone: any } }
	self._loose = {} :: { [Painting]: Loose } -- let go of a moment ago
	self._left = {} :: { [string]: number } -- room -> paintings not restored yet
	self._tallies = {} :: { [number]: Tally }
	self._total = 0
	self._restored = 0
	self._fees = 0
	self._startedAt = Workspace:GetServerTimeNow()
	self._finished = false
	self._homeQueue = nil :: any
	self._leavePrompt = nil :: ProximityPrompt?
	local rooms = Instance.new("Folder")
	rooms.Name = "RestorationRooms"
	rooms.Parent = ReplicatedStorage
	self._rooms = self._trove:Add(rooms)
end

function RestorationService:_tally(userId: number): Tally
	local tally = self._tallies[userId]
	if not tally then
		tally = { Hung = 0, Cleaned = 0, Fees = 0 }
		self._tallies[userId] = tally
	end
	return tally
end

function RestorationService:_publish()
	Workspace:SetAttribute("RestoredCount", self._restored)
	Workspace:SetAttribute("RestoreTotal", self._total)
	Workspace:SetAttribute("RestoreFees", self._fees)
	if self._leavePrompt then
		self._leavePrompt.Enabled = playing() and not self._finished
	end
end

---------------------------------------------------------------------------
-- Paintings
---------------------------------------------------------------------------
-- The room a point is in: the smallest AmbienceZone box holding it.
local function roomAt(position: Vector3): string
	local best, bestVolume = "Museum", math.huge
	for _, zone in CollectionService:GetTagged(Tags.AmbienceZone) do
		if zone:IsA("BasePart") then
			local p = zone.CFrame:PointToObjectSpace(position)
			local half = zone.Size / 2 + Vector3.one * 0.5
			local volume = zone.Size.X * zone.Size.Y * zone.Size.Z
			local name = zone:GetAttribute("Room")
			if
				typeof(name) == "string"
				and volume < bestVolume
				and math.abs(p.X) <= half.X
				and math.abs(p.Y) <= half.Y
				and math.abs(p.Z) <= half.Z
			then
				best, bestVolume = name, volume
			end
		end
	end
	return best
end

function RestorationService:_add(root: Instance)
	local id = root:GetAttribute("CarryId")
	local holder = root.Parent
	local canvas = holder and holder:FindFirstChild("Canvas", true)
	if not root:IsA("BasePart") or typeof(id) ~= "string" or id == "" or self._paintings[id] then
		return
	end
	if not (holder and canvas and canvas:IsA("BasePart")) then
		warn("[RestorationService] no canvas in " .. root:GetFullName())
		return
	end
	local offsets = {}
	for _, part in holder:GetDescendants() do
		if part:IsA("BasePart") and part:GetAttribute("CarryId") == id then
			offsets[part] = root.CFrame:ToObjectSpace(part.CFrame)
		end
	end
	-- A frame is four bars or one whole piece, so its bottom edge is measured.
	local body, drop = canvas, canvas.Size.Y / 2
	for part in offsets do
		local rel = canvas.CFrame:ToObjectSpace(part.CFrame)
		local half = part.Size / 2
		local reach = math.abs(rel.RightVector.Y) * half.X
			+ math.abs(rel.UpVector.Y) * half.Y
			+ math.abs(rel.LookVector.Y) * half.Z
		drop = math.max(drop, reach - rel.Position.Y)
		if part.Size.X * part.Size.Y > body.Size.X * body.Size.Y then
			body = part
		end
	end
	local size = root:GetAttribute("CarrySize")
	local title = root:GetAttribute("Title")
	local spanX, spanY = WebMask.Span(canvas.Size.X, canvas.Size.Y)
	local painting: Painting = {
		Root = root,
		Canvas = canvas,
		Id = id,
		Title = if typeof(title) == "string" and title ~= "" then title else "Untitled",
		Room = roomAt(canvas.Position + canvas.CFrame.LookVector),
		Home = root.CFrame,
		Offsets = offsets,
		Body = body,
		Drop = drop,
		Mask = WebMask.New(),
		Span = Vector2.new(spanX, spanY),
		Fee = ArtFee.For(if typeof(size) == "number" then size else 4, self.Tuning.Tiers),
		Wipers = {},
		Easel = nil,
		Spot = nil,
		Trove = self._trove:Extend(),
	}
	self._paintings[id] = painting
	self._total += 1
	self._left[painting.Room] = (self._left[painting.Room] or 0) + 1
	root:SetAttribute("Web", "Webbed")
	root:SetAttribute("HomeCFrame", painting.Home)
	root:SetAttribute("HomeRoom", painting.Room)
	root:SetAttribute("Fee", painting.Fee)
	root:SetAttribute("EaselId", "")
	-- Someone has it in their hands: it's off its easel, and its place on the wall waits for it.
	-- Let go of it: it may be on its way to an easel or back to its place.
	local lastCarrier = 0
	painting.Trove:Connect(root:GetAttributeChangedSignal("CarriedBy"), function()
		local carrier = root:GetAttribute("CarriedBy")
		if typeof(carrier) == "number" and carrier ~= 0 then
			lastCarrier = carrier
			self:_settle(painting)
			self:_leaveEasel(painting)
			self:_makeSpot(painting)
		elseif not root.Anchored then
			self:_letLoose(painting, lastCarrier)
		end
	end)
end

-- Put every part of the painting where it belongs round `rootCFrame`, fixed there.
local function fix(painting: Painting, rootCFrame: CFrame)
	for part, offset in painting.Offsets do
		part.Anchored = true
	end
	for part, offset in painting.Offsets do
		part.AssemblyLinearVelocity = Vector3.zero
		part.AssemblyAngularVelocity = Vector3.zero
		part.CFrame = rootCFrame * offset
	end
end

-- What this player has in their hands.
function RestorationService:_held(player: Player): Painting?
	local root = rootOf(player)
	local id = root and root:GetAttribute("CarryId")
	local painting = if typeof(id) == "string" then self._paintings[id] else nil
	return if painting and painting.Root:GetAttribute("CarriedBy") == player.UserId then painting else nil
end

-- Out of everyone's hands (the Carry simulation's own state, changed from outside it).
local function letGo(painting: Painting)
	for _, player in Players:GetPlayers() do
		local root = rootOf(player)
		if root and root:GetAttribute("CarryId") == painting.Id then
			root:SetAttribute("CarryId", "")
		end
	end
	painting.Root:SetAttribute("CarriedBy", 0)
end

local function giveTo(painting: Painting, player: Player): boolean
	local root = rootOf(player)
	if root == nil or (root:GetAttribute("CarryId") or "") ~= "" then
		return false
	end
	for part in painting.Offsets do
		part.Anchored = false
	end
	painting.Root:SetAttribute("Lifted", true)
	painting.Root:SetAttribute("CarriedBy", player.UserId)
	root:SetAttribute("CarryId", painting.Id)
	return true
end

---------------------------------------------------------------------------
-- The place on the wall
---------------------------------------------------------------------------
function RestorationService:_makeSpot(painting: Painting)
	if painting.Spot then
		return
	end
	local canvas = painting.Home * (painting.Offsets[painting.Canvas] or CFrame.new())
	local spot = Instance.new("Part")
	spot.Name = "PaintingSpot"
	spot.Anchored = true
	spot.CanCollide = false
	spot.CanTouch = false
	spot.CanQuery = false
	spot.CastShadow = false
	spot.Transparency = 1
	spot.Size = Vector3.new(painting.Canvas.Size.X, painting.Canvas.Size.Y, 0.1)
	spot.CFrame = canvas
	spot:SetAttribute("ArtId", painting.Id)
	painting.Trove:Add(spot)
	painting.Spot = spot
	spot.Parent = painting.Root.Parent and painting.Root.Parent.Parent or Workspace
	CollectionService:AddTag(spot, Tags.PaintingSpot)
end

local function removeSpot(painting: Painting)
	if painting.Spot then
		painting.Trove:Remove(painting.Spot)
		painting.Spot = nil
	end
end

-- Back in its place, clean: restored for good.
function RestorationService:_hang(painting: Painting, player: Player?)
	local root = painting.Root
	if root:GetAttribute("Web") == "Restored" then
		return
	end
	self:_leaveEasel(painting)
	letGo(painting)
	self:_settle(painting)
	fix(painting, painting.Home)
	root:SetAttribute("Lifted", false)
	root:SetAttribute("WebMask", nil)
	root:SetAttribute("Web", "Restored")
	-- Nobody can take it down again.
	CollectionService:RemoveTag(root, Tags.Carryable)
	for part in painting.Offsets do
		part:SetAttribute("CarryId", "")
	end
	removeSpot(painting)
	painting.Trove:Destroy()

	self._restored += 1
	self._fees += painting.Fee
	self._left[painting.Room] -= 1
	self._rooms:SetAttribute(painting.Room, self._left[painting.Room])
	if player then
		local tally = self:_tally(player.UserId)
		tally.Hung += 1
		tally.Fees += painting.Fee
	end
	for userId in painting.Wipers do
		self:_tally(userId).Cleaned += 1
	end
	self:_publish()
	self.Client.Restored:FireAll(
		if player then player.UserId else 0,
		painting.Title,
		painting.Fee,
		painting.Home.Position
	)
	if self._restored == self._total then
		self._trove:AddPromise(Promise.delay(self.Tuning.AllDonePause):andThen(function()
			Knit.GetService("GameFlowService"):Depart()
		end))
	end
end

---------------------------------------------------------------------------
-- Easels
---------------------------------------------------------------------------
function RestorationService:_addEasel(easel: Instance)
	if not easel:IsA("BasePart") or self._easels[easel] then
		return
	end
	easel:SetAttribute("ArtId", "")
	local part = Instance.new("Part")
	part.Name = "EaselZone"
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = true -- the zone's overlap checks need it
	part.Transparency = 1
	part.CFrame, part.Size = EaselZone.Box(easel, self.Tuning.EaselZoneWidth, self.Tuning.EaselZoneHeight)
	local zone = self._trove:Add(Zone.new(part))
	zone:relocate() -- out of the Workspace, so it never blocks a click on a painting
	zone:setAccuracy("Precise") -- every frame: a throw crosses the zone in a few
	-- (not trove:Connect: Trove can't read ZonePlus's connections. The zone drops them when destroyed)
	zone.itemEntered:Connect(function(body: BasePart)
		local id = body:GetAttribute("CarryId")
		local painting = if typeof(id) == "string" then self._paintings[id] else nil
		if painting then
			self:_landOn(painting, easel)
		end
	end)
	self._easels[easel] = { Part = part, Zone = zone }
end

-- The zones follow the debug window's sliders.
function RestorationService:_resizeZones()
	for easel, entry in self._easels do
		entry.Part.CFrame, entry.Part.Size =
			EaselZone.Box(easel, self.Tuning.EaselZoneWidth, self.Tuning.EaselZoneHeight)
	end
end

-- A player clicked a webbed painting standing on an easel: clean it, unless
-- somebody else is.
function RestorationService:_join(player: Player, id: unknown)
	local painting = if typeof(id) == "string" then self._paintings[id] else nil
	local easel = painting and painting.Easel
	local root = rootOf(player)
	if
		not (playing() and root and painting and easel)
		or self._sessions[player]
		or self:_held(player)
		or painting.Root:GetAttribute("Web") ~= "Webbed"
		or (root.Position - painting.Canvas.Position).Magnitude > Carry.Setting("Reach") + 4
	then
		return
	end
	self:_startCleaning(player, easel, painting)
end

-- Where a painting's canvas stands on an easel: upright, its frame's bottom
-- edge on the ledge.
local function standing(painting: Painting, easel: BasePart): CFrame
	return easel.CFrame * CFrame.new(0, painting.Drop, -0.15)
end

function RestorationService:_place(painting: Painting, easel: BasePart)
	letGo(painting)
	self:_settle(painting)
	local canvasCFrame = standing(painting, easel)
	local offset = painting.Offsets[painting.Canvas] or CFrame.new()
	fix(painting, canvasCFrame * offset:Inverse())
	painting.Easel = easel
	easel:SetAttribute("ArtId", painting.Id)
	painting.Root:SetAttribute("EaselId", easel:GetAttribute("EaselId"))
end

function RestorationService:_leaveEasel(painting: Painting)
	local easel = painting.Easel
	if easel == nil then
		return
	end
	painting.Easel = nil
	easel:SetAttribute("ArtId", "")
	painting.Root:SetAttribute("EaselId", "")
	for player, session in self._sessions do
		if session.Painting == painting then
			self:_stopCleaning(player)
		end
	end
end

---------------------------------------------------------------------------
-- Catching what's thrown
---------------------------------------------------------------------------
-- Just let go of: a webbed painting is tracked by the easels' zones (one zone
-- tracks an item for all of them), a clean one by _watchHome.
function RestorationService:_letLoose(painting: Painting, userId: number)
	self:_settle(painting)
	local zone = nil
	if painting.Root:GetAttribute("Web") == "Webbed" then
		local _, entry = next(self._easels)
		if entry then
			zone = entry.Zone
			zone:trackItem(painting.Body)
		end
	end
	self._loose[painting] = {
		UserId = userId,
		Last = painting.Canvas.Position,
		Until = time() + self.Tuning.CatchTime,
		Zone = zone,
	}
end

-- No longer in the air: picked up, landed, or CatchTime is over.
function RestorationService:_settle(painting: Painting)
	local loose = self._loose[painting]
	if loose == nil then
		return
	end
	self._loose[painting] = nil
	-- (the zone has already let go of a part that left the game)
	if loose.Zone and loose.Zone.trackedItems[painting.Body] then
		loose.Zone:untrackItem(painting.Body)
	end
end

-- A thrown painting entered an easel's zone.
function RestorationService:_landOn(painting: Painting, easel: BasePart)
	local loose = self._loose[painting]
	if
		loose == nil
		or not playing()
		or painting.Root.Anchored
		or painting.Root:GetAttribute("Web") ~= "Webbed"
		or easel:GetAttribute("ArtId") ~= ""
	then
		return
	end
	self:_place(painting, easel)
	local player = Players:GetPlayerByUserId(loose.UserId)
	local thrower = if player then rootOf(player) else nil
	if
		player
		and thrower
		and (thrower.Position - PromptLocation.Position(easel)).Magnitude <= self.Tuning.EaselReach
	then
		self:_startCleaning(player, easel, painting)
	end
end

-- How near the straight path from a to b comes to a point.
local function passes(a: Vector3, b: Vector3, point: Vector3): number
	local path = b - a
	local lengthSq = path:Dot(path)
	local t = if lengthSq > 1e-6 then math.clamp((point - a):Dot(path) / lengthSq, 0, 1) else 0
	return (a + path * t - point).Magnitude
end

-- Every physics step: clean paintings passing their own place on the wall hang
-- themselves, and whatever has been loose for CatchTime is left alone.
function RestorationService:_watchHome()
	for painting, loose in self._loose do
		local root = painting.Root
		if root.Parent == nil or root.Anchored or time() > loose.Until or not playing() then
			self:_settle(painting)
			continue
		end
		if root:GetAttribute("Web") ~= "Clean" then
			continue
		end
		local from, to = loose.Last, painting.Canvas.Position
		loose.Last = to
		local place = painting.Home * (painting.Offsets[painting.Canvas] or CFrame.new())
		-- (from the room's side: not through the wall from the room behind)
		if
			passes(from, to, place.Position)
				<= self.Tuning.WallCatch + math.max(painting.Canvas.Size.X, painting.Canvas.Size.Y) / 4
			and (from - place.Position):Dot(place.LookVector) > -0.5
		then
			self:_hang(painting, Players:GetPlayerByUserId(loose.UserId))
		end
	end
end

---------------------------------------------------------------------------
-- Cleaning
---------------------------------------------------------------------------
-- The one player cleaning this painting, if any.
function RestorationService:_cleanerOf(painting: Painting): Player?
	for player, session in self._sessions do
		if session.Painting == painting then
			return player
		end
	end
	return nil
end

function RestorationService:_startCleaning(player: Player, easel: BasePart, painting: Painting)
	local root = rootOf(player)
	if root == nil or self:_cleanerOf(painting) then
		return
	end
	local now = time()
	self._sessions[player] = { Easel = easel, Painting = painting, From = root.Position, Budget = 1, At = now }
	painting.Root:SetAttribute("Cleaning", true)
	root:SetAttribute("Restoring", easel:GetAttribute("EaselId"))
end

function RestorationService:_stopCleaning(player: Player)
	local session = self._sessions[player]
	if session == nil then
		return
	end
	self._sessions[player] = nil
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root then
		root:SetAttribute("Restoring", "")
	end
	session.Painting.Root:SetAttribute("Cleaning", false)
end

function RestorationService:_wipe(player: Player, points: unknown)
	local session = self._sessions[player]
	if session == nil or typeof(points) ~= "table" then
		return
	end
	if session.Painting.Root:GetAttribute("Web") ~= "Webbed" then
		return -- already clean, shining on the easel
	end
	local list = points :: { unknown }
	local count = #list
	if count < 2 or count > MAX_POINTS or count % 2 ~= 0 then
		return
	end
	for i = 1, count do
		local value = list[i]
		if typeof(value) ~= "number" or value ~= value then
			return
		end
		list[i] = math.clamp(value, 0, 1)
	end
	local path = list :: { number }
	local t = self.Tuning
	local now = time()
	-- How much wiping they've had time for since the last message (a little saved up for lag).
	session.Budget = math.min(session.Budget + (now - session.At) * t.WipeSpeed, t.WipeSpeed * 0.6)
	session.At = now
	local painting = session.Painting
	local spanX, spanY = painting.Span.X, painting.Span.Y
	local cleared = 0
	local ax, ay = path[1], path[2]
	if count == 2 then
		cleared = WebMask.Wipe(painting.Mask, ax, ay, ax, ay, spanX, spanY, t.BrushRadius)
	end
	for i = 3, count, 2 do
		local bx, by = path[i], path[i + 1]
		local length = Vector2.new((bx - ax) * spanX, (by - ay) * spanY).Magnitude
		if length > session.Budget then
			break
		end
		session.Budget -= length
		cleared += WebMask.Wipe(painting.Mask, ax, ay, bx, by, spanX, spanY, t.BrushRadius)
		ax, ay = bx, by
	end
	if cleared == 0 then
		return
	end
	painting.Wipers[player.UserId] = true
	if WebMask.Share(painting.Mask) >= t.CleanShare then
		self:_finishCleaning(painting)
	else
		painting.Root:SetAttribute("WebMask", WebMask.Encode(painting.Mask))
	end
end

-- The last wisps fall away; CleanPause later it leaves the easel.
function RestorationService:_finishCleaning(painting: Painting)
	painting.Root:SetAttribute("Web", "Clean")
	painting.Root:SetAttribute("WebMask", nil)
	painting.Trove:AddPromise(Promise.delay(self.Tuning.CleanPause):andThen(function()
		self:_handOver(painting)
	end))
end

-- Into the hands of whoever cleaned it, if they're still at the easel.
function RestorationService:_handOver(painting: Painting)
	local player = self:_cleanerOf(painting)
	if player == nil then
		return -- it waits on the easel: click to lift it
	end
	self:_stopCleaning(player)
	if painting.Easel then
		giveTo(painting, player)
	end
end

---------------------------------------------------------------------------
-- Every STEP
---------------------------------------------------------------------------
function RestorationService:_step()
	for player, session in self._sessions do
		local root = rootOf(player)
		local hiding = root and root:GetAttribute("HideSpotId")
		if
			root == nil
			or (typeof(hiding) == "string" and hiding ~= "")
			or (root.Position - session.From).Magnitude > self.Tuning.StepAway
		then
			self:_stopCleaning(player)
		end
	end
	for _, painting in self._paintings do
		local root = painting.Root
		-- Fell out of the world: back on the wall, as it was.
		if painting.Spot and not root.Anchored and root.Position.Y < painting.Home.Y - FALL then
			letGo(painting)
			fix(painting, painting.Home)
			root:SetAttribute("Lifted", false)
			removeSpot(painting)
		end
	end
end

---------------------------------------------------------------------------
-- The end of the night
---------------------------------------------------------------------------
-- The "Leave for the night" prompt at the back of the elevator's cab.
function RestorationService:_addElevator(cab: Instance)
	if not cab:IsA("BasePart") or self._leavePrompt then
		return
	end
	local location = Instance.new("Part")
	location.Name = PromptLocation.Name
	location.Anchored = true
	location.CanCollide = false
	location.CanTouch = false
	location.CanQuery = false
	location.Transparency = 1
	location.Size = Vector3.one * 0.5
	-- At the cab's far end from the doors: the side away from the museum's middle.
	local outward = cab.Position * Vector3.new(1, 0, 1)
	outward = if math.abs(outward.X) > math.abs(outward.Z)
		then Vector3.new(math.sign(outward.X), 0, 0)
		else Vector3.new(0, 0, math.sign(outward.Z))
	local depth = math.abs(cab.CFrame:VectorToObjectSpace(outward):Dot(cab.Size))
	location.CFrame = CFrame.new(cab.Position + outward * (depth / 2 - 1.5) - Vector3.new(0, cab.Size.Y / 2 - 4, 0))
	location.Parent = cab.Parent
	self._trove:Add(location)
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "LeavePrompt"
	prompt.ActionText = "Leave for the night"
	prompt.ObjectText = "Elevator"
	prompt.HoldDuration = 2
	prompt.MaxActivationDistance = 7
	prompt.RequiresLineOfSight = false
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Parent = location
	self._leavePrompt = prompt
	self._trove:Connect(prompt.Triggered, function(player: Player)
		local root = rootOf(player)
		if root and playing() and not self._finished and (root.Position - location.Position).Magnitude < 12 then
			Knit.GetService("GameFlowService"):Depart()
		end
	end)
	self:_publish()
end

-- GameFlowService calls this as Results starts: pay everyone and send the results.
function RestorationService:OnResults()
	if self._finished then
		return
	end
	self._finished = true
	self:_publish()
	for player in self._sessions do
		self:_stopCleaning(player)
	end
	local players = Players:GetPlayers()
	local cut = math.floor(self._fees / math.max(#players, 1))
	local data = Knit.GetService("DataService")
	local rows = {}
	for _, player in players do
		data:AddCash(player, cut)
		local newBest = data:RecordNight(player, self._restored)
		local tally = self:_tally(player.UserId)
		table.insert(rows, {
			UserId = player.UserId,
			Name = player.DisplayName,
			Hung = tally.Hung,
			Cleaned = tally.Cleaned,
			Cut = cut,
			NewBest = newBest,
		})
	end
	table.sort(rows, function(a, b)
		return a.Hung + a.Cleaned > b.Hung + b.Cleaned
	end)
	self.Client.Results:FireAll({
		Restored = self._restored,
		Total = self._total,
		Fees = self._fees,
		Seconds = math.floor(Workspace:GetServerTimeNow() - self._startedAt),
		Players = rows,
	})
end

-- The queue that takes the crew home (made on first use).
function RestorationService:_queue(hubId: number): any
	if self._homeQueue then
		return self._homeQueue
	end
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ From = Places.Current() })
	self._trove:Add(options)
	self._homeQueue = self._trove:Add(
		TeleportQueueService.new({
			PlaceId = hubId,
			Id = "CrewHome",
			MaxPlayers = 50,
			TeleportOptions = options,
		}),
		"Destroy"
	)
	return self._homeQueue
end

-- Everyone (or one player) back to the Hub, together.
function RestorationService:SendHome(players: { Player })
	local hub = Places.Get(Places.Hub)
	if #players == 0 or hub == nil then
		return
	end
	if RunService:IsStudio() then
		print(
			string.format(
				"[RestorationService] would teleport %d player(s) to the Hub (%d); skipped in Studio",
				#players,
				hub.Id
			)
		)
		return
	end
	local queue = self:_queue(hub.Id)
	for _, player in players do
		queue:Add(player)
	end
	-- Flush yields (ReserveServer + teleport), so it runs in a Promise.
	self._trove:AddPromise(Promise.new(function(resolve)
		resolve(queue:Flush())
	end):andThen(function(result: string, detail: any)
		if result ~= TeleportQueueService.FlushResult.Success then
			warn("[RestorationService] teleport to the Hub failed: " .. tostring(result) .. " " .. tostring(detail))
		end
	end))
end

---------------------------------------------------------------------------
-- Dev
---------------------------------------------------------------------------
function RestorationService:Command(player: Player, name: string)
	local session = self._sessions[player]
	local mine = if session then session.Painting else self:_held(player)
	if name == "CleanMine" and mine and mine.Root:GetAttribute("Web") == "Webbed" then
		self:_finishCleaning(mine)
	elseif name == "RestoreMine" and mine then
		self:_hang(mine, player)
	elseif name == "RestoreTen" then
		local count = 0
		for _, painting in self._paintings do
			if count < 10 and painting.Root:GetAttribute("Web") == "Webbed" then
				count += 1
				self:_hang(painting, player)
			end
		end
	elseif name == "AddSavedCash" then
		Knit.GetService("DataService"):AddCash(player, 1000)
	elseif name == "ResetSavedCash" then
		local data = Knit.GetService("DataService")
		local saved = data:Get(player)
		if saved then
			data:AddCash(player, -saved.Cash)
		end
	end
end

function RestorationService:KnitStart()
	local trove = self._trove
	self:_publish()

	-- Places on the wall are remembered as they stand, so only once the level is built.
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		for _, root in CollectionService:GetTagged(Tags.Carryable) do
			self:_add(root)
		end
		for room, left in self._left do
			self._rooms:SetAttribute(room, left)
		end
		for _, easel in CollectionService:GetTagged(Tags.Easel) do
			self:_addEasel(easel)
		end
		for _, cab in CollectionService:GetTagged(Tags.Elevator) do
			self:_addElevator(cab)
		end
		self:_publish()
		print(string.format("[RestorationService] %d webbed paintings", self._total))

		local timer = trove:Add(Timer.new(STEP))
		trove:Connect(timer.Tick, function()
			self:_step()
		end)
		timer:StartNow()
		trove:Connect(RunService.PostSimulation, function()
			self:_watchHome()
		end)
	end))

	trove:Connect(Workspace:GetAttributeChangedSignal("FlowState"), function()
		if playing() and not self._finished then
			self._startedAt = Workspace:GetServerTimeNow()
		end
		self:_publish()
	end)
	trove:Connect(Players.PlayerRemoving, function(player)
		self:_stopCleaning(player)
	end)

	trove:Connect(self.Client.Wipe, function(player: Player, points: unknown)
		self:_wipe(player, points)
	end)
	trove:Connect(self.Client.Clean, function(player: Player, id: unknown)
		self:_join(player, id)
	end)
	trove:Connect(self.Client.StepBack, function(player: Player)
		self:_stopCleaning(player)
	end)
	trove:Connect(self.Client.LeaveNow, function(player: Player)
		if Workspace:GetAttribute("FlowState") == "Results" then
			self:SendHome({ player })
		end
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if canTune(player) and typeof(name) == "string" then
			self:Command(player, name)
		end
	end)
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or typeof((Config :: any)[key]) ~= "number" then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 1e4 then
			return
		end
		self.Tuning[key] = value
		if key == "EaselZoneWidth" or key == "EaselZoneHeight" then
			self:_resizeZones()
		end
	end)
end

return RestorationService
