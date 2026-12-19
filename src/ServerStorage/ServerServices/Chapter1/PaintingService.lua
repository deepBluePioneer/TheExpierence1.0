--!strict
--[[
	PaintingService (server)

	Paintings on the walls (Tags.Painting, on each painting's frame part; the
	frame's Model also holds the canvas). Most are just decoration. Those with
	attribute HidesNook = true hide a nook in the wall: once the painting is
	lifted off (the Carry simulation sets Lifted on its root, the frame), the
	nook opens. There is no Pull prompt any more: players click to carry art.

	Gold bars in the nook (Tags.GoldBar, attribute NookId = the painting's
	NookId) each have a "Take" prompt that stays disabled until that painting
	has dropped. Taking one adds HeistConfig.GoldBarValue to the team's haul
	(HeistService:AddLoot) and removes the bar.
	Each nook can be looted once per server.

	Server checks: prompt range, the painting really dropped, each bar given
	out once (two players can't both take it).

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning, DropAll,
	ResetAll (re-hang paintings and restore bars, for testing) and GiveGold,
	used by the "Paintings" section of the debug window.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local PaintingConfig = require(ReplicatedStorage.Source.Shared.PaintingConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

local TUNABLE = table.freeze({
	PullHoldDuration = true,
	TakeHoldDuration = true,
	MaxActivationDistance = true,
	GoldPerBar = true,
	DropOutSpeed = true,
	DropSpin = true,
})

type PaintingRecord = {
	Frame: BasePart,
	Parts: { BasePart },
	Home: { [BasePart]: CFrame },
	Prompt: ProximityPrompt?,
	Trove: any,
}
type BarRecord = { Part: BasePart, Prompt: ProximityPrompt, Taken: boolean, Trove: any }
type BarTemplate = { Template: BasePart, Parent: Instance, Live: BasePart? }

local PaintingService = Knit.CreateService({
	Name = "PaintingService",
	Client = {
		Collected = Knit.CreateSignal(), -- server -> the collecting player: (amount, position)
		Dropped = Knit.CreateSignal(), -- server -> all: (frame)
		SetTuning = Knit.CreateSignal(), -- dev: (key, value)
		DropAll = Knit.CreateSignal(), -- dev
		ResetAll = Knit.CreateSignal(), -- dev
		GiveGold = Knit.CreateSignal(), -- dev: (amount), negative clears
	},
})

function PaintingService:KnitInit()
	self.Tuning = table.clone(PaintingConfig)
	self._trove = Trove.new()
	self._paintings = {} :: { [BasePart]: PaintingRecord }
	self._bars = {} :: { [BasePart]: BarRecord }
	self._templates = {} :: { BarTemplate }
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

local function nookId(instance: Instance): string?
	local id = instance:GetAttribute("NookId")
	return if typeof(id) == "string" and id ~= "" then id else nil
end

local function inRange(player: Player, part: BasePart, range: number): boolean
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return root ~= nil
		and root:IsA("BasePart")
		and (root.Position - PromptLocation.Position(part)).Magnitude <= range + 3
end

function PaintingService:_paintingFor(id: string): PaintingRecord?
	for frame, record in self._paintings do
		if nookId(frame) == id then
			return record
		end
	end
	return nil
end

function PaintingService:_nookOpen(id: string?): boolean
	if id == nil then
		return true -- a loose bar with no painting in front of it
	end
	local painting = self:_paintingFor(id)
	return painting == nil or painting.Frame:GetAttribute("Dropped") == true
end

function PaintingService:_refreshBars()
	for part, bar in self._bars do
		bar.Prompt.Enabled = not bar.Taken and self:_nookOpen(nookId(part))
	end
end

---------------------------------------------------------------------------
-- Paintings
---------------------------------------------------------------------------
function PaintingService:_onPaintingAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._paintings[instance] then
		return
	end
	local model = instance.Parent
	local parts: { BasePart } = {}
	local home: { [BasePart]: CFrame } = {}
	for _, descendant in (if model and model:IsA("Model") then model:GetDescendants() else { instance }) do
		if descendant:IsA("BasePart") then
			table.insert(parts, descendant)
			home[descendant] = descendant.CFrame
		end
	end
	local record: PaintingRecord = { Frame = instance, Parts = parts, Home = home, Prompt = nil, Trove = Trove.new() }
	self._paintings[instance] = record

	if instance:GetAttribute("HidesNook") == true then
		-- Lifted off the wall by a player (Carry simulation): the nook is open from now on.
		record.Trove:Connect(instance:GetAttributeChangedSignal("Lifted"), function()
			if instance:GetAttribute("Lifted") == true and instance:GetAttribute("Dropped") ~= true then
				instance:SetAttribute("Dropped", true)
				self.Client.Dropped:FireAll(instance)
				self:_refreshBars()
			end
		end)
	end
	self:_refreshBars()
end

function PaintingService:_onPaintingRemoved(instance: Instance)
	local record = self._paintings[instance :: BasePart]
	if record then
		self._paintings[instance :: BasePart] = nil
		record.Trove:Destroy()
	end
end

-- Tip the painting off its hook: unanchor it (frame and canvas are welded)
-- and push it away from the wall with a little spin.
function PaintingService:_drop(record: PaintingRecord)
	local frame = record.Frame
	if frame:GetAttribute("Dropped") == true then
		return
	end
	frame:SetAttribute("Dropped", true)
	if record.Prompt then
		record.Prompt.Enabled = false
	end
	for _, part in record.Parts do
		part.Anchored = false
	end
	local t = self.Tuning
	local mass = frame.AssemblyMass
	frame:ApplyImpulse(frame.CFrame.LookVector * (t.DropOutSpeed * mass))
	frame:ApplyAngularImpulse(frame.CFrame.RightVector * (t.DropSpin * mass))
	self.Client.Dropped:FireAll(frame)
	self:_refreshBars()
end

function PaintingService:_rehang(record: PaintingRecord)
	for _, part in record.Parts do
		part.Anchored = true
		part.AssemblyLinearVelocity = Vector3.zero
		part.AssemblyAngularVelocity = Vector3.zero
		part.CFrame = record.Home[part]
	end
	record.Frame:SetAttribute("Dropped", false)
	record.Frame:SetAttribute("Lifted", false)
	record.Frame:SetAttribute("CarriedBy", 0)
	if record.Prompt then
		record.Prompt.Enabled = true
	end
end

---------------------------------------------------------------------------
-- Gold bars
---------------------------------------------------------------------------
function PaintingService:_onBarAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._bars[instance] then
		return
	end
	-- Remember the bar so the dev "Reset all" can put it back.
	local known = false
	for _, entry in self._templates do
		if entry.Live == instance then
			known = true
		end
	end
	if not known and instance.Parent then
		table.insert(self._templates, { Template = instance:Clone(), Parent = instance.Parent, Live = instance })
	end

	local trove = Trove.new()
	local prompt = trove:Add(Instance.new("ProximityPrompt"))
	prompt.Name = "TakePrompt"
	prompt.ActionText = "Take"
	prompt.ObjectText = "Gold bar"
	prompt.HoldDuration = self.Tuning.TakeHoldDuration
	prompt.MaxActivationDistance = self.Tuning.MaxActivationDistance
	prompt.RequiresLineOfSight = false
	prompt.Parent = PromptLocation.Parent(instance)
	local record: BarRecord = { Part = instance, Prompt = prompt, Taken = false, Trove = trove }
	self._bars[instance] = record
	prompt.Enabled = self:_nookOpen(nookId(instance))

	trove:Connect(prompt.Triggered, function(player: Player)
		if record.Taken or not self:_nookOpen(nookId(instance)) then
			return -- still behind the painting, or someone got it first
		end
		if not inRange(player, instance, self.Tuning.MaxActivationDistance) then
			return
		end
		record.Taken = true
		local heist = Knit.GetService("HeistService")
		local amount = heist.Tuning.GoldBarValue
		heist:AddLoot(player, amount, "Gold bar")
		self.Client.Collected:Fire(player, amount, instance.Position)
		instance:Destroy()
	end)
end

function PaintingService:_onBarRemoved(instance: Instance)
	local record = self._bars[instance :: BasePart]
	if record then
		self._bars[instance :: BasePart] = nil
		record.Trove:Destroy()
	end
end

---------------------------------------------------------------------------
-- Dev tools
---------------------------------------------------------------------------
function PaintingService:_applyTuning()
	local t = self.Tuning
	for _, record in self._paintings do
		if record.Prompt then
			record.Prompt.HoldDuration = t.PullHoldDuration
			record.Prompt.MaxActivationDistance = t.MaxActivationDistance
		end
	end
	for _, bar in self._bars do
		bar.Prompt.HoldDuration = t.TakeHoldDuration
		bar.Prompt.MaxActivationDistance = t.MaxActivationDistance
	end
end

function PaintingService:_resetAll()
	for _, record in self._paintings do
		self:_rehang(record)
	end
	for _, entry in self._templates do
		if entry.Live == nil or entry.Live.Parent == nil then
			local bar = entry.Template:Clone()
			entry.Live = bar
			bar.Parent = entry.Parent -- tag comes with the clone: _onBarAdded picks it up
		end
	end
	self:_refreshBars()
end

function PaintingService:KnitStart()
	local trove = self._trove
	-- Paintings and bars save their home spots when first seen: only watch them
	-- once the level is built (the builder moves them while it builds).
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Painting), function(instance)
			self:_onPaintingAdded(instance)
		end)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Painting), function(instance)
			self:_onPaintingRemoved(instance)
		end)
		for _, instance in CollectionService:GetTagged(Tags.Painting) do
			self:_onPaintingAdded(instance)
		end
		trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.GoldBar), function(instance)
			self:_onBarAdded(instance)
		end)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.GoldBar), function(instance)
			self:_onBarRemoved(instance)
		end)
		for _, instance in CollectionService:GetTagged(Tags.GoldBar) do
			self:_onBarAdded(instance)
		end
	end))

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or not TUNABLE[key] then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < 0 or value > 10000 then
			return
		end
		self.Tuning[key] = value
		self:_applyTuning()
	end)
	trove:Connect(self.Client.DropAll, function(player: Player)
		if canTune(player) then
			for frame, record in self._paintings do
				if frame:GetAttribute("HidesNook") == true then
					self:_drop(record)
				end
			end
		end
	end)
	trove:Connect(self.Client.ResetAll, function(player: Player)
		if canTune(player) then
			self:_resetAll()
		end
	end)
	trove:Connect(self.Client.GiveGold, function(player: Player, amount: unknown)
		if not canTune(player) or typeof(amount) ~= "number" or amount ~= amount then
			return
		end
		if amount > 0 then
			Knit.GetService("HeistService"):AddLoot(player, math.min(amount, 1e6), "Dev gold")
		end
	end)
end

return PaintingService
