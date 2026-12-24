--!strict
--[[
	HuntPacing (frozen): how the ball monster builds up over a night, and what makes
	it bolder. Data only. The night simulator (tools/level-viewer, its balanced
	rules) starts from these numbers and HuntService (Chapter 1) goes by them, so
	what is tuned there and written here is what the game does. HuntPace lays them
	over HuntConfig.
]]

return table.freeze({
	Quiet = 2, -- minutes from when the doors open before it comes in
	Terror = 3, -- minutes after that in which it only scares, and hunts nobody
	Build = 10, -- minutes from when it comes in until it is at full strength (0: at once)...
	Weakest = 0.25, -- ...from this part of it
	Breather = 60, -- seconds it stays away after it caught someone
	Faster = 20, -- % faster at full strength
	Senses = 15, -- % further it sees and hears then
	Round = 100, -- % its sight has widened by then, to all round at 100
	Scares = 60, -- % more often it scares them then
	Bold = 10, -- % bolder for every 10 paintings restored
	Explore = 20, -- % bolder once they have discovered every room
	Moods = 100, -- % of what a group of rooms does to it (HuntTempers)
	Grudge = 0, -- %: goes rather for who restored the most (below 0: the least)
})
