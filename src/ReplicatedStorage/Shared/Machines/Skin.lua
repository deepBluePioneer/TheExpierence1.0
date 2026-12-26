--!strict
--[[
	Skin: a machine figure's shell as smooth meshes, and how fire eats holes in
	them. As plain data, like Figure: the game (SkinMesh) and the level viewer
	(tools/level-viewer/figure_view.mjs) both draw it.

	The spiders and the eggs have one as well, which doesn't burn.

	A figure's Skin (made by tools/animatronic/export.mjs) is a list of pieces,
	each { bone, kind, colour, numbers, 1: it stays } in the bone's frame, in metres:
	  1 a ball:  where, right, up (3 each), its radius along each, and the angles it starts at and goes through
	             about its up (half a turn: the front or the back of one), and how far down from its top (half a turn: all)
	  2 a tube:  where, right, up, how wide its right and its front are, radius below, radius on top, height, 1: open
	  3 a loft:  an ellipse swept along points: which way its side is (3), then x, y, z and two radii of each point
	  4 turned:  a plate turned about an upright axis: where, right, up, the angle it starts at and goes through, then
	             how far out and how high each point of its outline is, going up
	  5 a ring:  round its up: where, right, up, its radius and its tube's
	What stays (a beak, the shoes) never burns away, it only blackens.
	Every piece is made of rings of points, one row of triangles from ring to
	ring, all about as large as Detail. What lies inside another ball is left out.

	All that one bone carries is one mesh. Each point has the burn (0 to 1) at
	which it is gone (Shell.Field, with finer edges), and as much of the shell is
	gone as has burnt. A triangle goes when its last point does; until then the points that
	are gone lie at the edge, so a hole grows smoothly and its edge is ragged as
	the field is, not as the triangles are. A point turns to char before it goes, and glows at the edge while it is on fire.

	  Of(def, settings) -> Skin | nil     settings: MascotConfig.Skin. Made once for a figure, then kept; nil: it has none
	      .Boxes     a figure of one block to each mesh, as large as it: Figure.Parts says where they are
	      .Meshes    P and N: 3 numbers a point, from the middle of its block; C: its colour; Goes: when it is gone.
	                 F: 3 points to a triangle, in the order they go; Falls: when each does
	  Bare(def, list)                     a list of its plain parts (Figure.Parts at damage Shell.HIDES), without those
	                                      Skin draws too
	  Whole(mesh) -> Worn                 not burnt: Dead (that many triangles, the first, are gone), P and C as they are now
	  Burn(mesh, worn, settings, burn, hot) -> boolean     as it is at that burn, never less than before. settings:
	      MascotConfig.Burn; hot: 0 to 1, how much of a fire there is on it. What changed: worn.Moved and worn.Shaded
	      list the points that did (emptied each time), and worn.Dead. false: nothing did
]]

local Figure = require(script.Parent.Figure)
local Shell = require(script.Parent.Shell)

export type Mesh = { P: { number }, N: { number }, C: { number }, F: { number }, Falls: { number }, Goes: { number }, Order: { number }, Last: { number }, Near: { { number } } }
export type Skin = { Boxes: any, Meshes: { Mesh } }
export type Worn = { P: { number }, C: { number }, Dead: number, Moved: { number }, Shaded: { number }, Burn: number, Seen: number, Edge: { number }, Shade: { number } }

type Ring = { number } -- its points
type Draft = { P: { number }, N: { number }, C: { number }, F: { number }, Stays: { [number]: boolean } } -- Stays: by point

local BALL, TUBE, LOFT, TURNED = 1, 2, 3, 4
local FULL = 2 * math.pi
local LEAST = 8 -- points round the thinnest thing
local INSIDE = 0.96 -- a point this deep in a ball of the same bone can't be seen
local EDGE = 0.5 -- how ragged the holes are, beside the field
local STAYS = 1.15 -- the burn at which what stays would go
local STEPS = 24 -- shades from its own colour to char, and from char to ember

local Skin = {}
local kept: { [any]: Skin } = {}

local function point(d: Draft, color: { number }, x: number, y: number, z: number, nx: number, ny: number, nz: number): number
	local n = #d.P
	d.P[n + 1], d.P[n + 2], d.P[n + 3] = x, y, z
	local long = math.max(math.sqrt(nx * nx + ny * ny + nz * nz), 1e-9)
	d.N[n + 1], d.N[n + 2], d.N[n + 3] = nx / long, ny / long, nz / long
	d.C[n + 1], d.C[n + 2], d.C[n + 3] = color[1], color[2], color[3]
	return n // 3 + 1
end

-- The way a triangle faces, as long as twice its area.
local function facing(P: { number }, a: number, b: number, c: number): (number, number, number)
	a, b, c = a * 3, b * 3, c * 3
	local ux, uy, uz = P[b - 2] - P[a - 2], P[b - 1] - P[a - 1], P[b] - P[a]
	local vx, vy, vz = P[c - 2] - P[a - 2], P[c - 1] - P[a - 1], P[c] - P[a]
	return uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
end

-- Triangles between two rings, whatever number of points each has. round: they are closed.
local function stitch(d: Draft, one: Ring, two: Ring, round: boolean)
	local m, n = if round and #one > 1 then #one else #one - 1, if round and #two > 1 then #two else #two - 1
	local i, j = 0, 0
	while i < m or j < n do
		local a, b = one[i % #one + 1], two[j % #two + 1]
		local c
		if j >= n or i < m and (i + 0.5) / m <= (j + 0.5) / n then
			i += 1
			c = one[i % #one + 1]
		else
			j += 1
			c = two[j % #two + 1]
		end
		local f = #d.F
		d.F[f + 1], d.F[f + 2], d.F[f + 3] = a, b, c
	end
end

-- How many points go round an ellipse.
local function around(a: number, b: number, sweep: number, detail: number): number
	return math.max(math.ceil(LEAST * sweep / FULL), math.floor(sweep * math.sqrt((a * a + b * b) / 2) / detail + 0.5))
end

-- A piece's own frame: from its numbers (where, right, up) to its bone's.
local function framed(v: { number }): (number, number, number, boolean) -> (number, number, number)
	local tx, ty, tz = v[5] * v[9] - v[6] * v[8], v[6] * v[7] - v[4] * v[9], v[4] * v[8] - v[5] * v[7]
	return function(x: number, y: number, z: number, way: boolean): (number, number, number)
		local s = if way then 0 else 1
		return v[1] * s + v[4] * x + v[7] * y + tx * z, v[2] * s + v[5] * x + v[8] * y + ty * z, v[3] * s + v[6] * x + v[9] * y + tz * z
	end
end

local function ball(d: Draft, color: { number }, v: { number }, detail: number)
	local out = framed(v)
	local a, b, c, from, sweep, down = v[10], v[11], v[12], v[13], v[14], v[15]
	local round = sweep > FULL - 1e-3
	local rows = math.max(math.ceil(down * 1.6), math.floor(down * math.sqrt((b * b + math.max(a, c) ^ 2) / 2) / detail + 0.5))
	local last: Ring?
	for row = 0, rows do
		local th = row / rows * down
		local ring, up = math.sin(th), math.cos(th)
		local count = if ring < 1e-6 then 0 else around(a * ring, c * ring, sweep, detail)
		local now: Ring = {}
		for k = 0, if round then math.max(count - 1, 0) else count do
			local turn = from + (if count > 0 then k / count else 0) * sweep
			local x, y, z = -math.cos(turn) * ring, up, math.sin(turn) * ring
			local px, py, pz = out(x * a, y * b, z * c, false)
			local nx, ny, nz = out(x / a, y / b, z / c, true)
			now[k + 1] = point(d, color, px, py, pz, nx, ny, nz)
		end
		if last then
			stitch(d, last, now, round)
		end
		last = now
	end
end

local function tube(d: Draft, color: { number }, v: { number }, detail: number)
	local out = framed(v)
	local wide, deep, low, top, high, open = v[10], v[11], v[12], v[13], v[14], v[15] == 1
	local function ring(r: number, y: number, nr: number, ny: number): Ring
		local now: Ring = {}
		local count = if r < 1e-6 then 1 else around(r * wide, r * deep, FULL, detail)
		for k = 1, count do
			local cos, sin = math.cos(k / count * FULL), math.sin(k / count * FULL)
			local px, py, pz = out(cos * r * wide, y, sin * r * deep, false)
			local nx, n2, nz = out(cos * nr / wide, ny, sin * nr / deep, true)
			now[k] = point(d, color, px, py, pz, nx, n2, nz)
		end
		return now
	end
	local function rings(count: number, make: (number) -> Ring)
		local last = make(0)
		for k = 1, count do
			local now = make(k / count)
			stitch(d, last, now, true)
			last = now
		end
	end
	rings(math.max(1, math.floor(high / detail + 0.5)), function(t)
		return ring(low + (top - low) * t, (t - 0.5) * high, high, low - top)
	end)
	for _, cap in if open then {} else { { low, -1 }, { top, 1 } } do
		if cap[1] > 1e-6 then
			rings(math.max(1, math.floor(cap[1] / detail + 0.5)), function(t)
				return ring(cap[1] * (1 - t), cap[2] * high / 2, 0, cap[2])
			end)
		end
	end
end

-- Through b at 0 and c at 1, by way of what is on either side.
local function curve(a: number, b: number, c: number, d: number, t: number): number
	return b + 0.5 * t * (c - a + t * (2 * a - 5 * b + 4 * c - d + t * (3 * (b - c) + d - a)))
end

local function loft(d: Draft, color: { number }, v: { number }, detail: number)
	local count = (#v - 3) // 5
	-- The line it is swept along, each step about as long as a triangle: x, y, z and the two radii.
	local line: { { number } } = {}
	local function at(k: number, n: number): number
		return v[3 + (math.clamp(k, 1, count) - 1) * 5 + n]
	end
	for k = 1, count - 1 do
		local long = math.sqrt((at(k + 1, 1) - at(k, 1)) ^ 2 + (at(k + 1, 2) - at(k, 2)) ^ 2 + (at(k + 1, 3) - at(k, 3)) ^ 2)
		local steps = math.max(2, math.floor(long / detail + 0.5))
		for step = if k == 1 then 0 else 1, steps do
			local now = {}
			for n = 1, 5 do
				now[n] = curve(at(k - 1, n), at(k, n), at(k + 1, n), at(k + 2, n), step / steps)
			end
			now[4], now[5] = math.max(now[4], 1e-4), math.max(now[5], 1e-4)
			table.insert(line, now)
		end
	end
	local first, faces = #d.P // 3, #d.F
	local rings: { Ring } = {}
	local widest = 0
	for _, p in line do
		widest = math.max(widest, around(p[4], p[5], FULL, detail))
	end
	for k, p in line do
		local a, b = line[math.max(1, k - 1)], line[math.min(#line, k + 1)]
		local tx, ty, tz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local long = math.sqrt(tx * tx + ty * ty + tz * tz)
		tx, ty, tz = tx / long, ty / long, tz / long
		local dot = v[1] * tx + v[2] * ty + v[3] * tz
		local sx, sy, sz = v[1] - tx * dot, v[2] - ty * dot, v[3] - tz * dot
		long = math.sqrt(sx * sx + sy * sy + sz * sz)
		sx, sy, sz = sx / long, sy / long, sz / long
		local ux, uy, uz = ty * sz - tz * sy, tz * sx - tx * sz, tx * sy - ty * sx
		local now: Ring = {}
		for n = 1, widest do
			local cos, sin = math.cos(n / widest * FULL), math.sin(n / widest * FULL)
			local c, s, nc, ns = cos * p[4], sin * p[5], cos / p[4], sin / p[5]
			now[n] = point(d, color, p[1] + sx * c + ux * s, p[2] + sy * c + uy * s, p[3] + sz * c + uz * s, sx * nc + ux * ns, sy * nc + uy * ns, sz * nc + uz * ns)
		end
		if k > 1 then
			stitch(d, rings[k - 1], now, true)
		end
		rings[k] = now
	end
	-- It narrows and bends: each point faces as the triangles about it do.
	local N = table.create(#d.P - first * 3, 0)
	for f = faces + 1, #d.F, 3 do
		local a, b, c = d.F[f], d.F[f + 1], d.F[f + 2]
		local x, y, z = facing(d.P, a, b, c)
		local o = a * 3
		if x * d.N[o - 2] + y * d.N[o - 1] + z * d.N[o] < 0 then
			x, y, z = -x, -y, -z
		end
		for _, q in { a, b, c } do
			local n = (q - first) * 3
			N[n - 2] += x
			N[n - 1] += y
			N[n] += z
		end
	end
	for n = 1, #N, 3 do
		local long = math.sqrt(N[n] ^ 2 + N[n + 1] ^ 2 + N[n + 2] ^ 2)
		if long > 1e-12 then
			d.N[first * 3 + n], d.N[first * 3 + n + 1], d.N[first * 3 + n + 2] = N[n] / long, N[n + 1] / long, N[n + 2] / long
		end
	end
	-- Its two ends.
	for _, e in { { 1, 2 }, { #line, #line - 1 } } do
		local p, q = line[e[1]], line[e[2]]
		local nx, ny, nz = p[1] - q[1], p[2] - q[2], p[3] - q[3]
		local rim: Ring = {}
		for n, o in rings[e[1]] do
			rim[n] = point(d, color, d.P[o * 3 - 2], d.P[o * 3 - 1], d.P[o * 3], nx, ny, nz)
		end
		stitch(d, rim, { point(d, color, p[1], p[2], p[3], nx, ny, nz) }, true)
	end
end

-- Points along a line of points, about as far apart as a triangle is long: where on it (from 1), and the share from there to the next.
local function steps(count: number, far: (number) -> number, detail: number): { { number } }
	local out = { { 1, 0 } }
	for k = 1, count - 1 do
		local n = math.max(1, math.floor(far(k) / detail + 0.5))
		for step = 1, n do
			table.insert(out, { k, step / n })
		end
	end
	return out
end

local function turned(d: Draft, color: { number }, v: { number }, detail: number)
	local out = framed(v)
	local from, sweep = v[10], v[11]
	local round = sweep > FULL - 1e-3
	local count = (#v - 11) // 2
	local function at(k: number, n: number): number
		return v[11 + (math.clamp(k, 1, count) - 1) * 2 + n]
	end
	local last: Ring?
	for _, s in steps(count, function(k)
		return math.sqrt((at(k + 1, 1) - at(k, 1)) ^ 2 + (at(k + 1, 2) - at(k, 2)) ^ 2)
	end, detail) do
		local k, t = s[1], s[2]
		local r, y = curve(at(k - 1, 1), at(k, 1), at(k + 1, 1), at(k + 2, 1), t), curve(at(k - 1, 2), at(k, 2), at(k + 1, 2), at(k + 2, 2), t)
		local on = math.min(1, t + 0.05) - math.max(0, t - 0.05)
		local a, b = math.max(0, t - 0.05), math.max(0, t - 0.05) + on
		local dr = curve(at(k - 1, 1), at(k, 1), at(k + 1, 1), at(k + 2, 1), b) - curve(at(k - 1, 1), at(k, 1), at(k + 1, 1), at(k + 2, 1), a)
		local dy = curve(at(k - 1, 2), at(k, 2), at(k + 1, 2), at(k + 2, 2), b) - curve(at(k - 1, 2), at(k, 2), at(k + 1, 2), at(k + 2, 2), a)
		r = math.max(r, 0)
		local parts = math.max(1, around(r, r, sweep, detail))
		local now: Ring = {}
		for n = 0, if round then parts - 1 else parts do
			local turn = from + n / parts * sweep
			local sin, cos = math.sin(turn), math.cos(turn)
			local px, py, pz = out(sin * r, y, cos * r, false)
			local nx, ny, nz = out(sin * dy, -dr, cos * dy, true)
			now[n + 1] = point(d, color, px, py, pz, nx, ny, nz)
		end
		if last then
			stitch(d, last, now, round)
		end
		last = now
	end
end

local function ring(d: Draft, color: { number }, v: { number }, detail: number)
	local out = framed(v)
	local wide, thick = v[10], v[11]
	local long, short = around(wide, wide, FULL, detail), around(thick, thick, FULL, detail)
	local first: Ring?
	local last: Ring?
	for n = 1, long do
		local cos, sin = math.cos(n / long * FULL), math.sin(n / long * FULL)
		local now: Ring = {}
		for k = 1, short do
			local c, s = math.cos(k / short * FULL), math.sin(k / short * FULL)
			local px, py, pz = out(cos * (wide + c * thick), s * thick, sin * (wide + c * thick), false)
			local nx, ny, nz = out(cos * c, s, sin * c, true)
			now[k] = point(d, color, px, py, pz, nx, ny, nz)
		end
		if last then
			stitch(d, last, now, true)
		end
		first, last = first or now, now
	end
	stitch(d, last :: Ring, first :: Ring, true)
end

-- Whether a point is deep inside one of these balls.
local function inside(balls: { { number } }, x: number, y: number, z: number): boolean
	for _, v in balls do
		local dx, dy, dz = x - v[1], y - v[2], z - v[3]
		local tx, ty, tz = v[5] * v[9] - v[6] * v[8], v[6] * v[7] - v[4] * v[9], v[4] * v[8] - v[5] * v[7]
		local a = (dx * v[4] + dy * v[5] + dz * v[6]) / v[10]
		local b = (dx * v[7] + dy * v[8] + dz * v[9]) / v[11]
		local c = (dx * tx + dy * ty + dz * tz) / v[12]
		if a * a + b * b + c * c < INSIDE * INSIDE and (math.atan2(c, -a) - v[13]) % FULL <= v[14] then
			return true
		end
	end
	return false
end

-- What one bone carries, tidied: only the triangles that can be seen, and the points they use, facing outwards.
local function finish(d: Draft, balls: { { number } }): (Mesh, { boolean })
	local now: { [number]: number } = {}
	local P, N, C, F, stays = {}, {}, {}, {}, {}
	local hid = table.create(#d.P // 3, false)
	for k = 1, #d.P // 3 do
		hid[k] = inside(balls, d.P[k * 3 - 2], d.P[k * 3 - 1], d.P[k * 3])
	end
	for f = 1, #d.F, 3 do
		local a, b, c = d.F[f], d.F[f + 1], d.F[f + 2]
		if hid[a] and hid[b] and hid[c] then
			continue
		end
		local x, y, z = facing(d.P, a, b, c)
		if x * x + y * y + z * z < 1e-14 then
			continue -- no size at all
		end
		local out = 0
		for _, q in { a, b, c } do
			out += x * d.N[q * 3 - 2] + y * d.N[q * 3 - 1] + z * d.N[q * 3]
		end
		for _, q in if out < 0 then { a, c, b } else { a, b, c } do
			if not now[q] then
				for n = q * 3 - 2, q * 3 do
					table.insert(P, d.P[n])
					table.insert(N, d.N[n])
					table.insert(C, d.C[n])
				end
				now[q] = #P // 3
				stays[now[q]] = d.Stays[q] == true
			end
			table.insert(F, now[q])
		end
	end
	return { P = P, N = N, C = C, F = F, Falls = {}, Goes = {}, Order = {}, Last = {}, Near = {} }, stays
end

-- When each point goes, for all the meshes together: by the field where it is as the figure stands at rest.
local function age(def: any, boxes: any, meshes: { Mesh }, stays: { { boolean } }, first: number)
	local rest = Figure.Parts(boxes, table.create(Figure.Inputs(def), 0), Figure.Place(0, 0, 0, 0), 1)
	local all: { { M: Mesh, K: number, V: number, A: number, Stays: boolean } } = {}
	local total = 0
	for n, mesh in meshes do
		local area = table.create(#mesh.P // 3, 0)
		for f = 1, #mesh.F, 3 do
			local x, y, z = facing(mesh.P, mesh.F[f], mesh.F[f + 1], mesh.F[f + 2])
			local a = math.sqrt(x * x + y * y + z * z) / 6
			for k = f, f + 2 do
				local q = mesh.F[k]
				area[q] += a
				total += if stays[n][q] then 0 else a
			end
		end
		local at, r, u = rest[n].At, rest[n].Right, rest[n].Up
		local tx, ty, tz = r[2] * u[3] - r[3] * u[2], r[3] * u[1] - r[1] * u[3], r[1] * u[2] - r[2] * u[1]
		for k, a in area do
			local x, y, z = mesh.P[k * 3 - 2], mesh.P[k * 3 - 1], mesh.P[k * 3]
			local wx, wy, wz = at[1] + r[1] * x + u[1] * y + tx * z, at[2] + r[2] * x + u[2] * y + ty * z, at[3] + r[3] * x + u[3] * y + tz * z
			local fine = math.sin(wx * 47 + 2 * math.sin(wy * 31)) * math.sin(wy * 53 + 1.7 * math.sin(wz * 37)) + math.sin(wz * 43 + wx * 29)
			table.insert(all, { M = mesh, K = k, V = Shell.Field(wx, wy, wz) + EDGE * fine, A = a, Stays = stays[n][k] })
		end
	end
	table.sort(all, function(a, b)
		return if a.Stays == b.Stays then a.V < b.V else b.Stays
	end)
	local sum, value, goes = 0, -math.huge, 0
	for _, o in all do
		if o.Stays then
			goes = STAYS + 0.05 * math.clamp(o.V / 3, -1, 1)
		else
			sum += o.A
		end
		if not o.Stays and o.V - value > 1e-6 then -- (Two points in one place go together.)
			value, goes = o.V, first + (1 - first) * math.min(1, sum / total)
		end
		o.M.Goes[o.K] = goes
		table.insert(o.M.Order, o.K)
	end
	for _, mesh in meshes do
		local G, F = mesh.Goes, mesh.F
		local sets: { { [number]: boolean } } = {}
		for k = 1, #G do
			sets[k], mesh.Near[k], mesh.Last[k] = {}, {}, G[k]
		end
		local faces = {}
		for f = 1, #F, 3 do
			local a, b, c = F[f], F[f + 1], F[f + 2]
			table.insert(faces, { a, b, c, math.max(G[a], G[b], G[c]) })
			for _, e in { { a, b }, { b, c }, { c, a }, { b, a }, { c, b }, { a, c } } do
				if not sets[e[1]][e[2]] then
					sets[e[1]][e[2]] = true
					table.insert(mesh.Near[e[1]], e[2])
					mesh.Last[e[1]] = math.max(mesh.Last[e[1]], G[e[2]])
				end
			end
		end
		table.sort(faces, function(a, b)
			return a[4] < b[4]
		end)
		for n, f in faces do
			F[n * 3 - 2], F[n * 3 - 1], F[n * 3] = f[1], f[2], f[3]
			mesh.Falls[n] = f[4]
		end
	end
end

function Skin.Of(def: any, settings: any, first: number): Skin?
	if not def.Skin then
		return nil
	end
	local old = kept[def]
	if old then
		return old
	end
	local drafts: { [number]: Draft } = {}
	local balls: { [number]: { { number } } } = {}
	local bones: { number } = {}
	for _, piece in def.Skin do
		local b, kind, color, v = piece[1], piece[2], piece[3], piece[4]
		if not drafts[b] then
			drafts[b], balls[b] = { P = {}, N = {}, C = {}, F = {}, Stays = {} }, {}
			table.insert(bones, b)
		end
		local before = #drafts[b].P // 3
		if kind == BALL then
			if v[15] > math.pi - 1e-3 then
				table.insert(balls[b], v)
			end
			ball(drafts[b], color, v, settings.Detail)
		elseif kind == TUBE then
			tube(drafts[b], color, v, settings.Detail)
		elseif kind == LOFT then
			loft(drafts[b], color, v, settings.Detail)
		elseif kind == TURNED then
			turned(drafts[b], color, v, settings.Detail)
		else
			ring(drafts[b], color, v, settings.Detail)
		end
		if piece[5] == 1 then
			for k = before + 1, #drafts[b].P // 3 do
				drafts[b].Stays[k] = true
			end
		end
	end
	local meshes: { Mesh } = {}
	local stays: { { boolean } } = {}
	local parts: { { number } } = {}
	for n, b in bones do
		local mesh
		mesh, stays[n] = finish(drafts[b], balls[b])
		-- Its block, and every point from the middle of that.
		local least, most = { math.huge, math.huge, math.huge }, { -math.huge, -math.huge, -math.huge }
		for k, v in mesh.P do
			local c = (k - 1) % 3 + 1
			least[c], most[c] = math.min(least[c], v), math.max(most[c], v)
		end
		for k, v in mesh.P do
			local c = (k - 1) % 3 + 1
			mesh.P[k] = v - (least[c] + most[c]) / 2
		end
		meshes[n] = mesh
		parts[n] = { b, 2, most[1] - least[1], most[2] - least[2], most[3] - least[3], (least[1] + most[1]) / 2, (least[2] + most[2]) / 2, (least[3] + most[3]) / 2, 1, 0, 0, 0, 1, 0, 1, 1, 1, 1, 0, 0 }
	end
	local boxes = table.clone(def)
	boxes.Parts, boxes.Spans = parts, {}
	age(def, boxes, meshes, stays, first)
	local skin = { Boxes = boxes, Meshes = meshes }
	kept[def] = skin
	return skin
end

function Skin.Bare(def: any, list: { Figure.Part })
	for _, k in def.SkinToo do
		list[k].Gone = true
	end
end

function Skin.Whole(mesh: Mesh): Worn
	return { P = table.clone(mesh.P), C = table.clone(mesh.C), Dead = 0, Moved = {}, Shaded = {}, Burn = 0, Seen = 0, Edge = {}, Shade = table.create(#mesh.Goes, 0) }
end

function Skin.Burn(mesh: Mesh, worn: Worn, settings: any, burn: number, hot: number): boolean
	local G, P, moved, shaded = mesh.Goes, mesh.P, worn.Moved, worn.Shaded
	table.clear(moved)
	table.clear(shaded)
	burn = math.max(burn, worn.Burn)
	local dead = worn.Dead
	if burn > worn.Burn then
		worn.Burn = burn
		while dead < #mesh.Falls and mesh.Falls[dead + 1] <= burn + 1e-6 do
			dead += 1
		end
		-- The points that went lie at the edge, on the way to those of their neighbours that are left.
		while worn.Seen < #mesh.Order and G[mesh.Order[worn.Seen + 1]] <= burn do
			worn.Seen += 1
			table.insert(worn.Edge, mesh.Order[worn.Seen])
		end
		local edge = worn.Edge
		for n = #edge, 1, -1 do
			local k = edge[n]
			if mesh.Last[k] <= burn + 1e-6 then
				edge[n] = edge[#edge]
				edge[#edge] = nil
				continue
			end
			local x, y, z, sum = 0, 0, 0, 0
			local o, g = k * 3, G[k]
			for _, q in mesh.Near[k] do
				local much = G[q] - burn
				if much > 0 then
					local t = (burn - g) / (G[q] - g)
					local e = q * 3
					x += much * (P[o - 2] + (P[e - 2] - P[o - 2]) * t)
					y += much * (P[o - 1] + (P[e - 1] - P[o - 1]) * t)
					z += much * (P[o] + (P[e] - P[o]) * t)
					sum += much
				end
			end
			worn.P[o - 2], worn.P[o - 1], worn.P[o] = x / sum, y / sum, z / sum
			table.insert(moved, k)
		end
	end
	local char, ember = settings.Char, settings.Ember
	local function paint(k: number)
		local left = math.max(0, G[k] - burn)
		local black = math.floor(math.clamp(1 - left / math.max(settings.Chars, 1e-3), 0, 1) * STEPS + 0.5)
		local glow = math.floor(math.clamp(1 - left / math.max(settings.Embers, 1e-3), 0, 1) * hot * STEPS + 0.5)
		local shade = black * 32 + glow
		if worn.Shade[k] == shade then
			return
		end
		worn.Shade[k] = shade
		for c = 1, 3 do
			local n = k * 3 - 3 + c
			local own = mesh.C[n]
			local v = own + (char[c] - own) * black / STEPS
			worn.C[n] = v + (ember[c] - v) * glow / STEPS
		end
		table.insert(shaded, k)
	end
	for _, k in worn.Edge do
		paint(k)
	end
	local reach = burn + math.max(settings.Chars, settings.Embers)
	for n = worn.Seen + 1, #mesh.Order do
		local k = mesh.Order[n]
		if G[k] > reach then
			break
		end
		paint(k)
	end
	local changed = dead ~= worn.Dead or #moved > 0 or #shaded > 0
	worn.Dead = dead
	return changed
end

return table.freeze(Skin)
