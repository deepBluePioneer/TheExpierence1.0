--!strict
--[[
	Kit: the building blocks of the Chapter 1 shell. Every wall, opening,
	floor and ceiling part of the shell is made here, from grid cells
	(Grid.STEP studs), so pieces always meet face to face: no part overlaps
	another and none leaves a slit. A look change (a material, trim) is one
	edit here, not one per section.

	Sizes and places are whole cells. Kit.Box checks every face is on the grid
	(Y included) and errors otherwise, so an off-grid piece can't slip in.

	  Kit.Box(parent, name, lo, hi, color, material?)      a box between two grid corners
	  Kit.Cells(parent, name, i0, i1, j0, j1, y0, y1, ...) the same, by cell indices (inclusive)
	  Kit.Opening(parent, opening, top, color)             sill, lintel and DoorwayMarker for a door
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Grid = require(script.Parent.Grid)
local Tags = require(ReplicatedStorage.Source.Tags)

local STEP = Grid.STEP
local DOORWAY_TAG: string = (Tags :: any).Doorway or "Doorway"

local Kit = {}

Kit.TRIM_COLOR = Color3.fromRGB(38, 38, 42) -- lintels and ceilings (LevelBuilder TRIM_COLOR)

local function onGrid(v: Vector3): boolean
	return Grid.onGrid(v.X) and Grid.onGrid(v.Y) and Grid.onGrid(v.Z)
end

function Kit.Box(
	parent: Instance,
	name: string,
	lo: Vector3,
	hi: Vector3,
	color: Color3,
	material: Enum.Material?
): Part?
	if not (onGrid(lo) and onGrid(hi)) then
		error(string.format("[Kit] %s off the grid: %s .. %s", name, tostring(lo), tostring(hi)), 2)
	end
	local size = hi - lo
	if size.X <= 0 or size.Y <= 0 or size.Z <= 0 then
		return nil
	end
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = CFrame.new((lo + hi) / 2)
	p.Color = color
	p.Material = material or Enum.Material.Concrete
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- Cells i0..i1, j0..j1 (inclusive), from y0 to y1.
function Kit.Cells(
	parent: Instance,
	name: string,
	i0: number,
	i1: number,
	j0: number,
	j1: number,
	y0: number,
	y1: number,
	color: Color3,
	material: Enum.Material?
): Part?
	return Kit.Box(
		parent,
		name,
		Vector3.new(i0 * STEP, y0, j0 * STEP),
		Vector3.new((i1 + 1) * STEP, y1, (j1 + 1) * STEP),
		color,
		material
	)
end

export type Opening = {
	alongX: boolean,
	line: number,
	a0: number,
	a1: number,
	width: number,
	bottom: number,
	height: number,
	center: Vector3,
	[string]: any,
}

-- The invisible marker every opening carries (tagged Doorway): the size of the opening, one wall thick.
function Kit.Marker(parent: Instance, opening: Opening): Part
	local rotation = if opening.alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0)
	local p = Instance.new("Part")
	p.Name = "DoorwayMarker"
	p.Anchored = true
	p.Size = Vector3.new(opening.width, opening.height, STEP)
	p.CFrame = CFrame.new(opening.center) * rotation
	p.Color = Color3.new(1, 0, 1)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	CollectionService:AddTag(p, DOORWAY_TAG)
	p.Parent = parent
	return p
end

-- An opening through a wall line: the sill under a raised door, the lintel
-- over it up to the wall's top, and its marker. `y0` is the floor under it.
function Kit.Opening(parent: Instance, opening: Opening, y0: number, top: number, color: Color3)
	local i0, i1, j0, j1
	if opening.alongX then
		i0, i1, j0, j1 = opening.a0, opening.a1, opening.line, opening.line
	else
		i0, i1, j0, j1 = opening.line, opening.line, opening.a0, opening.a1
	end
	local bottom = y0 + opening.bottom
	local head = bottom + opening.height
	if opening.bottom > 0 then
		Kit.Cells(parent, "Sill", i0, i1, j0, j1, y0, bottom, color)
	end
	if head < top then
		Kit.Cells(parent, "Lintel", i0, i1, j0, j1, head, top, Kit.TRIM_COLOR)
	end
	Kit.Marker(parent, opening)
end

-- Rectangles covering a set of cells ({ [i]: { [j]: true } }), greedily:
-- runs along X, then runs of equal runs stacked along Z. Returns { i0, i1, j0, j1 }.
function Kit.Rects(set: { [number]: { [number]: boolean } }): { { number } }
	local is = {}
	for i in set do
		table.insert(is, i)
	end
	table.sort(is)
	-- by row: j -> sorted list of i
	local rows: { [number]: { number } } = {}
	for _, i in is do
		for j in set[i] do
			rows[j] = rows[j] or {}
			table.insert(rows[j], i)
		end
	end
	local js = {}
	for j in rows do
		table.insert(js, j)
		table.sort(rows[j])
	end
	table.sort(js)
	local open: { [string]: { number } } = {} -- "i0,i1" -> rect still growing along Z
	local rects: { { number } } = {}
	local lastJ: number? = nil
	for _, j in js do
		local runs = {}
		local list = rows[j]
		local start, prev = list[1], list[1]
		for k = 2, #list + 1 do
			local i = list[k]
			if i ~= nil and i == prev + 1 then
				prev = i
			else
				table.insert(runs, { start, prev })
				if i ~= nil then
					start, prev = i, i
				end
			end
		end
		local nextOpen: { [string]: { number } } = {}
		for _, run in runs do
			local key = run[1] .. "," .. run[2]
			local rect = open[key]
			if rect and lastJ == j - 1 then
				rect[4] = j
				open[key] = nil
			else
				rect = { run[1], run[2], j, j }
				table.insert(rects, rect)
			end
			nextOpen[key] = rect
		end
		open = nextOpen
		lastJ = j
	end
	return rects
end

return table.freeze(Kit)
