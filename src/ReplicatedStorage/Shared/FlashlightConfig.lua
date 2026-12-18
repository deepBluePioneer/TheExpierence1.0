--!strict
-- Head lamp defaults (FlashlightService builds it, FlashlightController aims
-- and tunes it). Every player has one from spawn; it is always on.
return table.freeze({
	Brightness = 2.6, -- the beam (SpotLight)
	Range = 48, -- studs
	Angle = 52, -- degrees, full cone
	Color = Color3.fromRGB(255, 242, 222), -- warm white
	Shadows = true,
	SpillBrightness = 0.35, -- a faint PointLight round the player, so other players can see you (off on your own screen)
	SpillRange = 9,
	Forward = 0.75, -- studs in front of the head's centre (past the face and hair, so they don't shadow the beam)
	Up = 0.25,
	AimSpeed = 18, -- how fast your own beam follows the camera (per second; higher is snappier)
})
