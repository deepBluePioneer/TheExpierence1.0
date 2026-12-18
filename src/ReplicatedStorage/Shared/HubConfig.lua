--!strict
-- Hub Place queue tunables (frozen defaults; HubQueueService and HubQueueController keep live copies).
return table.freeze({
	QueueTime = 15, -- seconds of countdown once the first player is in a queue
	FullQueueTime = 5, -- countdown is cut to this once the queue is full
	RejoinCooldown = 2, -- seconds after leaving before a player can join a queue again
	RetryTime = 10, -- countdown restarts at this after a failed teleport
	StepInterval = 0.1, -- seconds between queue steps (server Timer) and UI clock ticks (client Timer)
	WallGroup = "QueueWall", -- collision group of the invisible queue walls
	QueuedGroup = "Queued", -- collision group of queued players' characters
	DoorCloseLead = 2.5, -- elevator doors start shutting this many seconds before the group leaves
	DoorTime = 1.6, -- seconds for the elevator doors to open or shut
})
