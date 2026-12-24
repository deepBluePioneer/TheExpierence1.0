--!strict
--!native
--[[
	Glass: a label for each window and each stretch of roof glass, so that rain
	and lightning can go on it.

	  Glass.Of(L) -> { { name, type (from Glass.Kinds), tag, kind, room, at (its
	                 middle), out (the way it faces, 1 long), area, size, panes } },
	                 for a layout with .windows and .roofs
	    size: { across, up } of upright glass, { x, z } of a roof's. panes: each
	    one's corners, { { x, y, z } }.
	  Marks the windows, pieces and sides it is made of with .label.
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Sizes = require(script.Parent.Sizes)

type Vec = { number } -- x, y, z
type Part = { from: any, points: { Vec }, out: Vec? }

local Glass = {}

-- kind: "Window", rain falls past it; "Roof", on it.
Glass.Kinds = {
	WindowGlass = { tag = "StormWindow" :: any, kind = "Window", upright = true },
	RoofGlass = { tag = "StormWindow" :: any, kind = "Roof", upright = false },
	RoofSideGlass = { tag = "StormWindow" :: any, kind = "Window", upright = true },
	IndoorGlass = { tag = false :: any, kind = "Roof", upright = false }, -- under another roof: no rain
}

local function lengthOf(v: Vec): number
	return math.sqrt(v[1] * v[1] + v[2] * v[2] + v[3] * v[3])
end

local function spot(x: number, z: number): number
	return Lists.Round(x * 1000) * 10000000 + Lists.Round(z * 1000)
end

-- Those that share a corner line, together. keys: the names of an item's lines.
local function joined(list: { any }, keys: (item: any) -> { string }): { { any } }
	local at: { [string]: { any } }, groups, seen, names = {}, {}, {}, {}
	for _, item in list do
		names[item] = keys(item)
		for _, key in names[item] do
			at[key] = at[key] or {}
			table.insert(at[key], item)
		end
	end
	for n, start in list do
		if n % 64 == 0 then
			Pace.Rest()
		end
		if seen[start] then
			continue
		end
		local group, k = { start }, 1
		seen[start] = true
		while k <= #group do
			for _, key in names[group[k]] do
				for _, by in at[key] do
					if not seen[by] then
						seen[by] = true
						table.insert(group, by)
					end
				end
			end
			k += 1
		end
		table.insert(groups, group)
	end
	return groups
end

function Glass.Of(L: any): { any }
	local all, counts = {}, {}
	local function add(kind: string, room: string, parts: { Part })
		local area, middle, out, corners = 0, { 0, 0, 0 }, { 0, 0, 0 }, {}
		local mids: { Vec } = {}
		for _, part in parts do
			local points = part.points
			local n, mid = { 0, 0, 0 }, { 0, 0, 0 } -- n: twice its area, square to it
			local a = points[1]
			for k = 3, #points do
				local p, q = points[k - 1], points[k]
				local ux, uy, uz = p[1] - a[1], p[2] - a[2], p[3] - a[3]
				local vx, vy, vz = q[1] - a[1], q[2] - a[2], q[3] - a[3]
				n[1] += uy * vz - uz * vy
				n[2] += uz * vx - ux * vz
				n[3] += ux * vy - uy * vx
			end
			local size = lengthOf(n) / 2
			for _, p in points do
				table.insert(corners, p)
				for c = 1, 3 do
					mid[c] += p[c] / #points
				end
			end
			area += size
			for c = 1, 3 do
				local facing = if part.out then part.out[c] else n[c] * math.sign(n[2]) / (2 * size) -- up, unless it is told
				middle[c] += mid[c] * size
				out[c] += facing * size
			end
			table.insert(mids, mid)
		end
		-- On the glass, whatever its shape.
		local at, nearest = mids[1], math.huge
		for _, mid in mids do
			local far = lengthOf({ mid[1] - middle[1] / area, mid[2] - middle[2] / area, mid[3] - middle[3] / area })
			if far < nearest - 1e-6 then
				at, nearest = mid, far
			end
		end
		local long = lengthOf(out)
		long = if long == 0 then 1 else long
		local span = {}
		for c = 1, 3 do
			local low, high = math.huge, -math.huge
			for _, p in corners do
				low, high = math.min(low, p[c]), math.max(high, p[c])
			end
			span[c] = high - low
		end
		local name, what = `{room}_{kind}`, Glass.Kinds[kind]
		counts[name] = (counts[name] or 0) + 1
		local label = {
			name = `{name}_{counts[name]}`,
			type = kind,
			tag = what.tag,
			kind = what.kind,
			room = room,
			at = at,
			out = { out[1] / long, out[2] / long, out[3] / long },
			area = area,
			size = if what.upright
				then { math.sqrt(span[1] * span[1] + span[3] * span[3]), span[2] }
				else { span[1], span[3] },
			panes = Lists.Map(parts, function(part)
				return part.points
			end),
		}
		for _, part in parts do
			part.from.label = label
		end
		table.insert(all, label)
	end

	for _, w in L.windows do
		local x, z, u, n = w.x, w.z, w.u, w.n
		local function corner(side: number, y: number): Vec
			return { x + u[1] * side * Sizes.Window.width / 2, y, z + u[2] * side * Sizes.Window.width / 2 }
		end
		add("WindowGlass", w.room, {
			{
				from = w,
				points = { corner(-1, w.low), corner(1, w.low), corner(1, w.high), corner(-1, w.high) },
				out = { -n[1], 0, -n[2] },
			},
		})
	end
	for _, roof in L.roofs do
		local indoor = roof.space.inside
		local function glass(list: { any }): { any }
			return Lists.Filter(list, function(v)
				return v.glass
			end)
		end
		local function lines(piece: any): { string }
			return Lists.Map(piece.points, function(p, k)
				local q = piece.points[k % #piece.points + 1]
				local a, b = spot(p[1], p[3]), spot(q[1], q[3])
				return if a < b then `{a} {b}` else `{b} {a}`
			end)
		end
		for _, group in joined(glass(roof.pieces), lines) do
			add(
				if indoor then "IndoorGlass" else "RoofGlass",
				roof.space.name,
				Lists.Map(group, function(p): Part
					return { from = p, points = p.points }
				end)
			)
		end
		-- Upright: only those that face one of the same eight ways.
		local function posts(s: any): { string }
			local way = Lists.Round(math.atan2(s.out[2], s.out[1]) / math.pi * 4 + 8) % 8
			return { `{spot(s.a[1], s.a[2])} {way}`, `{spot(s.b[1], s.b[2])} {way}` }
		end
		for _, group in joined(glass(roof.sides), posts) do
			add(
				if indoor then "IndoorGlass" else "RoofSideGlass",
				roof.space.name,
				Lists.Map(group, function(s): Part
					return {
						from = s,
						out = { s.out[1], 0, s.out[2] },
						points = {
							{ s.a[1], s.low[1], s.a[2] },
							{ s.b[1], s.low[2], s.b[2] },
							{ s.b[1], s.high[2], s.b[2] },
							{ s.a[1], s.high[1], s.a[2] },
						},
					}
				end)
			)
		end
	end
	return all
end

return Glass
