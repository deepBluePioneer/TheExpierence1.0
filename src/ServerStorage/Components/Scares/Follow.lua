--!strict
--[[
	Follow (a scare, see Show and Lurk): it goes up to the ceiling where they can't see it,
	and follows them along it from room to room, FollowNear studs behind or more. The lights
	stay steady: only looking up behind them gives it away.

	  Rise    it hauls itself up to the ceiling
	  Trail   after them, by the way they went
	  Still   they turned and could see it: it stops dead. Once. If they look away it
	          goes on; if they keep looking, or come nearer, it scurries off

	Rule: only where a ceiling holds it. Where it ends, or they hide, it is over; ends it
	only short of where they stand about, it waits there FollowWait seconds.
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor
local CRUMB = 4 -- studs between two spots of theirs it remembers

local Lurk = require(script.Parent.Lurk)

local Follow = { Steady = { Rise = true, Trail = true, Still = true } :: { [string]: boolean } }

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function Follow.Spots(t: any, eye: Vector3): { Vector3 }
	return t:Roofed(t:Behind(eye, eye - UP, t.Config.TerrorNear, t.Config.HauntFar, 30))
end

-- Behind their back.
function Follow.Score(_t: any, turn: number, far: number, _spot: Vector3): number
	return turn * 0.3 - far
end

function Follow.Walk(config: { [string]: any }): number
	return config.HauntWalk
end

function Follow.Holds(t: any, eye: Vector3, spot: Vector3): boolean
	return Lurk.Holds(t, eye, spot)
end

function Follow.Start(t: any, feet: Vector3)
	Lurk.Start(t, feet)
	t.About.Trail, t.About.Froze = { t.Search:Floor(t.Root.Position) or t.Root.Position }, false
end

function Follow.Risen(t: any, _feet: Vector3)
	t:Used()
	t.Phase, t.Goal, t.Until = "Trail", nil, t.Now() + t.Config.FollowMost
end

function Follow.Think(t: any, feet: Vector3, center: Vector3, dt: number)
	local config, now, root, about = t.Config, t.Now(), t.Root, t.About
	if root == nil or root.Parent == nil or t:Hides(root) then
		t:Over()
		return
	end
	-- Where they have been, up to where they are.
	local trail = about.Trail
	local at = t.Search:Floor(root.Position)
	if at and (at - trail[#trail]).Magnitude >= CRUMB then
		table.insert(trail, at)
	end
	if t.Phase == "Rise" then
		if now > t.Until then
			t:Over()
		end
		return
	end
	local _, off = t:Nearest(center)
	local looker = t:Looker(center, config.FollowSeen)
	if t.Phase == "Still" then
		t.Looked = if looker then t.Looked + dt else 0
		if off < config.FollowScare or looker and now > t.Until then
			t:Spotted(looker)
			t:Scurry(feet)
		elseif looker == nil and now > about.Turned + 1 then
			t.Phase, t.Until = "Trail", about.Ends
		end
		if looker then
			about.Turned = now
		end
		return
	end
	if looker or off < config.FollowScare then
		if about.Froze or off < config.FollowScare then
			t:Spotted(looker)
			t:Scurry(feet)
			return
		end
		about.Froze, about.Turned, about.Ends = true, now, t.Until
		t.Phase, t.Goal, t.Until, t.Looked = "Still", nil, now + config.FollowStill, 0
		return
	end
	if now > t.Until or off > config.LurkLeave then
		t:Over()
		return
	end
	-- As near as it dares: the last spot of theirs that is FollowNear from where they are now.
	local goal, creeps = nil, false
	while #trail > 1 and flat(trail[2] - root.Position).Magnitude >= config.FollowNear do
		table.remove(trail, 1)
	end
	if flat(trail[1] - root.Position).Magnitude >= config.FollowNear then
		goal = trail[1]
	elseif flat(root.Position - feet).Magnitude > config.FollowNear then
		if about.Short == trail[1] then
			if now > about.Waited + config.FollowWait then
				t:Over()
				return
			end
		else
			goal, creeps = trail[1], true -- they have stood about since: it creeps up on them, instead of waiting rooms away
		end
	else
		t.Goal = nil -- near enough
	end
	if goal and flat(goal - feet).Magnitude > CRUMB and (t.Goal == nil or (goal - t.Goal).Magnitude > CRUMB * 2) then
		t.Goal, about.Creeps = goal, creeps
	end
end

function Follow.Arrived(t: any, ok: boolean, _feet: Vector3)
	t.Goal = nil
	if not ok and t.About.Creeps then
		t.About.Short, t.About.Waited = t.About.Trail[1], t.Now() -- the ceiling ends short of them: it waits here until they go on
	elseif not ok then
		t:Over() -- the ceiling ends here
	end
end

function Follow.Want(t: any): (string, number?, any)
	if t.Phase == "Rise" then
		return "Rise", nil, nil
	end
	local far = if t.Root then flat(t.Root.Position - (t.Goal or t.Root.Position)).Magnitude else 0
	return if t.Goal then "Go" else "Stand", if far > 0 and #t.About.Trail > 3 then t.Config.FollowFast else t.Config.FollowPace, nil
end

function Follow.Stays(t: any): boolean
	return t.Phase ~= "Sneak"
end

return Follow
