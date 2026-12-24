--!strict
--!native
--[[
	Regions: joins the generator's many small flat pieces into as few big ones as
	can be, so that a museum is thousands of parts and not a hundred thousand.
	Numbers in, numbers out.

	  Regions.Rects({ { u0, u1, v0, v1 } }) -> the same area in fewer rectangles.
	    They may touch, not overlap.
	  Regions.Facets({ { points = { { x, y, z } }, look } }) -> { Facet }
	    pieces in order as seen from above, none upright. Those that touch, lie in
	    one plane and have the same look become one facet:
	      look
	      rects      { { a, b, c, d } }: upright-sided ones that slope one way at
	                 most, corners in order
	      triangles  { { a, b, c } }: any other
]]

local Lists = require(script.Parent.Parent.Lists)

export type Point = { number } -- x, y, z
export type Facet = { look: any, rects: { { Point } }, triangles: { { Point } } }
type Flat = { number } -- x, z, and which corner of a facet it is

local NEAR = 0.03 -- studs: a piece this close to a facet's plane is on it
local LEAST = 0.02 -- square studs: smaller ones are dropped

local Regions = {}

local function name(v: number): number
	return math.floor(v * 100 + 0.5)
end

function Regions.Rects(cells: { { number } }): { { number } }
	-- The grid all their sides lie on.
	local function sides(k: number): ({ number }, { [number]: number })
		local found: { number }, at: { [number]: number } = {}, {}
		for _, c in cells do
			for _, v in { c[k], c[k + 1] } do
				if not at[name(v)] then
					at[name(v)] = 1
					table.insert(found, v)
				end
			end
		end
		table.sort(found)
		for n, v in found do
			at[name(v)] = n
		end
		return found, at
	end
	local us, uAt = sides(1)
	local vs, vAt = sides(3)
	local wide = #us
	local filled: { [number]: boolean } = {}
	for _, c in cells do
		for v = vAt[name(c[3])], vAt[name(c[4])] - 1 do
			for u = uAt[name(c[1])], uAt[name(c[2])] - 1 do
				filled[v * wide + u] = true
			end
		end
	end
	local out: { { number } } = {}
	for v = 1, #vs - 1 do
		for u = 1, wide - 1 do
			if not filled[v * wide + u] then
				continue
			end
			-- As far along as it goes, then as far across; or the other way round, if that is bigger.
			local best, bestU, bestV = 0, u, v
			for way = 1, 2 do
				local u1, v1 = u, v
				local function row(at: number): boolean
					for k = u, u1 do
						if not filled[at * wide + k] then
							return false
						end
					end
					return true
				end
				local function column(at: number): boolean
					for k = v, v1 do
						if not filled[k * wide + at] then
							return false
						end
					end
					return true
				end
				for turn = 1, 2 do
					if way == turn then
						while u1 + 1 < wide and column(u1 + 1) do
							u1 += 1
						end
					else
						while v1 + 1 < #vs and row(v1 + 1) do
							v1 += 1
						end
					end
				end
				local area = (us[u1 + 1] - us[u]) * (vs[v1 + 1] - vs[v])
				if area > best then
					best, bestU, bestV = area, u1, v1
				end
			end
			for at = v, bestV do
				for k = u, bestU do
					filled[at * wide + k] = nil
				end
			end
			table.insert(out, { us[u], us[bestU + 1], vs[v], vs[bestV + 1] })
		end
	end
	return out
end

-- Twice the area, positive one way round and negative the other.
local function turn(a: Flat, b: Flat, c: Flat): number
	return (b[1] - a[1]) * (c[2] - a[2]) - (b[2] - a[2]) * (c[1] - a[1])
end
local function areaOf(loop: { Flat }): number
	local sum, p = 0, loop[#loop]
	for _, q in loop do
		sum += p[1] * q[2] - q[1] * p[2]
		p = q
	end
	return sum / 2
end
local function within(p: Flat, a: Flat, b: Flat, c: Flat, by: number): boolean
	return turn(a, b, p) >= by and turn(b, c, p) >= by and turn(c, a, p) >= by
end
local function same(a: Flat, b: Flat): boolean
	return math.abs(a[1] - b[1]) < 1e-4 and math.abs(a[2] - b[2]) < 1e-4
end

-- Without corners on a straight line.
local function plain(loop: { Flat }): { Flat }
	local again = true
	while again and #loop > 3 do
		again = false
		for n = #loop, 1, -1 do
			local a, b, c = loop[(n - 2) % #loop + 1], loop[n], loop[n % #loop + 1]
			local long = math.max(math.abs(c[1] - a[1]) + math.abs(c[2] - a[2]), 0.01)
			local back = math.abs(c[1] - a[1]) + math.abs(c[2] - a[2]) < 0.03 -- out to b and back again
			if back or math.abs(turn(a, b, c)) < 0.004 * long or same(a, b) then
				table.remove(loop, n)
				again = true
				if #loop <= 3 then
					break
				end
			end
		end
	end
	return loop
end

-- A loop that comes by the same corner twice is as many loops.
local function apart(loop: { Flat }): { { Flat } }
	local loops: { { Flat } }, path: { Flat } = {}, {}
	for _, p in loop do
		for k, q in path do
			if math.abs(p[1] - q[1]) + math.abs(p[2] - q[2]) < 0.01 then
				table.insert(loops, table.move(path, k, #path, 1, {}))
				for _ = k, #path do
					table.remove(path)
				end
				break
			end
		end
		table.insert(path, p)
	end
	table.insert(loops, path)
	return loops
end

-- One loop of a shape and its holes, joined by a slit to each hole.
local function joined(outer: { Flat }, holes: { { Flat } }): { Flat }
	local function rightmost(hole: { Flat }): number
		local at = 1
		for n, p in hole do
			if p[1] > hole[at][1] then
				at = n
			end
		end
		return at
	end
	table.sort(holes, function(a, b)
		return a[rightmost(a)][1] > b[rightmost(b)][1]
	end)
	for _, hole in holes do
		local from = rightmost(hole)
		local p = hole[from]
		-- The nearest corner that is in plain sight.
		local best, least = 0, math.huge
		for n, q in outer do
			local far = (q[1] - p[1]) ^ 2 + (q[2] - p[2]) ^ 2
			if far >= least then
				continue
			end
			local before, after = outer[(n - 2) % #outer + 1], outer[n % #outer + 1]
			-- The way to it must leave the corner on the inside.
			local fits = if turn(before, q, after) >= 0
				then turn(before, q, p) >= 0 and turn(q, after, p) >= 0
				else turn(before, q, p) >= 0 or turn(q, after, p) >= 0
			if not fits then
				continue
			end
			local seen = true
			for _, loop in { outer, hole } do
				for k, a in loop do
					local b = loop[k % #loop + 1]
					if same(a, q) or same(b, q) or same(a, p) or same(b, p) then
						continue
					end
					if turn(p, q, a) * turn(p, q, b) < 0 and turn(a, b, p) * turn(a, b, q) < 0 then
						seen = false
						break
					end
				end
			end
			if seen then
				best, least = n, far
			end
		end
		if best == 0 then
			continue -- none: it is filled in
		end
		local with: { Flat } = {}
		table.move(outer, 1, best, 1, with)
		for k = 0, #hole do
			table.insert(with, hole[(from - 1 + k) % #hole + 1])
		end
		table.move(outer, best, #outer, #with + 1, with)
		outer = with
	end
	return outer
end

local function cutUp(loop: { Flat }): { { Flat } }
	local out: { { Flat } } = {}
	local left = table.clone(loop)
	while #left > 3 do
		-- The ear with the widest corners, for no needles. With no corner on its sides, if there is one.
		local best, worth = 0, -1
		for _, by in { -1e-7, 1e-3 } do
			for n, b in left do
				local a, c = left[(n - 2) % #left + 1], left[n % #left + 1]
				local area = turn(a, b, c)
				if area <= 1e-6 then
					continue
				end
				local long = math.max(
					(b[1] - a[1]) ^ 2 + (b[2] - a[2]) ^ 2,
					(c[1] - b[1]) ^ 2 + (c[2] - b[2]) ^ 2,
					(a[1] - c[1]) ^ 2 + (a[2] - c[2]) ^ 2
				)
				if area / long <= worth then
					continue
				end
				local clear = true
				for _, p in left do
					if not (same(p, a) or same(p, b) or same(p, c)) and within(p, a, b, c, by) then
						clear = false
						break
					end
				end
				if clear then
					best, worth = n, area / long
				end
			end
			if best > 0 then
				break
			end
		end
		if best == 0 then -- none: what is flat or folded back on itself goes
			for n, b in left do
				if math.abs(turn(left[(n - 2) % #left + 1], b, left[n % #left + 1])) <= 1e-6 then
					best = n
				end
			end
			if best == 0 then
				break
			end
			table.remove(left, best)
			continue
		end
		local a, b, c = left[(best - 2) % #left + 1], left[best], left[best % #left + 1]
		table.insert(out, { a, b, c })
		table.remove(left, best)
	end
	if #left == 3 and turn(left[1], left[2], left[3]) > 1e-6 then
		table.insert(out, left)
	end
	return out
end

-- The loops round some pieces that touch: lines two of them share fall away.
local function outline(pieces: { { Flat } }): { { Flat } }
	local function spot(p: Flat): number
		return math.floor(p[1] * 500 + 0.5) * 10000000 + math.floor(p[2] * 500 + 0.5)
	end
	type Line = { from: Flat, to: Flat, a: number, b: number, gone: boolean? }
	local lines: { Line }, leaving: { [number]: { Line } } = {}, {}
	for _, piece in pieces do
		for n, p in piece do
			local q = piece[n % #piece + 1]
			local a, b = spot(p), spot(q)
			if a == b then
				continue
			end
			local shared = false
			for _, l in leaving[b] or {} do
				if l.b == a and not l.gone then
					l.gone, shared = true, true
					break
				end
			end
			if not shared then
				local line: Line = { from = p, to = q, a = a, b = b }
				table.insert(lines, line)
				leaving[a] = leaving[a] or {}
				table.insert(leaving[a], line)
			end
		end
	end
	local loops: { { Flat } } = {}
	for _, start in lines do
		if start.gone then
			continue
		end
		local loop: { Flat } = {}
		local line: Line? = start
		while line do
			line.gone = true
			table.insert(loop, line.from)
			if line.b == start.a then
				break
			end
			-- Where more than one goes on: the first, turning back over the inside.
			local back = math.atan2(line.from[2] - line.to[2], line.from[1] - line.to[1])
			local on: Line?, least = nil, math.huge
			for _, l in leaving[line.b] or {} do
				if not l.gone then
					local way = (back - math.atan2(l.to[2] - l.from[2], l.to[1] - l.from[1])) % (2 * math.pi)
					if way < 1e-6 then
						way = 2 * math.pi
					end
					if way < least then
						on, least = l, way
					end
				end
			end
			line = on
		end
		if #loop > 2 then
			table.insert(loops, loop)
		end
	end
	return loops
end

local function inside(p: Flat, loop: { Flat }): boolean
	local odd = false
	for n, a in loop do
		local b = loop[n % #loop + 1]
		if (a[2] > p[2]) ~= (b[2] > p[2]) and p[1] < (b[1] - a[1]) * (p[2] - a[2]) / (b[2] - a[2]) + a[1] then
			odd = not odd
		end
	end
	return odd
end

local function laid(points: { Point }): { Flat }
	local flat: { Flat } = {}
	for _, q in points do
		table.insert(flat, { q[1], q[3] })
	end
	if areaOf(flat) < 0 then
		local turned: { Flat } = {}
		for k = #flat, 1, -1 do
			table.insert(turned, flat[k])
		end
		flat = turned
	end
	return flat
end

local function trianglesOf(flats: { { Flat } }): { { Flat } }
	local outers: { { Flat } }, holes: { { Flat } }, out: { { Flat } } = {}, {}, {}
	for _, whole in outline(flats) do
		for _, loop in apart(whole) do
			local area = areaOf(loop)
			if math.abs(area) > LEAST then
				table.insert(if area > 0 then outers else holes, plain(loop))
			end
		end
	end
	for _, outer in outers do
		local own: { { Flat } } = {}
		for _, hole in holes do
			if inside({ (hole[1][1] + hole[2][1]) / 2, (hole[1][2] + hole[2][2]) / 2 }, outer) then
				table.insert(own, hole)
			end
		end
		for _, triangle in cutUp(joined(outer, own)) do
			if math.abs(areaOf(triangle)) > LEAST then
				table.insert(out, triangle)
			end
		end
	end
	-- Should some of it be missing after all: every piece by itself.
	local whole, covered = 0, 0
	for _, flat in flats do
		whole += math.abs(areaOf(flat))
	end
	for _, triangle in out do
		covered += math.abs(areaOf(triangle))
	end
	if math.abs(whole - covered) > math.max(0.5, whole * 0.001) then
		out = {}
		for _, flat in flats do
			for k = 2, #flat - 1 do
				table.insert(out, { flat[1], flat[k], flat[k + 1] })
			end
		end
	end
	return out
end

-- A triangle is two wedges, or one if it has a square corner.
local function partsOf(triangles: { { Flat } }): number
	local count = 0
	for _, t in triangles do
		local square = false
		for n = 1, 3 do
			local p, a, b = t[n], t[n % 3 + 1], t[(n + 1) % 3 + 1]
			square = square or math.abs((a[1] - p[1]) * (b[1] - p[1]) + (a[2] - p[2]) * (b[2] - p[2])) < 0.01
		end
		count += if square then 1 else 2
	end
	return count
end

function Regions.Facets(pieces: { any }): { Facet }
	type Piece = {
		points: { Point },
		look: any,
		area: number,
		plane: { number },
		square: boolean,
		used: boolean,
		order: number,
	}
	local list: { Piece } = {}
	for _, piece in pieces do
		local points: { Point } = piece.points
		-- Its plane, y = a * x + b * z + c, from the way it faces.
		local nx, ny, nz, p = 0, 0, 0, points[#points]
		local mx, my, mz = 0, 0, 0
		for _, q in points do
			nx += (p[2] - q[2]) * (p[3] + q[3])
			ny += (p[3] - q[3]) * (p[1] + q[1])
			nz += (p[1] - q[1]) * (p[2] + q[2])
			mx, my, mz = mx + q[1] / #points, my + q[2] / #points, mz + q[3] / #points
			p = q
		end
		if ny > 0 then -- all the same way round
			local turned: { Point } = {}
			for n = #points, 1, -1 do
				table.insert(turned, points[n])
			end
			points = turned
		end
		-- Its box, and whether it fills it.
		local u0, u1, v0, v1 = math.huge, -math.huge, math.huge, -math.huge
		for _, q in points do
			u0, u1 = math.min(u0, q[1]), math.max(u1, q[1])
			v0, v1 = math.min(v0, q[3]), math.max(v1, q[3])
		end
		local square = math.abs((u1 - u0) * (v1 - v0) - math.abs(ny) / 2) < 1e-3
		local area = math.abs(ny) / 2
		if area < LEAST / 20 then
			continue
		end
		local a, b = -nx / ny, -nz / ny
		table.insert(list, {
			points = points,
			look = piece.look,
			area = area,
			plane = { a, b, my - a * mx - b * mz },
			square = if square then { u0, u1, v0, v1 } else nil,
			used = false,
			order = #list,
		})
	end
	-- Which pieces have a line in common.
	local function spot(q: Point): number
		return math.floor(q[1] * 100 + 0.5) * 10000000 + math.floor(q[3] * 100 + 0.5)
	end
	local at: { [number]: { Piece } } = {}
	for _, piece in list do
		for _, q in piece.points do
			local s = spot(q)
			at[s] = at[s] or {}
			table.insert(at[s], piece)
		end
	end
	-- The biggest first: their planes are the surest.
	local order = table.clone(list)
	table.sort(order, function(a, b)
		return a.area > b.area or a.area == b.area and a.order < b.order
	end)
	local facets: { Facet } = {}
	for _, first in order do
		if first.used then
			continue
		end
		first.used = true
		local plane, group = first.plane, { first }
		local n = 1
		while n <= #group do
			local piece = group[n]
			for k, p in piece.points do
				local q = piece.points[k % #piece.points + 1]
				local there = spot(q)
				for _, other in at[spot(p)] do
					if other.used or other.look ~= first.look then
						continue
					end
					local shares, on = false, true
					for _, v in other.points do
						shares = shares or spot(v) == there
						on = on and math.abs(plane[1] * v[1] + plane[2] * v[3] + plane[3] - v[2]) < NEAR
					end
					if shares and on then
						other.used = true
						table.insert(group, other)
					end
				end
			end
			n += 1
		end
		local function lift(x: number, z: number): Point
			return { x, plane[1] * x + plane[2] * z + plane[3], z }
		end
		local flats: { { Flat } } = {}
		for _, piece in group do
			table.insert(flats, laid(piece.points))
		end
		local rects: { { number } }, triangles = {}, trianglesOf(flats)
		if math.abs(plane[1]) < 1e-3 or math.abs(plane[2]) < 1e-3 then
			-- Or its square pieces joined, and the others by themselves: if that is fewer parts.
			local cells: { { number } }, loose: { { Flat } } = {}, {}
			for k, piece in group do
				if piece.square then
					table.insert(cells, piece.square)
				else
					table.insert(loose, flats[k])
				end
			end
			local joinedCells, rest = Regions.Rects(cells), trianglesOf(loose)
			if #joinedCells + partsOf(rest) <= partsOf(triangles) then
				rects, triangles = joinedCells, rest
			end
		end
		local facet: Facet = {
			look = first.look,
			rects = Lists.Map(rects, function(r)
				return { lift(r[1], r[3]), lift(r[2], r[3]), lift(r[2], r[4]), lift(r[1], r[4]) }
			end),
			triangles = Lists.Map(triangles, function(t)
				return Lists.Map(t, function(p)
					return lift(p[1], p[2])
				end)
			end),
		}
		table.insert(facets, facet)
	end
	return facets
end

return Regions
