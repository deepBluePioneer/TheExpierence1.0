--!strict
--[[
	BurnConfig: what a flamethrower sets alight, and how that burns. BurnFeel is
	the rules, FireService (server) runs them, BurnController draws them; the
	level viewer (tools/level-viewer/burning.mjs) runs the same files.

	Kinds: each thing that can burn:
	  Catch    seconds in a flame before it is alight (out of it, it cools as fast)
	  Lasts    seconds it goes on burning out of the flame
	  Burn     seconds alight until it has burnt all the way (0: it takes no harm)
	  Radius   studs round its middle that a flame must touch (a painting's is its own size)
	The spiders are SwarmMind's: those in a flame die, and are alight as they do.

	Fires: how a fire on each looks: Rate and Size times its Layers', Light its
	brightness and Range, Box how large it is (across, up, deep; a painting's is
	its own) and High how far its middle is over the thing's own. A layer is as in FlameConfig, but it rises from
	anywhere in the thing's box.
]]

local FlameConfig = require(script.Parent.FlameConfig)

local flames = FlameConfig.Layers

local function tint(at: number, r: number, g: number, b: number): FlameConfig.Tint
	return { At = at, Color = Color3.fromRGB(r, g, b) }
end

-- stylua: ignore
local LAYERS: { [string]: FlameConfig.Layer } = {
	-- The body of the fire.
	Blaze = {
		When = "Firing", Texture = flames.Body.Texture, Rate = 26, Burst = 0,
		LifeMin = 0.4, LifeMax = 0.8, SpeedMin = 1.5, SpeedMax = 4, Spread = 14, Drag = 0.6, Rise = 9, Turn = 120, Long = 0,
		Size = 1, Strength = 0.5, Glow = 0.8, Bright = 1.4, Lit = 0,
		Sizes = { { 0, 0.5 }, { 0.3, 0.9 }, { 1, 0.35 } },
		Fades = { { 0, 0 }, { 0.2, 0.9 }, { 0.65, 0.5 }, { 1, 0 } },
		Colors = { tint(0, 255, 206, 110), tint(0.35, 255, 136, 36), tint(0.75, 220, 60, 10), tint(1, 70, 14, 6) },
	},
	-- Torn flames that lick up from it.
	Licks = {
		When = "Firing", Texture = flames.Tongues.Texture, Rate = 30, Burst = 0,
		LifeMin = 0.45, LifeMax = 0.9, SpeedMin = 3, SpeedMax = 7, Spread = 10, Drag = 0.8, Rise = 12, Turn = 0, Long = 0.5,
		Size = 1, Strength = 0.95, Glow = 1, Bright = 3, Lit = 0,
		Sizes = { { 0, 0.4 }, { 0.3, 1.1 }, { 1, 0.5 } },
		Fades = { { 0, 0 }, { 0.15, 1 }, { 0.6, 0.8 }, { 1, 0 } },
		Colors = { tint(0, 255, 232, 170), tint(0.4, 255, 156, 54), tint(0.8, 232, 60, 10), tint(1, 130, 18, 6) },
	},
	Sparks = {
		When = "Firing", Texture = flames.Embers.Texture, Rate = 6, Burst = 0,
		LifeMin = 0.8, LifeMax = 1.8, SpeedMin = 3, SpeedMax = 9, Spread = 30, Drag = 0.6, Rise = 5, Turn = 0, Long = 0.6,
		Size = 0.7, Strength = 1, Glow = 1, Bright = 8, Lit = 0,
		Sizes = { { 0, 0.4 }, { 0.3, 0.9 }, { 1, 0.5 } },
		Fades = { { 0, 0 }, { 0.1, 1 }, { 0.7, 0.7 }, { 1, 0 } },
		Colors = { tint(0, 255, 230, 160), tint(0.5, 255, 140, 40), tint(1, 255, 60, 16) },
	},
	Fumes = {
		When = "Firing", Texture = flames.Smoke.Texture, Rate = 7, Burst = 0,
		LifeMin = 1.2, LifeMax = 2.2, SpeedMin = 3, SpeedMax = 6, Spread = 12, Drag = 0.4, Rise = 4, Turn = 40, Long = 0,
		Size = 1, Strength = 0.4, Glow = 0, Bright = 1, Lit = 1,
		Sizes = { { 0, 0.5 }, { 0.4, 1.5 }, { 1, 2.6 } },
		Fades = { { 0, 0 }, { 0.3, 0.8 }, { 1, 0 } },
		Colors = { tint(0, 54, 47, 43), tint(1, 26, 24, 24) },
	},
}

return table.freeze({
	Kinds = {
		Painting = { Catch = 0.5, Lasts = 4, Burn = 9, Radius = 0 },
		Mascot = { Catch = 0.6, Lasts = 6, Burn = 13, Radius = 3 },
		Ball = { Catch = 0.25, Lasts = 5, Burn = 0, Radius = 4 },
	} :: { [string]: { Catch: number, Lasts: number, Burn: number, Radius: number } },

	Order = { "Fumes", "Blaze", "Licks", "Sparks" },
	Layers = LAYERS,
	Fires = {
		Painting = { Rate = 2, Size = 1, Light = 1.4, Range = 20, Box = Vector3.new(0, 0, 0.5), High = 0 },
		Mascot = { Rate = 2.8, Size = 1.6, Light = 1.2, Range = 26, Box = Vector3.new(5, 8, 5.5), High = 4.5 },
		Ball = { Rate = 5, Size = 2.4, Light = 2.4, Range = 34, Box = Vector3.new(11, 8, 11), High = 1 },
		Spider = { Rate = 1.6, Size = 0.75, Light = 0, Range = 0, Box = Vector3.new(1, 0.5, 1), High = 0.2 },
	} :: { [string]: { Rate: number, Size: number, Light: number, Range: number, Box: Vector3, High: number } },
	LightColor = FlameConfig.LightColor,
	Area = 24, -- square studs of a fire that Rate is for: it goes by how large the thing is
	Up = 0.25, -- seconds for a fire to come up to strength
	Down = 0.8, -- and to die down
	Far = 170, -- studs from the camera beyond which no fire is drawn
	Spiders = 20, -- burning spiders that are shown with a fire: the nearest
	SpiderFor = 4, -- seconds each burns

	Wide = 0.7, -- studs from its middle a flame is wide at the nozzle...
	Widens = 0.13, -- ...and this much more for every stud on (SwarmMind's)
	Step = 0.1, -- seconds between two looks at what is in a flame
	Flee = 9, -- seconds the ball lets everyone be after it caught fire, at least

	Char = { 0.05, 0.045, 0.04 }, -- what a painting's colours turn to
	-- The marks a flame leaves on the museum (Shared/Scorch).
	Scorch = {
		Rays = 4, -- places it lands, every Step
		Wide = 0.17, -- how wide its cone is: studs to the side for every stud on
		Reach = 0.9, -- of the flame's own reach that still chars
		Darken = 0.2, -- how much darker each landing makes a mark, near the nozzle
		Apart = 1.5, -- studs: nearer than this to a mark, it is that one it darkens
		Small = 1.3, -- studs from the middle of a new mark to its edge
		Large = 3, -- and of one that is burnt black
		Least = 0.5, -- no mark where there is less room than this
		Room = 1500, -- marks a museum holds: then the oldest makes room
		Far = 150, -- studs from the camera to which they are drawn
		Shown = 500, -- at most
		Cools = 2.5, -- seconds a fresh one glows
		Dark = 0.95, -- how much a black one hides
		Char = { 0.018, 0.015, 0.013 },
		Ember = { 1, 0.55, 0.16 },
		Blot = flames.Smoke.Texture,
		Veins = flames.Tongues.Texture,
	},
	Through = 0.7, -- how far a painting has burnt as the canvas starts to go through

	Sliders = {
		{ "Up", 0, 2, 0.05 }, { "Down", 0, 4, 0.1 }, { "Far", 20, 400, 10 }, { "Spiders", 0, 60, 1 }, { "SpiderFor", 0, 5, 0.1 },
		{ "Flee", 0, 60, 1 }, { "Through", 0, 0.95, 0.05 },
	} :: { { any } },
	KindSliders = {
		{ "Catch", 0, 5, 0.05 }, { "Lasts", 0, 30, 0.5 }, { "Burn", 0, 60, 1 }, { "Radius", 0, 10, 0.5 },
	} :: { { any } },
	ScorchSliders = {
		{ "Rays", 0, 12, 1 }, { "Wide", 0, 0.5, 0.01 }, { "Reach", 0.1, 1, 0.05 }, { "Darken", 0.02, 1, 0.02 }, { "Apart", 0.3, 4, 0.1 },
		{ "Small", 0.3, 4, 0.1 }, { "Large", 0.5, 6, 0.1 }, { "Far", 20, 400, 10 }, { "Shown", 0, 1500, 50 }, { "Cools", 0, 15, 0.5 }, { "Dark", 0, 1, 0.05 },
	} :: { { any } },
	FireSliders = {
		{ "Rate", 0, 8, 0.1 }, { "Size", 0.1, 4, 0.05 }, { "Light", 0, 10, 0.1 }, { "Range", 0, 60, 1 },
	} :: { { any } },
}) -- stylua: ignore
