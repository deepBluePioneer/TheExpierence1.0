--!strict
--[[
	SoundMixService (server, every place): the sound mix kept in a data store,
	so sounds can be balanced and replaced without changing code.

	Store "SoundMix_v1":
	  Published  what players hear. Read once when a server starts, so a running
	             round never changes. Also keeps the mix it replaced (Previous).
	  Draft      the mix being worked on (SoundMix place). Devs only.
	Both hold only what differs from SoundConfig (SoundMixRules). If the store
	can't be read, nothing is overridden and the game plays the code's values.

	Edits are saved together SaveDelay seconds after the last one (and when the
	server closes). Only the keys that changed are merged into the stored draft,
	so two people mixing in different servers keep each other's work.

	Client:
	  Published  property { Ready, Version, Keys, Mix }
	  Draft      property { Ready, Keys, Mix, Candidates, Status, Error? } for devs;
	             { Ready = false } for everyone else. Status: "Saved" | "Unsaved" | "Failed"
	Dev only (Studio / DebugConfig.AllowedUserIds), every argument checked:
	  Edit(keys, mix)               { [key] = its whole delta }, the whole mix delta or nil
	  AddCandidate(key, assetText)  -> ok, message (looks the audio up on Roblox)
	  RemoveCandidate(key, asset)
	  Publish(), RevertDraft(), UndoPublish()  -> ok, message

	Tests: in Studio, the Workspace attribute SoundMixStore names another store
	("" = one that always fails), so the real mix stays untouched.
]]

local DataStoreService = game:GetService("DataStoreService")
local MarketplaceService = game:GetService("MarketplaceService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)

local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)
local SoundMixConfig = require(ReplicatedStorage.Source.Shared.SoundMixConfig)
local Rules = require(ReplicatedStorage.Source.Shared.SoundMixRules)

local AUDIO_ASSET_TYPE = 3 -- Enum.AssetType.Audio

local SoundMixService = Knit.CreateService({
	Name = "SoundMixService",
	Client = {
		Published = Knit.CreateProperty({ Ready = false, Version = 0, Keys = {}, Mix = {} }),
		Draft = Knit.CreateProperty({ Ready = false }),
	},
})

local function isDev(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

function SoundMixService:KnitInit()
	self._trove = Trove.new()
	self._published = Rules.Empty()
	self._previous = nil :: any -- the mix Published replaced
	self._draft = Rules.Empty()
	self._draftReady = false
	self._resync = true -- the next save also reads the stored draft back, even with nothing to write
	self._dirtyKeys = {} :: { [string]: true }
	self._dirtyCandidates = {} :: { [string]: true }
	self._dirtyMix = {} :: { [string]: true }
	self._saveAt = nil :: number?
	self._saving = nil :: any -- the save's promise while one is running
	self._status = "Saved"
	self._error = nil :: string?
end

-- Yields and errors: call inside a pcall or a Promise.
function SoundMixService:_store(): GlobalDataStore
	local name = SoundMixConfig.Store
	if RunService:IsStudio() then
		local test = Workspace:GetAttribute("SoundMixStore")
		if typeof(test) == "string" then
			name = test
		end
	end
	return DataStoreService:GetDataStore(name)
end

---------------------------------------------------------------------------
-- Telling clients
---------------------------------------------------------------------------
function SoundMixService:_sendPublished()
	local mix = self._published
	self.Client.Published:Set({ Ready = true, Version = mix.Version, Keys = mix.Keys, Mix = mix.Mix, CanUndo = self._previous ~= nil })
end

function SoundMixService:_sendDraft(only: Player?)
	local draft = self._draft
	local value = {
		Ready = self._draftReady,
		Keys = draft.Keys,
		Mix = draft.Mix,
		Candidates = draft.Candidates,
		Status = self._status,
		Error = self._error,
	}
	for _, player in if only then { only } else Players:GetPlayers() do
		if isDev(player) then
			self.Client.Draft:SetFor(player, value)
		end
	end
end

---------------------------------------------------------------------------
-- Loading and saving
---------------------------------------------------------------------------
function SoundMixService:_load()
	local ok, saved = pcall(function()
		return self:_store():GetAsync("Published")
	end)
	if ok then
		self._published = Rules.Clean(saved)
		if typeof(saved) == "table" and typeof(saved.Previous) == "table" then
			self._previous = Rules.Clean(saved.Previous)
		end
	else
		warn("[SoundMixService] couldn't read the published mix, so sounds use SoundConfig: " .. tostring(saved))
	end
	self:_sendPublished()

	local draftOk, draft = pcall(function()
		return self:_store():GetAsync("Draft")
	end)
	if draftOk then
		self._resync = false
		-- No draft yet: start from what's published.
		local clean = if draft == nil then Rules.Clean(self._published) else Rules.Clean(draft)
		self:_keepUnsaved(clean)
		if draft == nil then
			for key in clean.Keys do
				self._dirtyKeys[key] = true
			end
			for name in clean.Mix do
				self._dirtyMix[name] = true
			end
		end
	else
		self._status = "Failed"
		self._error = "Data store: " .. tostring(draft)
	end
	self._draftReady = true
	self:_sendDraft()
end

-- Takes `stored` as the draft, with edits not yet saved laid over it.
function SoundMixService:_keepUnsaved(stored: Rules.Mix)
	for key in self._dirtyKeys do
		stored.Keys[key] = self._draft.Keys[key]
	end
	for key in self._dirtyCandidates do
		stored.Candidates[key] = self._draft.Candidates[key]
	end
	for name in self._dirtyMix do
		stored.Mix[name] = self._draft.Mix[name]
	end
	self._draft = stored
end

function SoundMixService:_touch()
	self._saveAt = time() + SoundMixConfig.SaveDelay
	self._status = "Unsaved"
end

-- Merges the changed keys into the stored draft. Yields; true when all is saved.
function SoundMixService:_save(): boolean
	self._saveAt = nil
	local keys, candidates, mix = self._dirtyKeys, self._dirtyCandidates, self._dirtyMix
	if not self._resync and next(keys) == nil and next(candidates) == nil and next(mix) == nil then
		self._status, self._error = "Saved", nil
		self:_sendDraft()
		return true
	end
	self._dirtyKeys, self._dirtyCandidates, self._dirtyMix = {}, {}, {}
	-- Copies: more edits may arrive while the store is being written.
	local draft = {
		Keys = table.clone(self._draft.Keys),
		Candidates = table.clone(self._draft.Candidates),
		Mix = table.clone(self._draft.Mix),
	}
	local ok, result = pcall(function()
		return self:_store():UpdateAsync("Draft", function(old)
			local merged = Rules.Clean(old)
			for key in keys do
				merged.Keys[key] = draft.Keys[key]
			end
			for key in candidates do
				merged.Candidates[key] = draft.Candidates[key]
			end
			for name in mix do
				merged.Mix[name] = draft.Mix[name]
			end
			merged.Version += 1
			return merged
		end)
	end)
	if ok then
		self._resync = false
		self:_keepUnsaved(Rules.Clean(result))
		self._error = nil
		if self._saveAt == nil then
			self._status = "Saved"
		end
	else
		-- Keep them to try again.
		for key in keys do
			self._dirtyKeys[key] = true
		end
		for key in candidates do
			self._dirtyCandidates[key] = true
		end
		for name in mix do
			self._dirtyMix[name] = true
		end
		self._saveAt = time() + SoundMixConfig.RetryDelay
		self._status, self._error = "Failed", tostring(result)
	end
	self:_sendDraft()
	return ok
end

-- One save at a time. Resolves true when the draft is stored.
function SoundMixService:_flush(): any
	if self._saving then
		return self._saving:andThen(function()
			return self:_flush()
		end)
	end
	local saving = Promise.new(function(resolve)
		resolve(self:_save())
	end)
	if saving:getStatus() == Promise.Status.Started then
		self._saving = saving
		saving:finally(function()
			self._saving = nil
		end)
	end
	return saving
end

---------------------------------------------------------------------------
-- Dev calls
---------------------------------------------------------------------------
function SoundMixService.Client:Edit(player: Player, keys: any, mix: any): boolean
	return self.Server:Edit(player, keys, mix)
end

function SoundMixService:Edit(player: Player, keys: any, mix: any): boolean
	if not isDev(player) or not self._draftReady or typeof(keys) ~= "table" then
		return false
	end
	-- Check everything first: a bad edit changes nothing.
	local deltas = {}
	for key, fields in keys do
		local delta, valid = Rules.CleanKey(key, fields)
		if delta == nil or not valid then
			return false
		end
		deltas[key] = delta
	end
	local newMix = nil
	if mix ~= nil then
		local delta, valid = Rules.CleanMix(mix)
		if not valid then
			return false
		end
		newMix = delta
	end

	local draft = self._draft
	for key, delta in deltas do
		draft.Keys[key] = if next(delta) ~= nil then delta else nil
		self._dirtyKeys[key] = true
	end
	if newMix then
		for name in Rules.Mix do
			if draft.Mix[name] ~= newMix[name] then
				draft.Mix[name] = newMix[name]
				self._dirtyMix[name] = true
			end
		end
	end
	self:_touch()
	return true
end

function SoundMixService.Client:AddCandidate(player: Player, key: any, text: any): (boolean, string)
	return self.Server:AddCandidate(player, key, text)
end

function SoundMixService:AddCandidate(player: Player, key: any, text: any): (boolean, string)
	if not isDev(player) or not self._draftReady then
		return false, "Not allowed"
	end
	if typeof(key) ~= "string" or SoundConfig.Sounds[key] == nil then
		return false, "Unknown sound"
	end
	local asset = Rules.ParseAsset(text)
	if asset == nil then
		return false, "That isn't an audio id or link"
	end
	local id = tonumber(string.match(asset, "%d+")) :: number
	local ok, info = pcall(function()
		return MarketplaceService:GetProductInfoAsync(id, Enum.InfoType.Asset)
	end)
	if not ok or typeof(info) ~= "table" then
		return false, "Roblox has no asset with that id (or couldn't be reached)"
	end
	if info.AssetTypeId ~= AUDIO_ASSET_TYPE then
		return false, "That asset isn't audio"
	end
	local list = self._draft.Candidates[key] or {}
	for _, item in list do
		if item.Asset == asset then
			return false, "Already in the list"
		end
	end
	if #list >= Rules.MaxCandidates then
		return false, "The list is full: remove one first"
	end
	local longer = table.clone(list)
	table.insert(longer, { Asset = asset, Name = tostring(info.Name) })
	self._draft.Candidates[key] = Rules.CleanCandidates(longer)
	self._dirtyCandidates[key] = true
	self:_touch()
	self:_sendDraft()
	return true, "Added " .. tostring(info.Name)
end

function SoundMixService.Client:RemoveCandidate(player: Player, key: any, asset: any): boolean
	return self.Server:RemoveCandidate(player, key, asset)
end

function SoundMixService:RemoveCandidate(player: Player, key: any, asset: any): boolean
	if not isDev(player) or not self._draftReady or typeof(key) ~= "string" then
		return false
	end
	local list = self._draft.Candidates[key]
	if list == nil then
		return false
	end
	local shorter = {}
	for _, item in list do
		if item.Asset ~= asset then
			table.insert(shorter, item)
		end
	end
	if #shorter == #list then
		return false
	end
	self._draft.Candidates[key] = if #shorter > 0 then shorter else nil
	self._dirtyCandidates[key] = true
	self:_touch()
	self:_sendDraft()
	return true
end

-- Writes Published, keeping the mix it replaces.
function SoundMixService:_writePublished(keys: any, mix: any): (boolean, string)
	local ok, result = pcall(function()
		return self:_store():UpdateAsync("Published", function(old)
			local before = Rules.Clean(old)
			return {
				Version = before.Version + 1,
				Keys = keys,
				Mix = mix,
				Previous = { Version = before.Version, Keys = before.Keys, Mix = before.Mix },
			}
		end)
	end)
	if not ok then
		return false, "Not published: " .. tostring(result)
	end
	self._published = Rules.Clean(result)
	self._previous = Rules.Clean((result :: any).Previous)
	self:_sendPublished()
	return true, "Published. New servers will use it (version " .. self._published.Version .. ")"
end

function SoundMixService.Client:Publish(player: Player): (boolean, string)
	return self.Server:Publish(player)
end

function SoundMixService:Publish(player: Player): (boolean, string)
	if not isDev(player) or not self._draftReady then
		return false, "Not allowed"
	end
	self._resync = true -- pick up what others saved from their servers
	local _, saved = self:_flush():await()
	if saved ~= true then
		return false, "Not published: the draft couldn't be saved"
	end
	return self:_writePublished(self._draft.Keys, self._draft.Mix)
end

function SoundMixService.Client:UndoPublish(player: Player): (boolean, string)
	return self.Server:UndoPublish(player)
end

-- Back to the mix before the last publish (a second undo brings it back again).
function SoundMixService:UndoPublish(player: Player): (boolean, string)
	if not isDev(player) then
		return false, "Not allowed"
	end
	local previous = self._previous
	if previous == nil then
		return false, "Nothing to undo"
	end
	local ok, message = self:_writePublished(previous.Keys, previous.Mix)
	return ok, if ok then "Undone: the mix before it is published again" else message
end

function SoundMixService.Client:RevertDraft(player: Player): boolean
	return self.Server:RevertDraft(player)
end

-- The draft becomes the published mix again (candidates stay).
function SoundMixService:RevertDraft(player: Player): boolean
	if not isDev(player) or not self._draftReady then
		return false
	end
	self._resync = true
	local _, saved = self:_flush():await()
	if saved ~= true then
		return false
	end
	local draft = self._draft
	for key in draft.Keys do
		self._dirtyKeys[key] = true
	end
	for name in draft.Mix do
		self._dirtyMix[name] = true
	end
	local clean = Rules.Clean(self._published)
	for key in clean.Keys do
		self._dirtyKeys[key] = true
	end
	for name in clean.Mix do
		self._dirtyMix[name] = true
	end
	draft.Keys, draft.Mix = clean.Keys, clean.Mix
	self:_touch()
	self:_sendDraft()
	return true
end

function SoundMixService:KnitStart()
	self._trove:AddPromise(Promise.new(function(resolve)
		self:_load()
		resolve()
	end):catch(function(err)
		warn("[SoundMixService] " .. tostring(err))
	end))

	self._trove:Connect(Players.PlayerAdded, function(player)
		self:_sendDraft(player)
	end)
	self:_sendDraft()

	local timer = self._trove:Add(Timer.new(0.5))
	self._trove:Connect(timer.Tick, function()
		if self._saveAt and time() >= self._saveAt and self._saving == nil then
			self:_flush()
		end
	end)
	timer:Start()

	game:BindToClose(function()
		if self._saveAt then
			self:_flush():await()
		end
	end)
	if Places.Current() == "SoundMix" then
		print("[SoundMixService] mixing in store " .. tostring(Workspace:GetAttribute("SoundMixStore") or SoundMixConfig.Store))
	end
end

return SoundMixService
