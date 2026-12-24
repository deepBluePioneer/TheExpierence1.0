--!strict
--[[
	StormController (client, cosmetics only; every place)

	The thunderstorm seen and heard through the museum's windows (Chapter 1)
	and the Hub's reception windows and skylight. StormService
	announces each lightning strike on Workspace attributes (StormStrikeAt,
	StormStrikeSeed, StormStrikePower, StormStrikeDistance, StormStrikeId); every
	client computes the same flash from them, so all players see it together.

	Windows are parts tagged StormWindow (LevelBuilder "Windows"): window glass
	(Kind "Window") or a sky point over a glass roof (Kind "Roof"). Each holds:
	  Flash  an ObjectValue -> the window's FlashSource part, whose SpotLight is
	         aimed into the room
	  Rain   an Attachment for the rain-on-glass (or rain-on-roof) loop
	Parts tagged RainEmitter hold a ParticleEmitter of rain outside the glass.

	On a strike:
	  - every window within MaxDistance pulses its SpotLight 1..Pulses times;
	    the nearest ShadowWindows cast shadows, so the window bars fall across
	    the floor
	  - the outdoor ambient flashes toward white (the grounds and sky light up)
	  - thunder follows after ThunderDelayMin..ThunderDelayMax: a close crack,
	    a far rumble, or a muffled one deep inside, away from any window
	Rain: the RainLoops nearest windows within RainRange play rain on the glass,
	their emitters rain, and a faint distant-rain bed plays everywhere. The rain
	gusts (GustAmount / GustPeriod) and surges after a strike (StrikeSwell);
	the sounds are on the Weather bus, muffled by distance (AudioController).

	Debug window (F4) section "Storm": strike now, storm on/off, tuning and
	gizmos (windows, rain, shadow casters).
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local StormConfig = require(ReplicatedStorage.Source.Shared.StormConfig)

local SCAN_STEP = 0.5 -- seconds between nearest-window scans

local Tuning = table.clone(StormConfig) :: { [string]: any }
local DebugDraw = { Enabled = false, Windows = true, Rain = true, Shadows = true }
local Switches = { Flash = true, Thunder = true, Rain = true }

local TUNING = {
	{ "FlashBrightness", 0, 40, 0.25 },
	{ "FlashRange", 10, 100, 1 },
	{ "FlashAngle", 20, 120, 1 },
	{ "RoofBrightness", 0, 40, 0.25 },
	{ "RoofRange", 20, 160, 1 },
	{ "FlashLength", 0.2, 2, 0.05 },
	{ "Pulses", 1, 6, 1 },
	{ "OutdoorFlash", 0, 1, 0.05 },
	{ "ShadowWindows", 0, 16, 1 },
	{ "MaxDistance", 50, 400, 5 },
	{ "ThunderDelayMin", 0, 3, 0.05 },
	{ "ThunderDelayMax", 0.5, 8, 0.1 },
	{ "NearDelay", 0, 4, 0.05 },
	{ "ThunderWindows", 1, 12, 1 },
	{ "ThunderHear", 10, 300, 1 },
	{ "OutsideHear", 5, 150, 1 },
	{ "RainRange", 20, 150, 1 },
	{ "RainLoops", 0, 12, 1 },
	{ "ParticleRate", 0, 400, 5 },
	{ "RainFade", 1, 80, 1 },
	{ "OtherRoomGain", 0, 1, 0.05 },
	{ "GustAmount", 0, 1, 0.05 },
	{ "GustPeriod", 2, 40, 0.5 },
	{ "StrikeSwell", 0, 1.5, 0.05 },
	{ "StrikeSwellTime", 1, 30, 0.5 },
}
local GIZMO_GROUPS = {
	{ "Windows", "Windows and sky points (blue)" },
	{ "Rain", "Rain loops and emitters running (cyan)" },
	{ "Shadows", "Windows casting shadows (yellow)" },
}

type Window = {
	Part: BasePart,
	Light: SpotLight?,
	Rain: Attachment?,
	Room: string,
	Kind: string,
	Distance: number,
	Shadow: boolean,
}
-- Strength 0..1 eases toward Target each frame, so rain fades in and out at the
-- edge of its range instead of popping. BaseRate / BaseAlpha: the emitter's own
-- rate and transparency at full strength.
type Emitter = {
	Part: BasePart,
	Emitter: ParticleEmitter?,
	Strength: number,
	Target: number,
	Applied: number,
	BaseRate: number,
	Share: number, -- of ParticleRate: a small box needs fewer drops (its attribute, or 1)
	BaseAlpha: NumberSequence?,
}
type Pulse = { Start: number, Length: number, Amp: number }

local StormController = Knit.CreateController({ Name = "StormController" })

function StormController:KnitInit()
	self._trove = Trove.new()
	self._windows = {} :: { [BasePart]: Window }
	self._emitters = {} :: { [BasePart]: Emitter }
	self._loops = {} :: { [BasePart]: { any } } -- window part -> its rain sound handles
	self._pulses = {} :: { Pulse }
	self._strikeAt = -math.huge
	self._power = 0
	self._flash = 0
	self._baseOutdoor = Lighting.OutdoorAmbient
	self._outdoorTouched = false
	self._lastStrike = -math.huge
	self._intensity = 1 -- the rain's gust level now (loops and drops follow it)
end

---------------------------------------------------------------------------
-- Tagged parts
---------------------------------------------------------------------------
function StormController:_addWindow(instance: Instance)
	if not instance:IsA("BasePart") then
		return
	end
	local link = instance:FindFirstChild("Flash")
	local source = if link and link:IsA("ObjectValue") then link.Value else nil
	local light = source and source:FindFirstChildWhichIsA("SpotLight")
	local rain = instance:FindFirstChild("Rain")
	local room = instance:GetAttribute("Room")
	local kind = instance:GetAttribute("Kind")
	self._windows[instance] = {
		Part = instance,
		Light = light,
		Rain = if rain and rain:IsA("Attachment") then rain else nil,
		Room = if typeof(room) == "string" then room else "",
		Kind = if typeof(kind) == "string" then kind else "Window",
		Distance = math.huge,
		Shadow = false,
	}
end

function StormController:_removeWindow(instance: Instance)
	local window = self._windows[instance :: BasePart]
	if not window then
		return
	end
	self._windows[instance :: BasePart] = nil
	self:_stopLoops(window.Part, 0.5)
end

function StormController:_stopLoops(part: BasePart, fade: number)
	for _, handle in self._loops[part] or {} do
		handle:Stop(fade)
	end
	self._loops[part] = nil
end

-- Eases each rain emitter's strength toward its target (about a second for a
-- full fade) and applies it as a drop rate and a transparency.
local FADE_PER_SECOND = 1.2
local function fadedAlpha(base: NumberSequence?, strength: number): NumberSequence
	local keys = {}
	for _, k in (if base then base.Keypoints else { NumberSequenceKeypoint.new(0, 0), NumberSequenceKeypoint.new(1, 0) }) do
		table.insert(keys, NumberSequenceKeypoint.new(k.Time, 1 - (1 - k.Value) * strength))
	end
	return NumberSequence.new(keys)
end

function StormController:_fadeRain(dt: number)
	local step = FADE_PER_SECOND * dt
	for _, record in self._emitters do
		local emitter = record.Emitter
		if emitter then
			local s = record.Strength
			s = if s < record.Target then math.min(s + step, record.Target) else math.max(s - step, record.Target)
			record.Strength = s
			-- Applied: the strength x gust level last written; only rewrite on a real change.
			local level = s * self._intensity
			if math.abs(level - record.Applied) > 0.02 or (s == 0 and record.Applied ~= 0) then
				record.Applied = if s == 0 then 0 else level
				emitter.Enabled = s > 0
				local base = if emitter.Name == "Rain" then Tuning.ParticleRate * record.Share else record.BaseRate
				emitter.Rate = base * level
				emitter.Transparency = fadedAlpha(record.BaseAlpha, s)
			end
		end
	end
end

function StormController:_addEmitter(instance: Instance)
	if instance:IsA("BasePart") then
		local emitter = instance:FindFirstChildWhichIsA("ParticleEmitter")
		self._emitters[instance] = {
			Part = instance,
			Emitter = emitter,
			Strength = 0,
			Target = 0,
			Applied = -1,
			BaseRate = if emitter then emitter.Rate else 0,
			Share = instance:GetAttribute("Share") or 1,
			BaseAlpha = if emitter then emitter.Transparency else nil,
		}
		if emitter then
			emitter.Enabled = false
		end
	end
end

function StormController:_removeEmitter(instance: Instance)
	self._emitters[instance :: BasePart] = nil
end

-- How loud a window's storm is where you stand: full in its own room, OtherRoomGain
-- when it's in another room and heard through the walls.
function StormController:_through(window: Window): number
	local here = self._ambience and self._ambience:CurrentRoom()
	if here == nil or window.Room == here then
		return 1
	end
	return Tuning.OtherRoomGain
end

---------------------------------------------------------------------------
-- Strikes
---------------------------------------------------------------------------
function StormController:_onStrike()
	local at = Workspace:GetAttribute("StormStrikeAt")
	local seed = Workspace:GetAttribute("StormStrikeSeed")
	local power = Workspace:GetAttribute("StormStrikePower")
	local distance = Workspace:GetAttribute("StormStrikeDistance")
	if typeof(at) ~= "number" or typeof(seed) ~= "number" or typeof(power) ~= "number" or typeof(distance) ~= "number" then
		return
	end
	-- Pulses: the first is the brightest, the rest flicker after it.
	local rng = Random.new(seed)
	local linger = Workspace:GetAttribute("StormStrikeLinger")
	local stretch = if typeof(linger) == "number" then math.max(linger, 0.25) else 1
	local pulses: { Pulse } = {}
	local count = rng:NextInteger(1, math.max(1, math.floor(Tuning.Pulses)))
	local start = 0
	for i = 1, count do
		table.insert(pulses, { Start = start, Length = rng:NextNumber(0.05, 0.14) * stretch, Amp = if i == 1 then 1 else rng:NextNumber(0.35, 0.9) })
		start += rng:NextNumber(0.06, math.max(0.08, Tuning.FlashLength / count)) * stretch
	end
	self._pulses = pulses
	self._strikeAt = at
	self._power = power
	self._lastStrike = at

	-- Thunder: later and softer the further away the strike was.
	local delay = Tuning.ThunderDelayMin + (Tuning.ThunderDelayMax - Tuning.ThunderDelayMin) * distance
	local untilThunder = math.max(0, at - Workspace:GetServerTimeNow()) + delay
	self._trove:AddPromise(Promise.delay(untilThunder):andThen(function()
		self:_thunder(delay, power)
	end))
end

function StormController:_thunder(delay: number, power: number)
	if not Switches.Thunder then
		return
	end
	local key = if delay < Tuning.NearDelay then "Storm.ThunderNear" else "Storm.ThunderFar"
	-- Each window is its own thunder emitter: the clap sounds from the nearest
	-- few windows you're within earshot of, and nowhere else (deep inside the
	-- building, away from every window, you don't hear it).
	local near: { Window } = {}
	for _, window in self._windows do
		if window.Distance <= Tuning.ThunderHear and window.Part.Parent ~= nil then
			table.insert(near, window)
		end
	end
	table.sort(near, function(a, b)
		return a.Distance < b.Distance
	end)
	local count = math.min(#near, Tuning.ThunderWindows)
	-- Several windows together shouldn't be louder than one big clap.
	local share = (0.4 + 0.6 * power) / math.sqrt(math.max(count, 1))
	for i = 1, count do
		local window = near[i]
		local gain = share * self:_through(window)
		if gain > 0.01 then
			self._audio:Play(key, window.Rain or window.Part, { Volume = gain, Range = { Min = 12, Max = Tuning.ThunderHear } })
		end
	end
end

-- 0..~1.5: how bright the flash is `t` seconds after the strike.
function StormController:_flashAt(t: number): number
	if t < 0 then
		return 0
	end
	local f = 0
	for _, pulse in self._pulses do
		local dt = t - pulse.Start
		if dt >= 0 then
			f += pulse.Amp * math.exp(-dt / pulse.Length)
		end
	end
	return f
end

---------------------------------------------------------------------------
-- Per frame: the flash
---------------------------------------------------------------------------
function StormController:_step()
	local now = Workspace:GetServerTimeNow()
	local f = if Switches.Flash then self:_flashAt(now - self._strikeAt) * self._power else 0
	if f < 0.01 then
		f = 0
	end
	local was = self._flash
	self._flash = f
	if f == 0 and was == 0 then
		return
	end
	for _, window in self._windows do
		local light = window.Light
		if light then
			local lit = f > 0 and window.Distance <= Tuning.MaxDistance
			light.Enabled = lit
			if lit then
				local roof = window.Kind == "Roof"
				light.Brightness = (if roof then Tuning.RoofBrightness else Tuning.FlashBrightness) * f
				light.Range = if roof then Tuning.RoofRange else Tuning.FlashRange
				light.Angle = if roof then 90 else Tuning.FlashAngle
				light.Shadows = window.Shadow
			end
		end
	end
	-- The grounds and sky light up too.
	if f > 0 then
		self._outdoorTouched = true
		Lighting.OutdoorAmbient = self._baseOutdoor:Lerp(Color3.fromRGB(200, 210, 235), math.clamp(f * Tuning.OutdoorFlash, 0, 1))
	elseif self._outdoorTouched then
		self._outdoorTouched = false
		Lighting.OutdoorAmbient = self._baseOutdoor
	end
end

---------------------------------------------------------------------------
-- Every SCAN_STEP: nearest windows, shadows, rain
---------------------------------------------------------------------------
function StormController:_scan()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye = camera.CFrame.Position
	local enabled = Workspace:GetAttribute("StormEnabled") ~= false
	local list: { Window } = {}
	for _, window in self._windows do
		window.Distance = (window.Part.Position - eye).Magnitude
		table.insert(list, window)
	end
	table.sort(list, function(a, b)
		return a.Distance < b.Distance
	end)

	-- Shadows only from the nearest few windows (and never from a far one).
	for i, window in list do
		window.Shadow = i <= Tuning.ShadowWindows and window.Distance <= Tuning.MaxDistance
	end

	-- Gusts: a slow swell and ease, and a surge after each strike.
	local now = Workspace:GetServerTimeNow()
	local swell = Tuning.StrikeSwell * math.max(0, 1 - (now - self._lastStrike) / math.max(Tuning.StrikeSwellTime, 0.1))
	local wave = math.clamp(math.noise(now / math.max(Tuning.GustPeriod, 0.5), 7.3) * 2, -1, 1)
	self._intensity = math.clamp(1 + Tuning.GustAmount * wave + swell, 0.15, 2)
	for part, handles in self._loops do
		local window = self._windows[part]
		local level = self._intensity * (if window then self:_through(window) else 1)
		for _, handle in handles do
			handle:SetVolume(level, SCAN_STEP * 1.5)
		end
	end

	-- Rain on the glass at the nearest windows.
	local wanted: { [BasePart]: Window } = {}
	if enabled and Switches.Rain then
		local n = 0
		for _, window in list do
			if n >= Tuning.RainLoops or window.Distance > Tuning.RainRange then
				break
			end
			if window.Rain then
				wanted[window.Part] = window
				n += 1
			end
		end
	end
	for part in self._loops do
		if not wanted[part] then
			self:_stopLoops(part, 1.5)
		end
	end
	-- Each window is its own rain emitter: the patter on its glass, plus the
	-- downpour outside coming in through it. Both fade out a few dozen studs in.
	for part, window in wanted do
		if not self._loops[part] then
			local handles = {}
			local key = if window.Kind == "Roof" then "Storm.RainRoof" else "Storm.RainGlass"
			local patter = self._audio:Loop(key, window.Rain, 0)
			if patter then
				table.insert(handles, patter)
			end
			if Tuning.OutsideRain then
				local range = { Min = math.min(8, Tuning.OutsideHear - 1), Max = Tuning.OutsideHear }
				local outside = self._audio:Loop("Storm.RainDistant", window.Rain, 0, range)
				if outside then
					table.insert(handles, outside)
				end
			end
			for _, handle in handles do
				handle:SetVolume(self._intensity * self:_through(window), 2)
			end
			self._loops[part] = handles
		end
	end

	-- Raindrops outside the glass near you.
	-- Rain particles: each emitter's target strength is 1 inside RainRange and
	-- falls to 0 over the next RainFade studs; _fadeRain eases toward it.
	for _, record in self._emitters do
		if record.Emitter then
			local d = (record.Part.Position - eye).Magnitude
			local on = enabled and Switches.Rain
			record.Target = if on then math.clamp(1 - (d - Tuning.RainRange) / math.max(Tuning.RainFade, 1), 0, 1) else 0
		end
	end
end

---------------------------------------------------------------------------
-- Gizmos and debug window
---------------------------------------------------------------------------
function StormController:_drawGizmos()
	if not DebugDraw.Enabled then
		return
	end
	for _, window in self._windows do
		if DebugDraw.Windows then
			Ceive.PushProperty("Color3", Color3.fromRGB(80, 140, 255))
			Ceive.Box:Draw(window.Part.CFrame, window.Part.Size + Vector3.one * 0.2, false)
			Ceive.Text:Draw(window.Part.Position + Vector3.new(0, window.Part.Size.Y / 2 + 1, 0), string.format("%s %s %.0f", window.Room, window.Kind, window.Distance), 11)
		end
		if DebugDraw.Shadows and window.Shadow then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
			Ceive.Box:Draw(window.Part.CFrame, window.Part.Size + Vector3.one * 0.6, false)
		end
		if DebugDraw.Rain and self._loops[window.Part] and window.Rain then
			Ceive.PushProperty("Color3", Color3.fromRGB(60, 230, 255))
			Ceive.Sphere:Draw(CFrame.new(window.Rain.WorldPosition), 1, 8, 360)
		end
	end
	if DebugDraw.Rain then
		Ceive.PushProperty("Color3", Color3.fromRGB(60, 230, 255))
		for _, record in self._emitters do
			if record.Emitter and record.Emitter.Enabled then
				Ceive.Box:Draw(record.Part.CFrame, record.Part.Size, false)
			end
		end
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	return IrisBind.Checkbox(target, key, label)
end

-- Stops every window's rain sounds; the next scan starts them again with the
-- current settings (their distances are fixed when a loop starts).
function StormController:_restartRain()
	for part in self._loops do
		self:_stopLoops(part, 0.5)
	end
end

function StormController:_drawPanel()
	local windows, roofs, loops = 0, 0, 0
	for _, window in self._windows do
		if window.Kind == "Roof" then
			roofs += 1
		else
			windows += 1
		end
	end
	for _ in self._loops do
		loops += 1
	end
	local since = Workspace:GetServerTimeNow() - self._lastStrike
	Iris.Text({ string.format("%d windows, %d sky points, %d rain loops; storm %s", windows, roofs, loops, if Workspace:GetAttribute("StormEnabled") == false then "OFF" else "on") })
	Iris.Text({ if since < 1e6 then string.format("last strike %.0f s ago (power %.2f), flash %.2f", since, self._power, self._flash) else "no strike yet" })
	Iris.SameLine()
	if Iris.Button({ "Strike now" }).clicked() then
		self._service:StrikeNow()
	end
	if Iris.Button({ "Big strike" }).clicked() then
		self._service:StrikeNow(1)
	end
	if Iris.Button({ "Storm on/off" }).clicked() then
		self._service:SetEnabled(Workspace:GetAttribute("StormEnabled") == false)
	end
	Iris.End()

	checkbox(Switches, "Flash", "Lightning flashes")
	checkbox(Switches, "Thunder", "Thunder")
	checkbox(Switches, "Rain", "Rain")

	Iris.SeparatorText({ "Strike interval (server)" })
	Iris.PushId("Interval")
	local minState = Iris.State(Tuning.IntervalMin)
	local maxState = Iris.State(Tuning.IntervalMax)
	local changed = Iris.SliderNum({ "IntervalMin", 1, 2, 120 }, { number = minState }).numberChanged()
	changed = Iris.SliderNum({ "IntervalMax", 1, 2, 240 }, { number = maxState }).numberChanged() or changed
	if changed then
		Tuning.IntervalMin, Tuning.IntervalMax = minState:get(), math.max(minState:get(), maxState:get())
		self._service:SetInterval(Tuning.IntervalMin, Tuning.IntervalMax)
	end
	Iris.PopId()

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Tuning" })
	if checkbox(Tuning, "OutsideRain", "Downpour through each window") then
		self:_restartRain()
	end
	for _, entry in TUNING do
		local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
		Iris.PushId(key)
		local state = IrisBind.State(Tuning, key)
		if Iris.SliderNum({ key, increment, min, max }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
			if key == "OutsideHear" then
				self:_restartRain()
			end
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in StormConfig do
			Tuning[key] = value
		end
		self._service:SetInterval(Tuning.IntervalMin, Tuning.IntervalMax)
	end
end

---------------------------------------------------------------------------
function StormController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("StormService")
	-- Only places with room zones have it (Chapters); the Hub is one room.
	local hasAmbience, ambience = pcall(Knit.GetController, "AmbienceController")
	self._ambience = if hasAmbience then ambience else nil

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.StormWindow), function(instance)
		self:_addWindow(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.StormWindow), function(instance)
		self:_removeWindow(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.StormWindow) do
		self:_addWindow(instance)
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.RainEmitter), function(instance)
		self:_addEmitter(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.RainEmitter), function(instance)
		self:_removeEmitter(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.RainEmitter) do
		self:_addEmitter(instance)
	end

	trove:Connect(Workspace:GetAttributeChangedSignal("StormStrikeId"), function()
		self:_onStrike()
	end)
	trove:Connect(Lighting:GetPropertyChangedSignal("OutdoorAmbient"), function()
		if self._flash == 0 and not self._outdoorTouched then
			self._baseOutdoor = Lighting.OutdoorAmbient -- someone else changed the base (the grade)
		end
	end)

	local scan = trove:Add(Timer.new(SCAN_STEP))
	scan.Tick:Connect(function()
		self:_scan()
	end)
	scan:StartNow()

	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_step()
		self:_fadeRain(dt)
		self:_drawGizmos()
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Storm", function()
		self:_drawPanel()
	end))
	trove:Add(function()
		Lighting.OutdoorAmbient = self._baseOutdoor
	end)
end

function StormController:Destroy()
	self._trove:Destroy()
end

return StormController
