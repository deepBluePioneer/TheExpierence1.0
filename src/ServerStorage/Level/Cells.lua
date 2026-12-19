--!strict
--[[
	Cells: the Chapter 1 floor plan as a map of 2 x 2 stud cells (Grid.STEP),
	and the checks that keep it whole.

	Every Plan.ROOMS box paints its cells with its name. Its walls are the
	one-cell ring round the box (the plan's convention: walls stand outside the
	room), except on its `open` sides; the N and S walls run across the corners
	when the side next to them is closed, as LevelBuilder's room() did. A wall
	cell may belong to two rooms (a wall they share): it is built once.
	`fills` add wall cells of their own. Doors turn a span of a wall's cells
	into an opening.

	Shell builds from this map, so the walls cover every cell edge between a
	room and anything else exactly once: no gaps, no doubled walls.

	Cells.Build(plan) -> (map, problems). `problems` lists everything that
	breaks the rules (empty = the plan is sound):
	  - a number off the grid
	  - two rooms painting the same floor cell
	  - a room's wall standing in another room's floor
	  - a door whose far side is half blocked, or blocked by a wall
	  - an open side that opens onto nothing (a gap to outside)
]]

local Grid = require(script.Parent.Grid)

local STEP = Grid.STEP

export type Door = { side: string, at: number, width: number?, bottom: number?, height: number? }
export type Room = {
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	y: number?,
	height: number?,
	doors: { Door }?,
	open: { string }?,
	fills: { { x0: number, x1: number, z0: number, z1: number } }?,
	[string]: any,
}

-- One door, as Shell builds it: its span of cells in one wall line.
export type Opening = {
	room: string,
	side: string,
	alongX: boolean, -- the wall runs along X (an N or S wall)
	line: number, -- the wall's cell index across it (j for N/S, i for E/W)
	a0: number, -- first cell along the wall
	a1: number, -- last cell along the wall
	width: number,
	bottom: number,
	height: number,
	center: Vector3, -- the opening's middle (world, at half its height)
}

export type Cell = {
	floor: string?, -- the room whose floor this is
	walls: { [string]: boolean }?, -- the rooms whose wall this is
	opening: Opening?, -- the door through it (a wall cell)
	fill: boolean?, -- a plan fill (wall stub)
}

export type Map = {
	cells: { [number]: { [number]: Cell } }, -- cells[i][j]
	rooms: { [string]: Room },
	openings: { Opening },
}

local WIDE = 14 -- default opening width (LevelBuilder WIDE)
local DOOR_H = 14 -- default opening height (LevelBuilder DOOR_H)
local H = 22 -- default room height (LevelBuilder H)

local Cells = {}

local function cellAt(map: Map, i: number, j: number): Cell
	local column = map.cells[i]
	if column == nil then
		column = {}
		map.cells[i] = column
	end
	local cell = column[j]
	if cell == nil then
		cell = {}
		column[j] = cell
	end
	return cell
end

function Cells.Get(map: Map, i: number, j: number): Cell?
	local column = map.cells[i]
	return if column then column[j] else nil
end

-- The cells of one wall side: { i, j } in order along it, and which way is out.
local function sideCells(room: Room, side: string, open: { [string]: boolean }): ({ { number } }, number, number)
	local i0, i1 = room.x0 // STEP, room.x1 // STEP - 1
	local j0, j1 = room.z0 // STEP, room.z1 // STEP - 1
	local list = {}
	if side == "N" or side == "S" then
		local j = if side == "N" then j0 - 1 else j1 + 1
		local from = if open.W then i0 else i0 - 1
		local to = if open.E then i1 else i1 + 1
		for i = from, to do
			table.insert(list, { i, j })
		end
		return list, 0, if side == "N" then -1 else 1
	end
	local i = if side == "W" then i0 - 1 else i1 + 1
	for j = j0, j1 do
		table.insert(list, { i, j })
	end
	return list, if side == "W" then -1 else 1, 0
end

function Cells.Build(rooms: { Room }): (Map, { string })
	local map: Map = { cells = {}, rooms = {}, openings = {} }
	local problems: { string } = {}
	local function problem(text: string)
		table.insert(problems, text)
	end

	-- 1. Every number on the grid.
	for _, room in rooms do
		map.rooms[room.name] = room
		for _, key in { "x0", "x1", "z0", "z1" } do
			if not Grid.onGrid(room[key]) then
				problem(string.format("%s: %s = %s is off the %d-stud grid", room.name, key, tostring(room[key]), STEP))
			end
		end
		if room.x1 <= room.x0 or room.z1 <= room.z0 then
			problem(room.name .. ": empty box")
		end
		for _, door in room.doors or {} do
			local width = door.width or WIDE
			if not Grid.onGrid(door.at - width / 2) or not Grid.onGrid(door.at + width / 2) then
				problem(
					string.format(
						"%s: %s door at %s (width %s) has edges off the grid",
						room.name,
						door.side,
						tostring(door.at),
						tostring(width)
					)
				)
			end
		end
		for _, fill in room.fills or {} do
			for _, key in { "x0", "x1", "z0", "z1" } do
				if not Grid.onGrid((fill :: any)[key]) then
					problem(string.format("%s: fill %s off the grid", room.name, key))
				end
			end
		end
	end
	if #problems > 0 then
		return map, problems -- the rest assumes whole cells
	end

	-- 2. Floors.
	for _, room in rooms do
		for i = room.x0 // STEP, room.x1 // STEP - 1 do
			for j = room.z0 // STEP, room.z1 // STEP - 1 do
				local cell = cellAt(map, i, j)
				if cell.floor and cell.floor ~= room.name then
					problem(string.format("%s and %s overlap at (%d, %d)", cell.floor, room.name, i * STEP, j * STEP))
				end
				cell.floor = cell.floor or room.name
			end
		end
	end

	-- 3. Walls (and fills).
	for _, room in rooms do
		local open: { [string]: boolean } = {}
		for _, side in room.open or {} do
			open[side] = true
		end
		for _, side in { "N", "S", "W", "E" } do
			if open[side] then
				continue
			end
			for _, ij in (sideCells(room, side, open)) do
				local cell = cellAt(map, ij[1], ij[2])
				if cell.floor then
					problem(
						string.format(
							"%s's %s wall stands in %s's floor at (%d, %d)",
							room.name,
							side,
							cell.floor,
							ij[1] * STEP,
							ij[2] * STEP
						)
					)
				end
				cell.walls = cell.walls or {};
				(cell.walls :: any)[room.name] = true
			end
		end
		for _, fill in room.fills or {} do
			for i = fill.x0 // STEP, fill.x1 // STEP - 1 do
				for j = fill.z0 // STEP, fill.z1 // STEP - 1 do
					local cell = cellAt(map, i, j)
					if cell.floor then
						problem(
							string.format(
								"%s's fill stands in %s's floor at (%d, %d)",
								room.name,
								cell.floor,
								i * STEP,
								j * STEP
							)
						)
					end
					cell.walls = cell.walls or {};
					(cell.walls :: any)[room.name] = true
					cell.fill = true
				end
			end
		end
	end

	-- 4. Doors: a span of one wall's cells, open onto a floor beyond.
	for _, room in rooms do
		local open: { [string]: boolean } = {}
		for _, side in room.open or {} do
			open[side] = true
		end
		for _, door in room.doors or {} do
			local width = door.width or WIDE
			local alongX = door.side == "N" or door.side == "S"
			local line, di, dj
			if door.side == "N" then
				line, di, dj = room.z0 // STEP - 1, 0, -1
			elseif door.side == "S" then
				line, di, dj = room.z1 // STEP, 0, 1
			elseif door.side == "W" then
				line, di, dj = room.x0 // STEP - 1, -1, 0
			else
				line, di, dj = room.x1 // STEP, 1, 0
			end
			local a0 = (door.at - width / 2) // STEP
			local a1 = (door.at + width / 2) // STEP - 1
			local lo, hi = if alongX then room.x0 else room.z0, if alongX then room.x1 else room.z1
			if door.at - width / 2 < lo or door.at + width / 2 > hi then
				problem(
					string.format(
						"%s: %s door at %s runs past the room's side",
						room.name,
						door.side,
						tostring(door.at)
					)
				)
			end
			local bottom = door.bottom or 0
			local height = door.height or DOOR_H
			local mid = (line + 0.5) * STEP
			local y = (room.y or 0) + bottom + height / 2
			local opening: Opening = {
				room = room.name,
				side = door.side,
				alongX = alongX,
				line = line,
				a0 = a0,
				a1 = a1,
				width = width,
				bottom = bottom,
				height = height,
				center = if alongX then Vector3.new(door.at, y, mid) else Vector3.new(mid, y, door.at),
			}
			-- Beyond the wall: all floor (a room or an open corridor end), all
			-- nothing (outside: the lift), never a mix and never a wall.
			local floors, walls, empty = {}, 0, 0
			for a = a0, a1 do
				local i, j = if alongX then a else line, if alongX then line else a
				local cell = cellAt(map, i, j)
				if cell.opening and cell.opening ~= opening then
					-- Both rooms opened the same span: one opening, built once.
					opening = cell.opening
				end
				cell.opening = opening
				local beyond = Cells.Get(map, i + di, j + dj)
				if beyond and beyond.floor then
					floors[beyond.floor] = true
				elseif beyond and beyond.walls and not beyond.opening then
					walls += 1
				else
					empty += 1
				end
			end
			local count = 0
			for _ in floors do
				count += 1
			end
			if walls > 0 and count > 0 then
				problem(
					string.format(
						"%s: %s door at %s is half blocked by a wall",
						room.name,
						door.side,
						tostring(door.at)
					)
				)
			elseif count > 0 and empty > 0 then
				problem(
					string.format("%s: %s door at %s opens half onto nothing", room.name, door.side, tostring(door.at))
				)
			end
			if not table.find(map.openings, opening) then
				table.insert(map.openings, opening)
			end
		end
	end

	-- 5. Open sides must open onto a floor or a doorway, the whole way along
	-- (after every room's doors: a corridor's open end faces the room's door).
	for _, room in rooms do
		local open: { [string]: boolean } = {}
		for _, side in room.open or {} do
			open[side] = true
		end
		for side in open do
			local i0, i1 = room.x0 // STEP, room.x1 // STEP - 1
			local j0, j1 = room.z0 // STEP, room.z1 // STEP - 1
			local cells = {}
			if side == "N" or side == "S" then
				local j = if side == "N" then j0 - 1 else j1 + 1
				for i = i0, i1 do
					table.insert(cells, { i, j })
				end
			else
				local i = if side == "W" then i0 - 1 else i1 + 1
				for j = j0, j1 do
					table.insert(cells, { i, j })
				end
			end
			local bad = 0
			for _, ij in cells do
				local cell = Cells.Get(map, ij[1], ij[2])
				-- A neighbour's wall closing part of the end is fine; open air is a gap.
				if not (cell and (cell.floor or cell.opening or cell.walls)) then
					bad += 1
				end
			end
			if bad > 0 then
				problem(
					string.format(
						"%s: open %s side opens onto nothing (a gap) for %d studs",
						room.name,
						side,
						bad * STEP
					)
				)
			end
		end
	end

	return map, problems
end

-- The plan's rooms checked; errors with every problem when there are any.
function Cells.Validate(rooms: { Room }): Map
	local map, problems = Cells.Build(rooms)
	if #problems > 0 then
		error("[Cells] the floor plan breaks the grid rules:\n  " .. table.concat(problems, "\n  "), 2)
	end
	return map
end

-- The top of the wall in a cell: the tallest of the rooms it belongs to.
function Cells.WallTop(map: Map, cell: Cell): number
	local top = 0
	for name in cell.walls or {} do
		local room = map.rooms[name]
		top = math.max(top, (room.y or 0) + (room.height or H))
	end
	return top
end

return Cells
