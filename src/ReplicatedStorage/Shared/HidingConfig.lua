--!strict
-- Hiding spot defaults (frozen). HidingSpots.Tuning is the live copy the
-- simulation reads; the debug window changes it on the client and sends the
-- change to HidingService so the server's copy matches (the simulation must
-- compute the same on both sides).
--
-- The tentacle ball's side (how close it sees into a crawlspace, prying a
-- cabinet open, ...) lives in TentacleBallConfig under "Hide".
return table.freeze({
	-- Simulation (server + client)
	Enabled = true,
	Reach = 6, -- studs from a spot's exit point within which Hide works (also its ProximityPrompt range)
	StunTime = 1.2, -- seconds a player can't move after being pulled out
	FlushPush = 28, -- studs/s they're thrown out at
	FlushLift = 10, -- and upward

	-- Client
	LookYaw = 40, -- degrees you can look left/right while hidden
	LookPitch = 20, -- degrees up/down
	LookSensitivity = 0.004, -- look-around per pixel of mouse movement (first person locks the mouse)
	VignetteAlpha = 0.35, -- how dark the screen edges get while hidden (0 = black)
	HeartbeatRange = 70, -- the vignette pulses faster as the ball gets closer than this
	RattleAmount = 0.12, -- studs the cabinet doors shake while the ball pries
	DoorSwingTime = 0.25, -- seconds for flung-open doors to swing
	DoorOpenHold = 2.5, -- seconds they stay open before swinging shut
})
