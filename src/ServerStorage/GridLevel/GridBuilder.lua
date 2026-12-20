--!strict
--[[
	GridBuilder: builds a GridMap as plain parts, one piece per grid cell, so
	each can later be swapped for a modular asset of the same size. Pieces
	meet face to face and never overlap, so no two faces z-fight: walls are
	panels between posts, ceilings stop at the walls' faces.

	Per space, a Model named after it (tagged GridRoom; RoomMin / RoomMax its
	box from floor to ceiling, Kind, Round) holding:
	  - Floor:   one Tile x FloorThickness x Tile part per tile, top at y = 0
	  - Ceiling: one per tile at the space's height, short of any wall it
	             meets by half its thickness (a round room's container roofs
	             its tiles too, at its own height)
	  - Wall:    one panel per wall edge, WallThickness thick, centred on the
	             grid line, Tile - WallThickness long (between two posts),
	             from the floor to the ceiling's top
	  - Lintel:  the panel over a doorway, from the door's top up
	  - Post:    a WallThickness-square pillar on every grid point a wall
	             reaches, in that wall's colour
	  - DoorwayMarker: one invisible part per doorway (tagged Doorway; From, To),
	             the size of the opening, LookVector through it
	Walls between two spaces are built once, by the owner GridMap picks.

	GridBuilder.Build(parent, map, settings) -> { [name]: Model }, parts
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tags = require(ReplicatedStorage.Source.Tags)
local GridMap = require(ReplicatedStorage.Source.Shared.GridLevel.GridMap)

-- With fallbacks: Studio's command bar keeps an older Tags loaded (as Kit does).
local GRID_ROOM_TAG: string = (Tags :: any).GridRoom or "GridRoom"
local DOORWAY_TAG: string = (Tags :: any).Doorway or "Doorway"

export type Settings = {
	Tile: number,
	WallThickness: number,
	FloorThickness: number,
	CeilingThickness: number,
	FloorColor: Color3,
	CeilingColor: Color3,
	CorridorColor: Color3,
	[string]: any,
}

local GridBuilder = {}

local MATERIAL = Enum.Material.SmoothPlastic

local function box(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = MATERIAL
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function wallColor(map: GridMap.Map, owner: string, settings: Settings): Color3
	local space = map.spaces[owner]
	if space.kind == "Corridor" then
		return settings.CorridorColor
	end
	return space.color or settings.CorridorColor
end

-- A wall panel on an edge, from y0 to y1 (studs): between the posts at its ends.
local function edgePiece(
	parent: Instance,
	name: string,
	e: GridMap.Edge,
	y0: number,
	y1: number,
	color: Color3,
	settings: Settings
): Part?
	if y1 <= y0 then
		return nil
	end
	local T, W = settings.Tile, settings.WallThickness
	local y = (y0 + y1) / 2
	if e.axis == "x" then
		return box(parent, name, Vector3.new(T - W, y1 - y0, W), CFrame.new((e.i + 0.5) * T, y, e.j * T), color)
	end
	return box(parent, name, Vector3.new(W, y1 - y0, T - W), CFrame.new(e.i * T, y, (e.j + 0.5) * T), color)
end

local function marker(parent: Instance, o: GridMap.Opening, settings: Settings): Part
	local T = settings.Tile
	local mid = (o.s0 + o.s1) / 2 * T
	local width = (o.s1 - o.s0) * T
	local center = if o.axis == "x"
		then Vector3.new(mid, o.height / 2, o.line * T)
		else Vector3.new(o.line * T, o.height / 2, mid)
	-- Size.X = the opening's width; LookVector = through it.
	local rotation = if o.axis == "x" then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0)
	local p = box(
		parent,
		"DoorwayMarker",
		Vector3.new(width, o.height, settings.WallThickness),
		CFrame.new(center) * rotation,
		Color3.new(1, 0, 1)
	)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p:SetAttribute("From", o.a)
	p:SetAttribute("To", o.b)
	CollectionService:AddTag(p, DOORWAY_TAG)
	return p
end

function GridBuilder.Build(parent: Instance, map: GridMap.Map, settings: Settings): ({ [string]: Model }, number)
	local T = settings.Tile
	local ceilingTop = settings.CeilingThickness
	local models: { [string]: Model } = {}
	local parts = 0
	for _, name in map.order do
		local space = map.spaces[name]
		local model = Instance.new("Model")
		model.Name = name
		model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
		model:SetAttribute("Kind", space.kind)
		model:SetAttribute("Round", space.circle ~= nil)
		model:SetAttribute("RoomMin", Vector3.new(space.x0 * T, 0, space.z0 * T))
		model:SetAttribute("RoomMax", Vector3.new(space.x1 * T, space.height, space.z1 * T))
		CollectionService:AddTag(model, GRID_ROOM_TAG)
		models[name] = model
	end

	-- Where a wall or lintel stands, its top: ceilings below it stop at its face.
	local W = settings.WallThickness
	local pieceTop: { [string]: number } = {}
	for _, e in map.edges do
		local top = e.height + ceilingTop
		if e.opening == nil or e.opening.height < top then
			pieceTop[string.format("%s:%d:%d", e.axis, e.i, e.j)] = top
		end
	end
	local function inset(axis: string, i: number, j: number, y: number): number
		local top = pieceTop[string.format("%s:%d:%d", axis, i, j)]
		return if top and top > y then W / 2 else 0
	end
	-- Posts reaching up into a ceiling layer at y (a corner it must go round).
	local postSpan: { [string]: { number } } = {}
	for _, post in map.posts do
		postSpan[post.i .. ":" .. post.j] = { post.bottom, post.height + ceilingTop }
	end
	local function postAt(i: number, j: number, y: number): boolean
		local span = postSpan[i .. ":" .. j]
		return span ~= nil and span[1] < y + ceilingTop and span[2] > y
	end
	local function slab(model: Model, x0: number, x1: number, z0: number, z1: number, y: number)
		if x1 > x0 and z1 > z0 then
			box(
				model,
				"Ceiling",
				Vector3.new(x1 - x0, ceilingTop, z1 - z0),
				CFrame.new((x0 + x1) / 2, y + ceilingTop / 2, (z0 + z1) / 2),
				settings.CeilingColor
			)
			parts += 1
		end
	end
	-- One tile's ceiling: short of the walls on its sides, and round a post on
	-- a corner neither side keeps it from (inside a stepped circle's steps):
	-- then it's split into bands so it never overlaps the post.
	local function ceiling(model: Model, i: number, j: number, y: number)
		local north, south = inset("x", i, j, y), inset("x", i, j + 1, y)
		local west, east = inset("z", i, j, y), inset("z", i + 1, j, y)
		local x0, x1 = i * T + west, (i + 1) * T - east
		local z0, z1 = j * T + north, (j + 1) * T - south
		local a = W / 2
		local nw = north == 0 and west == 0 and postAt(i, j, y)
		local ne = north == 0 and east == 0 and postAt(i + 1, j, y)
		local sw = south == 0 and west == 0 and postAt(i, j + 1, y)
		local se = south == 0 and east == 0 and postAt(i + 1, j + 1, y)
		if not (nw or ne or sw or se) then
			slab(model, x0, x1, z0, z1, y)
			return
		end
		local top, bottom = if nw or ne then z0 + a else z0, if sw or se then z1 - a else z1
		if top > z0 then
			slab(model, x0 + (if nw then a else 0), x1 - (if ne then a else 0), z0, top, y)
		end
		slab(model, x0, x1, top, bottom, y)
		if bottom < z1 then
			slab(model, x0 + (if sw then a else 0), x1 - (if se then a else 0), bottom, z1, y)
		end
	end

	-- Floors and ceilings, one per tile.
	local floorSize = Vector3.new(T, settings.FloorThickness, T)
	for i, column in map.tiles do
		for j, name in column do
			local space = map.spaces[name]
			local x, z = (i + 0.5) * T, (j + 0.5) * T
			box(models[name], "Floor", floorSize, CFrame.new(x, -settings.FloorThickness / 2, z), settings.FloorColor)
			ceiling(models[name], i, j, space.height)
			parts += 1
			local container = space.inside and map.spaces[space.inside]
			if container then
				ceiling(models[container.name], i, j, container.height)
			end
		end
	end

	-- Walls and lintels, one per edge.
	for _, e in map.edges do
		local top = e.height + ceilingTop
		local color = wallColor(map, e.owner, settings)
		local opening = e.opening
		local piece = if opening
			then edgePiece(models[e.owner], "Lintel", e, opening.height, top, color, settings)
			else edgePiece(models[e.owner], "Wall", e, 0, top, color, settings)
		if piece then
			parts += 1
		end
	end

	-- Posts on every grid point a wall reaches.
	for _, post in map.posts do
		local top = post.height + ceilingTop
		if top > post.bottom then
			box(
				models[post.owner],
				"Post",
				Vector3.new(W, top - post.bottom, W),
				CFrame.new(post.i * T, (post.bottom + top) / 2, post.j * T),
				wallColor(map, post.owner, settings)
			)
			parts += 1
		end
	end

	for _, o in map.openings do
		marker(models[o.a], o, settings)
	end

	for _, name in map.order do
		models[name].Parent = parent
	end
	return models, parts
end

return GridBuilder
