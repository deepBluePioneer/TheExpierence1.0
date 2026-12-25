--!strict
--!native
--[[
	Rain: where rain falls outside each stretch of glass, and never indoors.
	Particles go through everything, so what is under them decides:

	  - it falls only where there is no roof under it, or it ends above that roof
	  - over roof glass it ends above the highest roof below it
	  - before upright glass it falls in one box, as wide (to a few studs past the
	    glass) and as deep as fits there; where none fits, that glass has none

	  Rain.Of(L)   gives each label of .glass its .rain, or none:
	    x, y, z    the middle of the box it falls from
	    u          { x, z }, the way it is wide
	    wide, deep
	    fall       studs to where it ends; nil: to the ground
	  Rain.Cover(L) -> (x, z) -> height   of the highest roof over a point, or nil
	  Rain.Streak  studs: how long a drop is drawn
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)

type Cover = (x: number, z: number) -> number?

local OVER = 5 -- studs over the glass that it starts...
local HIGH = 14 -- ...and over a roof's
local OFF = 1 -- studs from a window...
local OFF_UP = 2 -- ...and from a roof's upright glass, past the eaves over it
local WIDER = 9 -- studs past each side of a window, if there is room...
local WIDER_UP = 2 -- ...and of a roof's upright glass
local DEEP = { 16, 12, 8, 5, 3 } -- studs: the deepest that fits
local STEP = 1 -- studs between the points looked at...
local WALL = 0.75 -- ...and round each: half a wall, and a little
local LEAST = 4 -- studs it falls, or it isn't worth having
local CELL = 8
local NO_PIECES: { any } = table.freeze({})

local Rain = {}
Rain.Streak = 2.8
local SLAB = 0.6 -- a roof's thickness, over its pieces (Builder/Shell)
local CLEAR = Rain.Streak / 2 + SLAB + 0.3 -- a drop's middle ends this far over a roof's pieces

function Rain.Cover(L: any): Cover
	local cells: { [number]: { any } } = {}
	for _, roof in L.roofs do
		for _, piece in roof.pieces do
			local points = piece.points
			local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
			for _, p in points do
				x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
				z0, z1 = math.min(z0, p[3]), math.max(z1, p[3])
			end
			-- Its plane: y = a x + b z + c.
			local o, a, b, c = points[1], 0, 0, points[1][2]
			local most = 1e-6
			for k = 3, #points do
				local p, q = points[k - 1], points[k]
				local ux, uy, uz = p[1] - o[1], p[2] - o[2], p[3] - o[3]
				local vx, vy, vz = q[1] - o[1], q[2] - o[2], q[3] - o[3]
				local d = ux * vz - uz * vx
				if math.abs(d) > most then
					most = math.abs(d)
					a, b = (uy * vz - uz * vy) / d, (ux * vy - uy * vx) / d
					c = o[2] - a * o[1] - b * o[3]
				end
			end
			local flat = { points = points, a = a, b = b, c = c, x0 = x0, x1 = x1, z0 = z0, z1 = z1 }
			for i = x0 // CELL, x1 // CELL do
				for j = z0 // CELL, z1 // CELL do
					local key = Lists.Key(i, j)
					cells[key] = cells[key] or {}
					table.insert(cells[key], flat)
				end
			end
		end
		Pace.Rest()
	end
	return function(x: number, z: number): number?
		local highest: number? = nil
		for _, piece in cells[Lists.Key(x // CELL, z // CELL)] or NO_PIECES do
			-- Most pieces in a cell are not over the point: their box says so at once.
			if x < piece.x0 or x > piece.x1 or z < piece.z0 or z > piece.z1 then
				continue
			end
			local points, within = piece.points, false
			local q = points[#points]
			for _, p in points do
				if (p[3] > z) ~= (q[3] > z) and x < (q[1] - p[1]) * (z - p[3]) / (q[3] - p[3]) + p[1] then
					within = not within
				end
				q = p
			end
			if within then
				local y = piece.a * x + piece.b * z + piece.c
				highest = math.max(highest or y, y)
			end
		end
		return highest
	end
end

-- The highest roof within WALL of a point.
local function near(cover: Cover, x: number, z: number): number
	local most = -math.huge
	for i = -1, 1 do
		for j = -1, 1 do
			most = math.max(most, cover(x + i * WALL, z + j * WALL) or -math.huge)
		end
	end
	return most
end

local function upright(cover: Cover, g: any): any
	local ox, oz = g.out[1], g.out[3]
	local long = math.sqrt(ox * ox + oz * oz)
	ox, oz = ox / long, oz / long
	local ux, uz = -oz, ox
	local s0, s1, front, low, high = math.huge, -math.huge, -math.huge, math.huge, -math.huge
	for _, pane in g.panes do
		for _, p in pane do
			local s = p[1] * ux + p[3] * uz
			s0, s1 = math.min(s0, s), math.max(s1, s)
			front = math.max(front, p[1] * ox + p[3] * oz)
			low, high = math.min(low, p[2]), math.max(high, p[2])
		end
	end
	local window = g.type == "WindowGlass"
	local gap = if window then OFF else OFF_UP
	-- Of a window: no roof at all. Of glass on a roof: one that leaves most of the glass free.
	local allowed = if window then -math.huge else low + (high - low) * 0.4
	local function free(s: number, deep: number): (boolean, number)
		local most = -math.huge
		local d = gap + WALL
		while d <= gap + deep do
			most = math.max(most, near(cover, ux * s + ox * (front + d), uz * s + oz * (front + d)))
			if most > allowed then
				return false, most
			end
			d += STEP
		end
		return true, most
	end
	for _, deep in DEEP do
		local ok, most = true, -math.huge
		local function look(s: number): boolean
			local fits, under = free(s, deep)
			most = if fits then math.max(most, under) else most
			return fits
		end
		local s = s0 + WALL
		while ok and s < s1 do
			ok = look(s)
			s += STEP
		end
		ok = ok and look(s1 - WALL)
		if ok then
			-- To each side as far as it stays free.
			local wider = if window then WIDER else WIDER_UP
			local a, b = s0, s1
			while a > s0 - wider and look(a - STEP) do
				a -= STEP
			end
			while b < s1 + wider and look(b + STEP) do
				b += STEP
			end
			local middle, off, y = (a + b) / 2, front + gap + deep / 2, high + OVER
			local fall = if most > -math.huge then y - most - CLEAR else nil
			if fall and fall < LEAST then
				return nil
			end
			return {
				x = ux * middle + ox * off,
				y = y,
				z = uz * middle + oz * off,
				u = { ux, uz },
				wide = b - a,
				deep = deep,
				fall = fall,
			}
		end
	end
	return nil
end

local function over(cover: Cover, g: any): any
	local x0, x1, z0, z1, top = math.huge, -math.huge, math.huge, -math.huge, -math.huge
	for _, pane in g.panes do
		for _, p in pane do
			x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
			z0, z1 = math.min(z0, p[3]), math.max(z1, p[3])
			top = math.max(top, p[2])
		end
	end
	local x = x0
	while x <= x1 do
		local z = z0
		while z <= z1 do
			top = math.max(top, near(cover, x, z))
			z += STEP * 2
		end
		x += STEP * 2
	end
	return {
		x = (x0 + x1) / 2,
		y = top + HIGH,
		z = (z0 + z1) / 2,
		u = { 1, 0 },
		wide = math.max(4, x1 - x0),
		deep = math.max(4, z1 - z0),
		fall = HIGH - CLEAR,
	}
end

function Rain.Of(L: any)
	local cover = Rain.Cover(L)
	for _, g in L.glass do
		if g.tag then
			g.rain = if g.kind == "Roof" then over(cover, g) else upright(cover, g)
			Pace.Rest()
		end
	end
end

return Rain
