--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	Door = "Door", -- door panel part, placed closed; attributes DoorId, Style ("Slide" | "Lift"), SlideSign, Locked
	DoorButton = "DoorButton", -- wall button part; attribute DoorId opens/closes every Door with that id
	Doorway = "Doorway", -- optional invisible marker part in a door opening (Size.X = width, LookVector = through)
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
})
