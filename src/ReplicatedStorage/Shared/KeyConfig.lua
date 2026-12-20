--!strict
--[[
	KeyConfig: the colored keys and the doors they open.

	Keys[id]:
	  Name    what players read ("the blue key")
	  Color   the key, its doors' signs and their buttons
	  Shape   "Diamond" | "Square" | "Circle": the key's bow and the doors' signs,
	          so nobody has to tell keys apart by color
	  Opens   what lies behind its doors, for messages
	  Room    the room whose paintings may hide it (nil = not placed yet)

	A door is locked by a key with `key = "<id>"` in its room module (Level/Rooms).
	The numbers are defaults: KeyService and KeyController keep live copies the
	debug window can tune.
]]
export type KeyDef = { Name: string, Color: Color3, Shape: string, Opens: string, Room: string? }

return table.freeze({
	Keys = table.freeze({
		Blue = table.freeze({
			Name = "blue key",
			Color = Color3.fromRGB(70, 150, 255),
			Shape = "Diamond",
			Opens = "Great Court",
			Room = "Lobby",
		}),
		Orange = table.freeze({
			Name = "orange key",
			Color = Color3.fromRGB(255, 140, 50),
			Shape = "Square",
			Opens = "west wing",
		}),
		Green = table.freeze({
			Name = "green key",
			Color = Color3.fromRGB(95, 215, 100),
			Shape = "Circle",
			Opens = "east wing",
		}),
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
