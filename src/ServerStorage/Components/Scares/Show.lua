--!strict
--[[
	Show (a scare): it stands in the next room where they can see it, and stares at
	them. If they never look, or walk out of its sight, it tries another spot.

	A scare tells TerrorDirector (`t`) where it can be made and what to do there.
	TerrorDirector sees to whom and when, to sneaking there and to running away.

	  Show.Spots(t, eye)          spots to make it from, for someone who looks from `eye`
	  Show.Score(t, turn, far, spot)   how good one is: `turn` degrees aside of where they look, `far` off
	  Show.Holds(t, eye, spot)    is it still of any use there? (they walk on meanwhile)
	  Show.Walk(config)           no further from them than this on foot (left out: any)
	  Show.Start(t, feet)         it is there: into its own phase (t.Phase), until t.Until
	  Show.Think(t, feet, center, dt)   one thought; ends with t:Over(), t:Again() or t:Scurry()
	  Show.Arrived(t, ok, feet)   it is where it wanted to Go, or can't get there
	  Show.Want(t)                what to do now: "Stand" | "Go" (to t.Goal) | "Rise", and at what pace
	  Show.Stays(t, player)       someone comes into its sight: does it stay?
	  Show.Steady[phase]          the lights stay steady round it then
	  Show.Early                  being seen on its way there counts as having made it
	  t.About                     what Spots or Start keep for later, by spot (t.Spot: the one it went to)
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor

local Show = { Steady = {} :: { [string]: boolean }, Early = true }

function Show.Spots(t: any, eye: Vector3): { Vector3 }
	return t:Doorways(eye)
end

-- Best a bit to the side of where they look: they may well catch sight of it, but not at once.
function Show.Score(t: any, turn: number, _far: number, _spot: Vector3): number
	return -math.abs(turn - t.Config.TerrorSide)
end

function Show.Holds(t: any, eye: Vector3, spot: Vector3): boolean
	local far = (spot - eye).Magnitude
	return far <= t.Config.TerrorFar * 1.3
		and far >= t.Config.TerrorNear * 0.7
		and t:Open(eye, spot + UP * EYE)
		and t:Apart(eye, spot)
end

function Show.Start(t: any, _feet: Vector3)
	t:Used()
	t.Phase, t.Hidden = "Show", 0
	t.Until = t.Now() + t.Random:NextNumber(t.Config.TerrorShowMin, t.Config.TerrorShowMax)
end

function Show.Think(t: any, feet: Vector3, center: Vector3, dt: number)
	if t:Noticed(feet, center, dt) then
		return
	end
	t.Hidden = if t:Open(t.Root.Position + UP, center) then 0 else t.Hidden + dt
	if t.Hidden > t.Config.TerrorLost or t.Now() > t.Until then
		t:Again(feet)
	end
end

function Show.Want(_t: any): (string, number?)
	return "Stand", nil
end

function Show.Stays(t: any, player: Player): boolean
	return player == t.Player
end

return Show
