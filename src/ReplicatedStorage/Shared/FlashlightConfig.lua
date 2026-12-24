--!strict
-- Flashlight defaults (FlashlightService builds the tool, FlashlightController
-- aims and tunes it). Every player spawns holding one, switched on; click to
-- turn it off and on. It's put away while you carry or wipe a painting, and
-- comes back to your hand afterwards if you had it out.
--
-- The lights sit at the lens of the torch in your hand. Three of them:
--   Beam   a narrow, bright hot spot (SpotLight)
--   Halo   a wide, dim ring around it (SpotLight)
--   Spill  a faint glow at the lens, lighting what's right next to you
-- and, on your own screen only, a Reach light: Roblox lights stop at 60
-- studs, so a fourth light sits just short of where your beam lands and
-- lights it, out to Reach studs (FlashlightController).
return table.freeze({
	Color = Color3.fromRGB(255, 240, 215), -- warm white
	Shadows = true,

	Brightness = 9, -- the hot spot
	Range = 60, -- studs (SpotLight range tops out at 60)
	Angle = 38, -- degrees, full cone

	HaloBrightness = 2.6, -- the wide ring (wide enough to light the floor at your feet)
	HaloRange = 60,
	HaloAngle = 125,

	Reach = 160, -- studs: how far your own beam lights, past the 60-stud limit
	ReachBrightness = 4, -- the light at the far end of your beam
	ReachAngle = 80, -- degrees: the size of the far spot
	ReachBack = 24, -- studs short of the surface it lights
	ReachFrom = 34, -- it fades in when the beam lands further than this...
	ReachFull = 52, -- ...and is at full strength from here

	SpillBrightness = 0.8, -- at the lens
	SpillRange = 9,

	-- The tool (model: LevelObjects package Flashlight_Vintage).
	Template = "Flashlight_Vintage",
	ToolName = "Flashlight",
	StartOn = true, -- switched on when you spawn
	StartEquipped = true, -- in your hand when you spawn
	-- Tool.Grip: where the hand holds it (the lens is the -Z end), the fingers
	-- pointing a little above the beam so the forearm rises to it (HoldConfig)
	Grip = CFrame.new(0, 0, 0.35) * CFrame.Angles(math.rad(25), 0, 0),
	LensAhead = 0.05, -- studs past the lens the lights sit

	-- Glare: your own beam and halo dim when what they land on is close, and
	-- dim more on artwork (any part with a CarryId: paintings and their frames),
	-- so a painting in your face isn't blown out. Other players' lamps aren't
	-- aimed on your screen, so this is your own lamp only.
	DimClose = 3, -- studs: at or nearer than this the beam is at DimNear
	DimNear = 0.3, -- share of full brightness up close
	DimFull = 20, -- studs: full brightness from here out
	ArtDim = 0.6, -- times that again while the beam is on artwork
	DimSpeed = 8, -- how fast the dimming follows (per second)

	AimSpeed = 16, -- how fast your own beam follows where you look (per second; higher is snappier)
	AimMinDistance = 6, -- aim at the point under the screen centre, but never nearer than this
})
