--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	Door = "Door", -- door panel part, placed closed; attributes DoorId, Style ("Slide" | "Lift"), SlideSign, Locked
	DoorButton = "DoorButton", -- wall button part; attribute DoorId opens/closes every Door with that id
	Painting = "Painting", -- a painting's frame part (its Model holds the canvas); HidesNook + NookId make it a hiding spot
	GoldBar = "GoldBar", -- a gold bar in a nook; NookId links it to its painting, Value = gold it gives
	FlickerLight = "FlickerLight", -- ceiling lamp part with a PointLight; FlickerStyle ("Buzz" | "Stutter" | "Dying"), FlickerSeed
	Chandelier = "Chandelier", -- swaying chandelier Model; its "Mount" part stays fixed, the rest swings from it
	Doorway = "Doorway", -- optional invisible marker part in a door opening (Size.X = width, LookVector = through)
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
})
