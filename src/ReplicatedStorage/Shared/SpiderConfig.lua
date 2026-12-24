--!strict
--[[
	SpiderConfig: defaults for the wandering spider (SpiderService moves it on
	the server, SpiderBody animates its legs on the client). The debug window's
	"Spider" section tunes a live copy; server keys are sent to SpiderService.
]]

return table.freeze({
	-- Spawning (server)
	Count = 0, -- spiders in the level (the first is the full-size one by the lift); none until ReplicatedStorage.Assets.Monsters has a Spider model
	MinScale = 0.35, -- sizes of the others, as a share of the full-size model
	MaxScale = 1.25,
	RoamRoomOnly = true, -- stay in the spawn room's box (floor, walls, ceiling); false = anywhere in the level
	SpawnRoom = "Lobby", -- Room attribute of the AmbienceZone it starts in
	SpawnOutsideLift = 9, -- studs out from the start lift (tag Elevator) toward the room's middle; 0 = anywhere in the room

	-- Wandering (server): it walks over floors, walls and ceilings
	Speed = 5, -- studs per second
	TurnRate = 1.4, -- most radians per second it turns while wandering
	WanderChange = 1.2, -- seconds between new turn decisions
	PauseChance = 0.06, -- chance per second it stops to "listen"
	PauseTime = 1.6, -- seconds a pause lasts
	ClimbChance = 0.45, -- on a wall: chance at each turn decision that it heads straight up (to the ceiling)
	BodyHeight = 1.1, -- studs from the surface to the body's centre
	SnapDistance = 1.6, -- how far past BodyHeight it feels for the surface under it
	ProbeAhead = 1.4, -- how far ahead it feels for a wall to climb
	ZoneMargin = 2.5, -- studs past a room box it may go (walls sit at the box's edge)

	-- Legs (client)
	JointGap = 0.3, -- 0..0.6: share of each leg piece's joint spacing removed so the pieces meet at the knees
	HipInset = 0.55, -- 0..1: pulls the leg roots in from the rig's hips toward the body (closes the gap)
	StanceReach = 0.7, -- how far out the feet rest, as a share of the leg's reach
	LegSplay = 38, -- degrees the front legs reach forward and the back legs back
	StepDistance = 1.3, -- studs a foot drifts from its rest spot before it steps
	StepTime = 0.16, -- seconds a step takes
	StepHeight = 0.55, -- studs a foot lifts mid-step
	CoxaLift = 30, -- degrees the first leg segment rises from the body
	TarsusAngle = 20, -- degrees the last segment leans out from straight down
	BodySmoothing = 14, -- how fast the drawn body follows the server's (per second)
	BobAmount = 0.07, -- studs the body bobs while walking
	LegLodDistance = 90, -- studs from the camera past which legs update every 4th frame
	TiltFollow = 0.6, -- 0..1: how much the body tilts to match its feet
})
