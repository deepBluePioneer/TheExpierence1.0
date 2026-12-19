--!strict
-- Chest lamp defaults (FlashlightService builds it, FlashlightController aims
-- and tunes it). Every player has one from spawn; it is always on.
--
-- The lamp clips to the upper right of the chest, below and beside the eyes,
-- so the shadows it casts are visible as you sweep it (a lamp at the eyes hides
-- every shadow behind the thing casting it). Three lights:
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

	-- Where it sits on the torso (studs from the torso's centre: right, up, out
	-- past the chest's front face).
	MountRight = 0.45,
	MountUp = 0.45,
	MountForward = 0.35, -- clear of layered clothing (puffy jackets wrap past the torso)

	AimSpeed = 16, -- how fast your own beam follows where you look (per second; higher is snappier)
	AimMinDistance = 6, -- aim at the point under the screen centre, but never nearer than this
})
