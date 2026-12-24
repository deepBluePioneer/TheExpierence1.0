--!strict
--[[
	LevelAssets: the package asset id of every template LevelBuilder uses, by
	set (the folder names in the Assets place and in ReplicatedStorage.Assets):
	  MuseumProps = table.freeze({ Bust_Greek = 123 })
	With LevelConfig.UseLatestPackages, LevelService loads the latest version of
	each when the server starts.

	Empty for now: every package belonged to the old account, and this game may
	not load them. A new template: publish it from the Assets place
	(/asset-normalize), add its id here, and insert its package into
	ReplicatedStorage.Assets.<Set> of each Chapter place (the fallback and the
	Studio preview).
]]

return table.freeze({}) :: { [string]: { [string]: number } }
