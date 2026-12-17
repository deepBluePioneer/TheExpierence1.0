--!strict
-- Security camera + drone defaults (frozen). The server keeps a live copy
-- (SecurityCameraService.Tuning) that the debug window changes through
-- SetTuning; the client keeps its own copy for the sweep and cone visuals.
-- A camera Model's attributes override these per camera (SweepAngle, ConeAngle,
-- Range, Pitch, SweepPeriod, Phase).
return table.freeze({
	Enabled = true,

	-- Camera sweep (yaw is measured from the mount's facing, out of the wall)
	SweepAngle = 50, -- degrees each side of centre
	SweepPeriod = 9, -- seconds for a full left-right-left sweep
	SweepPause = 0.18, -- fraction of the period spent paused at each end
	Pitch = 25, -- degrees the head tilts down
	TrackSpeed = 120, -- degrees/s it turns while tracking a player

	-- Vision cone
	ConeAngle = 40, -- full cone angle, degrees
	Range = 70, -- studs
	SpotTime = 1.5, -- seconds in the cone (in sight) to trigger the alarm
	DecayTime = 2.5, -- seconds for a full meter to drain once out of sight

	-- Alarm
	AlarmTime = 15, -- seconds the alarm lasts after the last sighting
	CooldownTime = 4, -- seconds after the alarm before it sweeps (and sees) again
	AlertBall = true, -- the alarm also tells the tentacle ball where the player is
	AlertInterval = 1, -- seconds between ball alerts while it can see them

	-- Drones
	-- One bot per room (DroneArena): another alarm in the room retargets it.
	DroneSpeed = 30, -- studs/s
	DroneAccel = 70, -- studs/s² (how fast they change velocity: momentum)
	DroneHover = 7, -- studs above the player's root they hold at
	DroneKeepDistance = 13, -- studs they keep from the player (their slot ring)
	DroneOrbitSpeed = 25, -- degrees/s their slots circle the player
	DroneSeparation = 7, -- studs: closer drones push apart
	DroneSeparationWeight = 1.3,
	DroneClearance = 4.5, -- studs kept from walls/props (distance field)
	DroneAvoidWeight = 1.8, -- strength of wall/prop avoidance
	DroneFeelerLength = 14, -- studs: long raycast feelers ahead
	DroneArenaMargin = 3, -- studs kept inside the room box
	DroneStuckTime = 1.2, -- seconds barely moving before it changes slot and lifts
	DroneSmoothing = 0.25, -- seconds: low-pass on the steering (higher = floatier)
	DroneTilt = 18, -- degrees of nose-down / bank at full speed
	RotorSpeed = 9, -- rotor revolutions per second (client cosmetic)
	DroneFireRange = 55, -- studs
	DroneFireInterval = 1.6, -- seconds between bursts
	DroneBurst = 3, -- shots per burst
	DroneShotGap = 0.12, -- seconds between shots in a burst
	DroneSpread = 2.5, -- degrees of aim error
	DroneDamage = 6, -- per hit
	DroneBulletSpeed = 320, -- studs/s
	DroneLoseTime = 4, -- seconds without a fix (sight, or the alarm while the player is in the room) before it searches
	DroneSearchRadius = 25, -- studs around the last sighting it searches (widens to this over 10 s)
	DroneSearchHop = 3.5, -- seconds per search point (or until it gets there)
	DroneSearchSpeed = 0.6, -- fraction of DroneSpeed while searching
	-- It flies home only when every camera in its room is back to Sweep (no time limit).
	-- Sounds: SoundConfig keys Camera.* and Bot.* (AudioController).
})
