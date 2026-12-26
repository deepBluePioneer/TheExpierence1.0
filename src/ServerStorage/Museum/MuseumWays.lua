--!strict
--[[
	MuseumWays: the CrawlMap of the museum that stands, made once for all who ask
	(HatchlingService's swarm, CastService's cast), spread over frames.

	  MuseumWays.Of(L) -> Promise<map>
]]

local CrawlMap = require(script.Parent.CrawlMap)
local Pace = require(script.Parent.Pace)
local Roofs = require(script.Parent.Roofs)

local BUSY = 0.01 -- seconds of a frame spent on making it

local MuseumWays = {}

local whose, made = nil :: any, nil :: any

function MuseumWays.Of(L: any): any
	if whose ~= L or made:getStatus() == "Cancelled" or made:getStatus() == "Rejected" then
		whose = L
		made = Pace.Run(function()
			return CrawlMap.Of(L, Roofs.Of(L, 1)) -- the roofs the game builds
		end, BUSY)
	end
	return made
end

return MuseumWays
