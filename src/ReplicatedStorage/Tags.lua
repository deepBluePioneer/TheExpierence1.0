--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	Speaker = "Speaker", -- ceiling speaker playing its room's music (attributes Room, SoundKey)
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	Door = "Door", -- door panel part, placed closed; attributes DoorId, Style ("Slide" | "Lift"), SlideSign, Locked
	DoorButton = "DoorButton", -- wall button part; attribute DoorId opens/closes every Door with that id
	Painting = "Painting", -- a painting's frame part (its Model holds the canvas); HidesNook + NookId make it a hiding spot
	Carryable = "Carryable", -- root part of a framed artwork you can lift and carry (Simulation/Carry); CarryId on every part, CarrySize; sim sets CarriedBy, Lifted
	GoldBar = "GoldBar", -- a gold bar in a nook; NookId links it to its painting, Value = gold it gives
	FlickerLight = "FlickerLight", -- ceiling lamp part with a PointLight; FlickerStyle ("Buzz" | "Stutter" | "Dying"), FlickerSeed
	Chandelier = "Chandelier", -- swaying chandelier Model; its "Mount" part stays fixed, the rest swings from it
	Doorway = "Doorway", -- optional invisible marker part in a door opening (Size.X = width, LookVector = through)
	HidingSpot = "HidingSpot", -- invisible anchor part of a hiding spot (its CFrame = the hidden pose); HideId, HideType ("Cabinet" | "Crawlspace"), Exit, Eye; FlushAt / PryStart set by the ball
	TeleportQueue = "TeleportQueue", -- hub queue zone part; Place = a Places key, MaxPlayers 1-4, Exit (CFrame outside the zone); server sets QueueCount, QueueEndsAt, QueueState
	HubElevatorDoor = "HubElevatorDoor", -- hub elevator door panel; Queue = its zone name, ClosedCFrame / OpenCFrame (HubElevatorController slides it)
	SecurityCamera = "SecurityCamera", -- wall camera Model (Head, Lens parts); Pivot (CFrame), DockId; server sets CameraState, Detect, TargetUserId, AimYaw, AimPitch, AlarmUntil
	DroneDock = "DroneDock", -- part a camera's drones launch from and return to; DockId (LookVector = out into the room)
	AmbienceZone = "AmbienceZone", -- invisible room box: Bed (sound key), Reverb (preset), Room
	DroneArena = "DroneArena", -- invisible box a dock's drones stay inside (their room); DockId
	SecurityDrone = "SecurityDrone", -- a flying drone part the server spawns on an alarm; DroneState, TargetUserId, Goal
	Elevator = "Elevator", -- invisible box inside the start elevator's cab (GameFlowService makes a zone of it)
	ElevatorDisplay = "ElevatorDisplay", -- floor display part above the elevator doors (client builds its SurfaceGui; Face attribute)
	ElevatorLight = "ElevatorLight", -- the cab's ceiling light (neon part with a PointLight); flickers during the ride
	ShaftLight = "ShaftLight", -- a light bar in the fake shaft behind the cab window; Span (studs it loops over)
	StormWindow = "StormWindow", -- a window's glass (or a glass roof's sky point): Room, Kind ("Window" | "Roof"); holds ObjectValue Flash (-> a FlashSource part with a SpotLight aimed in) and Attachment Rain (rain-on-glass sound)
	RainEmitter = "RainEmitter", -- invisible part outside a window or over a glass roof; its ParticleEmitter rains while you're near
	Spider = "Spider", -- invisible anchored root of a wandering spider (server moves it over floors, walls, ceilings); the client draws the rigged model and its IK legs on it; Speed, Paused
	Trailer = "Trailer", -- the place's trailer folder: each child folder is a shot of CutsceneService Helper points (TrailerService)
	HeadLamp = "HeadLamp", -- the "Lamp" Attachment on a character's torso holding its chest lamp's lights (FlashlightService; name kept from the old head lamp)
	LightFixture = "LightFixture", -- part holding a light fixture's light(s): Room, Emergency (exit/emergency: stays on); its lights have WantsShadow (the client's shadow budget picks which cast)
	LightSwitch = "LightSwitch", -- a light switch's plate; Room (the room it switches); its Model has a PromptLocation and a Toggle part
	DropZone = "DropZone", -- invisible box in the getaway van's cargo bed: art resting in it is delivered (HeistService)
	GetawayVan = "GetawayVan", -- the getaway van's body part; its Model's PromptLocation holds the "Drive away" prompt
	Leaderboard = "Leaderboard", -- Hub board part (its Front face shows the best-haul leaderboard; LeaderboardController draws it)
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
	MonsterSpawn = "MonsterSpawn", -- proving grounds: a station's spawn pad; Station attribute is its name (MonsterSpawnService)
	CageWall = "CageWall", -- proving grounds: a glass pane of the box the ball is shut in (NavCage grapples it)
	LabLight = "LabLight", -- proving grounds: a light fixture of the cage's lab; turns red in alert mode (LabAlertController)
	LabZone = "LabZone", -- proving grounds: invisible box filling the cage lab; inside it the lab's colour grade applies (LabAlertController, a ZoneRoot Zone)
	AlertSiren = "AlertSiren", -- proving grounds: a spinning siren light (a model with a Rotor part) that runs in alert mode (LabAlertController)
	CageLungeZone = "CageLungeZone", -- proving grounds: invisible box round the glass box; players in it get surprise head shots (NavCage, a ZoneRoot Zone)
	ClimbRoute = "ClimbRoute", -- invisible part holding a climb route: Attachments "1".."N" on walls/ceilings + a PathfindingLink (ClimbRoutes)
})
