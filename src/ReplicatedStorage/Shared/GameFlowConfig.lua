--!strict
--[[
	Game flow defaults (frozen). GameFlowService (server) and ElevatorController
	(client) each keep a live copy the debug window can tune.

	Round steps (Workspace attribute FlowState):
	  Gathering -> Ride -> Arrive -> Play
	Players spawn in the elevator with its doors shut and the ball off; the
	ride is faked on clients (the cab never moves); at the end the doors slide
	open and the ball wakes once players head out.
]]
return table.freeze({
	-- Server
	GatherTimeout = 20, -- most seconds to wait for the whole party to arrive
	StudioGatherTime = 3, -- no party size known (Studio): start this long after the first player loads
	RideTime = 18, -- seconds the elevator "moves"
	ArrivePause = 1.5, -- after the ding, before the doors open
	DoorOpenTime = 2.2, -- elevator doors slide this slowly
	WakeAfterExit = 10, -- the ball wakes this long after the first player steps out...
	WakeMax = 45, -- ...or this long after the doors open, whichever comes first
	DoorId = "Elevator", -- DoorId of the elevator's door panels
	LeaveHold = 1, -- seconds to hold the prompt that pulls the leave lever
	LeaveRange = 8, -- studs: how near the lever you must be
	LightsOnRoom = "Lobby", -- this room's lights flicker on as the elevator doors open ("" = none)

	-- Client (the illusion of moving)
	Floors = table.freeze({ "B5", "B4", "B3", "B2", "B1", "G" }), -- shown on the display, bottom to top
	AccelPart = 0.18, -- share of the ride spent speeding up
	DecelPart = 0.22, -- share spent slowing down
	ShaftSpeed = 45, -- studs/s the shaft lights pass at full speed
	Rumble = 0.05, -- camera rumble at full speed
	Jolt = 0.35, -- camera bump when the ride starts and stops
	FlickerAt = 0.55, -- the cab light stutters once at this share of the ride
	LeverSwing = 70, -- degrees the leave lever comes down when it's pulled
	LeverTime = 0.6, -- seconds that takes
})
