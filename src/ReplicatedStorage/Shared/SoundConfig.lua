--!strict
--[[
	SoundConfig: the catalogue of every sound in the game, by key.

	Code never uses asset ids: it plays keys through AudioController
	(Play(key, at?) for one-shots, Loop(key, at?) for loops). An empty Asset
	is silent, so a key can be wired up before its sound exists.

	Entry fields (defaults in DEFAULTS):
	  Asset        "rbxassetid://..." ("" = silent)
	  Bus          "Ambience" | "Sfx" | "Music" | "Ui" | "Weather" (rain and thunder: muffled by distance, indoor tail)
	  Volume       0..3
	  Loop         true for beds, hums, rotors, sirens
	  Pitch        playback speed
	  PitchJitter  ± random pitch per play (one-shots)
	  Min, Max     3D distance: full volume within Min, silent beyond Max
	  Cooldown     seconds before the same key can play again (one-shots)
	  Length       one-shots: stop after this many seconds (0 = whole file)
	  RandomStart  one-shots: start at a random point (slices of a long take)
	  MaxVoices    one-shots: at most this many playing at once (0 = no cap)

	Sources: free sites only (CC0 / Pixabay licence / royalty-free), credited
	in assets/audio/CREDITS.md with the Roblox id each was uploaded as.
]]

export type Bus = "Ambience" | "Sfx" | "Music" | "Ui" | "Weather"

export type Entry = {
	Asset: string,
	Bus: Bus,
	Volume: number,
	Loop: boolean,
	Pitch: number,
	PitchJitter: number,
	Min: number,
	Max: number,
	Cooldown: number,
	Length: number,
	RandomStart: boolean,
	MaxVoices: number,
}

local DEFAULTS: Entry = {
	Asset = "",
	Bus = "Sfx",
	Volume = 1,
	Loop = false,
	Pitch = 1,
	PitchJitter = 0,
	Min = 6,
	Max = 60,
	Cooldown = 0,
	Length = 0,
	RandomStart = false,
	MaxVoices = 0,
}

-- key = { Bus, Volume, Loop?, overrides... }; Asset ids are filled in as sounds are uploaded.
local SOUNDS: { [string]: { [string]: any } } = {
	-- Room ambience beds (2D, crossfaded by AmbienceController)
	["Ambience.Lobby"] = { Asset = "rbxassetid://116908081391348", Bus = "Ambience", Volume = 0.5, Loop = true },
	["Ambience.GreatHall"] = { Asset = "rbxassetid://77607872060489", Bus = "Ambience", Volume = 0.55, Loop = true },
	["Ambience.Warehouse"] = { Asset = "rbxassetid://108951187189401", Bus = "Ambience", Volume = 0.5, Loop = true },
	["Ambience.Offices"] = { Asset = "rbxassetid://134980621747159", Bus = "Ambience", Volume = 0.45, Loop = true },
	["Ambience.Atrium"] = { Asset = "rbxassetid://114605703857486", Bus = "Ambience", Volume = 0.5, Loop = true },
	["Ambience.Corridor"] = { Asset = "rbxassetid://85416774684145", Bus = "Ambience", Volume = 0.4, Loop = true },
	["Ambience.Egypt"] = { Asset = "rbxassetid://122319758410312", Bus = "Ambience", Volume = 0.45, Loop = true }, -- a dark tomb drone (was desert wind)
	["Ambience.Fossils"] = { Asset = "rbxassetid://114066762506439", Bus = "Ambience", Volume = 0.5, Loop = true },
	["Ambience.ArmsArmour"] = { Asset = "rbxassetid://121305637511323", Bus = "Ambience", Volume = 0.5, Loop = true }, -- a dark castle hall
	["Ambience.Greek"] = { Asset = "rbxassetid://100514288248462", Bus = "Ambience", Volume = 0.5, Loop = true }, -- a vast, almost empty hall with air handling
	["Ambience.Assyrian"] = { Asset = "rbxassetid://116512402816188", Bus = "Ambience", Volume = 0.45, Loop = true }, -- an ancient tomb drone
	["Ambience.Flight"] = { Asset = "rbxassetid://127427852814202", Bus = "Ambience", Volume = 0.45, Loop = true }, -- a huge hangar-like hall, machines far off
	["Ambience.Greenhouse"] = { Asset = "rbxassetid://72217070936640", Bus = "Ambience", Volume = 0.45, Loop = true }, -- rain heard inside a greenhouse
	["Ambience.EastAsian"] = { Asset = "rbxassetid://74240293508425", Bus = "Ambience", Volume = 0.45, Loop = true }, -- a quiet, empty room tone (was bamboo in the wind)
	["Spider.Skitter"] = { Asset = "rbxassetid://73177297346195", Bus = "Sfx", Volume = 0.35, Loop = true, Min = 4, Max = 30 }, -- each spider's body while it walks (louder and lower for big ones)
	["Spider.Step"] = { Asset = "rbxassetid://130078604018910", Bus = "Sfx", Volume = 0.3, PitchJitter = 0.12, Min = 2, Max = 18, MaxVoices = 6 }, -- one foot landing, where it lands (scaled by spider size)
	["Ambience.Legends"] = { Asset = "rbxassetid://102959611207563", Bus = "Ambience", Volume = 0.5, Loop = true }, -- a strange attic: the Hall of Legends' own bed
	-- Room music from the ceiling speakers (3D on the Music bus; SpeakerController
	-- fades a room's track in while you're in that room). Quiet: it sits under
	-- the beds and gameplay sounds.
	["Music.GreatHall"] = { Asset = "rbxassetid://134421089907316", Bus = "Music", Volume = 0.35, Loop = true, Min = 20, Max = 140 },
	["Music.Lobby"] = { Asset = "rbxassetid://118742256511725", Bus = "Music", Volume = 0.35, Loop = true, Min = 16, Max = 110 },
	["Music.Atrium"] = { Asset = "rbxassetid://86879690028199", Bus = "Music", Volume = 0.3, Loop = true, Min = 20, Max = 140 },
	["Music.ArmsArmour"] = { Asset = "rbxassetid://122495362871019", Bus = "Music", Volume = 0.3, Loop = true, Min = 16, Max = 110 },
	["Music.EastAsian"] = { Asset = "rbxassetid://76861447681993", Bus = "Music", Volume = 0.35, Loop = true, Min = 16, Max = 110 },
	["Music.Egypt"] = { Asset = "rbxassetid://79447216934412", Bus = "Music", Volume = 0.3, Loop = true, Min = 16, Max = 120 },
	["Music.FlightJazz"] = { Asset = "rbxassetid://137523861829372", Bus = "Music", Volume = 0.3, Loop = true, Min = 14, Max = 80 },
	["Music.Space"] = { Asset = "rbxassetid://93127806423500", Bus = "Music", Volume = 0.4, Loop = true, Min = 14, Max = 80 },
	-- Random one-shots around the room you're in (3D)
	["Ambience.Creak"] = { Asset = "rbxassetid://86626940110866", Bus = "Ambience", Volume = 0.6, PitchJitter = 0.12, Min = 10, Max = 90 },
	["Ambience.Drip"] = { Asset = "rbxassetid://134842398963037", Bus = "Ambience", Volume = 0.5, PitchJitter = 0.15, Min = 4, Max = 45 },
	["Ambience.Thud"] = { Asset = "rbxassetid://86958233354998", Bus = "Ambience", Volume = 0.6, PitchJitter = 0.1, Min = 15, Max = 120 },
	["Ambience.Pipe"] = { Asset = "rbxassetid://90566816309299", Bus = "Ambience", Volume = 0.5, PitchJitter = 0.1, Min = 10, Max = 90 },

	-- Lamps
	["Light.Buzz"] = { Asset = "rbxassetid://75182712879907", Volume = 0.35, Loop = true, Min = 2, Max = 22 },
	["Light.Spark"] = { Asset = "rbxassetid://138037957155307", Volume = 0.5, PitchJitter = 0.15, Min = 3, Max = 35, Cooldown = 0.25, Length = 1.2, RandomStart = true, MaxVoices = 3 },
	["Light.Crackle"] = { Asset = "rbxassetid://138037957155307", Volume = 0.45, PitchJitter = 0.1, Min = 3, Max = 35, Cooldown = 0.6, Length = 2, RandomStart = true, MaxVoices = 2 },

	-- Doors
	["Lights.Switch"] = { Asset = "rbxassetid://97504055101735", Bus = "Sfx", Volume = 0.7, PitchJitter = 0.06, Min = 2, Max = 24 }, -- a wall light switch flipped (from the switch)
	["Lights.Flicker"] = { Asset = "rbxassetid://138037957155307", Bus = "Sfx", Volume = 0.3, PitchJitter = 0.15, Min = 2, Max = 26, Length = 0.2, RandomStart = true, MaxVoices = 6 }, -- a tube ticking as it flashes while warming up (a slice of the flicker-on recording)
	["Lights.Settle"] = { Asset = "rbxassetid://97504055101735", Bus = "Sfx", Volume = 0.4, Pitch = 0.55, PitchJitter = 0.08, Min = 2, Max = 24, MaxVoices = 6 }, -- the low clunk as a fixture catches and holds (the switch click, pitched down)
	["Door.Button"] = { Asset = "rbxassetid://128858050235029", Volume = 0.8, PitchJitter = 0.05, Min = 3, Max = 40 },
	["Door.Denied"] = { Asset = "rbxassetid://120770903602919", Volume = 0.7, Min = 3, Max = 40 },
	["Door.Open"] = { Asset = "rbxassetid://77379981762554", Volume = 0.9, PitchJitter = 0.05, Min = 8, Max = 80 },
	["Door.Close"] = { Asset = "rbxassetid://98022697042429", Volume = 0.9, PitchJitter = 0.05, Min = 8, Max = 80 },

	-- Elevator (start of the round)
	["Elevator.Hum"] = { Asset = "", Volume = 0.6, Loop = true, Min = 6, Max = 40 },
	["Elevator.Jolt"] = { Asset = "", Volume = 0.9, Min = 6, Max = 40 },
	["Elevator.Ding"] = { Asset = "", Volume = 0.8, Min = 6, Max = 60 },
	["Elevator.Lever"] = { Asset = "rbxassetid://97504055101735", Volume = 0.9, Pitch = 0.45, Min = 4, Max = 50 }, -- the leave lever pulled, from the lever (the light switch click, pitched down)
	["Flashlight.Click"] = { Asset = "rbxassetid://97504055101735", Bus = "Sfx", Volume = 0.45, Pitch = 1.6, PitchJitter = 0.05, Min = 1, Max = 14 }, -- a flashlight switched on or off, from the torch (the light switch click, pitched up)


	-- Hiding
	["Hide.Enter"] = { Asset = "rbxassetid://98136568403452", Volume = 0.8, PitchJitter = 0.06, Min = 4, Max = 40 },
	["Hide.Exit"] = { Asset = "rbxassetid://82967651715496", Volume = 0.8, PitchJitter = 0.06, Min = 4, Max = 40 },
	["Carry.Grab"] = { Asset = "", Volume = 0.7, PitchJitter = 0.08, Min = 4, Max = 40 }, -- art lifted off the wall (no CC0 sound yet)
	["Carry.Drop"] = { Asset = "", Volume = 0.7, PitchJitter = 0.08, Min = 4, Max = 50 }, -- let go (no CC0 sound yet)
	-- Keys (KeyController; silent until sounds are picked)
	["Key.Take"] = { Asset = "", Bus = "Sfx", Volume = 0.8, PitchJitter = 0.04, Min = 4, Max = 40 }, -- a key taken from its alcove
	["Key.Unlock"] = { Asset = "", Bus = "Sfx", Volume = 0.9, Min = 6, Max = 60 }, -- a locked door's bolts drawing back (from the button it was used at)
	-- Restoration (RestorationController; silent until sounds are picked)
	["Restore.Wipe"] = { Asset = "", Bus = "Sfx", Volume = 0.5, Loop = true, Min = 4, Max = 30 }, -- cloth dragging through web, from the canvas
	["Restore.Clean"] = { Asset = "", Bus = "Sfx", Volume = 0.7, Min = 5, Max = 50 }, -- the last wisps fall off a painting
	["Restore.Place"] = { Asset = "", Bus = "Sfx", Volume = 0.6, PitchJitter = 0.06, Min = 4, Max = 40 }, -- a painting set on an easel
	["Restore.Hang"] = { Asset = "", Bus = "Sfx", Volume = 0.8, PitchJitter = 0.04, Min = 6, Max = 60 }, -- a painting back on its hook
	["Ui.Results"] = { Asset = "", Bus = "Ui", Volume = 0.6, Min = 30, Max = 400 }, -- the results screen opens
	["Hide.Heartbeat"] = { Asset = "rbxassetid://130597023254925", Bus = "Ui", Volume = 0.8, Loop = true },
	["Hide.Breath"] = { Asset = "rbxassetid://137181731155690", Bus = "Ui", Volume = 0.35, Loop = true },

	-- Tentacle ball
	["Ball.Move"] = { Asset = "rbxassetid://85695127706048", Volume = 0.8, Loop = true, Min = 8, Max = 90 },
	["Ball.Prowl"] = { Asset = "rbxassetid://85326891670753", Volume = 0.6, PitchJitter = 0.12, Min = 8, Max = 70, Cooldown = 2 },
	["Ball.Spotted"] = { Asset = "rbxassetid://91718092925411", Bus = "Music", Volume = 0.9, Cooldown = 6, Min = 40, Max = 200 },
	["Ball.Search"] = { Asset = "rbxassetid://85326891670753", Volume = 0.6, PitchJitter = 0.1, Min = 8, Max = 70, Cooldown = 3 },
	["Ball.Strike"] = { Asset = "rbxassetid://120667355393069", Volume = 0.9, PitchJitter = 0.08, Min = 8, Max = 90, Cooldown = 0.8 },
	["Ball.CheckHide"] = { Asset = "rbxassetid://82760752466510", Volume = 0.8, PitchJitter = 0.08, Min = 6, Max = 60, Cooldown = 2 },
	["Ball.Thud"] = { Asset = "rbxassetid://119771616994223", Volume = 0.9, PitchJitter = 0.1, Min = 10, Max = 100, Cooldown = 0.5 },
	["Ball.Hit"] = { Asset = "rbxassetid://133297473612156", Bus = "Ui", Volume = 0.9, PitchJitter = 0.06, Cooldown = 0.3, Min = 10, Max = 80 },
	["Music.Chase"] = { Asset = "rbxassetid://71160199544516", Bus = "Music", Volume = 0.7, Loop = true },

	-- Security cameras
	["Camera.Servo"] = { Asset = "rbxassetid://107287945325410", Volume = 0.3, Loop = true, Min = 3, Max = 30 },
	["Camera.Beep"] = { Asset = "rbxassetid://76544280089603", Volume = 0.6, Min = 4, Max = 50 },
	["Camera.Siren"] = { Asset = "rbxassetid://110946158383845", Volume = 0.8, Loop = true, Min = 10, Max = 120 },
	["Camera.AlarmLayer"] = { Asset = "rbxassetid://116143354947149", Bus = "Music", Volume = 0.5, Loop = true },
	["Camera.PowerDown"] = { Asset = "rbxassetid://77354606621054", Volume = 0.6, Min = 4, Max = 50 },

	-- Security bots
	["Bot.Rotor"] = { Asset = "rbxassetid://94487926023136", Volume = 0.6, Loop = true, Min = 6, Max = 80 },
	["Bot.Launch"] = { Asset = "rbxassetid://91591662856657", Volume = 0.8, Min = 6, Max = 80 },
	["Bot.LockOn"] = { Asset = "rbxassetid://111578164488761", Volume = 0.7, Min = 6, Max = 70, Cooldown = 1.5 },
	["Bot.Scan"] = { Asset = "rbxassetid://107523938951503", Volume = 0.5, PitchJitter = 0.05, Min = 6, Max = 70, Cooldown = 2.5 },
	["Bot.PowerDown"] = { Asset = "rbxassetid://121321495990076", Volume = 0.6, Min = 6, Max = 70 },
	["Bot.Shot"] = { Asset = "rbxassetid://73036641392196", Volume = 0.8, PitchJitter = 0.08, Min = 6, Max = 120 },
	["Bot.Impact"] = { Asset = "rbxassetid://131554003472219", Volume = 0.6, PitchJitter = 0.15, Min = 3, Max = 45 },

	-- Storm (StormController): thunder after each lightning strike, rain at windows and glass roofs
	["Storm.ThunderNear"] = { Asset = "rbxassetid://85887604560857", Bus = "Weather", Volume = 1, PitchJitter = 0.06, Min = 60, Max = 500 },
	["Storm.ThunderFar"] = { Asset = "rbxassetid://135330898063492", Bus = "Weather", Volume = 0.8, PitchJitter = 0.08, Min = 60, Max = 500 },
	["Storm.ThunderMuffled"] = { Asset = "rbxassetid://80316724608981", Bus = "Weather", Volume = 0.6, PitchJitter = 0.08, Min = 60, Max = 500 }, -- a real rumble, low-passed as if through walls
	["Storm.RainGlass"] = { Asset = "rbxassetid://118625807092894", Bus = "Weather", Volume = 0.06, Loop = true, Min = 4, Max = 40 },
	["Storm.RainRoof"] = { Asset = "rbxassetid://104254464571247", Bus = "Weather", Volume = 0.13, Loop = true, Min = 10, Max = 70 },
	["Storm.RainDistant"] = { Asset = "rbxassetid://101385151790976", Bus = "Weather", Volume = 0.05, Loop = true },

	-- The caged ball (CageController): arms hitting the inside of the glass box
	["Cage.GlassThud"] = { Asset = "", Volume = 0.6, PitchJitter = 0.12, Min = 4, Max = 50, MaxVoices = 4 }, -- an arm's tip sticking to the glass
	["Lab.Alarm"] = { Asset = "", Loop = true, Volume = 0.7, Min = 10, Max = 90 }, -- the lab's alert alarm, from each siren (LabAlertController)
	["Cage.GlassShatter"] = { Asset = "", Volume = 1, PitchJitter = 0.05, Min = 8, Max = 120 }, -- the pane breaking (CageController)
	["Cage.GlassCrack"] = { Asset = "", Volume = 0.9, PitchJitter = 0.1, Min = 5, Max = 60, MaxVoices = 4 }, -- the glass cracking where an arm hit (CrackController)
	["Cage.GlassSlam"] = { Asset = "", Volume = 1, PitchJitter = 0.06, Min = 6, Max = 70 }, -- a surprise head shot slamming the glass in front of a face

	-- Screen UI
	["Ui.Click"] = { Asset = "rbxassetid://115150232316011", Bus = "Ui", Volume = 0.6 },
	["Ui.AlarmSting"] = { Asset = "rbxassetid://130254568878691", Bus = "Ui", Volume = 0.8, Cooldown = 3, Min = 30, Max = 160 },
	["Ui.MeterTick"] = { Asset = "rbxassetid://104971505830022", Bus = "Ui", Volume = 0.4, Cooldown = 0.12, Min = 30, Max = 160 },
}

-- Other recordings to try for a key in the SoundMix place's Mixer, next to the
-- one above. Only sounds already uploaded to Roblox and credited in
-- assets/audio/CREDITS.md; never AI-generated audio. (Audio ids pasted into the
-- Mixer are kept in its draft and show "licence not recorded".)
export type Candidate = { Asset: string, Name: string, Source: string, Licence: string }

local CANDIDATES: { [string]: { Candidate } } = {
	-- The earlier picks, uploaded and credited before they were replaced.
	["Ambience.Warehouse"] = {
		{ Asset = "rbxassetid://75719005522624", Name = "Large Warehouse/Factory Ambience", Source = "Freesound, fimrod", Licence = "CC0" },
	},
	["Ambience.Offices"] = {
		{ Asset = "rbxassetid://120208857072931", Name = "Ambient low hum (aircon)", Source = "Freesound, TimBahrij", Licence = "CC0" },
	},
	["Ambience.Corridor"] = {
		{ Asset = "rbxassetid://111096487819513", Name = "Room white noise", Source = "Freesound, Littleboot", Licence = "CC0" },
	},
	["Ambience.Egypt"] = {
		{ Asset = "rbxassetid://90043247990887", Name = "Desert wind stereo", Source = "Freesound, KasDonatov", Licence = "CC0" },
	},
	["Ambience.EastAsian"] = {
		{ Asset = "rbxassetid://71921007469115", Name = "Bamboo Creaking in Wind", Source = "Freesound, Yoyodaman234", Licence = "CC0" },
	},
	["Storm.ThunderNear"] = {
		{ Asset = "rbxassetid://140711695625209", Name = "Thunderclap", Source = "Freesound, Fission9", Licence = "CC0" },
	},
	["Storm.ThunderFar"] = {
		{ Asset = "rbxassetid://140028658714160", Name = "Distant Thunder 4", Source = "Freesound, Fission9", Licence = "CC0" },
	},
	["Storm.ThunderMuffled"] = {
		{ Asset = "rbxassetid://72236323810678", Name = "Thunder DRY rolling distant low rumbles", Source = "Freesound, TRP", Licence = "CC0" },
	},
	["Storm.RainRoof"] = {
		{ Asset = "rbxassetid://74741798117463", Name = "Rain as heard from inside a greenhouse", Source = "Freesound, richwise", Licence = "CC0" },
	},
	["Storm.RainDistant"] = {
		{ Asset = "rbxassetid://86707022698836", Name = "Heavy_Rain_Loop", Source = "Freesound, Rubaoliva", Licence = "CC0" },
	},
}

local catalogue: { [string]: Entry } = {}
for key, fields in SOUNDS do
	local entry = table.clone(DEFAULTS)
	for name, value in fields do
		(entry :: any)[name] = value
	end
	catalogue[key] = table.freeze(entry)
end

return table.freeze({
	Sounds = table.freeze(catalogue),
	Candidates = table.freeze(CANDIDATES),
	Defaults = table.freeze(table.clone(DEFAULTS)), -- the fields an entry gets when it leaves one out
	Buses = table.freeze({ "Ambience", "Sfx", "Music", "Ui", "Weather" }),
	-- Bus volumes and effects (AudioController reads its live copy).
	Mix = table.freeze({
		Master = 1,
		Ambience = 0.8,
		Sfx = 1,
		Music = 0.7,
		Ui = 0.9,
		MuffleDb = -24, -- high/mid cut on Ambience + Sfx while hidden
		-- Weather (rain, thunder): heard from inside. Every weather sound gets its own
		-- low-pass, deeper the further you are from where it plays (the window), and
		-- the bus adds a fixed indoor tail.
		Weather = 0.9,
		WeatherNearDb = -8, -- treble cut right at the glass
		WeatherFarDb = -32, -- treble cut at WeatherMuffleEnd and beyond
		WeatherMidFarDb = -12, -- mid cut at WeatherMuffleEnd and beyond
		WeatherMuffleStart = 3, -- studs from the source where the muffling starts to deepen
		WeatherMuffleEnd = 30, -- studs where it is at its deepest
		WeatherDecay = 2.2, -- the indoor reverb tail (seconds)
		WeatherWet = -13, -- its level (dB)
		FadeTime = 2, -- seconds for ambience crossfades
	}),
	-- Reverb presets on the Ambience + Sfx buses, chosen by the room you're in.
	Reverb = table.freeze({
		None = table.freeze({ DecayTime = 0.3, WetLevel = -60 }),
		Room = table.freeze({ DecayTime = 0.8, WetLevel = -14 }),
		Corridor = table.freeze({ DecayTime = 1.4, WetLevel = -11 }),
		Hall = table.freeze({ DecayTime = 3.2, WetLevel = -8 }),
		Warehouse = table.freeze({ DecayTime = 2.4, WetLevel = -9 }),
	}),
})
