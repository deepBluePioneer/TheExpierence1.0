--!strict
--[[
	AmbienceController (client): room sound for Chapter 1.

	Rooms are parts tagged AmbienceZone (built by LevelBuilder "Audio"), with
	attributes Room, Bed (a SoundConfig key) and Reverb (a SoundConfig.Reverb
	preset). Each becomes a ZoneRoot zone (Zone.fromRegion, kept outside
	Workspace so it never blocks raycasts).

	On a Timer (CHECK_STEP) it finds the room the camera is in (the smallest
	zone containing it, so doorway overlaps pick the room you're entering):
	  - the room's bed fades up and the others fade out (Mix.FadeTime)
	  - AudioController reverb switches to the room's preset
	  - every OneShotMin..OneShotMax seconds a random creak / drip / thud /
	    pipe plays at a random point in that room, OneShotMinDistance+ away

	Debug window (F4) section "Ambience": current room, switches, one-shot
	timing, gizmo of the zones.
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
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)

local CHECK_STEP = 0.25

local Defaults = table.freeze({
	Beds = true,
	OneShots = true,
	OneShotMin = 8, -- seconds between random one-shots
	OneShotMax = 20,
	OneShotMinDistance = 12, -- studs from you, at least
	BedShare = 0.55, -- volume of each of a room's four bed emitters
	BedHeight = 8, -- studs above the floor the bed emitters sit
})
local Tuning = table.clone(Defaults) :: { [string]: any }
local DebugDraw = { Zones = false }

-- Which one-shots each room likes (weights). No drips: the random dripping was
-- taken out (2026-12-18).
local ONE_SHOTS: { [string]: { { any } } } = {
	Warehouse = { { "Ambience.Creak", 3 }, { "Ambience.Pipe", 3 }, { "Ambience.Thud", 2 } },
	Atrium = { { "Ambience.Creak", 2 }, { "Ambience.Thud", 1 } },
	GreatHall = { { "Ambience.Creak", 3 }, { "Ambience.Thud", 2 } },
	Greenhouse = { { "Ambience.Creak", 1 } },
	HallOfLegends = { { "Ambience.Creak", 3 } }, -- old timbers settling
	Default = { { "Ambience.Creak", 3 }, { "Ambience.Pipe", 1 }, { "Ambience.Thud", 1 } },
}

type Room = { Part: BasePart, Zone: any, Name: string, Bed: string, Reverb: string, Volume: number, CFrame: CFrame, Size: Vector3 }

local AmbienceController = Knit.CreateController({ Name = "AmbienceController" })

function AmbienceController:KnitInit()
	self._trove = Trove.new()
	self._rooms = {} :: { [BasePart]: Room }
	self._beds = {} :: { [Room]: { any } } -- room -> its bed's AudioController loop handles (3D)
	self._current = nil :: Room?
	self._nextOneShot = 0
	self._random = Random.new()
end

function AmbienceController:_onZoneAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._rooms[instance] then
		return
	end
	local bed = instance:GetAttribute("Bed")
	local reverb = instance:GetAttribute("Reverb")
	self._rooms[instance] = {
		Part = instance,
		Zone = Zone.fromRegion(instance.CFrame, instance.Size),
		Name = tostring(instance:GetAttribute("Room") or instance.Name),
		Bed = if typeof(bed) == "string" then bed else "Ambience.Corridor",
		Reverb = if typeof(reverb) == "string" then reverb else "Room",
		Volume = instance.Size.X * instance.Size.Y * instance.Size.Z,
		CFrame = instance.CFrame,
		Size = instance.Size,
	}
end

function AmbienceController:_onZoneRemoved(instance: Instance)
	local room = self._rooms[instance :: BasePart]
	if room then
		self._rooms[instance :: BasePart] = nil
		room.Zone:destroy()
		if self._current == room then
			self._current = nil
		end
	end
end

function AmbienceController:_roomAt(position: Vector3): Room?
	local best: Room? = nil
	for _, room in self._rooms do
		if (best == nil or room.Volume < best.Volume) and room.Zone:findPoint(position) == true then
			best = room
		end
	end
	return best
end

-- The room the camera is in (its AmbienceZone Room name), or nil.
function AmbienceController:CurrentRoom(): string?
	local room = self._current
	return if room then room.Name else nil
end

-- A room's bed: four 3D emitters spread over the room's quarters, loud
-- anywhere inside it and fading out over the next room or so, so the room
-- sounds around you instead of in your head.
function AmbienceController:_bedFor(room: Room): { any }
	local handles = self._beds[room]
	if handles then
		return handles
	end
	handles = {}
	local size = room.Size
	local reach = math.max(size.X, size.Z)
	local range = { Min = math.max(reach * 0.3, 8), Max = math.sqrt(size.X ^ 2 + size.Z ^ 2) * 0.5 + 40 }
	local y = -size.Y / 2 + math.min(Tuning.BedHeight, size.Y * 0.5)
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		local position = room.CFrame:PointToWorldSpace(Vector3.new(corner.X * size.X / 4, y, corner.Y * size.Z / 4))
		local handle = self._audio:Loop(room.Bed, position, 0, range)
		if handle then
			table.insert(handles, handle)
		end
	end
	self._beds[room] = handles
	return handles
end

function AmbienceController:_pickOneShot(room: Room): string
	local list = ONE_SHOTS[room.Name] or ONE_SHOTS.Default
	local total = 0
	for _, e in list do
		total += e[2]
	end
	local roll = self._random:NextNumber(0, total)
	for _, e in list do
		roll -= e[2]
		if roll <= 0 then
			return e[1]
		end
	end
	return list[1][1]
end

function AmbienceController:_step()
	local camera = Workspace.CurrentCamera
	if camera == nil then
		return
	end
	local eye = camera.CFrame.Position
	local room = self:_roomAt(eye)
	local fade = SoundConfig.Mix.FadeTime

	if room ~= self._current then
		self._current = room
		self._audio:SetReverb(if room then room.Reverb else "None")
	end
	local wanted = if room and Tuning.Beds then room else nil
	if wanted then
		self:_bedFor(wanted)
	end
	for bedRoom, handles in self._beds do
		if bedRoom == wanted then
			for _, handle in handles do
				handle:SetVolume(Tuning.BedShare, fade)
			end
		else
			for _, handle in handles do
				handle:Stop(fade) -- fades out, then frees itself
			end
			self._beds[bedRoom] = nil
		end
	end

	local now = time()
	if room and Tuning.OneShots and now >= self._nextOneShot then
		self._nextOneShot = now + self._random:NextNumber(Tuning.OneShotMin, math.max(Tuning.OneShotMax, Tuning.OneShotMin))
		local half = room.Size / 2
		local point = eye
		for _ = 1, 6 do -- a few tries for a spot far enough away
			local local_ = Vector3.new(
				self._random:NextNumber(-half.X, half.X),
				self._random:NextNumber(-half.Y * 0.2, half.Y * 0.8),
				self._random:NextNumber(-half.Z, half.Z)
			)
			point = room.CFrame:PointToWorldSpace(local_)
			if (point - eye).Magnitude >= Tuning.OneShotMinDistance then
				break
			end
		end
		self._audio:Play(self:_pickOneShot(room), point)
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

local SLIDERS = {
	{ "OneShotMin", 1, 60, 0.5 },
	{ "OneShotMax", 1, 90, 0.5 },
	{ "OneShotMinDistance", 0, 60, 1 },
	{ "BedShare", 0, 1, 0.05 },
	{ "BedHeight", 0, 30, 1 },
}

function AmbienceController:_drawPanel()
	local room = self._current
	Iris.Text({ if room then string.format("In: %s  (bed %s, reverb %s)", room.Name, room.Bed, room.Reverb) else "In: no ambience zone" })
	checkbox(Tuning, "Beds", "Room beds")
	checkbox(Tuning, "OneShots", "Random one-shots")
	for _, e in SLIDERS do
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
	if Iris.Button({ "One-shot now" }).clicked() then
		self._nextOneShot = 0
	end
	Iris.SameLine()
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Defaults do
			Tuning[k] = v
		end
	end
	Iris.End()
	checkbox(DebugDraw, "Zones", "Ambience zones (blue; current = yellow)")
end

function AmbienceController:_drawGizmos()
	if not (DebugDraw.Zones and Ceive.Enabled ~= false) then
		return
	end
	for _, room in self._rooms do
		local current = room == self._current
		Ceive.PushProperty("Color3", if current then Color3.fromRGB(255, 220, 60) else Color3.fromRGB(80, 160, 255))
		Ceive.Box:Draw(room.CFrame, room.Size, false)
		Ceive.Text:Draw(room.CFrame.Position + Vector3.new(0, room.Size.Y / 2 - 2, 0), room.Name .. " · " .. room.Reverb, 13)
	end
end

function AmbienceController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.AmbienceZone) do
		self:_onZoneAdded(instance)
	end
	trove:Add(function()
		for part in self._rooms do
			self:_onZoneRemoved(part)
		end
		for _, handles in self._beds do
			for _, handle in handles do
				handle:Stop()
			end
		end
	end)

	local timer = trove:Add(Timer.new(CHECK_STEP))
	trove:Connect(timer.Tick, function()
		self:_step()
	end)
	timer:StartNow()
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Ambience", function()
		self:_drawPanel()
	end))
end

function AmbienceController:Destroy()
	self._trove:Destroy()
end

return AmbienceController
