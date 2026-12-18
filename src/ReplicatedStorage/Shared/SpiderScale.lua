--!strict
--[[
	SpiderScale: one spider's view of the shared spider tuning, at its size.

	Each spider root carries a Scale attribute (1 = the full-size model).
	Distances that belong to the body (how high it stands, how far it feels,
	how long its steps are) grow with it; speed grows with its square root,
	so small spiders scurry and big ones lumber, without the small ones
	crawling. Everything else reads straight through, so live tuning from the
	debug window still applies to every spider.
]]

local SCALED: { [string]: number } = {
	BodyHeight = 1,
	SnapDistance = 1,
	ProbeAhead = 1,
	StepDistance = 1,
	StepHeight = 1,
	BobAmount = 1,
	Speed = 0.5, -- exponent
}

local SpiderScale = {}

function SpiderScale.view(tuning: { [string]: any }, scale: number): { [string]: any }
	return setmetatable({}, {
		__index = function(_, key: string): any
			if key == "Scale" then
				return scale
			end
			local value = tuning[key]
			local power = SCALED[key]
			if power and type(value) == "number" then
				return value * scale ^ power
			end
			return value
		end,
	}) :: any
end

return SpiderScale
