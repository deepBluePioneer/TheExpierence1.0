--!strict
--[[
	HeistService (server, Chapter 1): the round's goal.

	Players carry paintings (Simulation/Carry) to the getaway van at the
	Warehouse loading dock. A piece that is dropped or thrown into the van's
	cargo bed (Tags.DropZone, a ZoneRoot zone) and rests there for
	DeliverDelay is delivered: it is anchored where it lies, can't be carried
	again, and its value goes into the team's haul. When the haul reaches the
	night's quota the van's "Drive away" prompt (Tags.GetawayVan, on its
	PromptLocation) turns on; pressing it ends the round (GameFlowService:
	Depart -> Departing -> Results). Gold bars from the painting nooks add
	GoldBarValue each (AddLoot).

	Stacking: a delivered piece glides (StackTime) to lie flat, face up, on one
	of two piles in the cargo bed (front and back half), long side along the
	truck; the lower pile takes it, front first. A piece too long for half the
	bed lies across both. Pile heights are published on the DropZone part
	(StackFront, StackBack) for the debug gizmo.

	Values: at LevelReady every art root (Tags.Carryable) gets ArtValue from
	its size and CarryId (Shared/ArtValue), and Masterpieces of the Large and
	Grand pieces get Masterpiece = true and MasterpieceValue.

	Published on Workspace: HeistQuota, HeistHaul, HeistQuotaMet (numbers,
	bool). Client.Delivered (userId, title, value) for toasts; Client.Results
	(table) once, for the results screen.

	Results: the haul is split evenly; each player's cut goes to DataService
	(saved Cash), then SendHome sends everyone back to the Hub together through
	a TeleportQueueService queue (one server for the crew; skipped in Studio).
	Client.LeaveNow lets a player go on the results screen early.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning, Command
	("AddCash", "MeetQuota", "DeliverHeld", "Reset", "AddSavedCash",
	"ResetSavedCash"), from the "Heist" section.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)
local TeleportQueueService = require(ReplicatedStorage.CustomPackages.TeleportQueue.TeleportQueueService)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.HeistConfig)
local ArtValue = require(ReplicatedStorage.Source.Shared.ArtValue)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

local REACH = 10 -- studs, the van prompt
local REST_SPEED = 2 -- studs/s: slower than this counts as resting

type Tally = { Pieces: number, Value: number, Gold: number, Best: { Title: string, Value: number }? }

local HeistService = Knit.CreateService({
	Name = "HeistService",
	Client = {
		Delivered = Knit.CreateSignal(), -- (userId, title, value)
		Results = Knit.CreateSignal(), -- (results table)
		LeaveNow = Knit.CreateSignal(), -- client -> server: back to the Hub from the results screen
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
		Command = Knit.CreateSignal(), -- dev: (name)
	},
})

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function HeistService:KnitInit()
	self.Tuning = table.clone(Config) :: { [string]: any }
	self._trove = Trove.new()
	self._haul = 0
	self._quota = 0
	self._tallies = {} :: { [number]: Tally }
	self._names = {} :: { [number]: string }
	self._zones = {} :: { [BasePart]: any }
	self._resting = {} :: { [BasePart]: number } -- art root -> time it started resting in the van
	self._watched = {} :: { [BasePart]: boolean }
	self._vanPrompts = {} :: { [Instance]: ProximityPrompt }
	self._startedAt = Workspace:GetServerTimeNow()
	self._finished = false
	self._homeQueue = nil :: any
	self._piles = {} :: { [BasePart]: { number } } -- drop zone -> { front height, back height }
end

---------------------------------------------------------------------------
-- Quota and haul
---------------------------------------------------------------------------
function HeistService:_computeQuota(): number
	local players = math.max(#Players:GetPlayers(), 1)
	return self.Tuning.QuotaBase + self.Tuning.QuotaPerPlayer * (players - 1)
end

function HeistService:_publish()
	Workspace:SetAttribute("HeistQuota", self._quota)
	Workspace:SetAttribute("HeistHaul", self._haul)
	local met = self._quota > 0 and self._haul >= self._quota
	Workspace:SetAttribute("HeistQuotaMet", met)
	for _, prompt in self._vanPrompts do
		prompt.Enabled = met
	end
end

function HeistService:_tally(userId: number): Tally
	local tally = self._tallies[userId]
	if not tally then
		tally = { Pieces = 0, Value = 0, Gold = 0, Best = nil }
		self._tallies[userId] = tally
	end
	local player = Players:GetPlayerByUserId(userId)
	if player then
		self._names[userId] = player.DisplayName
	end
	return tally
end

-- Loot that isn't a painting (gold bars): straight into the haul.
function HeistService:AddLoot(player: Player?, value: number, label: string)
	if value ~= value or value <= 0 then
		return
	end
	self._haul += value
	if player then
		local tally = self:_tally(player.UserId)
		tally.Gold += value
	end
	self:_publish()
	self.Client.Delivered:FireAll(if player then player.UserId else 0, label, value)
end

---------------------------------------------------------------------------
-- Values
---------------------------------------------------------------------------
function HeistService:_stampValues()
	local candidates = {}
	local roots: { [string]: BasePart } = {}
	for _, root in CollectionService:GetTagged(Tags.Carryable) do
		if root:IsA("BasePart") then
			local id = root:GetAttribute("CarryId")
			local size = root:GetAttribute("CarrySize")
			if typeof(id) == "string" and id ~= "" then
				local s = if typeof(size) == "number" then size else 4
				root:SetAttribute("ArtValue", ArtValue.Value(id, s, self.Tuning.Tiers))
				root:SetAttribute("Masterpiece", nil)
				roots[id] = root
				if ArtValue.Tier(s, self.Tuning.Tiers).Name ~= "Small" and ArtValue.Tier(s, self.Tuning.Tiers).Name ~= "Medium" then
					table.insert(candidates, id)
				end
				self:_watch(root)
			end
		end
	end
	local seed = math.floor(Workspace:GetServerTimeNow()) % 100000
	for id in ArtValue.PickMasterpieces(candidates, self.Tuning.Masterpieces, seed) do
		roots[id]:SetAttribute("ArtValue", self.Tuning.MasterpieceValue)
		roots[id]:SetAttribute("Masterpiece", true)
	end
end

-- Who carried it last gets the credit.
function HeistService:_watch(root: BasePart)
	if self._watched[root] then
		return
	end
	self._watched[root] = true
	self._trove:Connect(root:GetAttributeChangedSignal("CarriedBy"), function()
		local carrier = root:GetAttribute("CarriedBy")
		if typeof(carrier) == "number" and carrier ~= 0 then
			root:SetAttribute("LastCarriedBy", carrier)
		end
	end)
end

---------------------------------------------------------------------------
-- Delivery
---------------------------------------------------------------------------
local function inAnyZone(zones: { [BasePart]: any }, position: Vector3): boolean
	for _, zone in zones do
		if zone:findPoint(position) == true then
			return true
		end
	end
	return false
end

-- The zone a point is in (the truck it was delivered to).
function HeistService:_zoneAt(position: Vector3): BasePart?
	for part, zone in self._zones do
		if zone:findPoint(position) == true then
			return part
		end
	end
	return next(self._zones)
end

-- Lay the piece flat on the lower pile of its truck: every part of the piece
-- (anchored) follows one tweened CFrame, keeping its offset from the root.
function HeistService:_stack(root: BasePart, parts: { BasePart })
	local zonePart = self:_zoneAt(root.Position)
	if zonePart == nil then
		return
	end
	-- The piece's box in the root's own axes (X width, Y height, Z depth).
	local rootCF = root.CFrame
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	for _, part in parts do
		local cf = rootCF:ToObjectSpace(part.CFrame)
		local half = part.Size / 2
		for _, sx in { -1, 1 } do
			for _, sy in { -1, 1 } do
				for _, sz in { -1, 1 } do
					local corner = cf * Vector3.new(half.X * sx, half.Y * sy, half.Z * sz)
					lo, hi = lo:Min(corner), hi:Max(corner)
				end
			end
		end
	end
	local center, size = (lo + hi) / 2, hi - lo

	-- Face up (LookVector = the zone's up), long side along the truck (zone Z).
	local zx, zy, zz = zonePart.CFrame.XVector, zonePart.CFrame.YVector, zonePart.CFrame.ZVector
	local right, up = if size.X >= size.Y then zz else zx, if size.X >= size.Y then -zx else zz
	local rotation = CFrame.fromMatrix(Vector3.zero, right, up, -zy)
	local long = math.max(size.X, size.Y)

	-- The bed: from the zone's front to just inside the rear lip, floor 0.6 up.
	local zSize = zonePart.Size
	local a, b = -zSize.Z / 2 + 0.2, zSize.Z / 2 - 0.8
	local floorY = -zSize.Y / 2 + 0.6
	local half = (b - a) / 2
	local piles = self._piles[zonePart] or { 0, 0 }
	self._piles[zonePart] = piles
	local slotZ, base
	if long <= half - 0.2 then
		local pick = if piles[2] < piles[1] then 2 else 1
		slotZ = if pick == 1 then a + half / 2 else b - half / 2
		base = piles[pick]
		piles[pick] = base + size.Z + self.Tuning.StackGap
	else
		slotZ = (a + b) / 2
		base = math.max(piles[1], piles[2])
		piles[1] = base + size.Z + self.Tuning.StackGap
		piles[2] = piles[1]
	end
	zonePart:SetAttribute("StackFront", piles[1])
	zonePart:SetAttribute("StackBack", piles[2])
	local targetCenter = zonePart.CFrame * Vector3.new(0, floorY + base + size.Z / 2, slotZ)
	local target = CFrame.new(targetCenter - rotation:VectorToWorldSpace(center)) * rotation

	-- Glide there.
	local offsets = {}
	for _, part in parts do
		offsets[part] = rootCF:ToObjectSpace(part.CFrame)
	end
	local driver = Instance.new("CFrameValue")
	driver.Value = rootCF
	local trove = self._trove:Extend()
	trove:Add(driver)
	trove:Connect(driver.Changed, function(cf: CFrame)
		for part, offset in offsets do
			part.CFrame = cf * offset
		end
	end)
	local tween = trove:Add(TweenService:Create(driver, TweenInfo.new(self.Tuning.StackTime, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Value = target }), "Cancel")
	trove:Connect(tween.Completed, function()
		for part, offset in offsets do
			part.CFrame = target * offset
		end
		trove:Destroy()
	end)
	tween:Play()
end

function HeistService:_deliver(root: BasePart, creditUserId: number?)
	if root:GetAttribute("Delivered") == true then
		return
	end
	local id = root:GetAttribute("CarryId")
	local value = root:GetAttribute("ArtValue")
	local title = root:GetAttribute("Title")
	local worth = if typeof(value) == "number" then value else 0
	local name = if typeof(title) == "string" and title ~= "" then title else "Untitled"
	-- Lock it in the truck: anchored, no longer carryable by anyone, then stacked.
	local parts: { BasePart } = {}
	for _, part in (if root.Parent then root.Parent:GetDescendants() else {}) do
		if part:IsA("BasePart") and part:GetAttribute("CarryId") == id then
			part.AssemblyLinearVelocity = Vector3.zero
			part.AssemblyAngularVelocity = Vector3.zero
			part.Anchored = true
			part:SetAttribute("CarryId", "")
			table.insert(parts, part)
		end
	end
	root:SetAttribute("Delivered", true)
	root:SetAttribute("CarryId", "")
	CollectionService:RemoveTag(root, Tags.Carryable)
	self:_stack(root, parts)

	local last = root:GetAttribute("LastCarriedBy")
	local userId = creditUserId or (if typeof(last) == "number" then last else 0)
	if userId ~= 0 then
		local tally = self:_tally(userId)
		tally.Pieces += 1
		tally.Value += worth
		if tally.Best == nil or worth > tally.Best.Value then
			tally.Best = { Title = name, Value = worth }
		end
	end
	self._haul += worth
	self:_publish()
	self.Client.Delivered:FireAll(userId, name, worth)
end

function HeistService:_checkVan()
	if next(self._zones) == nil or self._finished then
		return
	end
	local now = time()
	local seen: { [BasePart]: boolean } = {}
	for _, root in CollectionService:GetTagged(Tags.Carryable) do
		if root:IsA("BasePart") and root:GetAttribute("Lifted") == true and inAnyZone(self._zones, root.Position) then
			local carrier = root:GetAttribute("CarriedBy")
			local free = carrier == nil or carrier == 0
			if free and root.AssemblyLinearVelocity.Magnitude < REST_SPEED then
				seen[root] = true
				local since = self._resting[root] or now
				self._resting[root] = since
				if now - since >= self.Tuning.DeliverDelay then
					self._resting[root] = nil
					self:_deliver(root)
				end
			end
		end
	end
	for root in self._resting do
		if not seen[root] then
			self._resting[root] = nil
		end
	end
end

---------------------------------------------------------------------------
-- The van
---------------------------------------------------------------------------
function HeistService:_onVanAdded(van: Instance)
	if self._vanPrompts[van] then
		return
	end
	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "DriveAwayPrompt"
	prompt.ActionText = "Drive away"
	prompt.ObjectText = "Getaway van"
	prompt.HoldDuration = 1
	prompt.MaxActivationDistance = REACH
	prompt.RequiresLineOfSight = false
	prompt.KeyboardKeyCode = Enum.KeyCode.E
	prompt.Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton
	prompt.Enabled = Workspace:GetAttribute("HeistQuotaMet") == true
	prompt.Parent = PromptLocation.Parent(van)
	self._vanPrompts[van] = prompt
	self._trove:Add(prompt)
	self._trove:Connect(prompt.Triggered, function(player: Player)
		if self._haul < self._quota or self._quota <= 0 then
			return
		end
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local anchor = PromptLocation.Find(van) or (if van:IsA("BasePart") then van else nil)
		if not (root and root:IsA("BasePart") and anchor) then
			return
		end
		if (root.Position - anchor.Position).Magnitude > REACH + 4 then
			return
		end
		Knit.GetService("GameFlowService"):Depart()
	end)
end

---------------------------------------------------------------------------
-- The end
---------------------------------------------------------------------------
-- GameFlowService calls this as Results starts: pay everyone and send the results.
function HeistService:OnResults()
	if self._finished then
		return
	end
	self._finished = true
	for _, prompt in self._vanPrompts do
		prompt.Enabled = false
	end
	local players = Players:GetPlayers()
	local cut = math.floor(self._haul / math.max(#players, 1))
	local data = Knit.GetService("DataService")
	local rows = {}
	local best: { Title: string, Value: number, Name: string }? = nil
	for _, player in players do
		data:AddCash(player, cut)
		data:RecordHeist(player, self._haul)
		local tally = self:_tally(player.UserId)
		table.insert(rows, {
			UserId = player.UserId,
			Name = player.DisplayName,
			Pieces = tally.Pieces,
			Value = tally.Value,
			Gold = tally.Gold,
			Cut = cut,
		})
	end
	for userId, tally in self._tallies do
		if tally.Best and (best == nil or tally.Best.Value > best.Value) then
			best = { Title = tally.Best.Title, Value = tally.Best.Value, Name = self._names[userId] or "?" }
		end
	end
	table.sort(rows, function(a, b)
		return a.Value + a.Gold > b.Value + b.Gold
	end)
	self.Client.Results:FireAll({
		Haul = self._haul,
		Quota = self._quota,
		Seconds = math.floor(Workspace:GetServerTimeNow() - self._startedAt),
		Players = rows,
		Best = best,
	})
end

-- The queue that takes the crew home (made on first use).
function HeistService:_queue(hubId: number): any
	if self._homeQueue then
		return self._homeQueue
	end
	local options = Instance.new("TeleportOptions")
	options:SetTeleportData({ From = Places.Current(), Heist = true })
	self._trove:Add(options)
	self._homeQueue = self._trove:Add(TeleportQueueService.new({
		PlaceId = hubId,
		Id = "HeistHome",
		MaxPlayers = 50,
		TeleportOptions = options,
	}), "Destroy")
	return self._homeQueue
end

-- Everyone (or one player) back to the Hub, together.
function HeistService:SendHome(players: { Player })
	local hub = Places.Get(Places.Hub)
	if #players == 0 or hub == nil then
		return
	end
	if RunService:IsStudio() then
		print(string.format("[HeistService] would teleport %d player(s) to the Hub (%d); skipped in Studio", #players, hub.Id))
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
			warn("[HeistService] teleport to the Hub failed: " .. tostring(result) .. " " .. tostring(detail))
		end
	end))
end

---------------------------------------------------------------------------
-- Dev
---------------------------------------------------------------------------
function HeistService:Command(player: Player, name: string)
	if name == "AddCash" then
		self:AddLoot(player, 1000, "Dev cash")
	elseif name == "MeetQuota" then
		if self._haul < self._quota then
			self:AddLoot(player, self._quota - self._haul, "Dev: quota")
		end
	elseif name == "DeliverHeld" then
		local character = player.Character
		local hrp = character and character:FindFirstChild("HumanoidRootPart")
		local carrying = hrp and hrp:GetAttribute("CarryId")
		if typeof(carrying) ~= "string" or carrying == "" then
			return
		end
		for _, root in CollectionService:GetTagged(Tags.Carryable) do
			if root:IsA("BasePart") and root:GetAttribute("CarryId") == carrying then
				hrp:SetAttribute("CarryId", "")
				root:SetAttribute("CarriedBy", 0)
				self:_deliver(root, player.UserId)
				return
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
	elseif name == "Reset" then
		self._haul = 0
		self._tallies = {}
		self._finished = false
		self._quota = self:_computeQuota()
		self:_publish()
	end
end

function HeistService:KnitStart()
	local trove = self._trove

	local function onZoneAdded(instance: Instance)
		if instance:IsA("BasePart") and self._zones[instance] == nil then
			self._zones[instance] = Zone.fromRegion(instance.CFrame, instance.Size)
		end
	end
	local function onZoneRemoved(instance: Instance)
		local zone = self._zones[instance :: BasePart]
		if zone then
			self._zones[instance :: BasePart] = nil
			zone:destroy()
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.DropZone), onZoneAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.DropZone), onZoneRemoved)
	for _, instance in CollectionService:GetTagged(Tags.DropZone) do
		onZoneAdded(instance)
	end
	trove:Add(function()
		for part in self._zones do
			onZoneRemoved(part)
		end
	end)

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.GetawayVan), function(van)
		self:_onVanAdded(van)
	end)
	for _, van in CollectionService:GetTagged(Tags.GetawayVan) do
		self:_onVanAdded(van)
	end

	-- Values once the level is built; the quota once the round starts (party known).
	local function onLevelReady()
		if Workspace:GetAttribute("LevelReady") == true then
			self:_stampValues()
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelReady"), onLevelReady)
	onLevelReady()
	self._quota = self:_computeQuota()
	self:_publish()
	trove:Connect(Workspace:GetAttributeChangedSignal("FlowState"), function()
		if Workspace:GetAttribute("FlowState") == "Play" and not self._finished then
			self._quota = self:_computeQuota()
			self._startedAt = Workspace:GetServerTimeNow()
			self:_publish()
		end
	end)

	local timer = trove:Add(Timer.new(self.Tuning.DeliverStep))
	trove:Connect(timer.Tick, function()
		self:_checkVan()
	end)
	timer:StartNow()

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
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 1e6 then
			return
		end
		self.Tuning[key] = value
		if key == "QuotaBase" or key == "QuotaPerPlayer" then
			self._quota = self:_computeQuota()
			self:_publish()
		end
	end)
end

return HeistService
