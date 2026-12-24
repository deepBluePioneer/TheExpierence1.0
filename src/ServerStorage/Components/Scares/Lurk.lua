--!strict
--[[
	Lurk (a scare, see Show): it waits on the ceiling of the next room for someone to
	come in. Then it drops, and is off, or hunts them after all (never in the first minutes).

	  Rise    it hauls itself up to the ceiling there
	  Crawl   along it, to where it is nearer to them, out of their sight
	  Lurk    it hangs there, and the lights stay steady. If they go far away, or
	          nobody comes, it lets go and walks on
	  Spring  someone came in under it: the lights start to flicker, and a moment later
	          it strikes, or scurries off. If they look its way while they are that
	          close it always scurries off, at once
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor

local Lurk = { Steady = { Rise = true, Crawl = true, Lurk = true } :: { [string]: boolean } }

function Lurk.Spots(t: any, eye: Vector3): { Vector3 }
	return t:Roofed(t:Behind(eye, eye - UP, t.Config.TerrorNear, t.Config.LurkFar, 40))
end

-- Rather where they are heading, and where nobody has been.
function Lurk.Score(t: any, turn: number, far: number, spot: Vector3): number
	return -far - turn * t.Config.LurkAhead - (if t:Been(spot) then t.Config.LurkNew else 0)
end

function Lurk.Walk(config: { [string]: any }): number
	return config.LurkWalk
end

-- Out of their sight, and not too far for them to come. Where they go meanwhile doesn't matter.
function Lurk.Holds(t: any, eye: Vector3, spot: Vector3): boolean
	local way = eye - spot
	return Vector3.new(way.X, 0, way.Z).Magnitude <= t.Config.LurkLeave and not t:Open(eye, spot + UP * EYE)
end

function Lurk.Start(t: any, _feet: Vector3)
	t.Phase, t.Goal = "Rise", nil
	t.Until = t.Now() + t.Config.LurkRiseMost
end

-- It is up there: a bit along it, to be nearer to where they would come in.
function Lurk.Risen(t: any, feet: Vector3)
	t.Phase, t.Goal, t.Until = "Crawl", nil, t.Now() + t.Config.LurkCrawlMost
	local root = t.Root
	if root and root.Parent then
		local least = math.huge
		for _, spot in t:Roofed(t:Behind(root.Position + UP, feet, 8, t.Config.LurkCrawl, 10)) do
			local far = (spot - root.Position).Magnitude
			if far < least and t.Search:Open(feet, spot) then
				t.Goal, least = spot, far
			end
		end
	end
	if t.Goal == nil then
		Lurk.Arrived(t)
	end
end

-- There, or as far as the ceiling goes: it waits.
function Lurk.Arrived(t: any)
	t.Phase, t.Goal = "Lurk", nil
	t:Used()
	t.Until = t.Now() + t.Random:NextNumber(t.Config.LurkMin, t.Config.LurkMax)
end

function Lurk.Think(t: any, feet: Vector3, center: Vector3, dt: number)
	local config, now = t.Config, t.Now()
	if t.Phase == "Rise" then
		if now > t.Until then
			t:Over()
		end
		return
	end
	-- Whoever is close and looks its way.
	if t:Glimpsed(center, config.LurkReach, dt) then
		if t.Phase ~= "Spring" then
			t.Sprung += 1
		end
		t:Scurry(feet)
		return
	end
	if t.Phase == "Spring" then
		if now < t.Until then
			return
		end
		if not t.Gentle and t.Random:NextNumber() < config.LurkAttack then
			t.Phase = "Strike"
			t.Struck += 1
		else
			t:Scurry(feet)
		end
		return
	end
	local player, off = t:Nearest(center)
	if player and off <= config.LurkReach and t:Open(t.Others[player].Position + UP, center) then
		t.Player, t.Root = player, t.Others[player]
		t.Phase, t.Goal = "Spring", nil
		t.Sprung += 1
		t.Until = now + config.LurkTell
	elseif off > config.LurkLeave then
		t:Over() -- they went: so does it
	elseif now > t.Until then
		if t.Phase == "Crawl" then
			Lurk.Arrived(t)
		else
			t:Over()
		end
	end
end

function Lurk.Want(t: any): (string, number?)
	if t.Phase == "Rise" then
		return "Rise", nil
	end
	return if t.Goal then "Go" else "Stand", t.Config.LurkPace
end

-- Up there someone below is what it waits for.
function Lurk.Stays(t: any): boolean
	return t.Phase ~= "Sneak"
end

return Lurk
