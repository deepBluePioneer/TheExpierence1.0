--!strict
--[[
	AudioController (client): plays every sound in the game by key, with the
	Audio API (AudioPlayer -> Wire -> AudioEmitter / bus; AudioListener).

	Keys and their settings live in Shared/SoundConfig. An empty Asset is
	silent, so features call Play/Loop whether or not the sound exists yet.

	Graph (built once, local to this client, in SoundService.GameAudio):
	  per bus (Ambience, Sfx, Music, Ui):
	    AudioListener (on the camera, AudioInteractionGroup "Bus<Name>")
	      -> BusIn fader -> [Ambience/Sfx: Muffle equalizer -> Room reverb]
	                     -> [Weather: Indoor reverb (a fixed tail)]
	      -> Master fader -> AudioDeviceOutput
	  Every sound is 3D: AudioPlayer -> AudioEmitter (same interaction group)
	  on the part, or on an Attachment at a position; distance from SoundConfig
	  Min/Max (or a Loop's range). Weather sounds (rain, thunder) go
	  AudioPlayer -> its own AudioEqualizer -> AudioEmitter: the equalizer cuts
	  more treble and mids the further the listener is from the emitter
	  (Mix.WeatherNearDb..WeatherFarDb over WeatherMuffleStart..End studs), so
	  the storm sounds like it's outside and you're in, clearer at the glass. Every sound has a place in the world; a call
	  with no place (at = nil) is refused with a warning. Nothing plays at the
	  listener and nothing follows the player.

	API:
	  Play(key, at: BasePart | Attachment | Vector3, options?) one-shot
	      options: { Volume: number?, Pitch: number?, Range: { Min, Max }? }
	  Loop(key, at, startVolume?, range?: { Min, Max }) -> Handle
	      Handle:SetVolume(v, fadeSeconds?) (multiplier of the key's Volume)
	      Handle:SetPitch(p) (multiplier of the key's Pitch)
	      Handle:Stop(fadeSeconds?) (destroys it once faded)
	  SetMuffle(amount 0..1)   low-pass on Ambience + Sfx (hidden, behind doors)
	  SetReverb(preset)         SoundConfig.Reverb preset name

	Values: SoundConfig, with the published mix from SoundMixService's data store
	laid over it once it arrives (sounds already playing are updated). Devs can
	tick "Use draft" (always on in the SoundMix place) to hear the draft
	instead; while it's on, every slider change is saved to the draft.
	For the mixer (SoundMixController):
	  Entry(key), BusMix()          the live values; change them, then Changed(key) / MixChanged()
	  DrawKeyEditor(key)            sliders for one key (call inside an Iris window)
	  DrawMix()                     buses, mutes, muffle, reverb, weather
	  SetCompare(key?)              hear this key's published version until SetCompare(nil)
	  LoadState(asset)              "Loading" | "Ready" | "Failed" | nil (never played)
	  IsChanged(key), ConfigLine(key), Draft(), Published()

	Debug window (F4) section "Audio": master and bus volumes, mutes, muffle
	and reverb test, a Play button per key (green = has a sound), gizmo of the
	live 3D emitters.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local SoundService = game:GetService("SoundService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)
local SoundMixConfig = require(ReplicatedStorage.Source.Shared.SoundMixConfig)
local Rules = require(ReplicatedStorage.Source.Shared.SoundMixRules)
local Places = require(ReplicatedStorage.Source.Shared.Places)

-- A live, editable copy of every entry: the Audio window (F4 → "Audio window")
-- tunes these, and "Print" writes them back out as SoundConfig lines.
local Sounds: { [string]: SoundConfig.Entry } = {}
local KeyOf: { [SoundConfig.Entry]: string } = {}
for key, entry in SoundConfig.Sounds do
	local live = table.clone(entry)
	Sounds[key] = live
	KeyOf[live] = key
end
local Mix = table.clone(SoundConfig.Mix) :: { [string]: number }
local Muted: { [string]: boolean } = { Ambience = false, Sfx = false, Music = false, Ui = false, Weather = false }
local DebugDraw = { Emitters = false }
local FADE_STEP = 1 / 30
local READY_TIMEOUT = 4 -- seconds to wait for an asset to load before dropping a one-shot

export type Handle = {
	Key: string,
	Player: AudioPlayer,
	Emitter: AudioEmitter?,
	Max: number,
	Base: number, -- the key's Volume
	Current: number, -- multiplier now
	Target: number, -- multiplier it fades to
	Rate: number, -- multiplier per second
	Pitch: number, -- multiplier of the key's Pitch
	Stopping: boolean,
	Trove: any,
	SetVolume: (self: Handle, volume: number, fade: number?) -> (),
	SetPitch: (self: Handle, pitch: number) -> (),
	Stop: (self: Handle, fade: number?) -> (),
}

type Bus = { In: AudioFader, Listener: AudioListener, Equalizer: AudioEqualizer?, Reverb: AudioReverb?, Indoor: AudioReverb? }
-- What the Audio window knows about each live emitter. Ranged: its Min/Max came
-- from code (a Loop range), so key tuning leaves its distances alone.
-- Filter: a Weather sound's own low-pass (see _weather).
type EmitterInfo = { Key: string, Min: number, Max: number, Ranged: boolean, Player: AudioPlayer, Filter: AudioEqualizer? }

local AudioController = Knit.CreateController({ Name = "AudioController" })

function AudioController:KnitInit()
	self._trove = Trove.new()
	self._buses = {} :: { [string]: Bus }
	self._handles = {} :: { [Handle]: true }
	self._emitters = {} :: { [AudioEmitter]: EmitterInfo } -- live 3D emitters (gizmos, Audio window)
	self._lastPlayed = {} :: { [string]: number }
	self._voices = {} :: { [string]: number } -- one-shots of each key playing now (MaxVoices)
	self._random = Random.new()
	self._muffle = 0
	self._reverb = "None"
	self._master = nil :: AudioFader?
	self._live = {} :: { [any]: true } -- one Trove per playing sound
	self._loadState = {} :: { [string]: string } -- asset -> "Loading" | "Ready" | "Failed"
	self._published = { Ready = false, Version = 0, Keys = {}, Mix = {} } :: any -- SoundMixService.Published
	self._draft = { Ready = false } :: any -- SoundMixService.Draft (devs)
	self._use = { Draft = Places.Current() == "SoundMix" }
	self._unsentKeys = {} :: { [string]: true } -- changed here, not yet sent to the draft
	self._unsentMix = false
	self._editedAt = {} :: { [string]: number } -- key ("" = the buses) -> when it was last changed here
	self._compare = nil :: string? -- key playing its published version
	self._compareKept = nil :: any -- that key's own values, put back afterwards
	self._trove:Add(function()
		for live in self._live do
			live:Destroy()
		end
	end)
	self:_build()
end

-- (KnitInit ends by building the graph, so other controllers can Play/Loop
-- from their KnitStart whatever order Knit starts them in.)

-- A Trove for one sound; it unregisters itself when destroyed (no growth).
function AudioController:_soundTrove(): any
	local trove = Trove.new()
	self._live[trove] = true
	trove:Add(function()
		self._live[trove] = nil
	end)
	return trove
end

---------------------------------------------------------------------------
-- Graph
---------------------------------------------------------------------------
local function wire(source: Instance, target: Instance, parent: Instance): Wire
	local w = Instance.new("Wire")
	w.SourceInstance = source
	w.TargetInstance = target
	w.Parent = parent
	return w
end

local function groupOf(bus: string): string
	return "Bus" .. bus
end

function AudioController:_build()
	local folder = self._trove:Add(Instance.new("Folder"))
	folder.Name = "GameAudio"
	folder.Parent = SoundService
	self._folder = folder

	local output = Instance.new("AudioDeviceOutput")
	output.Parent = folder
	local master = Instance.new("AudioFader")
	master.Name = "Master"
	master.Parent = folder
	wire(master, output, folder)
	self._master = master

	for _, name in SoundConfig.Buses do
		local busIn = Instance.new("AudioFader")
		busIn.Name = "BusIn_" .. name
		busIn.Parent = folder
		local last: Instance = busIn
		local equalizer, reverb, indoor = nil, nil, nil
		if name == "Weather" then
			indoor = Instance.new("AudioReverb")
			indoor.Name = "Indoor_Weather"
			indoor.Parent = folder
			wire(last, indoor, folder)
			last = indoor
		elseif name == "Ambience" or name == "Sfx" then
			equalizer = Instance.new("AudioEqualizer")
			equalizer.Name = "Muffle_" .. name
			equalizer.Parent = folder
			wire(last, equalizer, folder)
			last = equalizer
			reverb = Instance.new("AudioReverb")
			reverb.Name = "Reverb_" .. name
			reverb.Parent = folder
			wire(last, reverb, folder)
			last = reverb
		end
		wire(last, master, folder)

		local listener = Instance.new("AudioListener")
		listener.Name = "Listener_" .. name
		listener.AudioInteractionGroup = groupOf(name)
		wire(listener, busIn, folder)
		self._buses[name] = { In = busIn, Listener = listener, Equalizer = equalizer, Reverb = reverb, Indoor = indoor }
	end

	-- Listeners ride on the current camera.
	local function attach()
		local camera = Workspace.CurrentCamera
		for _, bus in self._buses do
			bus.Listener.Parent = camera or folder
		end
	end
	self._trove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), attach)
	attach()
	self._trove:Add(function()
		for _, bus in self._buses do
			bus.Listener:Destroy()
		end
	end)

	self:_applyMix()
	self:SetReverb("None")
end

function AudioController:_applyMix()
	if self._master then
		self._master.Volume = Mix.Master
	end
	for name, bus in self._buses do
		bus.In.Volume = if Muted[name] then 0 else (Mix[name] or 1)
		if bus.Equalizer then
			local cut = Mix.MuffleDb * self._muffle
			bus.Equalizer.HighGain = cut
			bus.Equalizer.MidGain = cut * 0.5
		end
		if bus.Indoor then
			bus.Indoor.DecayTime = Mix.WeatherDecay
			bus.Indoor.WetLevel = Mix.WeatherWet
		end
	end
end

---------------------------------------------------------------------------
-- Effects
---------------------------------------------------------------------------
function AudioController:SetMuffle(amount: number)
	self._muffle = math.clamp(amount, 0, 1)
	self:_applyMix()
end

function AudioController:SetReverb(preset: string)
	local settings = SoundConfig.Reverb[preset] or SoundConfig.Reverb.None
	self._reverb = if SoundConfig.Reverb[preset] then preset else "None"
	for _, bus in self._buses do
		local reverb = bus.Reverb
		if reverb then
			reverb.DecayTime = settings.DecayTime
			reverb.WetLevel = settings.WetLevel
		end
	end
end

---------------------------------------------------------------------------
-- Players
---------------------------------------------------------------------------
-- Every sound has a place in the world: a part, an attachment or a point.
-- Never the listener's own position (nil is refused with a warning).
type Target = BasePart | Attachment | Vector3
export type Range = { Min: number, Max: number }

-- A point 10 studs in front of the camera (the debug panels' Play buttons).
local function inFrontOfCamera(): Vector3
	local camera = Workspace.CurrentCamera
	return if camera then camera.CFrame.Position + camera.CFrame.LookVector * 10 else Vector3.zero
end

local warnedNoPlace: { [string]: true } = {}
-- False (and one warning per key) when a sound was given no place to play from.
local function hasPlace(key: string, at: any): boolean
	if at ~= nil then
		return true
	end
	if not warnedNoPlace[key] then
		warnedNoPlace[key] = true
		warn("[AudioController] " .. key .. " has no place in the world; every sound needs a part, attachment or point")
	end
	return false
end

-- Wires a new AudioPlayer for `entry` into an emitter at `at` (always 3D).
-- `range` overrides the key's Min/Max distances.
function AudioController:_player(entry: SoundConfig.Entry, at: Target, trove: any, range: Range?): (AudioPlayer, AudioEmitter?)
	local player = trove:Add(Instance.new("AudioPlayer"))
	player.Asset = entry.Asset
	player.Looping = entry.Loop
	player.Parent = self._folder
	local parent: Instance
	if typeof(at) == "Vector3" then
		local anchor = trove:Add(Instance.new("Attachment"))
		anchor.WorldPosition = at
		anchor.Parent = Workspace.Terrain
		parent = anchor
	else
		parent = at
	end
	local emitter = trove:Add(Instance.new("AudioEmitter"))
	emitter.AudioInteractionGroup = groupOf(entry.Bus)
	local min = math.max(if range then range.Min else entry.Min, 0)
	local max = math.max(if range then range.Max else entry.Max, min + 1)
	emitter:SetDistanceAttenuation({ [0] = 1, [min] = 1, [max] = 0 })
	emitter.Parent = parent
	local filter: AudioEqualizer? = nil
	if entry.Bus == "Weather" then
		-- Its own low-pass, set by distance each tick (_weather).
		local eq = trove:Add(Instance.new("AudioEqualizer"))
		eq.Name = "WeatherFilter"
		eq.MidRange = NumberRange.new(350, 3000)
		eq.HighGain = Mix.WeatherFarDb
		eq.MidGain = Mix.WeatherMidFarDb
		eq.Parent = emitter
		trove:Add(wire(player, eq, emitter))
		trove:Add(wire(eq, emitter, emitter))
		filter = eq
	else
		trove:Add(wire(player, emitter, emitter))
	end
	self._emitters[emitter] = { Key = KeyOf[entry] or "?", Min = min, Max = max, Ranged = range ~= nil, Player = player, Filter = filter }
	trove:Add(function()
		self._emitters[emitter] = nil
	end)
	return player, emitter
end

-- Calls `go` once the player's asset has loaded (or drops it after READY_TIMEOUT).
function AudioController:_whenReady(player: AudioPlayer, trove: any, go: () -> ())
	local asset = player.Asset
	if player.IsReady then
		self._loadState[asset] = "Ready"
		go()
		return
	end
	if self._loadState[asset] ~= "Ready" then
		self._loadState[asset] = "Loading"
	end
	trove:AddPromise(Promise.fromEvent(player:GetPropertyChangedSignal("IsReady"), function()
		return player.IsReady
	end)
		:timeout(READY_TIMEOUT)
		:andThen(function()
			self._loadState[asset] = "Ready"
			go()
		end)
		:catch(function()
			self._loadState[asset] = "Failed"
		end))
end

function AudioController:LoadState(asset: string): string?
	return self._loadState[asset]
end

function AudioController:Has(key: string): boolean
	local entry = Sounds[key]
	return entry ~= nil and entry.Asset ~= ""
end

-- options.Range overrides the key's Min/Max distances for this one play.
-- options.Force ignores Cooldown and MaxVoices (the mixer's Play buttons).
function AudioController:Play(key: string, at: Target, options: { Volume: number?, Pitch: number?, Range: Range?, Force: boolean? }?)
	local entry = Sounds[key]
	if entry == nil then
		warn("[AudioController] unknown sound key " .. key)
		return
	end
	if entry.Asset == "" or self._folder == nil or not hasPlace(key, at) then
		return
	end
	if typeof(at) == "Instance" and not at:IsDescendantOf(Workspace) then
		return
	end
	local now = time()
	local force = options ~= nil and options.Force == true
	if not force and entry.Cooldown > 0 and now - (self._lastPlayed[key] or -math.huge) < entry.Cooldown then
		return
	end
	local voices = self._voices[key] or 0
	if not force and entry.MaxVoices > 0 and voices >= entry.MaxVoices then
		return
	end
	self._lastPlayed[key] = now
	self._voices[key] = voices + 1

	local trove = self:_soundTrove()
	local player = self:_player(entry, at, trove, options and options.Range)
	player.Looping = false
	player.Volume = entry.Volume * (options and options.Volume or 1)
	local jitter = if entry.PitchJitter > 0 then self._random:NextNumber(-entry.PitchJitter, entry.PitchJitter) else 0
	player.PlaybackSpeed = math.max(entry.Pitch * (options and options.Pitch or 1) + jitter, 0.05)
	trove:Add(function()
		self._voices[key] = math.max((self._voices[key] or 1) - 1, 0)
	end)
	local function finish()
		trove:Destroy()
	end
	trove:Connect(player.Ended, finish)
	self:_whenReady(player, trove, function()
		local length = player.TimeLength
		if entry.Length > 0 and entry.Length < length then
			if entry.RandomStart then
				player.TimePosition = self._random:NextNumber(0, length - entry.Length)
			end
			length = entry.Length
		end
		player:Play()
		-- Stops a cut one-shot, and covers Ended never firing (e.g. the part streamed out).
		trove:AddPromise(Promise.delay(length / player.PlaybackSpeed + (if entry.Length > 0 then 0 else 1)):andThen(finish))
	end)
	if typeof(at) == "Instance" then
		trove:Connect(at.AncestryChanged, function()
			if not at:IsDescendantOf(Workspace) then
				finish()
			end
		end)
	end
end

local Handle = {}
Handle.__index = Handle

function Handle.SetVolume(self: Handle, volume: number, fade: number?)
	if self.Stopping then
		return
	end
	self.Target = math.max(volume, 0)
	local seconds = fade or 0
	self.Rate = if seconds > 0 then math.abs(self.Target - self.Current) / seconds else math.huge
end

function Handle.SetPitch(self: Handle, pitch: number)
	self.Pitch = pitch
	self.Player.PlaybackSpeed = math.max(Sounds[self.Key].Pitch * pitch, 0.05)
end

function Handle.Stop(self: Handle, fade: number?)
	self:SetVolume(0, fade)
	self.Stopping = true
end

function AudioController:_startLoop(handle: Handle)
	local player = handle.Player
	if player.Asset == "" then
		return
	end
	self:_whenReady(player, handle.Trove, function()
		if handle.Player ~= player then
			return -- swapped for another sound while loading
		end
		-- Start loops at a random point so many of the same hum don't phase.
		if player.TimeLength > 0 then
			player.TimePosition = self._random:NextNumber(0, player.TimeLength)
		end
		player:Play()
	end)
end

-- A loop whose key now has another sound: a fresh player takes over the old
-- one's wires, so the emitter, its filter and the handle carry on.
function AudioController:_swapPlayer(handle: Handle, asset: string)
	local old = handle.Player
	local emitter = handle.Emitter
	local player = handle.Trove:Add(Instance.new("AudioPlayer"))
	player.Asset = asset
	player.Looping = true
	player.Volume = old.Volume
	player.PlaybackSpeed = old.PlaybackSpeed
	player.Parent = self._folder
	if emitter then
		for _, child in emitter:GetChildren() do
			if child:IsA("Wire") and child.SourceInstance == old then
				child.SourceInstance = player
			end
		end
		local info = self._emitters[emitter]
		if info then
			info.Player = player
		end
	end
	handle.Player = player
	handle.Trove:Remove(old) -- destroys it
	self:_startLoop(handle)
end

function AudioController:Loop(key: string, at: Target, startVolume: number?, range: Range?): Handle?
	local entry = Sounds[key]
	if entry == nil then
		warn("[AudioController] unknown sound key " .. key)
		return nil
	end
	if self._folder == nil or not hasPlace(key, at) then
		return nil
	end
	local trove = self:_soundTrove()
	local player, emitter = self:_player(entry, at, trove, range)
	player.Looping = true
	player.PlaybackSpeed = entry.Pitch
	local volume = startVolume or 1
	local handle: Handle = setmetatable({
		Key = key,
		Player = player,
		Emitter = emitter,
		Max = if range then range.Max else entry.Max,
		Base = entry.Volume,
		Current = volume,
		Target = volume,
		Rate = math.huge,
		Pitch = 1,
		Stopping = false,
		Trove = trove,
	}, Handle) :: any
	player.Volume = entry.Volume * volume
	self._handles[handle] = true
	trove:Add(function()
		self._handles[handle] = nil
	end)
	self:_startLoop(handle)
	if typeof(at) == "Instance" then
		trove:Connect(at.AncestryChanged, function()
			if not at:IsDescendantOf(Workspace) then
				trove:Destroy()
			end
		end)
	end
	return handle
end

-- Weather sounds: the further the listener is from where one plays, the more
-- its treble and mids are cut (through the glass, then across the room).
function AudioController:_weather()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	local span = math.max(Mix.WeatherMuffleEnd - Mix.WeatherMuffleStart, 1)
	for emitter, info in self._emitters do
		local filter = info.Filter
		local parent = emitter.Parent
		if filter and parent then
			local at = if parent:IsA("Attachment") then parent.WorldPosition elseif parent:IsA("BasePart") then parent.Position else eye
			local t = math.clamp(((at - eye).Magnitude - Mix.WeatherMuffleStart) / span, 0, 1)
			t = t * (2 - t) -- eases out: most of the muffling happens in the first steps away
			filter.HighGain = Mix.WeatherNearDb + (Mix.WeatherFarDb - Mix.WeatherNearDb) * t
			filter.MidGain = Mix.WeatherMidFarDb * t
		end
	end
end

-- Fades every loop toward its target; destroys stopped loops once silent.
function AudioController:_fade(dt: number)
	for handle in self._handles do
		if handle.Current ~= handle.Target then
			local step = handle.Rate * dt
			if math.abs(handle.Target - handle.Current) <= step then
				handle.Current = handle.Target
			else
				handle.Current += if handle.Target > handle.Current then step else -step
			end
			handle.Player.Volume = handle.Base * handle.Current
		end
		if handle.Stopping and handle.Current <= 0 then
			handle.Trove:Destroy()
		end
	end
end

---------------------------------------------------------------------------
-- Live values (published mix, draft, the mixer)
---------------------------------------------------------------------------
function AudioController:Entry(key: string): SoundConfig.Entry?
	return Sounds[key]
end

function AudioController:BusMix(): { [string]: number }
	return Mix
end

function AudioController:Published(): any
	return self._published
end

function AudioController:Draft(): any
	return self._draft
end

function AudioController:UsingDraft(): boolean
	return self._use.Draft and self._draft.Ready == true
end

-- Differs from the code's values now.
function AudioController:IsChanged(key: string): boolean
	local entry = if self._compare == key then self._compareKept else Sounds[key]
	for field, value in SoundConfig.Sounds[key] do
		local now = entry[field]
		if typeof(value) == "number" then
			if math.abs(now - value) > 5e-4 then -- sliders leave rounding dust
				return true
			end
		elseif now ~= value then
			return true
		end
	end
	return false
end

function AudioController:ChangedKeys(): { string }
	local keys = {}
	for key in Sounds do
		if self:IsChanged(key) then
			table.insert(keys, key)
		end
	end
	table.sort(keys)
	return keys
end

-- A key was changed here: play it that way now, and save it to the draft.
function AudioController:Changed(key: string)
	self:_applyKey(key)
	self._editedAt[key] = time()
	if self:UsingDraft() then
		self._unsentKeys[key] = true
	end
end

function AudioController:MixChanged()
	self:_applyMix()
	self._editedAt[""] = time()
	if self:UsingDraft() then
		self._unsentMix = true
	end
end

-- The code's values with `overrides` ({ Keys, Mix }) laid over them, on
-- everything including what's playing. Values changed here a moment ago stay
-- (the server's copy may be older) unless `all`.
function AudioController:ApplyMix(overrides: any, all: boolean?)
	local now = time()
	local function settled(id: string): boolean
		return all == true or now - (self._editedAt[id] or -math.huge) > SoundMixConfig.Settle
	end
	for key, live in Sounds do
		if not settled(key) or self._unsentKeys[key] then
			continue
		end
		local fields = overrides.Keys[key] or {}
		local target = if self._compare == key then self._compareKept else live
		local changed = false
		for field, value in SoundConfig.Sounds[key] do
			local wanted = if fields[field] ~= nil then fields[field] else value
			if target[field] ~= wanted then
				target[field] = wanted
				changed = true
			end
		end
		if changed and target == live then
			self:_applyKey(key)
		end
	end
	if settled("") and not self._unsentMix then
		for name, value in SoundConfig.Mix do
			Mix[name] = overrides.Mix[name] or value
		end
		self:_applyMix()
	end
end

function AudioController:_refresh(all: boolean?)
	if self:UsingDraft() then
		self:ApplyMix(self._draft, all)
	elseif self._published.Ready then
		self:ApplyMix(self._published, all)
	end
end

-- Sends what changed since last time, as whole-key deltas.
function AudioController:_sendEdits()
	if next(self._unsentKeys) == nil and not self._unsentMix then
		return
	end
	local keys = {}
	for key in self._unsentKeys do
		local entry = (if self._compare == key then self._compareKept else Sounds[key]) :: any
		local fields = { Asset = entry.Asset, RandomStart = entry.RandomStart }
		for _, field in Rules.FieldOrder do
			fields[field] = entry[field]
		end
		keys[key] = (Rules.CleanKey(key, fields))
	end
	local mix = if self._unsentMix then (Rules.CleanMix(Mix)) else nil
	table.clear(self._unsentKeys)
	self._unsentMix = false
	self._trove:AddPromise(self._service
		:Edit(keys, mix)
		:andThen(function(ok: boolean)
			if not ok then
				warn("[AudioController] the server refused a mix change")
			end
		end)
		:catch(function(err)
			warn("[AudioController] a mix change wasn't sent: " .. tostring(err))
		end))
end

-- Hear a key's published version (or the code's, if none) without changing the draft.
function AudioController:SetCompare(key: string?)
	local before = self._compare
	if before == key then
		return
	end
	if before then
		for field, value in self._compareKept do
			(Sounds[before] :: any)[field] = value
		end
		self._compare, self._compareKept = nil, nil
		self:_applyKey(before)
	end
	if key and Sounds[key] then
		self._compareKept = table.clone(Sounds[key])
		self._compare = key
		local fields = self._published.Keys[key] or {}
		for field, value in SoundConfig.Sounds[key] do
			(Sounds[key] :: any)[field] = if fields[field] ~= nil then fields[field] else value
		end
		self:_applyKey(key)
	end
end

function AudioController:Comparing(): string?
	return self._compare
end

function AudioController:_startMix()
	self._service = Knit.GetService("SoundMixService")
	self._trove:Add(self._service.Published:Observe(function(value)
		self._published = value
		if not self:UsingDraft() then
			self:_refresh()
		end
	end))
	self._trove:Add(self._service.Draft:Observe(function(value)
		self._draft = value
		if self:UsingDraft() then
			self:_refresh()
		end
	end))
	local timer = self._trove:Add(Timer.new(SoundMixConfig.SendStep))
	self._trove:Connect(timer.Tick, function()
		self:_sendEdits()
	end)
	timer:Start()
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	local changed = false
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

local function slider(key: string, min: number, max: number, step: number): boolean
	local changed = false
	Iris.PushId(key)
	local state = IrisBind.State(Mix, key)
	if Iris.SliderNum({ key, step, min, max }, { number = state }).numberChanged() then
		Mix[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

function AudioController:_drawUseDraft()
	local draft = self._draft
	if not draft.Ready then
		Iris.Text({ "Mix: " .. (if self._published.Ready then "published version " .. self._published.Version else "code values") })
		return
	end
	if checkbox(self._use, "Draft", "Use draft (changes are saved to it)") then
		self:_sendEdits()
		self:_refresh(true)
	end
	Iris.Text({
		if self._use.Draft
			then "Mix: draft · " .. draft.Status
			else "Mix: published version " .. self._published.Version .. " (changes here aren't saved)",
	})
end

function AudioController:_drawPanel()
	local filled, total = 0, 0
	for _, entry in Sounds do
		total += 1
		if entry.Asset ~= "" then
			filled += 1
		end
	end
	local loops = 0
	for _ in self._handles do
		loops += 1
	end
	Iris.Text({ string.format("%d/%d sounds have audio · %d loops live · reverb %s", filled, total, loops, self._reverb) })

	self:_drawUseDraft()
	self:DrawMix()

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Emitters", "Live 3D emitters (cyan, radius = Max)")

	self:_drawAudition()
end

function AudioController:DrawMix()
	Iris.SeparatorText({ "Mix" })
	local changed = slider("Master", 0, 2, 0.05)
	local muted = false
	for _, name in SoundConfig.Buses do
		Iris.SameLine()
		changed = slider(name, 0, 2, 0.05) or changed
		muted = checkbox(Muted, name, "mute") or muted
		Iris.End()
	end
	changed = slider("MuffleDb", -60, 0, 1) or changed
	if changed then
		self:MixChanged()
	elseif muted then
		self:_applyMix()
	end
	Iris.SameLine()
	if Iris.Button({ if self._muffle > 0 then "Unmuffle" else "Test muffle" }).clicked() then
		self:SetMuffle(if self._muffle > 0 then 0 else 1)
	end
	for name in SoundConfig.Reverb do
		if Iris.Button({ name }).clicked() then
			self:SetReverb(name)
		end
	end
	Iris.End()
	Iris.SeparatorText({ "Weather (rain, thunder heard from inside)" })
	local weather = slider("WeatherNearDb", -60, 0, 1)
	weather = slider("WeatherFarDb", -60, 0, 1) or weather
	weather = slider("WeatherMidFarDb", -40, 0, 1) or weather
	weather = slider("WeatherMuffleStart", 0, 30, 0.5) or weather
	weather = slider("WeatherMuffleEnd", 5, 120, 1) or weather
	weather = slider("WeatherDecay", 0.1, 8, 0.1) or weather
	weather = slider("WeatherWet", -60, 0, 1) or weather
	if weather then
		self:MixChanged() -- the filters follow on the next tick
	end
	if Iris.Button({ "Reset mix" }).clicked() then
		for k, v in SoundConfig.Mix do
			Mix[k] = v
		end
		for k in Muted do
			Muted[k] = false
		end
		self:MixChanged()
	end
end

function AudioController:_drawAudition()
	Iris.SeparatorText({ "Audition (plays in front of you)" })
	local keys = {}
	for key in Sounds do
		table.insert(keys, key)
	end
	table.sort(keys)
	local group = ""
	for _, key in keys do
		local prefix = string.match(key, "^[^%.]+") or key
		if prefix ~= group then
			if group ~= "" then
				Iris.End()
			end
			group = prefix
			Iris.Tree({ prefix })
		end
		Iris.PushId(key)
		local entry = Sounds[key]
		Iris.SameLine()
		if Iris.Button({ "Play" }).clicked() then
			if entry.Loop then
				local handle = self:Loop(key, inFrontOfCamera())
				if handle then
					self._trove:AddPromise(Promise.delay(4):andThen(function()
						handle:Stop(0.5)
					end))
				end
			else
				self:Play(key, inFrontOfCamera())
			end
		end
		Iris.Text({ string.format("%s%s  [%s%s]", key, if entry.Asset == "" then "  (none)" else "", entry.Bus, if entry.Loop then ", loop" else "") })
		Iris.End()
		Iris.PopId()
	end
	if group ~= "" then
		Iris.End()
	end
end

-- Audio window settings (gizmos and the list). Distances are from the listener.
local View = {
	Gizmos = true, -- draw emitters in the world
	MinRings = true, -- green: full volume inside
	MaxRings = true, -- red: silent beyond
	Labels = true, -- key, distance and gain over each emitter
	Lines = false, -- a line from you to each audible emitter
	OnlyAudible = false, -- hide emitters you're too far from to hear
	Within = 150, -- only emitters this close (studs)
	Selected = "", -- the key being tuned
}

-- How loud an emitter is for the listener at distance d (its attenuation curve).
local function gainAt(info: EmitterInfo, d: number): number
	if d <= info.Min then
		return 1
	elseif d >= info.Max then
		return 0
	end
	return 1 - (d - info.Min) / (info.Max - info.Min)
end

local function emitterPosition(emitter: AudioEmitter): Vector3?
	local parent = emitter.Parent
	if parent and parent:IsA("BasePart") then
		return parent.Position
	elseif parent and parent:IsA("Attachment") then
		return parent.WorldPosition
	end
	return nil
end

local function listenerPosition(): Vector3
	local camera = Workspace.CurrentCamera
	return if camera then camera.CFrame.Position else Vector3.zero
end

function AudioController:_drawGizmos()
	if not ((DebugDraw.Emitters or View.Gizmos) and Ceive.Enabled ~= false) then
		return
	end
	local me = listenerPosition()
	for emitter, info in self._emitters do
		local position = emitterPosition(emitter)
		if position == nil or emitter.Name == "" then
			continue
		end
		local d = (position - me).Magnitude
		local gain = gainAt(info, d)
		if d > View.Within or (View.OnlyAudible and gain <= 0) then
			continue
		end
		local selected = info.Key == View.Selected
		local flat = CFrame.new(position) * CFrame.Angles(math.pi / 2, 0, 0)
		Ceive.PushProperty("Color3", if selected then Color3.fromRGB(255, 220, 60) else Color3.fromRGB(80, 220, 255))
		Ceive.Sphere:Draw(CFrame.new(position), if selected then 0.8 else 0.4, 12, 360) -- (CFrame, radius, subdivisions, degrees)
		if View.MinRings and info.Min > 0 then
			Ceive.PushProperty("Color3", Color3.fromRGB(90, 230, 120))
			Ceive.Circle:Draw(flat, info.Min, 32, 360)
		end
		if View.MaxRings then
			Ceive.PushProperty("Color3", Color3.fromRGB(240, 90, 80))
			Ceive.Circle:Draw(flat, info.Max, 48, 360)
		end
		if View.Lines and gain > 0 then
			Ceive.PushProperty("Color3", Color3.fromRGB(200, 200, 255))
			Ceive.Ray:Draw(me - Vector3.new(0, 1.5, 0), position) -- from just below your eye
		end
		if View.Labels then
			Ceive.PushProperty("Color3", Color3.new(1, 1, 1))
			local playing = if info.Player.IsPlaying then "" else " (stopped)"
			Ceive.Text:Draw(position + Vector3.new(0, 1.5, 0), string.format("%s  %.0f st  %d%%%s", info.Key, d, math.round(gain * 100), playing), 13)
		end
	end
end

-- Pushes a key's tuned settings onto everything of it that's alive now.
function AudioController:_applyKey(key: string)
	local entry = Sounds[key]
	for emitter, info in self._emitters do
		if info.Key == key and not info.Ranged then
			info.Min = math.max(entry.Min, 0)
			info.Max = math.max(entry.Max, info.Min + 1)
			emitter:SetDistanceAttenuation({ [0] = 1, [info.Min] = 1, [info.Max] = 0 })
		end
	end
	for handle in self._handles do
		if handle.Key == key then
			handle.Base = entry.Volume
			handle.Player.Volume = entry.Volume * handle.Current
			handle.Player.PlaybackSpeed = math.max(entry.Pitch * handle.Pitch, 0.05)
			if handle.Player.Asset ~= entry.Asset and not handle.Stopping then
				self:_swapPlayer(handle, entry.Asset)
			end
		end
	end
end

-- One key as a SoundConfig line: only the fields that differ from the defaults.
local FIELD_ORDER = { "Asset", "Bus", "Volume", "Loop", "Pitch", "PitchJitter", "Min", "Max", "Cooldown", "Length", "RandomStart", "MaxVoices" }
local function configLine(key: string): string
	local entry = Sounds[key] :: any
	local defaults = SoundConfig.Defaults :: any
	local parts = {}
	for _, field in FIELD_ORDER do
		local value = entry[field]
		if field == "Asset" or value ~= defaults[field] then
			local text = if typeof(value) == "string"
				then string.format("%q", value)
				elseif typeof(value) == "number" then string.format("%g", math.round(value * 1000) / 1000)
				else tostring(value)
			table.insert(parts, field .. " = " .. text)
		end
	end
	return string.format('\t["%s"] = { %s },', key, table.concat(parts, ", "))
end

function AudioController:ConfigLine(key: string): string
	return configLine(key)
end

-- Sliders for one key. True on a frame something changed.
function AudioController:DrawKeyEditor(key: string): boolean
	local entry = Sounds[key] :: any
	local changed = false
	if self._compare == key then
		Iris.Text({ "Playing the published version. Turn compare off to change it." })
		return false
	end
	IrisBind.Push("edit" .. key)
	for _, field in Rules.FieldOrder do
		local limits = Rules.Fields[field]
		changed = IrisBind.Slider(entry, field, field, limits.Min, limits.Max, limits.Step) or changed
	end
	changed = IrisBind.Checkbox(entry, "RandomStart", "Start at a random point (with Length)") or changed
	IrisBind.Pop()
	if changed then
		self:Changed(key)
	end
	return changed
end

-- A key back to the code's values.
function AudioController:ResetKey(key: string)
	for field, value in SoundConfig.Sounds[key] do
		(Sounds[key] :: any)[field] = value
	end
	self:Changed(key)
end

function AudioController:_drawAudioWindow()
	local me = listenerPosition()
	-- Live emitters, nearest first.
	local rows = {}
	for emitter, info in self._emitters do
		local position = emitterPosition(emitter)
		if position then
			local d = (position - me).Magnitude
			if d <= View.Within and not (View.OnlyAudible and gainAt(info, d) <= 0) then
				table.insert(rows, { Info = info, Distance = d })
			end
		end
	end
	table.sort(rows, function(a, b)
		return a.Distance < b.Distance
	end)
	local count = 0
	for _ in self._emitters do
		count += 1
	end
	Iris.Text({ string.format("%d live emitters · %d shown within %d studs · you at %.0f, %.0f, %.0f", count, #rows, View.Within, me.X, me.Y, me.Z) })

	Iris.SeparatorText({ "Gizmos" })
	Iris.SameLine()
	checkbox(View, "Gizmos", "Draw")
	checkbox(View, "MinRings", "Min (green)")
	checkbox(View, "MaxRings", "Max (red)")
	checkbox(View, "Labels", "Labels")
	checkbox(View, "Lines", "Lines to you")
	Iris.End()
	Iris.SameLine()
	checkbox(View, "OnlyAudible", "Only audible")
	Iris.PushId("Within")
	local within = Iris.State(View.Within)
	if Iris.SliderNum({ "Show within (studs)", 5, 10, 1000 }, { number = within }).numberChanged() then
		View.Within = within:get()
	end
	Iris.PopId()
	Iris.End()

	Iris.SeparatorText({ "Emitters (click one to tune its key)" })
	for i = 1, math.min(#rows, 30) do
		local row = rows[i]
		local info = row.Info
		Iris.PushId("row" .. i)
		local label = string.format(
			"%s%-26s %5.0f st  gain %3d%%  min %g  max %g%s%s",
			if info.Key == View.Selected then "▶ " else "  ",
			info.Key,
			row.Distance,
			math.round(gainAt(info, row.Distance) * 100),
			info.Min,
			info.Max,
			if info.Ranged then "  (range from code)" else "",
			if info.Player.IsPlaying then "" else "  stopped"
		)
		if Iris.Button({ label }).clicked() then
			View.Selected = info.Key
		end
		Iris.PopId()
	end
	if #rows > 30 then
		Iris.Text({ string.format("… and %d more (narrow 'Show within')", #rows - 30) })
	end

	Iris.SeparatorText({ "Tune" })
	local key = View.Selected
	local entry = Sounds[key]
	if entry == nil then
		Iris.Text({ "Click an emitter above to tune its sound." })
	else
		Iris.Text({ string.format("%s  [%s%s]%s", key, entry.Bus, if entry.Loop then ", loop" else "", if self:IsChanged(key) then "  · changed" else "") })
		self:DrawKeyEditor(key)
		Iris.SameLine()
		if Iris.Button({ "Play in front of me" }).clicked() then
			local camera = Workspace.CurrentCamera
			if camera then
				if entry.Loop then
					local handle = self:Loop(key, inFrontOfCamera())
					if handle then
						self._trove:AddPromise(Promise.delay(4):andThen(function()
							handle:Stop(0.5)
						end))
					end
				else
					self:Play(key, inFrontOfCamera())
				end
			end
		end
		if Iris.Button({ "Reset this key" }).clicked() then
			self:ResetKey(key)
		end
		if Iris.Button({ "Print this key" }).clicked() then
			print("[Audio] SoundConfig line:\n" .. configLine(key))
		end
		Iris.End()
	end

	Iris.SeparatorText({ "Copy out" })
	Iris.SameLine()
	if Iris.Button({ "Print changed keys" }).clicked() then
		local keys = {}
		keys = self:ChangedKeys()
		if #keys == 0 then
			print("[Audio] Nothing changed yet.")
		else
			local lines = {}
			for _, k in keys do
				table.insert(lines, configLine(k))
			end
			print("[Audio] " .. #keys .. " changed SoundConfig line(s), paste over the old ones:\n" .. table.concat(lines, "\n"))
		end
	end
	if Iris.Button({ "Print keys playing near me" }).clicked() then
		local seen, lines = {}, {}
		for _, row in rows do
			if not seen[row.Info.Key] then
				seen[row.Info.Key] = true
				table.insert(lines, configLine(row.Info.Key))
			end
		end
		print("[Audio] SoundConfig lines for the emitters shown:\n" .. table.concat(lines, "\n"))
	end
	if Iris.Button({ "Reset all" }).clicked() then
		for _, k in self:ChangedKeys() do
			self:ResetKey(k)
		end
	end
	Iris.End()
end

function AudioController:KnitStart()
	local fadeTimer = self._trove:Add(Timer.new(FADE_STEP))
	self._trove:Connect(fadeTimer.Tick, function()
		self:_fade(FADE_STEP)
		self:_weather()
	end)
	self._trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	fadeTimer:StartNow()
	self:_startMix()
	self._trove:Add(Knit.GetController("DebugPanelController"):Register("Audio", function()
		self:_drawPanel()
	end))
	self._trove:Add(Knit.GetController("DebugPanelController"):RegisterWindow("Audio", function()
		self:_drawAudioWindow()
	end))
end

function AudioController:Destroy()
	self._trove:Destroy()
end

return AudioController
