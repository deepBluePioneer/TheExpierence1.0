--!strict
--[[
	Heist defaults (frozen). HeistService (server) and HeistController
	(client) each keep a live copy the debug window (F4, "Heist") changes.

	The round: carry as many paintings as you dare to the getaway truck at the
	Warehouse loading dock, then drive away. Best hauls go on the Hub's
	leaderboard.
]]
return table.freeze({
	-- Value tiers by the piece's CarrySize (studs): { below this size, min $, max $ }
	Tiers = table.freeze({
		table.freeze({ Name = "Small", Below = 3, Min = 150, Max = 300 }),
		table.freeze({ Name = "Medium", Below = 6, Min = 400, Max = 800 }),
		table.freeze({ Name = "Large", Below = 10, Min = 1000, Max = 2500 }),
		table.freeze({ Name = "Grand", Below = math.huge, Min = 3000, Max = 4000 }),
	}),
	Masterpieces = 2, -- Large or Grand pieces picked each night to be worth MasterpieceValue
	MasterpieceValue = 6000,
	GoldBarValue = 250, -- each gold bar taken from a nook goes into the haul

	-- Delivery
	DeliverDelay = 0.5, -- seconds a dropped piece must rest in the van before it counts
	DeliverStep = 0.25, -- seconds between checks of the van
	StackTime = 0.6, -- seconds a delivered piece takes to glide onto its stack in the truck
	StackGap = 0.04, -- studs between stacked pieces

	-- Ending
	FadeTime = 2, -- seconds the screen takes to fade to black after "Drive away"
	ResultsTime = 20, -- seconds on the results screen before everyone goes back to the Hub

	-- Client
	HoverReach = 11, -- studs: the art label shows within this (same as carry reach)
	ShowDockMarker = true, -- a "Loading dock" marker on the van, seen through walls
	ToastTime = 3.5, -- seconds a delivery toast stays up
})
