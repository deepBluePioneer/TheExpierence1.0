--!strict
--[[
	Lives and spectating defaults (frozen). LivesService (server) and
	LivesController / SpectateController (client) keep a live copy the debug
	window (F4, "Lives") changes. Lives and RespawnTime are the night
	simulator's (tools/level-viewer/night.mjs).
]]
return table.freeze({
	-- Server
	Lives = 3, -- a night, each player
	RespawnTime = 5, -- seconds until you come back
	EndDelay = 4, -- seconds after the last one is out before the night ends

	-- Client: the camera behind whoever you watch
	Behind = 9, -- studs behind them...
	Above = 3.5, -- ...above their middle...
	Side = 1.5, -- ...and to their right
	BallBehind = 20, -- the same for the monster
	BallAbove = 6,
	Follow = 8, -- how quickly it follows
	Turn = 5, -- how quickly it turns with them
	Fov = 70,
	SwitchAfter = 15, -- seconds before it goes on to the next one by itself, until you choose someone (0: never)
})
