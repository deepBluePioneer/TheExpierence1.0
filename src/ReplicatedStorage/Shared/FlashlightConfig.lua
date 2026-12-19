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
return table.freeze({
	Color = Color3.fromRGB(255, 240, 215), -- warm white
	Shadows = true,

	Brightness = 7, -- the hot spot
	Range = 60, -- studs (SpotLight range tops out at 60)
	Angle = 28, -- degrees, full cone

	HaloBrightness = 2, -- the wide ring (wide enough to light the floor at your feet)
	HaloRange = 44,
	HaloAngle = 110,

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
