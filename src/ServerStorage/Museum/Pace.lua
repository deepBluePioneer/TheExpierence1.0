--!strict
--[[
	Pace: long work spread over many frames, so a server stays awake while it
	makes a museum.

	  Pace.Run(work, seconds) -> Promise   runs work(), at most about that many
	                                       seconds of it a frame
	  Pace.Rest()                          called often by the work: stops here
	                                       until the next frame if its time is up.
	                                       Does nothing outside Pace.Run.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Pace = {}

local running: thread?, stopAt = nil :: thread?, math.huge

function Pace.Rest()
	if running and os.clock() > stopAt and coroutine.running() == running then
		coroutine.yield()
	end
end

function Pace.Run(work: () -> any, seconds: number): any
	local Promise = require(ReplicatedStorage.Packages.promise)
	return Promise.new(function(resolve, reject, onCancel)
		local thread = coroutine.create(work)
		local connection: RBXScriptConnection
		connection = RunService.Heartbeat:Connect(function()
			running, stopAt = thread, os.clock() + seconds
			local fine, result = coroutine.resume(thread)
			running = nil
			if not fine then
				connection:Disconnect()
				reject(`{result}\n{debug.traceback(thread)}`)
			elseif coroutine.status(thread) == "dead" then
				connection:Disconnect()
				resolve(result)
			end
		end)
		onCancel(function()
			connection:Disconnect()
		end)
	end)
end

return Pace
