--!strict
-- Every CollectionService tag in the game. Require this instead of writing tag strings.
return table.freeze({
	TentacleBall = "TentacleBall", -- enemy ball part; client adds Verlet limbs to it
	LimbDonor = "LimbDonor", -- folder of one character's Head/arm/leg parts (ReplicatedStorage.Assets.LimbDonors)
})
