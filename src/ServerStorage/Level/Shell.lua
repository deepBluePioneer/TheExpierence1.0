--!strict
--[[
	Shell: builds every room of the Chapter 1 plan (MuseumPlan.ROOMS) from the
	cell map (Cells), with the Kit's pieces only.

	  - Walls: every wall cell is built once, by the room that owns it (the
	    tallest of the rooms it belongs to; on a tie, the first by name). A
	    room's wall cells merge into as few parts as fit (Kit.Rects). Walls
	    stand from the floor to the owner's ceiling top (height + one cell), so
	    the ceiling sits between them face to face.
	  - Openings: each door's cells get a sill (raised doors), a lintel up to
	    the wall's top and a DoorwayMarker (tagged Doorway).
	  - Ceilings: one slab over each room's floor, between its walls.
	  - Floors: the Baseplate, unless the room asks for a slab.

	Each room is a Model named after it with RoomMin / RoomMax (its box, floor
	to ceiling), parts named Wall / Sill / Lintel / Ceiling / Floor, as the
	passes after it (Portals, Windows, Lighting, Materials, Art, Audio ...)
	expect.

	Shell.Build(parent, map, hooks) -> { [name]: Model }
	hooks.lights(model, x0, x1, z0, z1, y): ceiling lamps for a room (LevelBuilder's addLights).
]]

local Grid = require(script.Parent.Grid)
local Cells = require(script.Parent.Cells)
local Kit = require(script.Parent.Kit)

local STEP = Grid.STEP
local H = 22 -- default room height (LevelBuilder H)

export type Hooks = {
	lights: ((model: Model, x0: number, x1: number, z0: number, z1: number, y: number) -> ())?,
}

local Shell = {}

local function topOf(room: Cells.Room): number
	return (room.y or 0) + (room.height or H)
end

-- Who builds a wall cell: the tallest room it belongs to (first by name on a tie).
local function ownerOf(map: Cells.Map, cell: Cells.Cell): string?
	local best, bestTop = nil, -math.huge
	for name in cell.walls or {} do
		local top = topOf(map.rooms[name])
		if top > bestTop or (top == bestTop and best and name < best) then
			best, bestTop = name, top
		end
	end
	return best
end

function Shell.Build(parent: Instance, map: Cells.Map, hooks: Hooks?): { [string]: Model }
	local models: { [string]: Model } = {}
	for name, room in map.rooms do
		local model = Instance.new("Model")
		model.Name = name
		local y0 = room.y or 0
		model:SetAttribute("RoomMin", Vector3.new(room.x0, y0, room.z0))
		model:SetAttribute("RoomMax", Vector3.new(room.x1, topOf(room), room.z1))
		models[name] = model
	end

	-- Wall cells by owner and top: { [owner]: { [top]: set } }.
	local byOwner: { [string]: { [number]: { [number]: { [number]: boolean } } } } = {}
	for i, column in map.cells do
		for j, cell in column do
			if cell.walls == nil or cell.opening ~= nil then
				continue
			end
			local owner = ownerOf(map, cell) :: string
			local top = topOf(map.rooms[owner]) + STEP
			local tops = byOwner[owner] or {}
			byOwner[owner] = tops
			local set = tops[top] or {}
			tops[top] = set
			set[i] = set[i] or {}
			set[i][j] = true
		end
	end
	for owner, tops in byOwner do
		local room = map.rooms[owner]
		local y0 = room.y or 0
		for top, set in tops do
			for _, r in Kit.Rects(set) do
				Kit.Cells(models[owner], "Wall", r[1], r[2], r[3], r[4], y0, top, room.color)
			end
		end
	end

	-- Openings: built by the room that declared the door, up to its cells' wall top.
	for _, opening in map.openings do
		local room = map.rooms[opening.room]
		local top = 0
		for a = opening.a0, opening.a1 do
			local i, j = if opening.alongX then a else opening.line, if opening.alongX then opening.line else a
			local cell = Cells.Get(map, i, j)
			local owner = cell and ownerOf(map, cell)
			top = math.max(top, if owner then topOf(map.rooms[owner]) + STEP else topOf(room) + STEP)
		end
		Kit.Opening(models[opening.room], opening :: any, room.y or 0, top, room.color)
	end

	-- Ceilings, floors and lamps.
	for name, room in map.rooms do
		local model = models[name]
		local y0, y1 = room.y or 0, topOf(room)
		Kit.Box(
			model,
			"Ceiling",
			Vector3.new(room.x0, y1, room.z0),
			Vector3.new(room.x1, y1 + STEP, room.z1),
			Kit.TRIM_COLOR
		)
		if room.slab then
			Kit.Box(
				model,
				"Floor",
				Vector3.new(room.x0, y0 - STEP, room.z0),
				Vector3.new(room.x1, y0, room.z1),
				Color3.fromRGB(58, 56, 54)
			)
		end
		if hooks and hooks.lights then
			hooks.lights(model, room.x0, room.x1, room.z0, room.z1, y1)
		end
		model.Parent = parent
	end
	return models
end

return Shell
