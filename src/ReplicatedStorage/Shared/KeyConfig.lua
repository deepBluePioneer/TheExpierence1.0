--!strict
--[[
	KeyConfig: the colored keys and the doors they open.

	Keys[id]:
	  Name    what players read ("the blue key")
	  Color   the key, its doors' signs and their buttons
	  Shape   "Circle" | "Triangle" | "Square" | "Diamond" | "Pentagon" | "Hexagon" |
	          "Octagon" (Components/KeyShape): the key's bow and the doors' signs, so
	          nobody has to tell keys apart by color
	  Opens   what lies behind its doors, for messages
	  Room    the room whose paintings may hide it (nil = not placed yet)

	A generated museum (LevelConfig.Builder = "Generated") uses the first six, one to
	a locked room, says itself where each is hidden (Tags.KeyPlace) and what it opens;
	their colors and shapes are the generator's (Museum/Locks).
	In the old museum a door is locked by a key with `key = "<id>"` in its room module
	(Level/Rooms), and only a key with a Room is placed.
	The numbers are defaults: KeyService and KeyController keep live copies the
	debug window can tune.
]]
export type KeyDef = { Name: string, Color: Color3, Shape: string, Opens: string, Room: string? }

return table.freeze({
	Keys = table.freeze({
		Red = table.freeze({ Name = "red key", Color = Color3.fromHex("#d0392b"), Shape = "Circle", Opens = "locked room" }),
		Blue = table.freeze({
			Name = "blue key",
			Color = Color3.fromHex("#2f6fd0"),
			Shape = "Square",
			Opens = "Great Court",
			Room = "Lobby",
		}),
		Yellow = table.freeze({ Name = "yellow key", Color = Color3.fromHex("#e8b720"), Shape = "Triangle", Opens = "locked room" }),
		Green = table.freeze({ Name = "green key", Color = Color3.fromHex("#2fa05a"), Shape = "Hexagon", Opens = "east wing" }),
		Purple = table.freeze({ Name = "purple key", Color = Color3.fromHex("#8a4fc4"), Shape = "Pentagon", Opens = "locked room" }),
		White = table.freeze({ Name = "white key", Color = Color3.fromHex("#eeeeea"), Shape = "Octagon", Opens = "locked room" }),
		Orange = table.freeze({ Name = "orange key", Color = Color3.fromRGB(255, 140, 50), Shape = "Diamond", Opens = "west wing" }),
	}) :: { [string]: KeyDef },

	-- Server
	PickupRange = 8, -- studs from which a key can be taken
	RevealDistance = 2.5, -- studs the painting must be off its place before the key counts as revealed
	AlcoveSize = 2.2, -- studs: the alcove's width and height (used when a key is hidden)
	AlcoveDepth = 1.5, -- studs into the wall, which is 2 thick
	AlcoveMaxHeight = 6, -- studs: the alcove's middle is never higher than this above the floor
	LightBrightness = 1.6, -- the alcove's lamp
	LightRange = 7,

	-- Client
	BobHeight = 0.15, -- studs a revealed key floats up and down
	BobTime = 2.2, -- seconds per bob
	BobEase = 4, -- how fast it starts bobbing once revealed (1/s)
	ToastTime = 4, -- seconds a message stays up
	NotePromptRange = 8, -- studs from which the note can be opened
	NoteRange = 10, -- studs: the size of the Zone round the open note; leaving it closes the note
})
