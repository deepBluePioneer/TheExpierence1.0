--!strict
--[[
	DoorService (server)

	Button-operated doors. Wall buttons (Tags.DoorButton) get a ProximityPrompt;
	pressing one toggles every door (Tags.Door) with the same DoorId attribute.
	Doors stay open until a button is pressed again.

	This service owns door STATE (attributes DoorOpen / DoorChangedAt); the
	Simulation's Doors group moves the panels from it, predicted on clients.

	Safety:
	  - prompt range, side of the door (DoorSide) and a per-button cooldown are
	    checked on the server
	  - a door won't close on a player or the tentacle ball: if the doorway is
	    occupied it refuses, and a closing door that becomes blocked reopens
	  - Locked doors ignore their buttons

	Locked doors with a KeyId: a press fires LockedPressed(player, doorId, keyId,
	button position) (KeyService decides, and calls UnlockKey), except on a button with Bolt = true,
	on the far side of the door, which unlocks it without the key.

	The doorway marker in each opening (Tags.Doorway) gets DoorClosed = true
	while the door blocks it, so the tentacle ball doesn't try to go through.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning and SetAll, used
	by the "Doors" section of the debug window.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Signal = require(ReplicatedStorage.Packages.Signal)

local Tags = require(ReplicatedStorage.Source.Tags)
local DoorConfig = require(ReplicatedStorage.Source.Shared.DoorConfig)
local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local Doors = require(ReplicatedStorage.Source.Simulation.Doors)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local DoorSide = require(ReplicatedStorage.Source.Shared.DoorSide)

local MARKER_SEARCH_RADIUS = 3
local WATCH_INTERVAL = 1 / 30 -- seconds between door safety checks

local TUNABLE = table.freeze({
	OpenTime = true,
	LiftClearance = true,
	PromptHoldDuration = true,
	MaxActivationDistance = true,
	ButtonCooldown = true,
	BlockPadding = true,
	BlockLookAhead = true,
	TrappedDepth = true,
})

type DoorRecord = { Part: BasePart, Marker: BasePart? }
type ButtonRecord = { Part: BasePart, Prompt: ProximityPrompt, ReadyAt: number, Trove: any }

local DoorService = Knit.CreateService({
	Name = "DoorService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		SetAll = Knit.CreateSignal(), -- (open: boolean), dev only
	},
})

function DoorService:KnitInit()
	self.Tuning = table.clone(DoorConfig)
	self._trove = Trove.new()
	self.LockedPressed = self._trove:Add(Signal.new()) -- (player, doorId, keyId, the button's position)
	self._doors = {} :: { [BasePart]: DoorRecord }
	self._buttons = {} :: { [BasePart]: ButtonRecord }
	self._overlap = OverlapParams.new()
	self._overlap.FilterType = Enum.RaycastFilterType.Include
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function doorId(instance: Instance): string?
	local id = instance:GetAttribute("DoorId")
	return if typeof(id) == "string" and id ~= "" then id else nil
end

function DoorService:_doorsWithId(id: string): { BasePart }
	local list = {}
	for part in self._doors do
		if doorId(part) == id then
			table.insert(list, part)
		end
	end
	return list
end

---------------------------------------------------------------------------
-- Doors
---------------------------------------------------------------------------
local function nearestMarker(position: Vector3): BasePart?
	local best, bestDistance = nil, MARKER_SEARCH_RADIUS
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		if marker:IsA("BasePart") then
			local distance = (marker.Position - position).Magnitude
			if distance < bestDistance then
				best, bestDistance = marker, distance
			end
		end
	end
	return best
end

function DoorService:_applyDoorDefaults(part: BasePart)
	local t = self.Tuning
	if typeof(part:GetAttribute("DoorClosedCFrame")) ~= "CFrame" then
		part:SetAttribute("DoorClosedCFrame", part.CFrame) -- placed closed in the level
	end
	if part:GetAttribute("DoorOpen") == nil then
		part:SetAttribute("DoorOpen", false)
	end
	if part:GetAttribute("DoorChangedAt") == nil then
		part:SetAttribute("DoorChangedAt", -1e6) -- long ago: fully at rest
	end
	if part:GetAttribute("DoorOpenTimeOverride") == nil then
		part:SetAttribute("DoorOpenTime", t.OpenTime)
	end
	if part:GetAttribute("DoorTravelOverride") == nil then
		local travel = if part:GetAttribute("Style") == "Lift" then part.Size.Y - t.LiftClearance else part.Size.X
		part:SetAttribute("DoorTravel", travel)
	end
end

function DoorService:_onDoorAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._doors[instance] then
		return
	end
	self:_applyDoorDefaults(instance)
	local closed = instance:GetAttribute("DoorClosedCFrame") :: CFrame
	self._doors[instance] = { Part = instance, Marker = nearestMarker(closed.Position) }
end

-- Is anyone (player or tentacle ball) standing in this door's closed volume?
-- How deep a tentacle ball's body reaches into a box (0 = just touching or
-- apart). `lead` also tests where it will be that many seconds from now.
local function ballDepth(cframe: CFrame, size: Vector3, padding: number, lead: number): number
	local half = size / 2 + Vector3.one * padding
	local deepest = 0
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if not ball:IsA("BasePart") then
			continue
		end
		local radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2
		local points = { ball.Position }
		if lead > 0 then
			table.insert(points, ball.Position + ball.AssemblyLinearVelocity * lead)
		end
		for _, point in points do
			local p = cframe:PointToObjectSpace(point)
			local nearest = Vector3.new(
				math.clamp(p.X, -half.X, half.X),
				math.clamp(p.Y, -half.Y, half.Y),
				math.clamp(p.Z, -half.Z, half.Z)
			)
			deepest = math.max(deepest, radius - (p - nearest).Magnitude)
		end
	end
	return deepest
end

-- Something in the way of a closing door: a character in the doorway, or a
-- tentacle ball in (or about to roll into) the doorway or the panel's
-- current spot.
function DoorService:_isBlocked(part: BasePart): boolean
	local closed = part:GetAttribute("DoorClosedCFrame")
	if typeof(closed) ~= "CFrame" then
		return false
	end
	local t = self.Tuning
	if
		ballDepth(closed, part.Size, t.BlockPadding, t.BlockLookAhead) > 0
		or ballDepth(part.CFrame, part.Size, t.BlockPadding, 0) > 0
	then
		return true
	end
	local include = {}
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(include, player.Character)
		end
	end
	if #include == 0 then
		return false
	end
	self._overlap.FilterDescendantsInstances = include
	local padding = t.BlockPadding * 2
	local size = part.Size + Vector3.new(padding, padding, padding + 1)
	return #Workspace:GetPartBoundsInBox(closed, size, self._overlap) > 0
end

-- Change a door's target, continuing smoothly from wherever it is now.
function DoorService:_setOpen(part: BasePart, open: boolean, now: number)
	if (part:GetAttribute("DoorOpen") == true) == open then
		return
	end
	local progress = Doors.Progress(part, now)
	local duration = part:GetAttribute("DoorOpenTime") :: number? or self.Tuning.OpenTime
	-- Pick ChangedAt so Progress() equals the current progress in the new direction.
	local alreadyDone = if open then progress else 1 - progress
	part:SetAttribute("DoorOpen", open)
	part:SetAttribute("DoorChangedAt", now - alreadyDone * duration)
end

---------------------------------------------------------------------------
-- Buttons
---------------------------------------------------------------------------
function DoorService:_refreshButtons(id: string)
	local doors = self:_doorsWithId(id)
	local open = doors[1] ~= nil and doors[1]:GetAttribute("DoorOpen") == true
	local locked = false
	for _, door in doors do
		locked = locked or door:GetAttribute("Locked") == true
	end
	for part, button in self._buttons do
		if doorId(part) == id then
			part:SetAttribute("DoorOpen", open)
			part:SetAttribute("DoorLocked", locked)
			local key = KeyConfig.Keys[part:GetAttribute("KeyId") :: string]
			local bolt = part:GetAttribute("Bolt") == true
			button.Prompt.ActionText = if locked then (if bolt then "Unlatch" else "Unlock") elseif open then "Close" else "Open"
			button.Prompt.ObjectText = if locked and key and not bolt
				then "Needs the " .. key.Name
				else (part:GetAttribute("Label") :: string?) or "Door"
			button.Prompt.Enabled = if locked then key ~= nil else part:GetAttribute("Once") ~= true
		end
	end
end

-- Toggle every door with this id. Returns what happened, for debugging.
function DoorService:Toggle(id: string): string
	local doors = self:_doorsWithId(id)
	if #doors == 0 then
		return "no doors"
	end
	for _, door in doors do
		if door:GetAttribute("Locked") == true then
			return "locked"
		end
	end
	local open = not (doors[1]:GetAttribute("DoorOpen") == true)
	if not open then
		for _, door in doors do
			if self:_isBlocked(door) then
				door:SetAttribute("DoorBlockedAt", time())
				return "blocked"
			end
		end
	end
	local now = time()
	for _, door in doors do
		self:_setOpen(door, open, now)
	end
	self:_refreshButtons(id)
	return if open then "opened" else "closed"
end

-- Open or close every door with this id from game code (e.g. the elevator at
-- the start of a round). Ignores Locked; still refuses to close on someone.
function DoorService:SetOpen(id: string, open: boolean): string
	local doors = self:_doorsWithId(id)
	if #doors == 0 then
		return "no doors"
	end
	if not open then
		for _, door in doors do
			if self:_isBlocked(door) then
				door:SetAttribute("DoorBlockedAt", time())
				return "blocked"
			end
		end
	end
	local now = time()
	for _, door in doors do
		self:_setOpen(door, open, now)
	end
	self:_refreshButtons(id)
	return if open then "opened" else "closed"
end

-- A press on a locked door's button.
function DoorService:_pressLocked(player: Player, button: BasePart, id: string)
	local keyId = button:GetAttribute("KeyId")
	if button:GetAttribute("Bolt") == true then
		self:_setLocked(id, false)
		self:SetOpen(id, true)
	elseif typeof(keyId) == "string" then
		self.LockedPressed:Fire(player, id, keyId, button.Position)
	end
end

function DoorService:_isLocked(id: string): boolean
	for _, door in self:_doorsWithId(id) do
		if door:GetAttribute("Locked") == true then
			return true
		end
	end
	return false
end

function DoorService:_setLocked(id: string, locked: boolean)
	for _, door in self:_doorsWithId(id) do
		door:SetAttribute("Locked", locked)
	end
	self:_refreshButtons(id)
end

function DoorService:_idsWithKey(keyId: string): { [string]: boolean }
	local ids = {}
	for part in self._doors do
		local id = doorId(part)
		if id and part:GetAttribute("KeyId") == keyId then
			ids[id] = true
		end
	end
	return ids
end

-- Unlock every door with this key, and open the one it was used at (nil = all of them).
function DoorService:UnlockKey(keyId: string, openId: string?)
	for id in self:_idsWithKey(keyId) do
		self:_setLocked(id, false)
		if openId == nil or openId == id then
			self:SetOpen(id, true)
		end
	end
end

-- Shut and lock them again (dev).
function DoorService:LockKey(keyId: string)
	for id in self:_idsWithKey(keyId) do
		self:SetOpen(id, false)
		self:_setLocked(id, true)
	end
end

function DoorService:_onButtonAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._buttons[instance] then
		return
	end
	local t = self.Tuning
	local trove = Trove.new()
	local prompt = trove:Add(Instance.new("ProximityPrompt"))
	prompt.Name = "DoorPrompt"
	prompt.ActionText = "Open"
	prompt.ObjectText = (instance:GetAttribute("Label") :: string?) or "Door"
	prompt.HoldDuration = t.PromptHoldDuration
	prompt.MaxActivationDistance = t.MaxActivationDistance
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Parent = PromptLocation.Parent(instance)

	local record: ButtonRecord = { Part = instance, Prompt = prompt, ReadyAt = 0, Trove = trove }
	self._buttons[instance] = record

	trove:Connect(prompt.Triggered, function(player: Player)
		local now = time()
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if not (root and root:IsA("BasePart")) then
			return
		end
		-- The prompt enforces range on the client; check again here.
		if (root.Position - PromptLocation.Position(instance)).Magnitude > self.Tuning.MaxActivationDistance + 3 then
			return
		end
		if now < record.ReadyAt then
			return
		end
		local id = doorId(instance)
		local door = if id then self:_doorsWithId(id)[1] else nil
		if door and not DoorSide.Same(door, root.Position, PromptLocation.Position(instance)) then
			return -- the button on the other side of the wall
		end
		record.ReadyAt = now + self.Tuning.ButtonCooldown
		if id then
			instance:SetAttribute("PressedAt", now) -- client plays the press
			if self:_isLocked(id) then
				self:_pressLocked(player, instance, id)
			else
				self:Toggle(id)
			end
		end
	end)

	local id = doorId(instance)
	if id then
		self:_refreshButtons(id)
	end
end

function DoorService:_onButtonRemoved(instance: Instance)
	local record = self._buttons[instance :: BasePart]
	if record then
		self._buttons[instance :: BasePart] = nil
		record.Trove:Destroy()
	end
end

---------------------------------------------------------------------------
-- Every frame (outside the simulation): don't crush anyone, update markers.
---------------------------------------------------------------------------
function DoorService:_watch()
	local now = time()
	for part, record in self._doors do
		local progress = Doors.Progress(part, now)
		local shut = part:GetAttribute("DoorOpen") ~= true
		local closing = shut and progress > 0
		-- Fully shut with a ball stuck inside the panel (pushed in, or it
		-- closed on it before this check): open up so it can get out.
		local trapped = shut and progress <= 0 and ballDepth(part.CFrame, part.Size, 0, 0) > self.Tuning.TrappedDepth
		if trapped or (closing and self:_isBlocked(part)) then
			part:SetAttribute("DoorBlockedAt", now)
			self:_setOpen(part, true, now) -- reopen
			local id = doorId(part)
			if id then
				self:_refreshButtons(id)
			end
		end
		local marker = record.Marker
		if marker then
			local closed = progress < 0.9
			if marker:GetAttribute("DoorClosed") ~= closed then
				marker:SetAttribute("DoorClosed", closed)
			end
		end
	end
end

function DoorService:_applyTuning()
	local t = self.Tuning
	for part in self._doors do
		if part:GetAttribute("DoorOpenTimeOverride") == nil then
			part:SetAttribute("DoorOpenTime", t.OpenTime)
		end
		if part:GetAttribute("DoorTravelOverride") == nil and part:GetAttribute("Style") == "Lift" then
			part:SetAttribute("DoorTravel", part.Size.Y - t.LiftClearance)
		end
	end
	for _, button in self._buttons do
		button.Prompt.HoldDuration = t.PromptHoldDuration
		button.Prompt.MaxActivationDistance = t.MaxActivationDistance
	end
end

function DoorService:KnitStart()
	local trove = self._trove

	-- Doors save where they're closed when first seen: only watch them once the
	-- level is built (the builder moves them while it builds).
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Door), function(instance)
			self:_onDoorAdded(instance)
		end)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Door), function(instance)
			self._doors[instance :: BasePart] = nil
		end)
		for _, instance in CollectionService:GetTagged(Tags.Door) do
			self:_onDoorAdded(instance)
		end

		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.DoorButton), function(instance)
			self:_onButtonAdded(instance)
		end)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.DoorButton), function(instance)
			self:_onButtonRemoved(instance)
		end)
		for _, instance in CollectionService:GetTagged(Tags.DoorButton) do
			self:_onButtonAdded(instance)
		end
	end))

	-- Door safety (reopen on a trapped/blocked ball, DoorClosed markers) runs on a Timer.
	local watchTimer = trove:Add(Timer.new(WATCH_INTERVAL))
	trove:Connect(watchTimer.Tick, function()
		self:_watch()
	end)
	watchTimer:StartNow()

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or not TUNABLE[key] then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 1000 then
			return
		end
		self.Tuning[key] = value
		self:_applyTuning()
	end)
	trove:Connect(self.Client.SetAll, function(player: Player, open: unknown)
		if not canTune(player) or typeof(open) ~= "boolean" then
			return
		end
		local ids = {}
		for part in self._doors do
			local id = doorId(part)
			if id then
				ids[id] = true
			end
		end
		for id in ids do
			local first = self:_doorsWithId(id)[1]
			if first and (first:GetAttribute("DoorOpen") == true) ~= open then
				self:Toggle(id)
			end
		end
	end)
end

return DoorService
