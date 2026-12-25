--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	Speaker = "Speaker", -- ceiling speaker playing its room's music (attributes Room, SoundKey)
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	Door = "Door", -- door panel part, placed closed; attributes DoorId, Style ("Slide" | "Lift"), SlideSign, Locked, KeyId (the KeyConfig key that unlocks it)
	DoorButton = "DoorButton", -- wall button part; attribute DoorId opens/closes every Door with that id; KeyId, Bolt (true = unlocks its door without the key), Once (true = its prompt is gone once the door is unlocked)
	Key = "Key", -- a key waiting to be taken (KeyService); KeyId, Revealed (it can be taken now)
	KeyPlace = "KeyPlace", -- a generated museum's own hiding place for a key (Museum/Builder/Locked): invisible part in the middle of the alcove, looking into the room; KeyId, Painting (the CarryId of what hangs before it), Opens
	Wall = "Wall", -- a wall part of the museum's shell (LevelBuilder section Finish); an alcove can be cut into it (Components/Alcove)
	KeyNote = "KeyNote", -- the note that shows where a key is (its Photo child shows the painting); KeyId, server sets Image, Aspect, Title
	Painting = "Painting", -- the frame part of a painting hung by a room module (LevelBuilder section Paintings); carried like every other (Carryable)
	Carryable = "Carryable", -- root part of a framed artwork you can lift and carry (Simulation/Carry); CarryId on every part, CarrySize, CarryCenter; sim sets CarriedBy, Lifted
	Easel = "Easel", -- the hidden "Rest" part of an easel: a painting's bottom edge sits on it; EaselId, Room; server sets ArtId (the CarryId standing on it, "" = empty)
	PaintingSpot = "PaintingSpot", -- invisible part at a taken-down painting's place on the wall (RestorationService); ArtId
	FlickerLight = "FlickerLight", -- ceiling lamp part with a PointLight; FlickerStyle ("Steady" | "Buzz" | "Stutter" | "Dying"), FlickerSeed
	Chandelier = "Chandelier", -- swaying chandelier Model; its "Mount" part stays fixed, the rest swings from it
	Doorway = "Doorway", -- optional invisible marker part in a door opening (Size.X = width, LookVector = through)
	GridArt = "GridArt", -- an artwork hung by GridArt (a Model): BlockCenter, BlockSize, BlockColor (its block of wall cells), Room, Title
	GridRoom = "GridRoom", -- a space of the grid-built level (GridLevel): a Model of its Floor/Ceiling/Wall/Lintel/Post parts; RoomMin, RoomMax, Kind ("Room" | "Corridor"), Round
	HidingSpot = "HidingSpot", -- invisible anchor part of a hiding spot (its CFrame = the hidden pose); HideId, HideType ("Cabinet" | "Crawlspace"), Exit, Eye; FlushAt / PryStart set by the ball
	TeleportQueue = "TeleportQueue", -- hub queue zone part; Place = a Places key, MaxPlayers 1-4, Exit (CFrame outside the zone); server sets QueueCount, QueueEndsAt, QueueState
	HubElevatorDoor = "HubElevatorDoor", -- hub elevator door panel; Queue = its zone name, ClosedCFrame / OpenCFrame (HubElevatorController slides it)
	SecurityCamera = "SecurityCamera", -- wall camera Model (Head, Lens parts); Pivot (CFrame), DockId; server sets CameraState, Detect, TargetUserId, AimYaw, AimPitch, AlarmUntil
	DroneDock = "DroneDock", -- part a camera's drones launch from and return to; DockId (LookVector = out into the room)
	AmbienceZone = "AmbienceZone", -- invisible room box: Bed (sound key), Reverb (preset), Room
	DroneArena = "DroneArena", -- invisible box a dock's drones stay inside (their room); DockId
	SecurityDrone = "SecurityDrone", -- a flying drone part the server spawns on an alarm; DroneState, TargetUserId, Goal
	Elevator = "Elevator", -- invisible box inside the start elevator's cab (GameFlowService makes a zone of it)
	LeaveLever = "LeaveLever", -- the housing of the elevator lever that ends the night (Components/LeverModel); Hinge, server sets Pulled
	ElevatorDisplay = "ElevatorDisplay", -- floor display part above the elevator doors (client builds its SurfaceGui; Face attribute)
	ElevatorLight = "ElevatorLight", -- the cab's ceiling light (neon part with a PointLight); flickers during the ride
	ShaftLight = "ShaftLight", -- a light bar in the fake shaft behind the cab window; Span (studs it loops over)
	StormWindow = "StormWindow", -- a window's glass (or a glass roof's sky point): Room, Kind ("Window" | "Roof"); holds ObjectValue Flash (-> a FlashSource part with a SpotLight aimed in) and Attachment Rain (rain-on-glass sound)
	RainEmitter = "RainEmitter", -- invisible part outside a window or over a glass roof; its ParticleEmitter rains while you're near
	Spider = "Spider", -- invisible anchored root of a wandering spider (server moves it over floors, walls, ceilings); the client draws the rigged model and its IK legs on it; Speed, Paused
	Trailer = "Trailer", -- the place's trailer folder: each child folder is a shot of CutsceneService Helper points (TrailerService)
	HeldItem = "HeldItem", -- a Tool the arm holds by IK (HoldController); attribute Hold = its pose in HoldConfig.Poses
	Egg = "Egg", -- a Hatchery egg (the museum's Builder; Shared/EggModel): a Model of parts Foot, Body, Glow and Flap1 to Flap4, which only show, and Collider, which stops walkers and never moves. Attributes At, Size, Turn, Lean, LeanTo, Own; Near (EggService sets it: someone is near); any EggConfig slider's name overrides that number for this egg. EggController opens it
	EggZone = "EggZone", -- the box of a room that holds eggs (the museum's Builder; attribute Room): EggService looks for players in it, grown by how far eggs feel
	Hatchling = "Hatchling", -- invisible anchored root of a Hatchling that is out of its egg (HatchlingService moves it: Shared/HatchlingMind); each client draws its head and six legs on it (Components/Hatchling: Shared/HatchlingBody). Attributes Phase ("Hatching", "Follow", "Dart" or "Hide"), Egg (where its egg stands), EggSize, EggHigh; any HatchlingConfig slider's name, as a number, changes that for this one only
	MapTool = "MapTool", -- a Map Tool (MapService gives every character one; also tagged HeldItem). While it is in your own hand MapController shows the minimap. Any MapConfig slider's name on it, as a number, changes that for its holder only
	Flamethrower = "Flamethrower", -- a flamethrower Tool (FlamethrowerModel): its Handle has Attachments Nozzle and Pilot; FlamethrowerController draws its fire
	HeadLamp = "HeadLamp", -- the "Lamp" Attachment on a character's torso holding its chest lamp's lights (FlashlightService; name kept from the old head lamp)
	LightFixture = "LightFixture", -- part holding a light fixture's light(s): Room, Emergency (exit/emergency: stays on); its lights have WantsShadow (the client's shadow budget picks which cast)
	LightSwitch = "LightSwitch", -- a light switch's plate; Room (the room it switches); its Model has a PromptLocation and a Toggle part
	Leaderboard = "Leaderboard", -- Hub board part (its Front face shows the best-restoration leaderboard; LeaderboardController draws it)
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
	HuntIgnore = "HuntIgnore", -- invisible box the hunting ball never searches in (HuntSearch)
	Hanging = "Hanging", -- what hangs from ceilings (a folder or model of it): the ball passes through it up there (NavCrawler)
	MonsterSpawn = "MonsterSpawn", -- proving grounds: a station's spawn pad; Station attribute is its name (MonsterSpawnService)
	CageWall = "CageWall", -- proving grounds: a glass pane of the box the ball is shut in (NavCage grapples it)
	LabLight = "LabLight", -- proving grounds: a light fixture of the cage's lab; turns red in alert mode (LabAlertController)
	LabZone = "LabZone", -- proving grounds: invisible box filling the cage lab; inside it the lab's colour grade applies (LabAlertController, a ZoneRoot Zone)
	AlertSiren = "AlertSiren", -- proving grounds: a spinning siren light (a model with a Rotor part) that runs in alert mode (LabAlertController)
	CageLungeZone = "CageLungeZone", -- proving grounds: invisible box round the glass box; players in it get surprise head shots (NavCage, a ZoneRoot Zone)
	ClimbRoute = "ClimbRoute", -- invisible part holding a climb route: Attachments "1".."N" on walls/ceilings + a PathfindingLink (ClimbRoutes)
	SoundStand = "SoundStand", -- SoundMix: one sound's stand (a model; Key attribute = its SoundConfig key; a Speaker part it plays from, a PromptLocation)
	SoundScenePad = "SoundScenePad", -- SoundMix: the part sound scenes play around (SoundScenes positions are offsets from it)
})
