--!strict
--[[
	GridBuilder: builds a GridMap as plain parts, one piece per grid cell, so
	each can later be swapped for a modular asset of the same size.

	Per space, a Model named after it (tagged GridRoom; RoomMin / RoomMax its
	box from floor to ceiling, Kind, Round) holding:
	  - Floor:   one Tile x FloorThickness x Tile part per tile, top at y = 0
	  - Ceiling: one per tile at the space's height (a round room's container
	             roofs its tiles too, at its own height)
	  - Wall:    one Tile-long part per wall edge, WallThickness thick, centred on
	             the grid line, from the floor to the ceiling's top
	  - Lintel:  the wall over a doorway, from the door's top up
	  - Post:    a WallThickness-square pillar where walls meet
	  - DoorwayMarker: one invisible part per doorway (tagged Doorway; From, To),
	             the size of the opening, LookVector through it
	Walls between two spaces are built once, by the owner GridMap picks.

	GridBuilder.Build(parent, map, settings) -> { [name]: Model }, parts
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Tags = require(ReplicatedStorage.Source.Tags)
local GridMap = require(script.Parent.GridMap)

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
	PostColor: Color3,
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

-- A wall piece on an edge, from y0 to y1 (studs).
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
		return box(parent, name, Vector3.new(T, y1 - y0, W), CFrame.new((e.i + 0.5) * T, y, e.j * T), color)
	end
	return box(parent, name, Vector3.new(W, y1 - y0, T), CFrame.new(e.i * T, y, (e.j + 0.5) * T), color)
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

	-- Floors and ceilings, one per tile.
	local floorSize = Vector3.new(T, settings.FloorThickness, T)
	local ceilingSize = Vector3.new(T, settings.CeilingThickness, T)
	for i, column in map.tiles do
		for j, name in column do
			local space = map.spaces[name]
			local x, z = (i + 0.5) * T, (j + 0.5) * T
			box(models[name], "Floor", floorSize, CFrame.new(x, -settings.FloorThickness / 2, z), settings.FloorColor)
			box(
				models[name],
				"Ceiling",
				ceilingSize,
				CFrame.new(x, space.height + ceilingTop / 2, z),
				settings.CeilingColor
			)
			parts += 2
			local container = space.inside and map.spaces[space.inside]
			if container then
				box(
					models[container.name],
					"Ceiling",
					ceilingSize,
					CFrame.new(x, container.height + ceilingTop / 2, z),
					settings.CeilingColor
				)
				parts += 1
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

	-- Posts where walls meet.
	local W = settings.WallThickness
	for _, post in map.posts do
		local top = post.height + ceilingTop
		box(
			models[post.owner],
			"Post",
			Vector3.new(W, top, W),
			CFrame.new(post.i * T, top / 2, post.j * T),
			settings.PostColor
		)
		parts += 1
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
