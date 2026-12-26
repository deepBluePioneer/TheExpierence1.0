--!strict
--[[
	HelmetHud (client, Fusion): the screens in the helmet's instrument cases
	(HelmetShape's "Cases") and its warning lamp: real parts that sway with it.
	HelmetController says how things stand; what they show is worked out in
	Shared/HelmetReadout.

	  HelmetHud.new(settings, parent)
	  hud:Fit(aspect)              the screen's shape
	  hud:Place(at)                where the helmet is; nil: put away
	  hud:Draw(state)              every frame: State below
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local Trove = require(ReplicatedStorage.Packages.Trove)
local HelmetReadout = require(ReplicatedStorage.Source.Shared.HelmetReadout)
local HelmetShape = require(ReplicatedStorage.Source.Shared.HelmetShape)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local FINE = 1100 -- pixels a stud, one stud ahead
local GROUND = Color3.fromRGB(16, 11, 6)
local MONO = Font.fromEnum(Enum.Font.RobotoMono)
local LINES = 44 -- of the heart's trace
local MARKS = 10 -- on the compass
local LAMP_OFF, LAMP_ON = Color3.fromRGB(58, 12, 8), Color3.fromRGB(255, 62, 34)
local AWAY = CFrame.new(0, -5000, 0)

export type State = {
	Heading: number, -- degrees, 0 north, 90 east
	Beats: number, -- the heart's, so far
	Near: number, -- 0..1: what hunts you
	Lives: number,
	Full: number,
	Room: string,
	Restored: number?, -- nil: the night isn't on
	Total: number,
}

local HelmetHud = {}
HelmetHud.__index = HelmetHud

local function screen(name: string, inside: any): Part
	return New("Part")({
		Name = name,
		Color = GROUND,
		Material = Enum.Material.SmoothPlastic,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		[Children] = inside,
	}) :: Part
end

function HelmetHud.new(settings: any, parent: Instance)
	local self = setmetatable({
		_settings = settings,
		_trove = Trove.new(),
		_places = {} :: { [BasePart]: CFrame },
		_aspect = 0,
		_tone = Value(Color3.new(1, 1, 1)),
		_glow = Value(settings.Glow),
		_lives = Value(3),
		_full = Value(3),
		_rate = Value("60"),
		_count = Value(""),
		_room = Value(""),
		_heart = {} :: { Frame },
		_marks = {} :: { { Tick: Frame, Letter: TextLabel } },
		_lamp = nil :: Part?,
		_light = nil :: PointLight?,
	}, HelmetHud)
	self:_build(parent)
	return self
end

function HelmetHud:_text(props: { [any]: any }): TextLabel
	local base: { [any]: any } = { BackgroundTransparency = 1, FontFace = MONO, TextColor3 = self._tone }
	for k, v in props do
		base[k] = v
	end
	return New("TextLabel")(base) :: TextLabel
end

function HelmetHud:_gui(name: string, inside: { any }): Instance
	local at = HelmetReadout.Places[name]
	return New("SurfaceGui")({
		Face = Enum.NormalId.Front,
		SizingMode = Enum.SurfaceGuiSizingMode.FixedSize,
		CanvasSize = Vector2.new(at.Wide, at.High) * FINE,
		LightInfluence = 0,
		Brightness = self._glow,
		ClipsDescendants = true,
		[Children] = inside,
	})
end

function HelmetHud:_build(parent: Instance)
	local model = self._trove:Add(Instance.new("Model"))
	model.Name = "Instruments"
	model.Parent = parent
	local tone = self._tone

	-- Your suit: the heart, and a seal for each life.
	for k = 1, LINES do
		self._heart[k] = New("Frame")({
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundColor3 = tone,
			BorderSizePixel = 0,
		}) :: Frame
	end
	local seals = Computed(function()
		local list = {}
		local full = self._full:get()
		for k = 1, full do
			local whole = k <= self._lives:get()
			table.insert(
				list,
				New("Frame")({
					Position = UDim2.new((k - 1) / full * 0.62, 14, 0.74, 0),
					Size = UDim2.new(0.62 / full, -10, 0.16, 0),
					BackgroundColor3 = tone,
					BackgroundTransparency = if whole then 0 else 1,
					[Children] = { New("UIStroke")({ Color = tone, Thickness = 2, Transparency = if whole then 0 else 0.5 }) },
				})
			)
		end
		return list
	end, Fusion.cleanup)
	local suit = screen("Suit", self:_gui("Suit", {
		New("Frame")({ Position = UDim2.fromScale(0.03, 0.08), Size = UDim2.fromScale(0.94, 0.56), BackgroundTransparency = 1, [Children] = self._heart }),
		seals,
		self:_text({ Position = UDim2.fromScale(0.64, 0.67), Size = UDim2.fromScale(0.33, 0.3), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 52, Text = self._rate }),
	}))

	-- Your work: which way you look, where you are, and what is restored.
	for k = 1, MARKS do
		self._marks[k] = {
			Tick = New("Frame")({ AnchorPoint = Vector2.new(0.5, 0), BackgroundColor3 = tone, BorderSizePixel = 0 }) :: Frame,
			Letter = self:_text({ AnchorPoint = Vector2.new(0.5, 0), Size = UDim2.fromOffset(80, 34), TextSize = 32 }),
		}
	end
	local strip = {}
	for _, mark in self._marks do
		table.insert(strip, mark.Tick)
		table.insert(strip, mark.Letter)
	end
	local work = screen("Work", self:_gui("Work", {
		New("Frame")({ Size = UDim2.fromScale(1, 0.46), BackgroundTransparency = 1, ClipsDescendants = true, [Children] = strip }),
		New("Frame")({ AnchorPoint = Vector2.new(0.5, 0), Position = UDim2.fromScale(0.5, 0), Size = UDim2.new(0, 5, 0.1, 0), BackgroundColor3 = tone, BorderSizePixel = 0 }),
		New("Frame")({ Position = UDim2.fromScale(0.03, 0.5), Size = UDim2.new(0.94, 0, 0, 2), BackgroundColor3 = tone, BackgroundTransparency = 0.6, BorderSizePixel = 0 }),
		self:_text({ Position = UDim2.fromScale(0.03, 0.53), Size = UDim2.fromScale(0.6, 0.44), TextXAlignment = Enum.TextXAlignment.Left, TextSize = 34, TextTruncate = Enum.TextTruncate.AtEnd, Text = self._room }),
		self:_text({ Position = UDim2.fromScale(0.5, 0.53), Size = UDim2.fromScale(0.47, 0.44), TextXAlignment = Enum.TextXAlignment.Right, TextSize = 46, Text = self._count }),
	}))

	-- The lamp on the frame.
	local light = New("PointLight")({ Color = LAMP_ON, Range = 1.6, Brightness = 0, Shadows = false }) :: PointLight
	local lamp = New("Part")({
		Name = "Lamp",
		Shape = Enum.PartType.Ball,
		Color = LAMP_OFF,
		Material = Enum.Material.SmoothPlastic,
		Anchored = true,
		CanCollide = false,
		CanQuery = false,
		CanTouch = false,
		CastShadow = false,
		[Children] = light,
	}) :: Part
	self._lamp, self._light = lamp, light
	for _, part in { suit, work, lamp } do
		self._places[part] = CFrame.identity
		part.CFrame = AWAY
		part.Parent = model
	end
end

function HelmetHud:Fit(aspect: number)
	if math.abs(aspect - self._aspect) < 0.02 then -- (as Helmet.Fit)
		return
	end
	self._aspect = aspect
	for part in self._places do
		local at = HelmetReadout.Spot(part.Name, aspect)
		local x, y, z = HelmetShape.Place(at.X, at.Y, HelmetReadout.Out)
		local lamp = part == self._lamp
		part.Size = if lamp then Vector3.one * at.Wide * -z else Vector3.new(at.Wide * -z, at.High * -z, 0.002)
		self._places[part] = if lamp then CFrame.new(x, y, z) else CFrame.lookAt(Vector3.new(x, y, z), Vector3.zero)
	end
end

function HelmetHud:Place(at: CFrame?)
	for part, own in self._places do
		part.CFrame = if at then at * own else AWAY
	end
end

function HelmetHud:Draw(state: State)
	local tone = HelmetReadout.Tone(state.Lives, state.Full)
	self._tone:set(Color3.fromRGB(tone[1], tone[2], tone[3]))
	self._glow:set(self._settings.Glow)
	self._lives:set(state.Lives)
	self._full:set(state.Full)
	self._rate:set(string.format("%d", HelmetReadout.Rate(self._settings, state.Near)))
	self._count:set(if state.Restored then `{state.Restored}/{state.Total}` else "")
	self._room:set(HelmetReadout.Room(state.Room))

	-- The heart. Its frame's sides are 0.94 and 0.56 of the panel's.
	local place = HelmetReadout.Places.Suit
	local wide, high = place.Wide * 0.94 * FINE, place.High * 0.56 * FINE
	local line = HelmetReadout.Trace(state.Beats, LINES + 1)
	for k, frame in self._heart do
		local x0, x1 = (k - 1) / LINES * wide, k / LINES * wide
		local y0, y1 = (0.72 - line[k] * 0.62) * high, (0.72 - line[k + 1] * 0.62) * high
		local dx, dy = x1 - x0, y1 - y0
		frame.Position = UDim2.fromOffset((x0 + x1) / 2, (y0 + y1) / 2)
		frame.Size = UDim2.fromOffset(math.sqrt(dx * dx + dy * dy) + 2, 5)
		frame.Rotation = math.deg(math.atan2(dy, dx))
	end

	local marks = HelmetReadout.Compass(state.Heading)
	for k, mark in self._marks do
		local to = marks[k]
		mark.Tick.Visible, mark.Letter.Visible = to ~= nil, to ~= nil and to.Text ~= ""
		if to then
			local at = 0.5 + to.At / 2
			mark.Tick.Position = UDim2.fromScale(at, 0.12)
			mark.Tick.Size = UDim2.new(0, 3, if to.Text == "" then 0.16 else 0.26, 0)
			mark.Letter.Position = UDim2.fromScale(at, 0.44)
			mark.Letter.Text = to.Text
		end
	end

	local alarm = HelmetReadout.Alarm(state.Beats, state.Near)
	local lamp, light = self._lamp :: Part, self._light :: PointLight
	lamp.Color = LAMP_OFF:Lerp(LAMP_ON, alarm)
	lamp.Material = if alarm > 0.05 then Enum.Material.Neon else Enum.Material.SmoothPlastic
	light.Brightness = alarm * 3
end

function HelmetHud:Destroy()
	self._trove:Destroy()
end

return HelmetHud
