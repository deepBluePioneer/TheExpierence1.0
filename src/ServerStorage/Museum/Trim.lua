--!strict
--!native
--[[
	Trim: what finishes the rooms off, in the style of each (TrimStyles).

	  Trim.Runs(L) -> { Run }
	    the walls as each space sees them, for a layout with .walls and .windows:
	    straight stretches, going round it with the space on the left. See Run.
	  Trim.Of(L) -> { Piece }
	    all the trim of a layout with .walls, .windows, .floors, .roofs, .hung,
	    .lights, .spots, .speakers and .signs, 4,000 to 6,500 pieces. Each is a
	    flat shape and how far it is drawn out:
	      room  the space it is in; nil outside
	      part  skirting, cornice, panel, paint, band, rail, pipe, door, window,
	            curtain, pilaster, border, threshold, handrail, rug, medal or beam
	      tone  "#rrggbb", or { texture, "#rrggbb" }
	      base  the shape's points { x, y, z }, studs, in order round it
	      by    { x, y, z }: which way and how far; nil: only the shape, lying on
	            the floor, seen from above
	      bare  which of its sides nobody can see: 0 is the side from the first
	            point to the second. nil when by is. Shared: don't change it
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Sizes = require(script.Parent.Sizes)
local TrimStyles = require(script.Parent.TrimStyles)

type Point = { number }
type Spans = { Point } -- { from, to }, by where they start
export type Run = {
	room: string?, -- nil: outside
	a: Point, -- from here to b, { x, z } in studs, in the middle of the wall
	b: Point,
	u: Point, -- along it
	n: Point, -- into the space
	long: number,
	floor: number | false, -- false beside stairs
	top: number,
	doors: { { index: number, from: number, to: number, high: number, round: { boolean } } }, -- studs along it; round: the wall's end at from and at to is a round post
	windows: { { mid: number, low: number, high: number } },
	at: (d: number, last: number) -> Point, -- the corner at its start (0) or end (1), d studs out from the middle of the wall: where two mouldings meet
}
export type Piece = {
	room: string?,
	part: string,
	tone: any,
	base: { Point },
	by: Point?,
	bare: { number }?,
}

local HALF = 0.5 -- studs: half a wall's thickness
local ROUND = 2 * math.pi
local key = Lists.Key

local Trim = {}

-- ------------------------------------------------------------------ Runs

local hypot = Lists.Hypot

-- Where two mouldings meet in the corner p between face f and the next one, g: d studs out from both.
local function cornerOf(f: any, g: any, p: Point): (number) -> Point
	local one, two = f or g, g or f
	local nx, nz, bend = one.n[1] + two.n[1], one.n[2] + two.n[2], 2
	if f and g then
		bend = math.max(1 + f.n[1] * g.n[1] + f.n[2] * g.n[2], 0.25)
	end
	return function(d)
		local k = d / bend
		return { p[1] + nx * k, p[2] + nz * k }
	end
end

-- Does the wall go straight on from one face to the other?
local function same(f: any, g: any): boolean
	return g ~= nil and f.u[1] * g.u[1] + f.u[2] * g.u[2] > 1 - 1e-9 and f.floor == g.floor and f.top == g.top
end

function Trim.Runs(L: any): { Run }
	local T, walls = L.tile, L.walls
	local spaces: { [string]: any } = {}
	for _, s in L.spaces do
		spaces[s.name] = s
	end
	local faces: { any } = {}
	local from: { [string]: { [number]: { any } } } = {} -- by room and the point they start at
	local function face(room: string?, a: Point, b: Point, floor: any, wall: any)
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local long = hypot(dx, dz)
		local s = if room then spaces[room] else nil
		local ux, uz = dx / long, dz / long
		local f = {
			room = room or nil,
			a = a,
			b = b,
			u = { ux, uz },
			n = { uz, -ux },
			long = long,
			floor = floor,
			door = wall.door,
			top = if s then math.min(wall.top, s.top or s.height) else wall.top,
		}
		table.insert(faces, f)
		local here = from[room or ""]
		if not here then
			here = {}
			from[room or ""] = here
		end
		local at = key(a[1] / T, a[2] / T)
		here[at] = here[at] or {}
		table.insert(here[at], f)
	end
	for _, e in walls.edges do
		local x = e.axis == "x"
		local a = { e.i * T, e.j * T }
		local b = if x then { a[1] + T, a[2] } else { a[1], a[2] + T }
		local pFloor, qFloor = if e.p then e.floors[1] else e.base, if e.q then e.floors[2] else e.base
		if x then
			face(e.p, a, b, pFloor, e)
			face(e.q, b, a, qFloor, e)
		else
			face(e.q, a, b, qFloor, e)
			face(e.p, b, a, pFloor, e)
		end
	end
	for _, s in walls.slants do
		local a, b = { s.a[1] * T, s.a[2] * T }, { s.b[1] * T, s.b[2] * T }
		face(s.left, a, b, if s.left then s.floors[1] else s.base, s)
		face(s.right, b, a, if s.right then s.floors[2] else s.base, s)
	end
	Pace.Rest()
	-- Each one's next: the first met, turning through the space.
	for _, f in faces do
		local least = math.huge
		for _, g in from[f.room or ""][key(f.b[1] / T, f.b[2] / T)] or {} do
			local u = g.u
			local turn = (math.atan2(u[1] * f.n[1] + u[2] * f.n[2], -u[1] * f.u[1] - u[2] * f.u[2]) + ROUND) % ROUND
			if turn == 0 then
				turn = ROUND
			end
			if turn < least then
				least = turn
				f.next = g
			end
		end
		if f.next then
			f.next.last = f
		end
	end
	Pace.Rest()

	local runs: { Run }, used: { [any]: boolean } = {}, {}
	local function round(p: Point): boolean
		local post = walls.postAt[key(p[1] / T, p[2] / T)]
		return post ~= nil and post.round == true
	end
	for _, any in faces do
		if used[any] then
			continue
		end
		local first = any
		while same(first, first.last) and first.last ~= any do
			first = first.last
		end
		local a, u, n = first.a, first.u, first.n
		local doors, windows, long = {} :: { any }, {}, 0
		local f = first
		while true do
			used[f] = true
			local door = f.door
			if door then
				local open = doors[#doors]
				if open and open.index == door.index then
					open.to = long + f.long - HALF
					open.round[2] = round(f.b)
				else
					table.insert(doors, {
						index = door.index,
						from = long + HALF,
						to = long + f.long - HALF,
						high = door.height,
						round = { round(f.a), round(f.b) },
					})
				end
			end
			long += f.long
			if not same(f, f.next) or used[f.next] then
				break
			end
			f = f.next
		end
		for _, w in L.windows do
			local dx, dz = w.x - a[1], w.z - a[2]
			local mid = dx * u[1] + dz * u[2]
			if math.abs(dx * n[1] + dz * n[2]) < 0.1 and mid > 0 and mid < long then
				table.insert(windows, { mid = mid, low = w.low, high = w.high })
			end
		end
		local starts, ends = cornerOf(first.last, first, a), cornerOf(f, f.next, f.b)
		table.insert(runs, {
			room = first.room,
			a = a,
			b = f.b,
			u = u,
			n = n,
			long = long,
			floor = first.floor,
			top = first.top,
			doors = doors,
			windows = windows,
			at = function(d, last)
				return if last == 1 then ends(d) else starts(d)
			end,
		})
	end
	return runs
end

-- ------------------------------------------------------------------ Shapes on a wall

local NONE: { number } = table.freeze({}) :: any
-- Bare sides of a moulding, by which of its ends are in corners: the one on the wall, and those ends.
-- stylua: ignore
local BARE = { ON = { { 0 }, { 0, 1 }, { 0, 3 }, { 0, 1, 3 } }, OFF = { NONE, { 1 }, { 3 }, { 1, 3 } } }

-- How far along the wall its corner is, d studs out from the middle of it.
local function reach(run: Run, d: number, last: number): number
	local p, a, u = run.at(d, last), run.a, run.u
	return (p[1] - a[1]) * u[1] + (p[2] - a[2]) * u[2]
end

-- A moulding all along the wall, y0 to y1 up and from d0 to d1 out from the middle of it, but for the gaps.
-- stylua: ignore
local function strip(out: { Piece }, run: Run, part: string, tone: any, y0: number, y1: number, d1: number, gaps: Spans, d0Given: number?)
	if y1 - y0 < 0.05 then
		return
	end
	local d0 = d0Given or HALF
	local a, u, n = run.a, run.u, run.n
	local function piece(s0: number?, s1: number?) -- nil: up to the corner
		local function point(s: number?, last: number, d: number): Point
			if s then
				return { a[1] + u[1] * s + n[1] * d, y0, a[2] + u[2] * s + n[2] * d }
			end
			local p = run.at(d, last)
			return { p[1], y0, p[2] }
		end
		local bare = if d0 <= HALF then BARE.ON else BARE.OFF
		table.insert(out, {
			room = run.room,
			part = part,
			tone = tone,
			base = { point(s0, 0, d0), point(s1, 1, d0), point(s1, 1, d1), point(s0, 0, d1) },
			by = { 0, y1 - y0, 0 },
			bare = bare[1 + (if s1 then 0 else 1) + (if s0 then 0 else 2)],
		})
	end
	local from: number? = nil
	for _, gap in gaps do
		if gap[1] > (from or reach(run, d0, 0)) + 0.05 then
			piece(from, gap[1])
		end
		from = math.max(from or -math.huge, gap[2])
	end
	if not from or from < reach(run, d0, 1) - 0.05 then
		piece(from, nil)
	end
end

-- A shape on the wall, { along, up }, drawn out from d0 to d1.
local function plate(out: { Piece }, run: Run, part: string, tone: any, points: { Point }, d1: number, d0Given: number?)
	local d0 = d0Given or HALF
	local a, u, n = run.a, run.u, run.n
	local base = table.create(#points)
	for k, p in points do
		base[k] = { a[1] + u[1] * p[1] + n[1] * d0, p[2], a[2] + u[2] * p[1] + n[2] * d0 }
	end
	table.insert(out, {
		room = run.room,
		part = part,
		tone = tone,
		base = base,
		by = { n[1] * (d1 - d0), 0, n[2] * (d1 - d0) },
		bare = NONE,
	})
end

-- stylua: ignore
local function box(out: { Piece }, run: Run, part: string, tone: any, s0: number, s1: number, y0: number, y1: number, d1: number, d0: number?)
	if s1 - s0 > 0.05 and y1 - y0 > 0.05 then
		plate(out, run, part, tone, { { s0, y0 }, { s1, y0 }, { s1, y1 }, { s0, y1 } }, d1, d0)
	end
end

-- ------------------------------------------------------------------ Doors

local DOOR_WIDE: { [string]: number } = { pylon = 1.3, beam = 1 } -- else Sizes.Casing
local DOOR_DEEP: { [string]: number } =
	{ cased = 0.68, steel = 0.72, grand = 0.75, temple = 0.75, pylon = 0.9, beam = 0.85 }

-- The frame of one doorway, from s0 to s1 along the wall with its jambs. One at a round post starts in the middle
-- of the wall, not on it: the post curves away from it, and would leave a gap to look through. left, right: the wall's ends; under: its cornice.
-- stylua: ignore
local function doorFrame(out: { Piece }, run: Run, kind: string, tone: any, door: any, s0: number, s1: number, left: number, right: number, under: number)
	local floor = run.floor :: number
	local from, to, high = door.from, door.to, door.high
	local space = under - high -- over the door
	local back = { if door.round[1] then 0 else HALF, if door.round[2] then 0 else HALF }
	if kind == "hazard" then
		local INK = TrimStyles.Tones.Ink
		for side = 1, 2 do
			local p, q = if side == 1 then s0 else to, if side == 1 then from else s1
			local k = 0
			while k * 1.5 < high - floor do
				box(out, run, "door", if k % 2 == 1 then INK else tone, p, q, floor + k * 1.5, math.min(high, floor + (k + 1) * 1.5), 0.65, back[side])
				k += 1
			end
		end
		local many = Lists.Round((s1 - s0) / 1.5)
		for k = 0, many - 1 do
			box(out, run, "door", if k % 2 == 1 then INK else tone, s0 + (s1 - s0) * k / many, s0 + (s1 - s0) * (k + 1) / many, high, high + math.min(0.8, space), 0.65)
		end
		return
	end
	local deep = DOOR_DEEP[kind]
	local classic = kind == "grand" or kind == "temple"
	for side = 1, 2 do
		local p, q = if side == 1 then s0 else to, if side == 1 then from else s1
		box(out, run, "door", tone, p, q, floor, high, deep, back[side])
		if classic then
			box(out, run, "door", tone, p, q, floor, floor + 1.5, deep + 0.15) -- its foot
		end
	end
	local function over(y0: number, y1: number, more: number, d: number)
		box(out, run, "door", tone, math.max(left, s0 - more), math.min(right, s1 + more), high + y0, high + math.min(y1, space), d)
	end
	if kind == "cased" or kind == "steel" then
		over(0, Sizes.Casing, 0, deep)
	elseif kind == "beam" then
		over(0, 1.3, 0.8, 1)
	elseif kind == "pylon" then
		over(0, 1.2, 0, deep)
		over(1.2, 1.5, 0.15, 1.05)
		over(1.5, 2.3, 0.4, 1.3)
	elseif classic then
		over(0, 0.8, 0, deep)
		over(0.8, 1.5, -0.1, 0.65)
		over(1.5, 2, 0.4, 1.15)
	end
	if kind == "temple" and space > 4.6 and s0 - 0.4 >= left and s1 + 0.4 <= right then
		plate(out, run, "door", tone, { { s0 - 0.4, high + 2 }, { s1 + 0.4, high + 2 }, { (s0 + s1) / 2, high + 4.4 } }, 0.95)
	end
end

-- ------------------------------------------------------------------ One stretch of wall

local W2 = Sizes.Window.width / 2
local ASIDE = { 0, 0.7, -0.7, 1.4, -1.4, 2.1, -2.1 } -- studs: how far from its place a pilaster may go
local SLIM = "EastAsianGallery" -- its pilasters are posts

-- hung: the paintings in its room.
local function trimRun(out: { Piece }, run: Run, style: TrimStyles.Style, hung: { any })
	local room, a, u, n, top, long = run.room, run.a, run.u, run.n, run.top, run.long
	local doors, windows, cornice = run.doors, run.windows, style.cornice
	local crown = math.min(cornice[1], if room and run.floor then (top - run.floor) / 8 else 9)
	local under = top - crown
	local kind: string?, tone = nil, nil :: any
	if style.door then
		kind, tone = style.door[1], style.door[2]
	end
	local wide = if kind then DOOR_WIDE[kind] or Sizes.Casing else 0
	-- Doors up to the ceiling: the cornice stops at the casing.
	local tall: Spans = {}
	for _, d in doors do
		if d.high > under then
			table.insert(tall, { d.from - wide, d.to + wide })
		end
	end
	strip(out, run, "cornice", cornice[3], top - crown * 0.45, top, HALF + cornice[2], tall) -- in two steps
	strip(out, run, "cornice", cornice[3], under, top - crown * 0.45, HALF + cornice[2] * 0.45, tall)
	if not run.floor then
		return -- beside stairs: they have their own
	end
	local floor: number = run.floor

	-- Doors first: what else there is stops at their frames.
	local left, right = reach(run, HALF, 0), reach(run, HALF, 1)
	local frames: { { number } } = {} -- from, to, the door's top
	for _, d in doors do
		if kind then
			local s0, s1 = math.max(left, d.from - wide), math.min(right, d.to + wide)
			table.insert(frames, { s0, s1, d.high })
			doorFrame(out, run, kind, tone, d, s0, s1, left, right, under)
		else
			table.insert(frames, { d.from, d.to, d.high })
		end
	end
	local foot = floor + style.skirt[1]
	strip(out, run, "skirting", style.skirt[3], floor, foot, HALF + style.skirt[2], frames)
	if style.panel then
		local high = floor + style.panel[1]
		strip(out, run, "panel", style.panel[2], foot, high, 0.6, frames)
		strip(out, run, "panel", style.panel[3], high, high + 0.25, 0.78, frames)
	end
	if style.paint then
		local high = floor + style.paint[1]
		strip(out, run, "paint", style.paint[2], foot, high, 0.53, frames)
		strip(out, run, "paint", style.paint[3], high, high + 0.15, 0.58, frames)
	end
	for _, band in style.bands or {} do
		strip(out, run, "band", band[3], floor + band[1], floor + band[2], 0.55, frames)
	end
	-- The rail runs over the paintings and most doors.
	if style.rail and under - floor > 21 then
		local y0, y1, gaps = floor + 20, floor + 20.3, {} :: Spans
		for _, w in windows do
			if w.low - 0.4 < y1 and w.high + 0.7 > y0 then
				table.insert(gaps, { w.mid - W2 - 0.6, w.mid + W2 + 0.6 })
			end
		end
		for _, f in frames do
			if f[3] + 4.5 > y0 then
				table.insert(gaps, { f[1] - 0.4, f[2] + 0.4 })
			end
		end
		Lists.SortBy(gaps, function(gap)
			return gap[1]
		end)
		strip(out, run, "rail", style.rail, y0, y1, 0.68, gaps)
	end
	if style.pipes and top - floor >= 20 then
		for k, pipe in style.pipes do
			local y = under - (k - 1) * 0.8
			strip(out, run, "pipe", pipe, y - 1.1, y - 0.6, 1.4, {}, 0.9)
		end
	end
	if style.border then
		local base = {}
		for k, p in { run.at(1.2, 0), run.at(1.2, 1), run.at(1.55, 1), run.at(1.55, 0) } do
			base[k] = { p[1], floor + 0.04, p[2] }
		end
		table.insert(out, { room = room, part = "border", tone = style.border, base = base })
	end

	if style.frame then
		for _, w in windows do
			local low, high = w.low - 0.36, w.high
			box(out, run, "window", style.frame, w.mid - W2 - 0.55, w.mid - W2, low, high, 0.66)
			box(out, run, "window", style.frame, w.mid + W2, w.mid + W2 + 0.55, low, high, 0.66)
			local head = math.min(high + 0.7, under)
			box(out, run, "window", style.frame, w.mid - W2 - 0.75, w.mid + W2 + 0.75, high, head, 0.74)
		end
	end
	if style.curtains then
		for _, w in windows do
			local rod = math.min(w.high + 0.5, under - 0.3)
			local gilt, reaches = TrimStyles.Tones.Gilt, W2 + 0.9
			box(out, run, "curtain", gilt, w.mid - reaches, w.mid + reaches, rod, rod + 0.18, 1.12, 0.94)
			for side = -1, 1, 2 do
				for k = 0, 3 do -- pleats
					local s = w.mid + side * (W2 + 0.75 - k * 0.42)
					local s0, s1 = math.min(s, s - side * 0.42), math.max(s, s - side * 0.42)
					local d1 = if k % 2 == 1 then 0.98 else 1.12
					box(out, run, "curtain", style.curtains, s0, s1, floor + 0.1, rod, d1, 0.78)
				end
			end
		end
	end
	-- Pilasters, evenly, where there is room between the paintings, windows and doors.
	if style.pilasters and long >= 16 then
		local busy: Spans = {}
		for _, f in frames do
			table.insert(busy, { f[1] - 0.6, f[2] + 0.6 })
		end
		for _, w in windows do
			table.insert(busy, { w.mid - W2 - 0.8, w.mid + W2 + 0.8 })
		end
		for _, h in hung do
			if h.n[1] * n[1] + h.n[2] * n[2] <= 0.999 then
				continue
			end
			local px, pz = h.o[1] + h.u[1] * h.a0 - a[1], h.o[2] + h.u[2] * h.a0 - a[2]
			local qx, qz = h.o[1] + h.u[1] * h.a1 - a[1], h.o[2] + h.u[2] * h.a1 - a[2]
			if math.abs(px * n[1] + pz * n[2] - HALF) < 0.1 then
				local p, q = px * u[1] + pz * u[2], qx * u[1] + qz * u[2]
				table.insert(busy, { math.min(p, q), math.max(p, q) })
			end
		end
		local many = Lists.Round(long / 14)
		local slim = room == SLIM
		local half, deep = if slim then 0.4 else 0.7, if slim then 0.77 else 0.87
		for k = 1, many - 1 do
			local at: number? = nil
			for _, d in ASIDE do
				local s, clear = long * k / many + d, true
				for _, b in busy do
					clear = clear and (s + 0.95 < b[1] or s - 0.95 > b[2])
				end
				if clear then
					at = s
					break
				end
			end
			if not at then
				continue
			end
			box(out, run, "pilaster", style.pilasters, at - half, at + half, floor, under, deep)
			if not slim then
				box(out, run, "pilaster", style.pilasters, at - 0.9, at + 0.9, floor, floor + 1.8, 1)
				box(out, run, "pilaster", style.pilasters, at - 0.9, at + 0.9, under - 1, under, 1)
			end
		end
	end
end

-- ------------------------------------------------------------------ Doorways and stairs

local function edgeOf(L: any, axis: string, line: number, along: number): any
	return if axis == "x" then L.walls.edgeAt.x[key(along, line)] else L.walls.edgeAt.z[key(line, along)]
end

-- A strip of stone in every doorway.
local function thresholds(out: { Piece }, L: any)
	local T = L.tile
	for _, door in L.openings do
		local e = edgeOf(L, door.axis, door.line, door.s0)
		if not e or not e.floors[1] or e.floors[1] ~= e.floors[2] then
			continue
		end
		local y, line = e.floors[1] + 0.05, door.line * T
		local s0, s1 = door.s0 * T + HALF, door.s1 * T - HALF
		local function at(s: number, d: number): Point
			return if door.axis == "x" then { s, y, line + d } else { line + d, y, s }
		end
		table.insert(out, {
			room = e.p,
			part = "threshold",
			tone = TrimStyles.Tones.Threshold,
			base = { at(s0, -HALF), at(s1, -HALF), at(s1, HALF), at(s0, HALF) },
		})
	end
end

-- Beside stairs: a sloping skirting and a handrail, where there is a wall.
local function besideStairs(out: { Piece }, L: any)
	local T = L.tile
	for _, stair in L.stairs do
		local x, a0, a1, y0, y1 = stair.axis == "x", stair.a0, stair.a1, stair.y0, stair.y1
		for way = 1, 2 do
			local b, side = if way == 1 then stair.b0 else stair.b1, 3 - way * 2
			local walled = true
			for a = a0, a1 - 1 do
				local e = edgeOf(L, stair.axis, b, a)
				walled = walled and e and not e.door
			end
			if not walled then
				continue
			end
			local function slope(part: string, tone: any, low: number, high: number, d0: number, d1: number)
				local function at(a: number, y: number): Point
					return if x then { a * T, y, b * T + side * d0 } else { b * T + side * d0, y, a * T }
				end
				table.insert(out, {
					room = stair.name,
					part = part,
					tone = tone,
					base = { at(a0, y0 + low), at(a1, y1 + low), at(a1, y1 + high), at(a0, y0 + high) },
					by = if x then { 0, 0, side * (d1 - d0) } else { side * (d1 - d0), 0, 0 },
					bare = NONE,
				})
			end
			slope("skirting", TrimStyles.Tones.Cream, 0, 1.9, HALF, 0.72)
			slope("handrail", TrimStyles.Tones.Walnut, 3.6, 3.95, 0.75, 1.05)
		end
	end
end

-- ------------------------------------------------------------------ Floors and beams

local RUG_Y, MEDAL_Y, STAR_Y = 0.05, 0.04, 0.06 -- studs over the floor

-- The rug and the round inlay in the middle of a room's floor.
local function floorPieces(out: { Piece }, L: any, s: any, style: TrimStyles.Style, tiles: { any })
	local T, y, whole = L.tile, tiles[1].y, {} :: { [number]: boolean }
	for _, t in tiles do
		if t.y == y then
			whole[key(t.i, t.j)] = true
		end
	end
	local wide, deep = s.box[2] - s.box[1], s.box[4] - s.box[3]
	local mx, mz = (s.box[1] + s.box[2]) / 2, (s.box[3] + s.box[4]) / 2
	local cx, cz = mx * T, mz * T
	-- Clear floor this far each way of the middle, and a tile more?
	local function fits(hx: number, hz: number): boolean
		for i = math.floor(mx - hx - 1), math.ceil(mx + hx + 1) - 1 do
			for j = math.floor(mz - hz - 1), math.ceil(mz + hz + 1) - 1 do
				if not whole[key(i, j)] then
					return false
				end
			end
		end
		return true
	end
	local function flat(part: string, tone: any, points: { Point })
		table.insert(out, { room = s.name, part = part, tone = tone, base = points })
	end

	if style.rug then
		local share = 0.32
		while share > 0.1 and not fits(wide * share, deep * share) do
			share -= 0.02
		end
		local hx, hz, up = wide * share * T, deep * share * T, y + RUG_Y
		if share > 0.1 and math.min(hx, hz) > 5 then
			local function rect(tone: any, x0: number, x1: number, z0: number, z1: number)
				flat("rug", tone, {
					{ cx + x0, up, cz + z0 },
					{ cx + x1, up, cz + z0 },
					{ cx + x1, up, cz + z1 },
					{ cx + x0, up, cz + z1 },
				})
			end
			local function ring(tone: any, from: number, to: number) -- from the edge in
				local X, Z, x, z = hx - from, hz - from, hx - to, hz - to
				rect(tone, -X, X, -Z, -z)
				rect(tone, -X, X, z, Z)
				rect(tone, -X, -x, -z, z)
				rect(tone, x, X, -z, z)
			end
			local field = { "WallCloth", style.rug[1] }
			ring(field, 0, 0.8)
			ring(style.rug[2], 0.8, 1.1)
			rect(field, 1.1 - hx, hx - 1.1, 1.1 - hz, hz - 1.1)
		end
	end
	if style.medal then
		local r = math.min(3.5, math.min(wide, deep) * 0.3)
		while r > 1.4 and not fits(r, r) do
			r -= 0.25
		end
		if r <= 1.4 then
			return
		end
		local star, dark, field, R = style.medal[1], style.medal[2], style.medal[3], r * T
		local function at(far: number, k: number, up: number): Point
			local turn = k * math.pi / 24
			return { cx + far * math.cos(turn), y + up, cz + far * math.sin(turn) }
		end
		local function ring(tone: any, from: number, to: number)
			for k = 0, 47 do
				flat("medal", tone, {
					at(from, k, MEDAL_Y),
					at(to, k, MEDAL_Y),
					at(to, k + 1, MEDAL_Y),
					at(from, k + 1, MEDAL_Y),
				})
			end
		end
		ring(dark, R * 0.92, R)
		ring(field, R * 0.84, R * 0.92)
		ring(dark, R * 0.8, R * 0.84)
		-- Eight points, long and short, on a round field.
		local round = {}
		for k = 0, 47 do
			table.insert(round, at(R * 0.8, k, MEDAL_Y))
		end
		flat("medal", field, round)
		for k = 0, 7 do
			local long = R * (if k % 2 == 1 then 0.5 else 0.76)
			for side = -1, 1, 2 do
				flat("medal", if side > 0 then star else dark, {
					{ cx, y + STAR_Y, cz },
					at(long, k * 6, STAR_Y),
					at(R * 0.24, k * 6 + side * 3, STAR_Y),
				})
			end
		end
	end
end

type Cord = { x: number, z: number, y: number?, at: Point?, high: number?, wide: number, u: Point?, over: number? }

-- What hangs from each room's ceiling, or shines up there: beams keep clear of it.
local function cordsOf(L: any): { [string]: { Cord } }
	local cords: { [string]: { Cord } } = {}
	local function add(room: string, cord: any)
		cords[room] = cords[room] or {}
		table.insert(cords[room], cord)
	end
	for _, list in { L.lights, L.spots } do
		for _, l in list do
			if l.roof then
				add(
					l.room,
					{ x = l.x, z = l.z, y = l.y, at = l.at, high = l.high, wide = l.wide or 0, u = l.u, over = l.over }
				)
			end
		end
	end
	for _, l in L.speakers do
		add(l.room, { x = l.x, z = l.z, wide = Sizes.Speaker.wide })
	end
	for _, sign in L.signs do
		for _, side in sign.sides do
			add(side.room, { x = sign.x, z = sign.z, wide = 0.3, u = sign.u, over = sign.wide / 2, high = sign.y1 })
		end
	end
	return cords
end

local BEAMS = 12 -- studs between them
local BEAM_ASIDE = { 0.02, 1.5, -1.5, 3, -3 } -- how far one may move from its place

-- Beams under a timber roof, across the room's shorter way. runs: its walls; cords: what hangs in it.
-- stylua: ignore
local function beamsOf(out: { Piece }, L: any, s: any, tone: any, runs: { Run }, cords: { Cord })
	local T, top = L.tile, s.top or s.height
	local across = if s.box[2] - s.box[1] <= s.box[4] - s.box[3] then 1 else 2 -- 1: x, 2: z
	local along = 3 - across
	local first, last = s.box[along * 2 - 1] * T, s.box[along * 2] * T
	-- Is a wall that runs along it, a cord or a spotlight's beam in the way of a beam at c?
	local function meets(c: number): boolean
		for _, r in runs do
			if math.abs(r.u[along]) < 0.1 and math.abs(r.a[along] - c) < 1.6 then
				return true
			end
		end
		for _, l in cords do
			if l.high and l.high < top - 1.5 then
				continue -- a sign under it
			end
			local p = if along == 1 then l.x else l.z
			if math.abs(p - c) < 1 + (if l.u and l.u[along] ~= 0 then l.over or 0 else l.wide) then
				return true
			end
			if l.at then
				local t = (c - p) / (l.at[along * 2 - 1] - p)
				local y = l.y :: number
				if t > 0 and t < 1 and y + (l.at[2] - y) * t > top - 1.4 then
					return true
				end
			end
		end
		return false
	end
	-- Where a line across the room at c crosses its walls, in order: in and out by turns.
	local function crossed(c: number): { number }
		local hits = {}
		for _, r in runs do
			local a, b = r.a, r.b
			if (a[along] - c) * (b[along] - c) < 0 then
				table.insert(hits, a[across] + (b[across] - a[across]) * (c - a[along]) / (b[along] - a[along]))
			end
		end
		table.sort(hits)
		return hits
	end
	local function bar(c: number, from: number, to: number, low: number, high: number, half: number)
		local function point(v: number, w: number): Point
			return if across == 2 then { w, low, v } else { v, low, w }
		end
		table.insert(out, {
			room = s.name,
			part = "beam",
			tone = tone,
			base = { point(from, c - half), point(to, c - half), point(to, c + half), point(from, c + half) },
			by = { 0, high - low, 0 },
			bare = NONE,
		})
	end
	local middle = (first / T + last / T) / 2 * T
	local k = math.ceil((first + 4 - middle) / BEAMS)
	while middle + k * BEAMS < last - 4 do
		local at: number? = nil
		for _, d in BEAM_ASIDE do
			if not meets(middle + k * BEAMS + d) then
				at = middle + k * BEAMS + d
				break
			end
		end
		k += 1
		if not at then
			continue
		end
		local hits = crossed(at)
		if #hits % 2 == 1 then
			continue
		end
		for m = 1, #hits, 2 do
			local p, q = hits[m], hits[m + 1]
			bar(at, p, q, top - 0.9, top + 0.3, 0.5)
			if q - p > 10 then -- on brackets
				bar(at, p + 0.5, p + 2.5, top - 1.5, top - 0.9, 0.4)
				bar(at, q - 2.5, q - 0.5, top - 1.5, top - 0.9, 0.4)
			end
		end
	end
end

-- ------------------------------------------------------------------ All of it

local function byRoom(list: { any }): { [string]: { any } }
	local rooms: { [string]: { any } } = {}
	for _, v in list do
		if v.room then
			rooms[v.room] = rooms[v.room] or {}
			table.insert(rooms[v.room], v)
		end
	end
	return rooms
end

function Trim.Of(L: any): { Piece }
	local out: { Piece } = {}
	local spaces: { [string]: any }, roofs: { [string]: any } = {}, {}
	for _, s in L.spaces do
		spaces[s.name] = s
	end
	for _, roof in L.roofs do
		roofs[roof.space.name] = roof
	end
	local runs, hung, cords = Trim.Runs(L), byRoom(L.hung), cordsOf(L)
	for _, run in runs do
		Pace.Rest()
		local room = run.room
		if room then
			trimRun(out, run, TrimStyles.For(spaces[room]), hung[room] or {})
		else
			trimRun(out, run, TrimStyles.For(nil), {})
		end
	end
	thresholds(out, L)
	besideStairs(out, L)
	local walls = byRoom(runs)
	for _, s in L.spaces do
		Pace.Rest()
		local style = TrimStyles.For(s)
		local tiles = Lists.Filter(L.floors[s.name] or {}, function(t)
			return not t.shape and t.y -- whole ones, and not stairs
		end)
		if #tiles == 0 then
			continue
		end
		floorPieces(out, L, s, style, tiles)
		local roof = roofs[s.name]
		if style.beams and roof and (roof.kind == "gable" or roof.kind == "hip") then
			beamsOf(out, L, s, style.beams, walls[s.name] or {}, cords[s.name] or {})
		end
	end
	return out
end

return Trim
