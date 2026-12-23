--!strict
--[[
	Feel (a scare, see Show): it stays beside a doorway of the next room, out of their
	sight (Poise), and once they could see it one of its limbs comes round the frame, high up, and feels about on the
	wall of their room. Once they look at it, or come near, it slips back, and the ball is off.

	Rule: the limb goes round the frame and along the wall, clear of everything, and no
	further than LimbIn studs into their room. It only looks as if: it never grabs.
]]

local UP = Vector3.yAxis
local EYE = 4 -- studs over the floor
local OFF = 1.2 -- studs the limb keeps from the wall and the frame
local THIN = 0.35 -- studs round the limb that must be free
local HEIGHTS = { 8, 9.5, 6.5, 11, 5.5 } -- studs over the floor it comes round the frame at, tried in turn
local ENDS = { { 1, 0.3 }, { 0.6, 0.6 }, { 0.2, 1 } } -- and where it ends: x LimbIn along the wall, and up it
-- Where the ball may be: further aside than the frame on its side, and further back than the wall. Below 0: in a
-- corridor as wide as the doorway, where the edge of the wall hides it from whoever looks in from the side.
local PLACES = { { 1.5, 1 }, { 3, 1 }, { 5, 1 }, { 7.5, 1 }, { -7, 1 }, { -7, 4 }, { -7, 8 }, { -7, 13 } }

local STEPS = { Vector3.xAxis * 5, Vector3.xAxis * -5, Vector3.zAxis * 5, Vector3.zAxis * -5 }

local Feel = { Steady = { Poise = true } :: { [string]: boolean } }

-- The way of the limb from the ball's middle, round the frame on `side` of a door, if there is one.
local function route(t: any, door: any, side: number, center: Vector3): { Vector3 }?
	local along = door.Side * side
	local reach = t.Config.LimbIn
	for _, height in HEIGHTS do
		local frame = door.At + along * door.Half + UP * height
		local points = { center }
		if (center - frame):Dot(along) > 0 then
			table.insert(points, frame + door.Out * (door.Depth + OFF) + along * 1.5) -- first to the frame
		end
		table.insert(points, frame + door.Out * (door.Depth + OFF) - along * OFF)
		table.insert(points, frame + door.Out * (door.Depth / 2) - along * OFF)
		table.insert(points, frame - door.Out * OFF - along * OFF)
		local clear = true
		for k = 2, #points do
			clear = clear and t:Open(points[k - 1], points[k]) and t:Free(points[k], THIN)
		end
		if not clear then
			continue
		end
		local corner = points[#points]
		for _, last in ENDS do
			local tip = corner + along * (OFF + reach * last[1]) + UP * (reach * last[2])
			local middle = corner + along * (OFF * 0.7) + UP * (reach * last[2] * 0.4)
			if t:Open(corner, middle) and t:Open(middle, tip) and t:Free(middle, THIN) and t:Free(tip, THIN) then
				table.insert(points, middle)
				table.insert(points, tip)
				return points
			end
		end
	end
	return nil
end

function Feel.Spots(t: any, eye: Vector3): { Vector3 }
	local search, found = t.Search, {}
	for _, door in t:Doors(eye) do
		for _, side in { 1, -1 } do
			for _, place in PLACES do
				local along = door.Side * side
				local aside = if place[1] > 0 then door.Half + t.Size + place[1] else door.Half - t.Size - 1
				local spot = search:Floor(door.At + door.Out * (door.Depth + t.Size + place[2]) + along * aside + UP * EYE)
				if
					spot == nil
					or not search:Clear(spot)
					or t:Open(eye, spot + UP * EYE)
					or t:Open(eye, spot + UP * EYE - along * t.Size) -- nor its edge
				then
					continue
				end
				local points = route(t, door, side, spot + UP * t.Lift)
				if points then
					table.insert(found, spot)
					t.About[spot] = { Door = door, Side = side, Tip = points[#points] }
					break
				end
			end
		end
	end
	return found
end

-- Best where they look, a bit aside, and where a few steps of theirs don't show it.
function Feel.Score(t: any, turn: number, _far: number, spot: Vector3): number
	local score = -math.abs(turn - 20) * 0.5
	for _, step in STEPS do
		if t:Open(t.Root.Position + UP + step, spot + UP * EYE) then
			score -= 40
		end
	end
	return score
end

-- They walk to and fro meanwhile: as long as they are about. It waits there for the right moment.
function Feel.Holds(t: any, eye: Vector3, _spot: Vector3): boolean
	local far = (t.About[t.Spot].Tip - eye).Magnitude
	return far <= t.Config.TerrorFar * 1.3 and far >= t.Config.TerrorKeep
end

function Feel.Start(t: any, _feet: Vector3)
	t.Phase, t.Goal, t.Looked = "Poise", nil, 0
	t.Until = t.Now() + t.Config.DartWait
end

function Feel.Think(t: any, feet: Vector3, center: Vector3, dt: number)
	local about, config = t.About[t.Spot], t.Config
	local eye = t.Root.Position + UP
	if t.Phase == "Poise" then
		-- Until they could see the limb, and not the ball.
		if (about.Tip - eye).Magnitude < config.TerrorKeep or t:Open(eye, center) and t:Faces(t.Root, center) then
			t:Scurry(feet)
		elseif t.Now() > t.Until or not Feel.Holds(t, eye, feet) then
			t:Again(feet)
		elseif t:Open(eye, about.Tip) and not t:Open(eye, center) then
			about.Points = route(t, about.Door, about.Side, center)
			if about.Points == nil then
				t:Again(feet)
				return
			end
			about.Tip = about.Points[#about.Points]
			t.Phase, t.Until = "Feel", t.Now() + config.LimbMost
			t:Used()
		end
		return
	end
	t.Looked = if t:Open(eye, about.Tip) and t:Faces(t.Root, about.Tip) then t.Looked + dt else 0
	if t.Looked >= config.LimbGlimpse or (about.Tip - eye).Magnitude < config.LimbNear then
		if t.Looked > 0 then
			t.Seen += 1
		end
		t:Scurry(feet) -- the limb first: NavHunt waits until it is in
	elseif t.Now() > t.Until then
		t:Over()
	end
end

function Feel.Want(t: any): (string, number?, any)
	local about = t.About[t.Spot]
	return if t.Phase == "Feel" then "Feel" else "Stand", nil, { Points = about.Points, Hold = t.Config.LimbHold, Look = about.Tip }
end

function Feel.Stays(t: any, player: Player): boolean
	return player == t.Player and t.Phase ~= "Sneak"
end

return Feel
