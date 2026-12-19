--!strict
-- Floating dust defaults (frozen). DustController keeps a live copy the debug
-- window (F4, "Dust") changes. Dust fills each room's AmbienceZone box.
return table.freeze({
	Enabled = true,

	Density = 4, -- motes alive per 1000 cubic studs
	MaxPerRoom = 900, -- cap on motes alive in one room
	ActiveRange = 50, -- studs from the camera to a room's box for it to emit
	Refresh = 0.5, -- seconds between checks of which rooms emit

	LifetimeMin = 9, -- seconds a mote lives
	LifetimeMax = 16,
	SizeMin = 0.05, -- studs
	SizeMax = 0.12,
	SpeedMin = 0.03, -- studs/s it starts drifting at
	SpeedMax = 0.2,
	Sink = 0.015, -- studs/s² it settles (negative floats up)
	Drag = 0.3,
	Opacity = 0.6, -- 0 hidden .. 1 solid, at its most visible
	LightInfluence = 1, -- 1: only shows where light falls on it (lamps, the flashlight)
	LightEmission = 0.15,
	Brightness = 1.6,
	Color = Color3.fromRGB(255, 244, 222),
})
