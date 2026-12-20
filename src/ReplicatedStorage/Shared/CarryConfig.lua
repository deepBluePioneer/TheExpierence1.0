--!strict
-- Carrying art (frozen defaults). The Carry simulation reads each value from
-- a Workspace attribute "Carry<Key>" first, so the dev panel can tune it live
-- on server and clients alike (CarryService writes those attributes).
return table.freeze({
	Reach = 11, -- studs from the camera to the art you click
	HoldDistance = 3, -- studs in front of the camera, plus HoldSizeFactor x the art's size
	HoldSizeFactor = 0.45,
	HoldHeight = 0, -- studs above (+) or below (-) the middle of your view the painting's centre is held
	FollowGain = 22, -- how hard it is pulled to the hold point (1/s), on top of moving along with you
	MaxSpeed = 45, -- studs/s cap on that pull
	TurnGain = 18, -- how fast it turns to face you (1/s)
	MaxTurn = 18, -- rad/s cap
	SeeThrough = 0.4, -- how see-through the painting you carry is, for you only (0 = solid, 1 = invisible)
	DropKeep = 0.3, -- share of its velocity it keeps when you let go
	ThrowSpeed = 90, -- studs/s a small piece leaves your hands at (throw: click again while carrying)
	ThrowSizeRef = 4, -- pieces up to this size get the full speed; bigger ones less (ThrowSizeRef / size)
	ThrowMinScale = 0.5, -- the biggest pieces still get this share of ThrowSpeed
	ThrowLift = 9, -- studs/s added upward, so it arcs
	ThrowSpin = 4, -- rad/s tumble about the camera's right axis
	MaxCarrySize = 14, -- studs; LevelBuilder hangs nothing bigger, so every painting can be carried
	HoldTimeout = 0, -- unused for now (0 = carry as long as you like)
})
