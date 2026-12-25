--!strict
--[[
	LightingController (client, cosmetics only)

	Flickering lamps: parts tagged FlickerLight (a glowing panel with a
	PointLight). Attribute FlickerStyle picks how it misbehaves:
	  Steady  - doesn't, and makes no hum (a generated museum's lamps)
	  Buzz    - faint constant wobble
	  Stutter - wobble plus the odd burst of rapid on/off
	  Dying   - stutters, and sometimes goes dark for a few seconds and sputters back
	Any lamp near the tentacle ball flickers hard on top of its style.

	Swaying chandeliers: Models tagged Chandelier. The part named "Mount" stays on
	the ceiling; every other part swings as one pendulum from the Mount's bottom,
	so its candle lights throw moving shadows. They swing harder when the ball
	is underneath.

	Everything is computed from workspace:GetServerTimeNow() and each object's
	seed (LightFlicker), so all players see the same flicker and sway without
	any networking. Changes are local: the server never sees them.

	Shadow budget: every fixture light (parts tagged LightFixture, lights
	with WantsShadow) can cast shadows, but Future renders a shadow map per
	casting light, so every ShadowRefresh seconds only the ShadowBudget best
	lights for the camera cast: lights whose range reaches the camera first,
	then the nearest, favouring those in front. Only Shadows is touched, so
	flicker, sway and light switches are unaffected.

	Debug window (F4) section "Lights": tuning sliders, on/off switches and
	gizmos (lamp state, chandelier pivots, ball range, shadow casters). Each
	room's Ambient is in the "Room grade" section (GradeController).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Timer = require(ReplicatedStorage.Packages.timer)

local Tags = require(ReplicatedStorage.Source.Tags)
local LightingConfig = require(ReplicatedStorage.Source.Shared.LightingConfig)
local LightFlicker = require(ReplicatedStorage.Source.Shared.LightFlicker)
local FixtureGlow = require(ReplicatedStorage.Source.Shared.FixtureGlow)
local ViewCull = require(script.Parent.Parent.Parent.Components.ViewCull)

local Tuning = table.clone(LightingConfig)
local TUNING = {
	{ "BuzzAmount", 0, 1, 0.01 },
	{ "BuzzRate", 0, 40, 0.5 },
	{ "WindowTime", 1, 20, 0.25 },
	{ "StutterChance", 0, 1, 0.01 },
	{ "StutterTime", 0, 4, 0.05 },
	{ "StutterRate", 2, 60, 1 },
	{ "DropoutChance", 0, 1, 0.01 },
	{ "DropoutTime", 0, 10, 0.1 },
	{ "SputterTime", 0, 4, 0.05 },
	{ "BallRange", 0, 120, 1 },
	{ "BallFlicker", 0, 1, 0.01 },
	{ "DarkColorBlend", 0, 1, 0.01 },
	{ "SwayDegrees", 0, 30, 0.25 },
	{ "SwayNearBallDegrees", 0, 45, 0.25 },
	{ "SwayPeriod", 0.5, 15, 0.1 },
	{ "CandleFlicker", 0, 1, 0.01 },
	{ "MaxDistance", 50, 1000, 10 },
	{ "ShadowBudget", 0, 96, 1 },
	{ "ShadowRefresh", 0.05, 2, 0.05 },
	{ "ShadowReach", 0, 200, 5 },
}

local Switches = { Flicker = true, Sway = true, BallReacts = true }

local DebugDraw = { Enabled = false, Lamps = true, Chandeliers = true, BallRange = false, Shadows = true }
local GIZMO_GROUPS = {
	{ "Shadows", "Lights casting shadows now (yellow)" },
	{ "Lamps", "Flicker lamps: lit (green) to dark (red), style label" },
	{ "Chandeliers", "Chandelier pivot and chain (cyan)" },
	{ "BallRange", "Ball flicker range (magenta)" },
}

local DARK = Color3.fromRGB(30, 26, 22)
local STYLES = { Steady = true, Buzz = true, Stutter = true, Dying = true }
local LAMP_SOUND_RANGE = 24 -- studs: lamps closer than this hum (SoundConfig Light.Buzz Max is 22)

type Lamp = {
	Part: BasePart,
	Light: Light?,
	BaseBrightness: number,
	BaseColor: Color3,
	Seed: number,
	Style: LightFlicker.Style,
	Factor: number,
	Range: number, -- how far its light reaches (for ViewCull)
	Buzz: any?, -- AudioController loop while you're near
	Glows: { FixtureGlow.Glow }, -- its glass, shade or lens, flickering with it
}

type Chandelier = {
	Model: Model,
	Pivot: CFrame,
	Parts: { BasePart },
	Offsets: { CFrame },
	Lights: { { Light: Light, Base: number, Seed: number } },
	Seed: number,
	Length: number,
}

local LightingController = Knit.CreateController({ Name = "LightingController" })

function LightingController:KnitInit()
	self._trove = Trove.new()
	self._lamps = {} :: { [Instance]: Lamp }
	self._chandeliers = {} :: { [Instance]: Chandelier }
	self._balls = {} :: { BasePart }
	self._loud = {} :: { Vector3 } -- where the balls are that make lamps flicker
	self._fixtures = {} :: { [BasePart]: { Light } } -- LightFixture part -> its WantsShadow lights
	self._casting = {} :: { [Light]: boolean }
	self._fixtureLights = 0
end

---------------------------------------------------------------------------
-- Shadow budget
---------------------------------------------------------------------------
function LightingController:_addFixture(instance: Instance)
	if not instance:IsA("BasePart") or self._fixtures[instance] then
		return
	end
	local lights = {}
	for _, d in instance:GetChildren() do
		if d:IsA("Light") and d:GetAttribute("WantsShadow") == true then
			d.Shadows = false -- the budget turns it on
			table.insert(lights, d)
		end
	end
	self._fixtures[instance] = lights
	self._fixtureLights += #lights
end

function LightingController:_removeFixture(instance: Instance)
	local lights = self._fixtures[instance :: BasePart]
	if lights then
		self._fixtures[instance :: BasePart] = nil
		self._fixtureLights -= #lights
		for _, light in lights do
			self._casting[light] = nil
		end
	end
end

-- Pick the lights that cast shadows this refresh.
function LightingController:_pickShadows()
	local camera = Workspace.CurrentCamera
	if not camera then
		return
	end
	local eye, look = camera.CFrame.Position, camera.CFrame.LookVector
	local reach = Tuning.ShadowReach
	ViewCull.Refresh()
	local candidates: { { Light: Light, Score: number } } = {}
	for holder, lights in self._fixtures do
		local offset = holder.Position - eye
		local distance = offset.Magnitude
		for _, light in lights do
			if not light.Enabled or light.Brightness < 0.05 then
				continue
			end
			local range = (light :: any).Range :: number
			if distance > range + reach then
				continue
			end
			-- A light none of whose reach is on screen casts no shadow you could see.
			if not ViewCull.Sees(holder.Position, range) then
				continue
			end
			-- Reaching the camera first (negative), then nearest; things
			-- behind you matter half as much (a negative score halves, a
			-- positive one doubles: times 2 on both put those behind you first).
			local inFront = if distance > 0.1 then offset:Dot(look) / distance else 1
			local gap = distance - range
			local score = if inFront >= 0 then gap elseif gap < 0 then gap / 2 else gap * 2
			table.insert(candidates, { Light = light, Score = score })
		end
	end
	table.sort(candidates, function(a, b)
		return a.Score < b.Score
	end)
	local budget = math.floor(Tuning.ShadowBudget)
	local wanted: { [Light]: boolean } = {}
	for i = 1, math.min(budget, #candidates) do
		wanted[candidates[i].Light] = true
	end
	for light in self._casting do
		if not wanted[light] then
			light.Shadows = false
			self._casting[light] = nil
		end
	end
	for light in wanted do
		if not self._casting[light] then
			light.Shadows = true
			self._casting[light] = true
		end
	end
end

local function seedFor(instance: Instance, position: Vector3): number
	local seed = instance:GetAttribute("FlickerSeed")
	if typeof(seed) == "number" then
		return seed
	end
	-- Position-based, so every client derives the same seed.
	return math.floor(position.X * 3.1 + position.Y * 7.7 + position.Z * 1.3) % 10007 + 1
end

---------------------------------------------------------------------------
-- Lamps
---------------------------------------------------------------------------
function LightingController:_addLamp(instance: Instance)
	if not instance:IsA("BasePart") or self._lamps[instance] then
		return
	end
	local style = instance:GetAttribute("FlickerStyle")
	local light = instance:FindFirstChildWhichIsA("Light")
	self._lamps[instance] = {
		Part = instance,
		Light = light,
		BaseBrightness = if light then light.Brightness else 1,
		BaseColor = instance.Color,
		Seed = seedFor(instance, instance.Position),
		Style = if typeof(style) == "string" and STYLES[style] then style :: any else "Buzz",
		Factor = 1,
		Range = if light then math.max((light :: any).Range, 8) else 16,
		Buzz = nil,
		Glows = {},
	}
	for _, glow in FixtureGlow.Of(instance) do
		if not glow.IsHolder then
			table.insert(self._lamps[instance].Glows, glow)
		end
	end
end

function LightingController:_removeLamp(instance: Instance)
	local lamp = self._lamps[instance]
	if lamp then
		self._lamps[instance] = nil
		if lamp.Buzz then
			lamp.Buzz:Stop()
			lamp.Buzz = nil
		end
		self:_applyLamp(lamp, 1) -- leave it as built
	end
end

function LightingController:_applyLamp(lamp: Lamp, factor: number)
	if math.abs(factor - lamp.Factor) < 0.01 then
		return
	end
	lamp.Factor = factor
	if lamp.Light then
		lamp.Light.Brightness = lamp.BaseBrightness * factor
	end
	local dark = (1 - factor) * Tuning.DarkColorBlend
	lamp.Part.Color = lamp.BaseColor:Lerp(DARK, dark)
	for _, glow in lamp.Glows do
		glow.Part.Color = glow.OnColor:Lerp(DARK, dark)
	end
end

---------------------------------------------------------------------------
-- Chandeliers
---------------------------------------------------------------------------
function LightingController:_addChandelier(instance: Instance)
	if not instance:IsA("Model") or self._chandeliers[instance] then
		return
	end
	local mount = instance:FindFirstChild("Mount")
	if not (mount and mount:IsA("BasePart")) then
		return
	end
	local pivot = CFrame.new(mount.Position - Vector3.new(0, mount.Size.Y / 2, 0))
	local record: Chandelier = {
		Model = instance,
		Pivot = pivot,
		Parts = {},
		Offsets = {},
		Lights = {},
		Seed = seedFor(instance, pivot.Position),
		Length = 0,
	}
	for _, d in instance:GetDescendants() do
		if d:IsA("BasePart") and d ~= mount then
			table.insert(record.Parts, d)
			table.insert(record.Offsets, pivot:ToObjectSpace(d.CFrame))
			record.Length = math.max(record.Length, pivot.Position.Y - d.Position.Y)
		elseif d:IsA("Light") then
			table.insert(record.Lights, { Light = d, Base = d.Brightness, Seed = #record.Lights + record.Seed * 3 })
		end
	end
	self._chandeliers[instance] = record
end

function LightingController:_removeChandelier(instance: Instance)
	local record = self._chandeliers[instance]
	if record then
		self._chandeliers[instance] = nil
		self:_poseChandelier(record, 0, 0) -- hang straight again
	end
end

function LightingController:_poseChandelier(record: Chandelier, ax: number, az: number)
	local swing = record.Pivot * CFrame.Angles(ax, 0, az)
	local cframes = table.create(#record.Parts)
	for i, offset in record.Offsets do
		cframes[i] = swing * offset
	end
	Workspace:BulkMoveTo(record.Parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
end

---------------------------------------------------------------------------
-- Per frame
---------------------------------------------------------------------------
function LightingController:_closeness(position: Vector3): number
	if not Switches.BallReacts or Tuning.BallRange <= 0 then
		return 0
	end
	local best = 0
	for _, at in self._loud do
		local d = (at - position).Magnitude
		best = math.max(best, 1 - d / Tuning.BallRange)
	end
	return best
end

-- Lamps within LAMP_SOUND_RANGE get a buzz loop; it stops once you're further away.
function LightingController:_lampSound(lamp: Lamp, distance: number)
	if distance <= LAMP_SOUND_RANGE and lamp.Buzz == nil then
		lamp.Buzz = self._audio:Loop("Light.Buzz", lamp.Part, 0)
	elseif distance > LAMP_SOUND_RANGE + 4 and lamp.Buzz then
		lamp.Buzz:Stop(0.3)
		lamp.Buzz = nil
	end
end

function LightingController:_step()
	local t = Workspace:GetServerTimeNow()
	local camera = Workspace.CurrentCamera
	local eye = if camera then camera.CFrame.Position else Vector3.zero
	local far = Tuning.MaxDistance

	-- The balls, and where the ones are that make lamps flicker (read once a
	-- frame, not once a lamp).
	local balls, loud = self._balls, self._loud
	table.clear(balls)
	table.clear(loud)
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
			table.insert(balls, ball)
			if ball:GetAttribute("HuntQuiet") ~= true then -- (quiet: it stalks someone and mustn't give itself away)
				table.insert(loud, ball.Position)
			end
		end
	end
	ViewCull.Refresh()
	local all, stepped = 0, 0

	for _, lamp in self._lamps do
		-- Switched off (LightSwitchController): no flicker work, no hum.
		if lamp.Light and not lamp.Light.Enabled then
			if lamp.Buzz then
				lamp.Buzz:Stop(0.2)
				lamp.Buzz = nil
			end
			lamp.Factor = -1 -- re-apply the flicker colour when it comes back on
			if #lamp.Glows > 0 then
				table.clear(lamp.Glows) -- and re-read its glass then (it may have streamed in since)
			end
			continue
		end
		if lamp.Factor == -1 then
			for _, glow in FixtureGlow.Of(lamp.Part) do
				if not glow.IsHolder then
					table.insert(lamp.Glows, glow)
				end
			end
		end
		local distance = (lamp.Part.Position - eye).Magnitude
		if lamp.Style ~= "Steady" then
			self:_lampSound(lamp, distance) -- (a steady one is a good lamp: it doesn't hum)
		end
		if distance > far then
			continue
		end
		all += 1
		-- Out of sight, with none of its light on screen and too far to hear
		-- its spark: left as it is. Flicker comes from the clock, so it is
		-- right again the frame it is seen.
		if distance > LAMP_SOUND_RANGE * 2 and not ViewCull.Sees(lamp.Part.Position, lamp.Range) then
			continue
		end
		stepped += 1
		local closeness = self:_closeness(lamp.Part.Position)
		local factor = if Switches.Flicker then LightFlicker.Factor(lamp.Seed, lamp.Style, t, Tuning, closeness) else 1
		local before = lamp.Factor
		self:_applyLamp(lamp, factor)
		-- Sounds: the buzz swells as it flickers; a spark on a hard drop,
		-- crackle when the ball is what's doing it.
		if lamp.Buzz then
			lamp.Buzz:SetVolume(0.5 + (1 - math.clamp(factor, 0, 1)) * 1.5, 0.05)
		end
		if before >= 0.6 and factor < 0.3 and distance < LAMP_SOUND_RANGE * 2 then
			self._audio:Play(if closeness > 0.4 then "Light.Crackle" else "Light.Spark", lamp.Part)
		end
	end

	ViewCull.Count("Lamps", stepped, all)

	for _, record in self._chandeliers do
		if (record.Pivot.Position - eye).Magnitude > far then
			continue
		end
		local body = record.Pivot.Position - Vector3.new(0, record.Length, 0)
		local closeness = self:_closeness(body)
		if Switches.Sway then
			local ax, az = LightFlicker.Sway(record.Seed, t, Tuning, closeness)
			self:_poseChandelier(record, ax, az)
		end
		local lit = record.Lights[1]
		if lit and not lit.Light.Enabled then
			continue -- switched off: it still sways (the head lamps catch it), candles skip
		end
		for _, candle in record.Lights do
			local wobble = 0.5 + 0.5 * math.noise(candle.Seed * 0.13, t * 6)
			local gutter = if closeness > 0 then 1 - closeness * 0.5 * LightFlicker.Hash(candle.Seed, math.floor(t * 10)) else 1
			candle.Light.Brightness = candle.Base * (1 - Tuning.CandleFlicker * wobble) * gutter
		end
	end
end

function LightingController:_drawGizmos()
	if not DebugDraw.Enabled then
		return
	end
	if DebugDraw.Lamps then
		for _, lamp in self._lamps do
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 60, 60):Lerp(Color3.fromRGB(80, 255, 120), lamp.Factor))
			Ceive.Box:Draw(lamp.Part.CFrame, lamp.Part.Size + Vector3.one * 0.3, false)
			Ceive.Text:Draw(lamp.Part.Position - Vector3.new(0, 1.2, 0), string.format("%s %.2f", lamp.Style, lamp.Factor), 12)
		end
	end
	if DebugDraw.Chandeliers then
		Ceive.PushProperty("Color3", Color3.fromRGB(60, 230, 255))
		for _, record in self._chandeliers do
			local hub = record.Parts[1]
			local body = if hub then hub.Position else record.Pivot.Position
			Ceive.Ray:Draw(record.Pivot.Position, body)
			Ceive.Sphere:Draw(record.Pivot, 0.5, 8, 360)
			Ceive.Sphere:Draw(CFrame.new(record.Pivot.Position - Vector3.new(0, record.Length, 0)), 0.4, 8, 360)
		end
	end
	if DebugDraw.Shadows then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
		for light in self._casting do
			local holder = light.Parent
			if holder and holder:IsA("BasePart") then
				Ceive.Sphere:Draw(CFrame.new(holder.Position), 0.6, 8, 360)
			end
		end
	end
	if DebugDraw.BallRange then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 70, 255))
		for _, ball in self._balls do
			Ceive.Sphere:Draw(CFrame.new(ball.Position), Tuning.BallRange, 24, 360)
		end
	end
end

---------------------------------------------------------------------------
-- Debug window
---------------------------------------------------------------------------
local checkbox = IrisBind.Checkbox -- (label, live value, and it follows a Reset)

function LightingController:_drawPanel()
	local lamps, styles = 0, { Steady = 0, Buzz = 0, Stutter = 0, Dying = 0 }
	for _, lamp in self._lamps do
		lamps += 1
		styles[lamp.Style] += 1
	end
	local chandeliers = 0
	for _ in self._chandeliers do
		chandeliers += 1
	end
	Iris.Text({ string.format("%d flicker lamps (steady %d, buzz %d, stutter %d, dying %d)  %d chandeliers", lamps, styles.Steady, styles.Buzz, styles.Stutter, styles.Dying, chandeliers) })
	local casting = 0
	for _ in self._casting do
		casting += 1
	end
	Iris.Text({ string.format("%d of %d fixture lights casting shadows (budget %d)", casting, self._fixtureLights, Tuning.ShadowBudget) })

	checkbox(Switches, "Flicker", "Flicker lamps")
	checkbox(Switches, "Sway", "Sway chandeliers")
	checkbox(Switches, "BallReacts", "React to the tentacle ball")

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Tuning" })
	for _, entry in TUNING do
		local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
		Iris.PushId(key)
		local state = IrisBind.State(Tuning, key)
		if Iris.SliderNum({ key, increment, min, max }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in LightingConfig do
			Tuning[key] = value
		end
	end
end

function LightingController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.FlickerLight), function(instance)
		self:_addLamp(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.FlickerLight), function(instance)
		self:_removeLamp(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.FlickerLight) do
		self:_addLamp(instance)
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Chandelier), function(instance)
		self:_addChandelier(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Chandelier), function(instance)
		self:_removeChandelier(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.Chandelier) do
		self:_addChandelier(instance)
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LightFixture), function(instance)
		self:_addFixture(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LightFixture), function(instance)
		self:_removeFixture(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.LightFixture) do
		self:_addFixture(instance)
	end
	local shadowTimer = trove:Add(Timer.new(Tuning.ShadowRefresh))
	trove:Connect(shadowTimer.Tick, function()
		shadowTimer.Interval = math.max(Tuning.ShadowRefresh, 0.05)
		self:_pickShadows()
	end)
	shadowTimer:StartNow()

	trove:Connect(RunService.RenderStepped, function()
		self:_step()
		self:_drawGizmos()
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Lights", function()
		self:_drawPanel()
	end))
end

function LightingController:Destroy()
	self._trove:Destroy()
end

return LightingController
