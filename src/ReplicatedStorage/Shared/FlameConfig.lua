--!strict
--[[
	FlameConfig: how the flamethrower's fire looks and feels. The game makes
	ParticleEmitters of it (FlameEmitters) and the level viewer
	(tools/level-viewer) runs particles by the same rules, so a number changed
	here changes both. FlameFeel does the maths. The fire touches nothing yet.

	Layers: the fire, from the nozzle outward. Each is one ParticleEmitter:
	  When                "Held" (always, in the hand), "Firing", "Cooling" (after it, less and less),
	                      or a Burst at once: "Start" (as it catches), "Stop" (as you let go)
	  Texture             one that every client already has
	  Rate, Burst         particles a second; at once
	  LifeMin, LifeMax    seconds
	  SpeedMin, SpeedMax  studs a second as they leave the nozzle
	  Spread              degrees to each side
	  Drag                they halve their speed this many times a second
	  Rise                studs a second, each second, upwards
	  Turn                degrees a second they spin, either way (not if they are Long)
	  Long                0: they face you; more: they lie along their way, this much stretched (Roblox's Squash)
	  Size                times Sizes (Roblox draws a particle twice as wide as its size)
	  Strength            times how solid Fades makes them
	  Glow                0 covers what is behind it, 1 only adds light
	  Bright              times its colour
	  Lit                 1: only as bright as the light that falls on it (smoke)
	  Sizes, Fades, Colors  over its life: { when (0 to 1), studs | how solid (0 to 1) | colour }
]]

export type Key = { number }
export type Tint = { At: number, Color: Color3 }
export type Layer = {
	When: string,
	Texture: string,
	Rate: number,
	Burst: number,
	LifeMin: number,
	LifeMax: number,
	SpeedMin: number,
	SpeedMax: number,
	Spread: number,
	Drag: number,
	Rise: number,
	Turn: number,
	Long: number,
	Size: number,
	Strength: number,
	Glow: number,
	Bright: number,
	Lit: number,
	Sizes: { Key },
	Fades: { Key },
	Colors: { Tint },
}

local PUFF = "rbxasset://textures/particles/smoke_main.dds" -- a soft, uneven blob
local TORN = "rbxasset://textures/particles/fire_main.dds" -- torn wisps of flame
local SPARKS = "rbxasset://textures/particles/fire_sparks_main.dds" -- a handful of specks

local function tint(at: number, r: number, g: number, b: number): Tint
	return { At = at, Color = Color3.fromRGB(r, g, b) }
end

local LAYERS: { [string]: Layer } = {
	-- A small blue flame under the nozzle, ready to light the fuel.
	Pilot = {
		When = "Held", Texture = PUFF, Rate = 30, Burst = 0,
		LifeMin = 0.08, LifeMax = 0.14, SpeedMin = 2, SpeedMax = 3.5, Spread = 5, Drag = 0, Rise = 4, Turn = 60, Long = 0,
		Size = 0.5, Strength = 0.8, Glow = 1, Bright = 1.6, Lit = 0,
		Sizes = { { 0, 0.13 }, { 0.4, 0.15 }, { 1, 0.03 } },
		Fades = { { 0, 0.6 }, { 0.3, 1 }, { 1, 0 } },
		Colors = { tint(0, 90, 140, 255), tint(0.6, 110, 170, 255), tint(1, 255, 170, 90) },
	},
	-- The jet: short, thin and white-hot.
	Core = {
		When = "Firing", Texture = PUFF, Rate = 100, Burst = 0,
		LifeMin = 0.18, LifeMax = 0.34, SpeedMin = 72, SpeedMax = 86, Spread = 1.2, Drag = 0.5, Rise = 0, Turn = 0, Long = 1,
		Size = 0.8, Strength = 0.4, Glow = 1, Bright = 1.6, Lit = 0,
		Sizes = { { 0, 0.32 }, { 0.5, 1 }, { 1, 1.6 } },
		Fades = { { 0, 0.8 }, { 0.5, 0.8 }, { 1, 0 } },
		Colors = { tint(0, 255, 250, 236), tint(0.5, 255, 230, 160), tint(1, 255, 160, 60) },
	},
	-- The stream itself, rolling and widening as the air slows it, and sooty at its end.
	Body = {
		When = "Firing", Texture = PUFF, Rate = 120, Burst = 0,
		LifeMin = 0.6, LifeMax = 1.08, SpeedMin = 40, SpeedMax = 78, Spread = 4, Drag = 1.9, Rise = 6, Turn = 180, Long = 0,
		Size = 0.7, Strength = 0.26, Glow = 0.7, Bright = 1.15, Lit = 0,
		Sizes = { { 0, 0.4 }, { 0.2, 1.7 }, { 1, 4.8 } },
		Fades = { { 0, 0.5 }, { 0.15, 0.8 }, { 0.6, 0.5 }, { 1, 0 } },
		Colors = { tint(0, 255, 206, 110), tint(0.25, 255, 146, 40), tint(0.6, 232, 70, 12), tint(0.85, 120, 22, 6), tint(1, 30, 11, 8) },
	},
	-- Torn flames in it, drawn out along their way, that curl up at its far end.
	Tongues = {
		When = "Firing", Texture = TORN, Rate = 110, Burst = 0,
		LifeMin = 0.62, LifeMax = 1.12, SpeedMin = 32, SpeedMax = 76, Spread = 6, Drag = 1.9, Rise = 18, Turn = 0, Long = 0.6,
		Size = 1.2, Strength = 0.9, Glow = 1, Bright = 3, Lit = 0,
		Sizes = { { 0, 0.4 }, { 0.3, 2.2 }, { 1, 4.6 } },
		Fades = { { 0, 0.5 }, { 0.1, 1 }, { 0.65, 0.8 }, { 1, 0 } },
		Colors = { tint(0, 255, 230, 160), tint(0.4, 255, 150, 50), tint(0.75, 230, 56, 10), tint(1, 130, 18, 6) },
	},
	-- Sparks with a short trail, that fly on, drop, and linger after the fire.
	Embers = {
		When = "Firing", Texture = SPARKS, Rate = 24, Burst = 12,
		LifeMin = 0.9, LifeMax = 2.2, SpeedMin = 34, SpeedMax = 76, Spread = 10, Drag = 1.2, Rise = -16, Turn = 0, Long = 0.8,
		Size = 0.8, Strength = 1, Glow = 1, Bright = 8, Lit = 0,
		Sizes = { { 0, 0.4 }, { 0.3, 1.5 }, { 1, 2.4 } },
		Fades = { { 0, 0 }, { 0.08, 1 }, { 0.7, 0.8 }, { 1, 0 } },
		Colors = { tint(0, 255, 230, 160), tint(0.4, 255, 150, 50), tint(1, 255, 60, 16) },
	},
	-- What is left once the fuel has burnt.
	Smoke = {
		When = "Firing", Texture = PUFF, Rate = 18, Burst = 0,
		LifeMin = 1.3, LifeMax = 2.3, SpeedMin = 46, SpeedMax = 60, Spread = 5, Drag = 1.9, Rise = 7, Turn = 40, Long = 0,
		Size = 0.7, Strength = 0.45, Glow = 0, Bright = 1, Lit = 1,
		Sizes = { { 0, 0.5 }, { 0.3, 3 }, { 1, 7 } },
		Fades = { { 0, 0 }, { 0.3, 0 }, { 0.5, 1 }, { 1, 0 } },
		Colors = { tint(0, 62, 54, 50), tint(1, 30, 28, 28) },
	},
	-- The flash as it catches...
	Flash = {
		When = "Start", Texture = PUFF, Rate = 0, Burst = 3,
		LifeMin = 0.07, LifeMax = 0.13, SpeedMin = 5, SpeedMax = 14, Spread = 6, Drag = 0, Rise = 0, Turn = 90, Long = 0,
		Size = 0.8, Strength = 0.4, Glow = 1, Bright = 3, Lit = 0,
		Sizes = { { 0, 0.6 }, { 0.35, 2.2 }, { 1, 2.8 } },
		Fades = { { 0, 1 }, { 0.35, 0.9 }, { 1, 0 } },
		Colors = { tint(0, 255, 250, 236), tint(0.5, 255, 216, 130), tint(1, 255, 140, 50) },
	},
	-- ...and the ball of fire that bursts out with it.
	Whoosh = {
		When = "Start", Texture = PUFF, Rate = 0, Burst = 22,
		LifeMin = 0.18, LifeMax = 0.42, SpeedMin = 8, SpeedMax = 36, Spread = 24, Drag = 3, Rise = 8, Turn = 180, Long = 0,
		Size = 0.65, Strength = 0.22, Glow = 1, Bright = 1.6, Lit = 0,
		Sizes = { { 0, 0.3 }, { 0.4, 1.4 }, { 1, 2.4 } },
		Fades = { { 0, 0.8 }, { 0.4, 0.7 }, { 1, 0 } },
		Colors = { tint(0, 255, 232, 180), tint(0.5, 255, 150, 50), tint(1, 180, 50, 10) },
	},
	-- The last lick at the nozzle as you let go.
	Lick = {
		When = "Stop", Texture = TORN, Rate = 0, Burst = 9,
		LifeMin = 0.2, LifeMax = 0.5, SpeedMin = 2, SpeedMax = 16, Spread = 14, Drag = 3, Rise = 12, Turn = 120, Long = 0,
		Size = 0.5, Strength = 0.8, Glow = 1, Bright = 2, Lit = 0,
		Sizes = { { 0, 0.3 }, { 0.4, 1 }, { 1, 1.2 } },
		Fades = { { 0, 0.4 }, { 0.2, 1 }, { 1, 0 } },
		Colors = { tint(0, 255, 200, 110), tint(0.5, 255, 116, 30), tint(1, 170, 36, 8) },
	},
	-- Smoke off the hot nozzle.
	Wisp = {
		When = "Cooling", Texture = PUFF, Rate = 16, Burst = 0,
		LifeMin = 0.8, LifeMax = 1.5, SpeedMin = 0.4, SpeedMax = 1.2, Spread = 14, Drag = 1, Rise = 2.2, Turn = 50, Long = 0,
		Size = 0.5, Strength = 0.17, Glow = 0, Bright = 1, Lit = 1,
		Sizes = { { 0, 0.08 }, { 0.4, 0.3 }, { 1, 0.75 } },
		Fades = { { 0, 0 }, { 0.2, 1 }, { 1, 0 } },
		Colors = { tint(0, 128, 120, 114), tint(1, 84, 82, 82) },
	},
}

return table.freeze({
	ToolName = "Flamethrower",
	-- The tool (FlamethrowerModel): its Handle's -Z is where the fire goes.
	Grip = CFrame.new(0, -0.1, 0.3) * CFrame.Angles(math.rad(25), 0, 0),
	Nozzle = Vector3.new(0, 0, -1.6), -- where the fire leaves, in the Handle
	PilotAt = Vector3.new(0, -0.19, -1.56), -- and its pilot flame

	Order = { "Smoke", "Body", "Tongues", "Core", "Whoosh", "Lick", "Embers", "Wisp", "Flash", "Pilot" },
	Layers = LAYERS,

	-- Its light. Near is at the nozzle, for you and what you hold; Far is in the stream, for the room.
	LightColor = Color3.fromRGB(255, 142, 56),
	NearBrightness = 1.2,
	NearRange = 14,
	NearAhead = 2.5, -- studs past the nozzle
	FarBrightness = 2,
	FarRange = 46,
	FarAhead = 17,
	Flicker = 0.4, -- share of the light that comes and goes...
	FlickerSpeed = 11, -- ...about this many times a second
	Stray = 0.8, -- studs the light in the stream wanders, so that shadows dance
	StraySpeed = 5, -- times a second, about
	ArmGlow = 0.55, -- how much of it falls on your own arm
	Edge = 0.2, -- how strongly the edges of your view glow

	-- It catches with a bang: a push that is at its strongest BangTime after you press, and gone soon after.
	BangTime = 0.07, -- seconds
	BangLight = 0.9, -- how much brighter it is then: 1 is twice as bright
	BangKick = 0.16, -- studs the tool is pushed back
	BangTurn = 5, -- degrees its nozzle is thrown up
	BangWiden = 4, -- degrees your view widens
	BangShake = 3, -- how much harder your view shakes: 1 is twice as hard

	-- The stream surges and weaves.
	Surge = 0.5, -- share of its particles that come and go...
	SurgeSpeed = 4, -- ...about this many times a second
	Sway = 1.2, -- degrees it weaves
	Carry = 1, -- how much of your own speed it takes along: at 1 it reaches as far ahead of you when you run as when you stand...
	CarryMost = 1.8, -- ...with at most this many times your speed, as the air slows it and not you

	-- The nozzle heats up as you fire: HotParts of the tool turn from the first of HotColors to the last.
	HeatTime = 1.4, -- seconds to get as hot as it gets
	CoolTime = 3, -- seconds to cool down
	HotParts = { "Muzzle", "Mouth" },
	HotColors = { tint(0, 24, 22, 22), tint(0.3, 96, 16, 8), tint(0.65, 226, 62, 14), tint(1, 255, 150, 60) },

	-- How it feels.
	BuildTime = 0.15, -- seconds for the stream to come up to strength
	FadeTime = 0.18, -- seconds for its light and shake to die down
	StartReach = 0.35, -- share of its speed that the stream starts with
	AimAt = 24, -- studs: the stream crosses the middle of your screen this far ahead
	Kick = 0.09, -- studs the tool is pushed back as you fire
	Tremble = 0.012, -- studs it shakes in your hand
	TrembleTurn = 0.5, -- degrees it shakes
	TrembleSpeed = 17, -- times a second, about
	Shake = 0.14, -- degrees your view shakes
	ShakeSpeed = 9, -- times a second, about

	-- What can be tried live, in the game's debug window and in the viewer: { name, least, most, step }.
	Sliders = {
		{ "BuildTime", 0, 1, 0.01 }, { "FadeTime", 0, 1, 0.01 }, { "StartReach", 0, 1, 0.05 }, { "AimAt", 5, 80, 1 },
		{ "Kick", 0, 0.5, 0.01 }, { "Tremble", 0, 0.1, 0.002 }, { "TrembleTurn", 0, 4, 0.1 }, { "TrembleSpeed", 1, 40, 1 },
		{ "Shake", 0, 1.5, 0.02 }, { "ShakeSpeed", 1, 30, 1 },
		{ "BangTime", 0.02, 0.4, 0.01 }, { "BangLight", 0, 4, 0.1 }, { "BangKick", 0, 0.5, 0.01 }, { "BangTurn", 0, 20, 0.5 },
		{ "BangWiden", 0, 15, 0.5 }, { "BangShake", 0, 10, 0.5 },
		{ "Surge", 0, 1, 0.05 }, { "SurgeSpeed", 1, 15, 0.5 }, { "Sway", 0, 8, 0.1 }, { "Carry", 0, 2, 0.05 }, { "CarryMost", 1, 4, 0.1 },
		{ "HeatTime", 0.1, 6, 0.1 }, { "CoolTime", 0.1, 10, 0.1 },
		{ "NearBrightness", 0, 10, 0.1 }, { "NearRange", 2, 60, 1 }, { "NearAhead", 0, 10, 0.5 },
		{ "FarBrightness", 0, 20, 0.1 }, { "FarRange", 4, 60, 1 }, { "FarAhead", 2, 30, 1 },
		{ "Flicker", 0, 1, 0.05 }, { "FlickerSpeed", 1, 30, 1 }, { "ArmGlow", 0, 2, 0.05 },
		{ "Stray", 0, 3, 0.1 }, { "StraySpeed", 1, 20, 0.5 }, { "Edge", 0, 1, 0.02 },
	} :: { { any } },
	LayerSliders = {
		{ "Rate", 0, 200, 1 }, { "Burst", 0, 60, 1 }, { "LifeMin", 0.05, 4, 0.01 }, { "LifeMax", 0.05, 4, 0.01 },
		{ "SpeedMin", 0, 120, 1 }, { "SpeedMax", 0, 120, 1 }, { "Spread", 0, 45, 0.5 }, { "Drag", 0, 8, 0.1 },
		{ "Rise", -40, 60, 1 }, { "Turn", 0, 360, 5 }, { "Long", 0, 4, 0.1 }, { "Size", 0.1, 4, 0.05 }, { "Strength", 0, 1, 0.02 },
		{ "Glow", 0, 1, 0.05 }, { "Bright", 0, 10, 0.1 },
	} :: { { any } },
})
