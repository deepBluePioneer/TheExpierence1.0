--!strict
--[[
	SpeakerController (client): room music from the ceiling speakers.

	Speakers are parts tagged Speaker (built by LevelBuilder "Audio"), with
	attributes Room (the AmbienceZone room they belong to) and SoundKey (a
	Music.* key in SoundConfig), and an "Emitter" attachment the sound plays
	from, in 3D on the Music bus.

	On a Timer (CHECK_STEP):
	  - every speaker in the room you're in (AmbienceController:CurrentRoom())
	    fades up; the rest fade out, so music never bleeds through walls
	  - the music ducks toward DuckLevel as the nearest tentacle ball comes
	    within DuckFar..DuckNear studs, so the chase sounds take over

	Loops are created on first entry to a room and kept (faded to 0) after.

	Debug window (F4) section "Room music": the room, the duck amount, the
	tunables, and a gizmo of every speaker (green = playing).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Tags = require(ReplicatedStorage.Source.Tags)

local CHECK_STEP = 0.25

local Defaults = table.freeze({
	Enabled = true,
	Volume = 1, -- multiplier on every speaker's key volume
	FadeIn = 3, -- seconds
	FadeOut = 2,
	DuckNear = 25, -- ball this close: music at DuckLevel
	DuckFar = 70, -- ball beyond this: no ducking
	DuckLevel = 0.15,
})
local Tuning = table.clone(Defaults) :: { [string]: any }
local DebugDraw = { Speakers = false }

local TUNING = {
	{ "Volume", 0, 2, 0.05 },
	{ "FadeIn", 0, 10, 0.25 },
	{ "FadeOut", 0, 10, 0.25 },
	{ "DuckNear", 0, 100, 1 },
	{ "DuckFar", 0, 200, 1 },
	{ "DuckLevel", 0, 1, 0.05 },
}

type Speaker = { Part: BasePart, Room: string, Key: string, Emitter: Attachment, Handle: any?, Playing: boolean }

local SpeakerController = Knit.CreateController({ Name = "SpeakerController" })

function SpeakerController:KnitInit()
	self._trove = Trove.new()
	self._speakers = {} :: { [BasePart]: Speaker }
	self._room = nil :: string?
	self._duck = 1
end

function SpeakerController:_onAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._speakers[instance] then
		return
	end
	local room = instance:GetAttribute("Room")
	local key = instance:GetAttribute("SoundKey")
	local emitter = instance:FindFirstChild("Emitter")
	if typeof(room) ~= "string" or typeof(key) ~= "string" then
		return
	end
	self._speakers[instance] = {
		Part = instance,
		Room = room,
		Key = key,
		Emitter = if emitter and emitter:IsA("Attachment") then emitter else (nil :: any),
		Handle = nil,
		Playing = false,
	}
end

function SpeakerController:_onRemoved(instance: Instance)
	local speaker = self._speakers[instance :: BasePart]
	if speaker then
		self._speakers[instance :: BasePart] = nil
		if speaker.Handle then
			speaker.Handle:Stop(0)
		end
	end
end

-- 1 with no ball near, down to DuckLevel within DuckNear.
function SpeakerController:_duckAmount(eye: Vector3): number
	local nearest = math.huge
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
			nearest = math.min(nearest, (ball.Position - eye).Magnitude)
		end
	end
	local span = math.max(Tuning.DuckFar - Tuning.DuckNear, 1)
	local t = math.clamp((nearest - Tuning.DuckNear) / span, 0, 1)
	return Tuning.DuckLevel + (1 - Tuning.DuckLevel) * t
end

function SpeakerController:_step()
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	self._room = self._ambience:CurrentRoom()
	self._duck = self:_duckAmount(camera.CFrame.Position)
	for _, speaker in self._speakers do
		local on = Tuning.Enabled and speaker.Room == self._room
		if on and speaker.Handle == nil then
			speaker.Handle = self._audio:Loop(speaker.Key, speaker.Emitter or speaker.Part, 0)
		end
		speaker.Playing = on
		if speaker.Handle then
			local target = if on then Tuning.Volume * self._duck else 0
			speaker.Handle:SetVolume(target, if on then Tuning.FadeIn else Tuning.FadeOut)
		end
	end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
local function checkbox(target: { [string]: any }, key: string, label: string)
	Iris.PushId(key)
	local state = Iris.State(target[key])
	if state:get() ~= target[key] then
		state:set(target[key])
	end
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
	end
	Iris.PopId()
end

function SpeakerController:_drawPanel()
	local count, playing = 0, 0
	for _, speaker in self._speakers do
		count += 1
		if speaker.Playing then
			playing += 1
		end
	end
	Iris.Text({ string.format("Room: %s   speakers %d (%d playing)   duck x%.2f", self._room or "-", count, playing, self._duck) })
	checkbox(Tuning, "Enabled", "Room music")
	checkbox(DebugDraw, "Speakers", "Speaker gizmos (green playing, grey idle)")
	for _, e in TUNING do
		Iris.PushId(e[1])
		local state = Iris.State(Tuning[e[1]])
		if state:get() ~= Tuning[e[1]] then
			state:set(Tuning[e[1]])
		end
		if Iris.SliderNum({ e[1], e[4], e[2], e[3] }, { number = state }).numberChanged() then
			Tuning[e[1]] = state:get()
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Defaults do
			Tuning[k] = v
		end
	end
end

function SpeakerController:_drawGizmos()
	if not (DebugDraw.Speakers and Ceive.Enabled ~= false) then
		return
	end
	for _, speaker in self._speakers do
		Ceive.PushProperty("Color3", if speaker.Playing then Color3.fromRGB(80, 230, 120) else Color3.fromRGB(150, 150, 150))
		Ceive.Sphere:Draw(speaker.Part.Position, 3, 12, 12)
		Ceive.Text:Draw(speaker.Part.Position - Vector3.new(0, 2, 0), speaker.Key, 13)
	end
end

function SpeakerController:KnitStart()
	self._audio = Knit.GetController("AudioController")
	self._ambience = Knit.GetController("AmbienceController")

	self._trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Speaker), function(instance)
		self:_onAdded(instance)
	end)
	self._trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Speaker), function(instance)
		self:_onRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.Speaker) do
		self:_onAdded(instance)
	end

	local timer = self._trove:Add(Timer.new(CHECK_STEP))
	self._trove:Connect(timer.Tick, function()
		self:_step()
	end)
	timer:StartNow()

	local panel = Knit.GetController("DebugPanelController")
	self._trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	self._trove:Add(panel:Register("Room music", function()
		self:_drawPanel()
	end))
end

return SpeakerController
