--!strict
--[[
	Leaderboard defaults (frozen). The most paintings a player's crew
	restored in one night is kept in an OrderedDataStore (DataService writes it, LeaderboardService in
	the Hub reads the top rows for the board in the reception).

	Keys are KeyPrefix .. UserId ("User_123"), the pattern Roblox's automatic
	right-to-be-forgotten deletion can match once a "User_{UserId}" template
	is added in Creator Hub > Data Stores Manager. Register the store in
	Creator Hub to also get the player list's Global / Friends tabs.
]]
return table.freeze({
	StoreName = "BestRestored_v1", -- the OrderedDataStore
	KeyPrefix = "User_",
	Rows = 10, -- names on the board
	RefreshTime = 60, -- seconds between reads of the top rows (Hub server)
	Title = "The Finest Restorers",
	Subtitle = "Paintings saved in a single night",
})
