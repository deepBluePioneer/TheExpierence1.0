--!strict
-- How the Chapter level is built when a server starts (LevelService).
return table.freeze({
	-- Which builder makes the level:
	--   "Generated"  a new museum from a seed (ServerStorage Museum/Level); the level
	--                viewer (tools/level-viewer) runs the same generator
	--   "Grid"       the rooms of GridLayout on the 4-stud tile grid (GridLevel), no assets
	--   "Museum"     the full hand-made museum (Level/LevelBuilder)
	Builder = "Generated",
	Rooms = 15, -- "Generated": how many rooms (8 to 31)
	Seed = 0, -- "Generated": the same seed gives the same museum; 0 = a new one each server
	-- Load the latest version of every package (InsertService:LoadAsset).
	-- false: build from the copies saved in ReplicatedStorage.Assets.
	-- Off for now: Level/LevelAssets has no packages this game may load. Turn it
	-- back on once some are published under this account.
	UseLatestPackages = false,
	-- Seconds to wait for one package before using its saved copy.
	LoadTimeout = 20,
	-- Extra tries per package after a failed load.
	LoadRetries = 2,
})
