--!strict
--[[
	Windows: tall sash windows, on the grid. In rooms' outside walls, 2 tiles wide
	with 2 or more between them and 1 at each end of the wall and beside doors,
	where nothing else of the museum is near outside (Sizes.Window.view).

	  Windows.Of(L) -> { { room, x, z (its middle), u (along the wall), n (into the
	                   room), low, high } }, for a layout with .walls
	  Marks what they cut: .hole { low, high, from, to } on edges (studs along
	  them) and posts, .holes on angled walls.
]]

local Lists = require(script.Parent.Lists)
local Sizes = require(script.Parent.Sizes)

local key = Lists.Key

local WINDOW = Sizes.Window
local HALF = WINDOW.width / 2
-- Rooms better off closed, or all glass already.
local NONE = {
	Elevator = true,
	HallOfLegends = true,
	Greenhouse = true,
	Planetarium = true,
	Theater = true,
	StorageVault = true,
	BoilerRoom = true,
	SecurityRoom = true,
	Restrooms = true,
	Archives = true,
	Hatchery = true,
}

-- The first tile of each window along a wall of this many: evenly, the same from both ends.
local function along(count: number): { number }
	local many = count // 4
	if many > 1 and many % 2 == 1 and count % 2 == 1 then
		many -= 1 -- no middle to put one on
	end
	local start, found = (count - (many * 4 - 2)) // 2, {}
	for k = 0, many - 1 do
		table.insert(found, if k < many / 2 then start + k * 4 else count - 2 - start - (many - 1 - k) * 4)
	end
	return found
end

local Windows = {}

function Windows.Of(L: any): { any }
	local T, walls, windows = L.tile, L.walls, {}
	local spaces = {}
	for _, s in L.spaces do
		spaces[s.name] = s
	end
	local function suits(name: string): boolean
		return spaces[name].kind == "Room" and not NONE[name]
	end
	local function add(room: string, floor: number, x: number, z: number, u: { number }, n: { number }): any
		local ceiling, low = spaces[room].top, floor + WINDOW.sill
		local high = math.min(floor + (if ceiling - floor >= 32 then WINDOW.tall else WINDOW.top), ceiling - 4)
		if high - low < WINDOW.least then
			return nil
		end
		for side = -HALF, HALF, HALF do
			for d = 2, WINDOW.view - 1, 2 do -- a hair further, as one on a tile's edge would hang on the last digit
				if
					walls.owner[key(
						math.floor((x + u[1] * side - n[1] * d) / T + 1e-6),
						math.floor((z + u[2] * side - n[2] * d) / T + 1e-6)
					)]
				then
					return nil
				end
			end
		end
		table.insert(windows, { room = room, x = x, z = z, u = u, n = n, low = low, high = high })
		return { low = low, high = high }
	end

	-- Straight walls: stretches of edges in a row, ended by doors and corners.
	local rows, rowOf = {}, {}
	for _, e in walls.edges do
		local room, floor = e.p or e.q, e.floors[if e.p then 1 else 2]
		if e.p and e.q or e.door or floor == false or not suits(room) then
			continue
		end
		local x = e.axis == "x"
		local line = if x then e.j else e.i
		local name = `{room},{e.axis},{line},{e.p ~= nil},{floor}`
		local row = rowOf[name]
		if not row then
			row = { room = room, floor = floor, x = x, line = line, side = if e.p then -1 else 1, at = {}, order = {} }
			rowOf[name] = row
			table.insert(rows, row)
		end
		row.at[if x then e.i else e.j] = e
		table.insert(row.order, if x then e.i else e.j)
	end
	for _, row in rows do
		local x, line, at = row.x, row.line, row.at
		for _, from in row.order do
			if at[from - 1] then
				continue
			end
			local count = 1
			while at[from + count] do
				count += 1
			end
			for _, k in along(count) do
				local mid = from + k + 1
				local hole = add(
					row.room,
					row.floor,
					(if x then mid else line) * T,
					(if x then line else mid) * T,
					if x then { 1, 0 } else { 0, 1 },
					if x then { 0, row.side } else { row.side, 0 }
				)
				if hole then
					at[mid - 1].hole = { low = hole.low, high = hole.high, from = T - HALF, to = T }
					at[mid].hole = { low = hole.low, high = hole.high, from = 0, to = HALF }
					walls.postAt[if x then key(mid, line) else key(line, mid)].hole = hole
				end
			end
		end
	end
	-- Angled ones, on the cells paintings use.
	for _, slant in walls.slants do
		local a, b = slant.a, slant.b
		local room, side, floor =
			slant.left or slant.right, if slant.left then 1 else -1, slant.floors[if slant.left then 1 else 2]
		if slant.left and slant.right or floor == false or not suits(room) then
			continue
		end
		local dx, dz = b[1] - a[1], b[2] - a[2]
		local long = math.sqrt(dx * dx + dz * dz) * T
		local u = { dx * T / long, dz * T / long }
		local count = (long - 1) // T
		local start = (long - count * T) / 2
		slant.holes = {}
		for _, k in along(count) do
			local mid = start + (k + 1) * T
			local hole =
				add(room, floor, a[1] * T + u[1] * mid, a[2] * T + u[2] * mid, u, { u[2] * side, -u[1] * side })
			if hole then
				table.insert(slant.holes, { low = hole.low, high = hole.high, from = mid - HALF, to = mid + HALF })
			end
		end
	end
	return windows
end

return Windows
