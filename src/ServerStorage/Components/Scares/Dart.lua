--!strict
--[[
	Dart (a scare, see Show): it waits beside a doorway of the next room, out of their
	sight, until they look that way. Then it shoots across the opening and is gone.

	Rule: both ends are out of their sight, and between them it is in plain sight for
	DartSeenMin to DartSeenMax seconds; its body has room all along; it never comes
	through the doorway.
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor
local BEYOND = { 7, 10, 14, 19 } -- studs behind the wall it crosses at, tried in turn
local BESIDE = 34 -- studs it may start from the middle of the doorway, at most

local Dart = { Steady = { Poise = true } :: { [string]: boolean } }

function Dart.Spots(t: any, eye: Vector3): { Vector3 }
	local config, search = t.Config, t.Search
	local found = {}
	for _, door in t:Doors(eye) do
		for _, beyond in BEYOND do
			local middle = search:Floor(door.At + door.Out * beyond + UP * EYE)
			if middle == nil or not t:Open(eye, middle + UP * EYE) then
				continue
			end
			-- From the middle to both sides, until they can't see it any more.
			local ends, seen = {}, 0
			for _, side in { 1, -1 } do
				for off = 1, BESIDE do
					local spot = middle + door.Side * (off * side)
					if not t:Open(eye, spot + UP * EYE) then
						local gone = search:Floor(middle + door.Side * ((off + 5) * side) + UP * EYE)
						if gone and not t:Open(eye, gone + UP * EYE) and search:Clear(gone) then
							seen += off
							table.insert(ends, gone)
						end
						break
					end
				end
			end
			local time = seen / (config.DartPace * 8)
			if #ends == 2 and time >= config.DartSeenMin and time <= config.DartSeenMax and search:Open(ends[1], ends[2]) then
				for k, from in ends do
					table.insert(found, from)
					t.About[from] = { To = ends[3 - k], Door = door.At + UP * EYE }
				end
				break
			end
		end
	end
	return found
end

-- They look there already, or soon will.
function Dart.Score(_t: any, turn: number, _far: number, _spot: Vector3): number
	return -turn * 0.5
end

-- They walk to and fro meanwhile: as long as they are about.
function Dart.Holds(t: any, eye: Vector3, _spot: Vector3): boolean
	local about = t.About[t.Spot]
	local far = (about.Door - eye).Magnitude
	return far <= t.Config.TerrorFar * 1.3
		and far >= t.Config.TerrorKeep
end

-- Now? Neither end in their sight, but what is between.
local function ready(t: any, eye: Vector3, center: Vector3): boolean
	local about = t.About[t.Spot]
	return t:Faces(t.Root, about.Door)
		and t:Open(eye, about.Door)
		and not t:Open(eye, center)
		and not t:Open(eye, about.To + UP * EYE)
end

function Dart.Start(t: any, _feet: Vector3)
	t.Phase, t.Goal = "Poise", nil
	t.Until = t.Now() + t.Config.DartWait
end

function Dart.Think(t: any, feet: Vector3, center: Vector3, _dt: number)
	if t.Phase == "Dart" then
		return -- nothing stops it now
	end
	local eye = t.Root.Position + UP
	if (center - eye).Magnitude < t.Config.TerrorKeep then
		t:Scurry(feet) -- they are coming through
	elseif t.Now() > t.Until or not Dart.Holds(t, eye, t.Spot) then
		t:Again(feet)
	elseif ready(t, eye, center) then
		t:Used()
		t.Phase, t.Goal = "Dart", t.About[t.Spot].To
	end
end

function Dart.Arrived(t: any, _ok: boolean, feet: Vector3)
	t:Scurry(feet) -- and on, wherever they can't see it
end

function Dart.Want(t: any): (string, number?, any)
	if t.Phase == "Dart" then
		return "Go", t.Config.DartPace, { Accel = t.Config.DartAccel, Straight = true }
	end
	return "Stand", nil, { Look = t.About[t.Spot].To + UP * EYE }
end

function Dart.Stays(t: any, player: Player): boolean
	return player == t.Player and t.Phase ~= "Sneak" -- seen on its way there, it is no surprise any more
end

return Dart
