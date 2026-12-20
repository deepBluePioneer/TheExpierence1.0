--!strict
-- How the Chapter level is built when a server starts (LevelService).
return table.freeze({
	-- Which builder makes the level: "Grid" generates the rooms and how they
	-- connect on the 4-stud tile grid (ServerStorage GridLevel, no assets yet);
	-- "Museum" is the full museum (Level/LevelBuilder).
	Builder = "Grid",
	-- Load the latest version of every package (InsertService:LoadAsset).
	-- false: build from the copies saved in ReplicatedStorage.Assets.
	UseLatestPackages = true,
	-- Seconds to wait for one package before using its saved copy.
	LoadTimeout = 20,
	-- Extra tries per package after a failed load.
	LoadRetries = 2,
})
