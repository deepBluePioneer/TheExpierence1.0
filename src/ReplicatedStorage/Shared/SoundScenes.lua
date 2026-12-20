--!strict
--[[
	SoundScenes: sounds that play together in the game, to balance against each
	other in the SoundMix place. The Mixer plays a scene around the scene pad.

	Layer:
	  Key    SoundConfig key
	  At     where, in studs from the pad (you stand on it; -Z is ahead)
	  Level  multiplier of the key's Volume, as the feature's code plays it
	  Pitch  multiplier of the key's Pitch
	  Range  { Min, Max } when the feature's code sets the distances itself
	  Every  one-shots: { shortest, longest } seconds between plays

	Levels are copied from the feature code at typical moments (a ball 25 studs
	away, etc.), so a scene is close to the game, not identical. For the final
	check, use "Use draft" in a Chapter 1 playtest.
]]

export type Layer = {
	Key: string,
	At: Vector3,
	Level: number?,
	Pitch: number?,
	Range: { Min: number, Max: number }?,
	Every: { number }?,
}
export type Scene = { Name: string, Reverb: string, Muffle: number?, Layers: { Layer } }

-- A room's bed, as AmbienceController places it: four emitters over the room's quarters.
local function bed(key: string, width: number, length: number, layers: { Layer }): { Layer }
	local reach = math.max(width, length)
	local range = { Min = math.max(reach * 0.3, 8), Max = math.sqrt(width ^ 2 + length ^ 2) * 0.5 + 40 }
	for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
		table.insert(layers, { Key = key, At = Vector3.new(corner.X * width / 4, 8, corner.Y * length / 4), Level = 0.55, Range = range })
	end
	return layers
end

local OUTSIDE = { Min = 8, Max = 45 } -- StormController's downpour through a window
local THUNDER = { Min = 12, Max = 90 }

local SCENES: { Scene } = {
	{
		Name = "Great Hall at rest",
		Reverb = "Hall",
		Layers = bed("Ambience.GreatHall", 60, 90, {
			{ Key = "Music.GreatHall", At = Vector3.new(0, 18, -20) },
			{ Key = "Ambience.Creak", At = Vector3.new(22, 10, -18), Every = { 8, 14 } },
			{ Key = "Ambience.Thud", At = Vector3.new(-26, 4, -24), Every = { 12, 20 } },
		}),
	},
	{
		Name = "Storm at a window",
		Reverb = "Room",
		Layers = bed("Ambience.Lobby", 48, 48, {
			{ Key = "Storm.RainGlass", At = Vector3.new(-8, 7, -14) },
			{ Key = "Storm.RainDistant", At = Vector3.new(-8, 7, -14), Range = OUTSIDE },
			{ Key = "Storm.RainGlass", At = Vector3.new(8, 7, -14) },
			{ Key = "Storm.RainDistant", At = Vector3.new(8, 7, -14), Range = OUTSIDE },
			{ Key = "Storm.ThunderNear", At = Vector3.new(-8, 7, -14), Level = 0.55, Range = THUNDER, Every = { 14, 22 } },
			{ Key = "Storm.ThunderFar", At = Vector3.new(8, 7, -14), Level = 0.45, Range = THUNDER, Every = { 9, 16 } },
		}),
	},
	{
		Name = "Glass roof in the rain",
		Reverb = "Room",
		Layers = bed("Ambience.Greenhouse", 48, 60, {
			{ Key = "Storm.RainRoof", At = Vector3.new(-12, 22, -12) },
			{ Key = "Storm.RainRoof", At = Vector3.new(12, 22, -12) },
			{ Key = "Storm.RainDistant", At = Vector3.new(0, 22, 12), Range = OUTSIDE },
		}),
	},
	{
		Name = "Corridor: lamps and spiders",
		Reverb = "Corridor",
		Layers = bed("Ambience.Corridor", 16, 60, {
			{ Key = "Light.Buzz", At = Vector3.new(0, 11, -8), Level = 0.8 },
			{ Key = "Light.Spark", At = Vector3.new(0, 11, -22), Every = { 4, 8 } },
			{ Key = "Spider.Skitter", At = Vector3.new(-6, 6, -14) },
			{ Key = "Spider.Step", At = Vector3.new(-6, 6, -14), Every = { 0.15, 0.35 } },
		}),
	},
	{
		Name = "Chase",
		Reverb = "Hall",
		Layers = bed("Ambience.GreatHall", 60, 90, {
			{ Key = "Music.GreatHall", At = Vector3.new(0, 18, -20), Level = 0.15 }, -- ducked by the ball
			{ Key = "Music.Chase", At = Vector3.new(0, 4, 25), Level = 0.7, Range = { Min = 40, Max = 220 } },
			{ Key = "Ball.Move", At = Vector3.new(0, 4, 25), Level = 1, Pitch = 1.2 },
			{ Key = "Ball.Strike", At = Vector3.new(0, 4, 18), Every = { 3, 6 } },
			{ Key = "Ball.Thud", At = Vector3.new(0, 2, 18), Every = { 4, 8 } },
		}),
	},
	{
		Name = "Hiding, ball outside",
		Reverb = "Hall",
		Muffle = 1,
		Layers = bed("Ambience.GreatHall", 60, 90, {
			{ Key = "Hide.Heartbeat", At = Vector3.new(0, 3, -2), Level = 0.95, Pitch = 1.35 },
			{ Key = "Hide.Breath", At = Vector3.new(0, 4, -2) },
			{ Key = "Ball.Move", At = Vector3.new(6, 3, -14), Level = 0.3, Pitch = 0.95 },
			{ Key = "Ball.CheckHide", At = Vector3.new(6, 3, -14), Every = { 5, 9 } },
		}),
	},
	{
		Name = "Security alarm",
		Reverb = "Hall",
		Layers = bed("Ambience.Atrium", 70, 70, {
			{ Key = "Camera.Siren", At = Vector3.new(0, 14, -22) },
			{ Key = "Camera.Servo", At = Vector3.new(0, 14, -22), Pitch = 1.3 },
			{ Key = "Camera.AlarmLayer", At = Vector3.new(0, 14, -22), Range = { Min = 30, Max = 160 } },
			{ Key = "Bot.Rotor", At = Vector3.new(10, 9, -14), Pitch = 1.1 },
			{ Key = "Bot.LockOn", At = Vector3.new(10, 9, -14), Every = { 5, 8 } },
			{ Key = "Bot.Shot", At = Vector3.new(10, 9, -14), Every = { 1.2, 2.4 } },
			{ Key = "Bot.Impact", At = Vector3.new(-4, 1, -5), Every = { 1.2, 2.4 } },
		}),
	},
	{
		Name = "Restoring a painting",
		Reverb = "Room",
		Layers = bed("Ambience.EastAsian", 48, 48, {
			{ Key = "Music.EastAsian", At = Vector3.new(0, 14, -14) },
			{ Key = "Restore.Wipe", At = Vector3.new(0, 5, -5) },
			{ Key = "Restore.Place", At = Vector3.new(0, 4, -5), Every = { 9, 13 } },
			{ Key = "Restore.Clean", At = Vector3.new(0, 5, -5), Every = { 10, 15 } },
			{ Key = "Restore.Hang", At = Vector3.new(14, 7, -10), Every = { 12, 17 } },
		}),
	},
	{
		Name = "Lab breakout",
		Reverb = "Room",
		Layers = {
			{ Key = "Lab.Alarm", At = Vector3.new(-18, 14, -24) },
			{ Key = "Ball.Move", At = Vector3.new(0, 5, -20), Level = 0.6, Pitch = 1.06 },
			{ Key = "Cage.GlassThud", At = Vector3.new(0, 6, -14), Every = { 0.8, 2 } },
			{ Key = "Cage.GlassCrack", At = Vector3.new(0, 6, -14), Every = { 3, 5 } },
			{ Key = "Cage.GlassSlam", At = Vector3.new(0, 5, -14), Every = { 6, 10 } },
			{ Key = "Cage.GlassShatter", At = Vector3.new(0, 6, -14), Every = { 16, 22 } },
		},
	},
}

return table.freeze(SCENES)
