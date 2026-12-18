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
	      -> Master fader -> AudioDeviceOutput
	  Every sound is 3D: AudioPlayer -> AudioEmitter (same interaction group)
	  on the part, or on an Attachment at a position; distance from SoundConfig
	  Min/Max (or a Loop's range). A sound with no source (at = nil) plays from
	  an AudioHead attachment that follows the camera, so nothing is 2D.

	API:
	  Play(key, at: BasePart | Attachment | Vector3 | nil, options?) one-shot
	      options: { Volume: number?, Pitch: number? } (multipliers)
	  Loop(key, at?, startVolume?, range?: { Min, Max }) -> Handle
	      Handle:SetVolume(v, fadeSeconds?) (multiplier of the key's Volume)
	      Handle:SetPitch(p) (multiplier of the key's Pitch)
	      Handle:Stop(fadeSeconds?) (destroys it once faded)
	  SetMuffle(amount 0..1)   low-pass on Ambience + Sfx (hidden, behind doors)
	  SetReverb(preset)         SoundConfig.Reverb preset name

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
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)

local Sounds = SoundConfig.Sounds
local Mix = table.clone(SoundConfig.Mix) :: { [string]: number }
local Muted: { [string]: boolean } = { Ambience = false, Sfx = false, Music = false, Ui = false }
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
	Stopping: boolean,
	Trove: any,
	SetVolume: (self: Handle, volume: number, fade: number?) -> (),
	SetPitch: (self: Handle, pitch: number) -> (),
	Stop: (self: Handle, fade: number?) -> (),
}

type Bus = { In: AudioFader, Listener: AudioListener, Equalizer: AudioEqualizer?, Reverb: AudioReverb? }

local AudioController = Knit.CreateController({ Name = "AudioController" })

function AudioController:KnitInit()
	self._trove = Trove.new()
	self._buses = {} :: { [string]: Bus }
	self._handles = {} :: { [Handle]: true }
	self._emitters = {} :: { [AudioEmitter]: number } -- live 3D emitters -> Max (gizmo)
	self._lastPlayed = {} :: { [string]: number }
	self._voices = {} :: { [string]: number } -- one-shots of each key playing now (MaxVoices)
	self._random = Random.new()
	self._muffle = 0
	self._reverb = "None"
	self._master = nil :: AudioFader?
	self._live = {} :: { [any]: true } -- one Trove per playing sound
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
		local equalizer, reverb = nil, nil
		if name == "Ambience" or name == "Sfx" then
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
		self._buses[name] = { In = busIn, Listener = listener, Equalizer = equalizer, Reverb = reverb }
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
type Target = BasePart | Attachment | Vector3 | nil
export type Range = { Min: number, Max: number }

-- Where sounds with no source play: an attachment that follows the camera, so
-- every sound is 3D (heard "in your head" when it has nowhere better to be).
function AudioController:_headAnchor(): Attachment
	local head = self._head
	if head == nil or head.Parent == nil then
		head = Instance.new("Attachment")
		head.Name = "AudioHead"
		head.Parent = Workspace.Terrain
		self._trove:Add(head)
		self._head = head
	end
	local camera = Workspace.CurrentCamera
	if camera then
		head.WorldPosition = camera.CFrame.Position
	end
	return head
end

-- Wires a new AudioPlayer for `entry` into an emitter at `at` (always 3D; nil
-- means the listener's head). `range` overrides the key's Min/Max distances.
function AudioController:_player(entry: SoundConfig.Entry, at: Target, trove: any, range: Range?): (AudioPlayer, AudioEmitter?)
	local player = trove:Add(Instance.new("AudioPlayer"))
	player.Asset = entry.Asset
	player.Looping = entry.Loop
	player.Parent = self._folder
	if at == nil then
		at = self:_headAnchor()
	end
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
	trove:Add(wire(player, emitter, emitter))
	self._emitters[emitter] = max
	trove:Add(function()
		self._emitters[emitter] = nil
	end)
	return player, emitter
end

-- Calls `go` once the player's asset has loaded (or drops it after READY_TIMEOUT).
local function whenReady(player: AudioPlayer, trove: any, go: () -> ())
	if player.IsReady then
		go()
		return
	end
	trove:AddPromise(Promise.fromEvent(player:GetPropertyChangedSignal("IsReady"), function()
		return player.IsReady
	end)
		:timeout(READY_TIMEOUT)
		:andThen(go)
		:catch(function() end))
end

function AudioController:Has(key: string): boolean
	local entry = Sounds[key]
	return entry ~= nil and entry.Asset ~= ""
end

function AudioController:Play(key: string, at: Target, options: { Volume: number?, Pitch: number? }?)
	local entry = Sounds[key]
	if entry == nil then
		warn("[AudioController] unknown sound key " .. key)
		return
	end
	if entry.Asset == "" or self._folder == nil then
		return
	end
	if typeof(at) == "Instance" and not at:IsDescendantOf(Workspace) then
		return
	end
	local now = time()
	if entry.Cooldown > 0 and now - (self._lastPlayed[key] or -math.huge) < entry.Cooldown then
		return
	end
	local voices = self._voices[key] or 0
	if entry.MaxVoices > 0 and voices >= entry.MaxVoices then
		return
	end
	self._lastPlayed[key] = now
	self._voices[key] = voices + 1

	local trove = self:_soundTrove()
	local player = self:_player(entry, at, trove)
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
	whenReady(player, trove, function()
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
	local entry = Sounds[self.Key]
	self.Player.PlaybackSpeed = math.max(entry.Pitch * pitch, 0.05)
end

function Handle.Stop(self: Handle, fade: number?)
	self:SetVolume(0, fade)
	self.Stopping = true
end

function AudioController:Loop(key: string, at: Target, startVolume: number?, range: Range?): Handle?
	local entry = Sounds[key]
	if entry == nil then
		warn("[AudioController] unknown sound key " .. key)
		return nil
	end
	if self._folder == nil then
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
		Stopping = false,
		Trove = trove,
	}, Handle) :: any
	player.Volume = entry.Volume * volume
	self._handles[handle] = true
	trove:Add(function()
		self._handles[handle] = nil
	end)
	if entry.Asset ~= "" then
		whenReady(player, trove, function()
			-- Start loops at a random point so many of the same hum don't phase.
			if player.TimeLength > 0 then
				player.TimePosition = self._random:NextNumber(0, player.TimeLength)
			end
			player:Play()
		end)
	end
	if typeof(at) == "Instance" then
		trove:Connect(at.AncestryChanged, function()
			if not at:IsDescendantOf(Workspace) then
				trove:Destroy()
			end
		end)
	end
	return handle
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
-- Debug
---------------------------------------------------------------------------
local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	local changed = false
	Iris.PushId(key)
	local state = Iris.State(target[key])
	if state:get() ~= target[key] then
		state:set(target[key])
	end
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
	local state = Iris.State(Mix[key])
	if state:get() ~= Mix[key] then
		state:set(Mix[key])
	end
	if Iris.SliderNum({ key, step, min, max }, { number = state }).numberChanged() then
		Mix[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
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

	Iris.SeparatorText({ "Mix" })
	local changed = slider("Master", 0, 2, 0.05)
	for _, name in SoundConfig.Buses do
		Iris.SameLine()
		changed = slider(name, 0, 2, 0.05) or changed
		changed = checkbox(Muted, name, "mute") or changed
		Iris.End()
	end
	changed = slider("MuffleDb", -60, 0, 1) or changed
	if changed then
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
	if Iris.Button({ "Reset mix" }).clicked() then
		for k, v in SoundConfig.Mix do
			Mix[k] = v
		end
		for k in Muted do
			Muted[k] = false
		end
		self:_applyMix()
	end

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Emitters", "Live 3D emitters (cyan, radius = Max)")

	Iris.SeparatorText({ "Audition (plays 2D; grey = no sound yet)" })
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
				local handle = self:Loop(key, nil)
				if handle then
					self._trove:AddPromise(Promise.delay(4):andThen(function()
						handle:Stop(0.5)
					end))
				end
			else
				self:Play(key, nil)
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

function AudioController:_drawGizmos()
	if not (DebugDraw.Emitters and Ceive.Enabled ~= false) then
		return
	end
	Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
	for emitter, max in self._emitters do
		local parent = emitter.Parent
		local position = if parent and parent:IsA("BasePart")
			then parent.Position
			elseif parent and parent:IsA("Attachment") then parent.WorldPosition
			else nil
		if position then
			Ceive.Sphere:Draw(position, 0.4, 8, 8)
			Ceive.Circle:Draw(CFrame.new(position) * CFrame.Angles(math.pi / 2, 0, 0), max, 24, 360)
		end
	end
end

function AudioController:KnitStart()
	local fadeTimer = self._trove:Add(Timer.new(FADE_STEP))
	self._trove:Connect(fadeTimer.Tick, function()
		self:_fade(FADE_STEP)
	end)
	self._trove:Connect(RunService.RenderStepped, function()
		self:_headAnchor() -- keep "no source" sounds on the listener
		self:_drawGizmos()
	end)
	fadeTimer:StartNow()
	self._trove:Add(Knit.GetController("DebugPanelController"):Register("Audio", function()
		self:_drawPanel()
	end))
end

function AudioController:Destroy()
	self._trove:Destroy()
end

return AudioController
