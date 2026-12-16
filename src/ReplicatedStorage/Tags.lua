--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	Doorway = "Doorway", -- optional invisible marker part in a door opening (Size.X = width, LookVector = through)
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
})
