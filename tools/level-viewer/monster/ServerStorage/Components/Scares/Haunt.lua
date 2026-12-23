--!strict
--[[
	Haunt (a scare, see Show): it paces for a while in the next room where they can't
	see it, so near that the lights flicker where they are.
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor

local Haunt = { Steady = {} :: { [string]: boolean } }

function Haunt.Spots(t: any, eye: Vector3): { Vector3 }
	return t:Behind(eye, eye - UP, t.Config.TerrorNear, t.Config.HauntFar, 24)
end

function Haunt.Score(_t: any, _turn: number, far: number, _spot: Vector3): number
	return -far
end

-- Only next door to them, not just near through a wall.
function Haunt.Walk(config: { [string]: any }): number
	return config.HauntWalk
end

function Haunt.Holds(t: any, eye: Vector3, spot: Vector3): boolean
	local far = (spot - eye).Magnitude
	return far <= t.Config.HauntFar * 1.3
		and far >= t.Config.TerrorNear * 0.7
		and not t:Open(eye, spot + UP * EYE)
		and t:Apart(eye, spot)
end

function Haunt.Start(t: any, _feet: Vector3)
	t:Used()
	t.Phase, t.Goal = "Haunt", nil
	t.Until = t.Now() + t.Random:NextNumber(t.Config.HauntMin, t.Config.HauntMax)
end

function Haunt.Think(t: any, feet: Vector3, center: Vector3, dt: number)
	if t:Noticed(feet, center, dt) then
		return
	end
	local eye = t.Root.Position + UP
	if (center - eye).Magnitude > t.Config.HauntFar * 1.3 or t.Now() > t.Until then
		t:Over() -- they went, or that was enough
	elseif t.Goal == nil then
		-- To and fro in there, never where they could see it.
		for _, spot in t:Behind(eye, feet, 8, 26, 6) do
			if t.Search:Open(feet, spot) then
				t.Goal = spot
				break
			end
		end
	end
end

function Haunt.Arrived(t: any, _ok: boolean, _feet: Vector3)
	t.Goal = nil -- another one
end

function Haunt.Want(t: any): (string, number?)
	return if t.Goal then "Go" else "Stand", t.Config.SweepPace
end

return Haunt
