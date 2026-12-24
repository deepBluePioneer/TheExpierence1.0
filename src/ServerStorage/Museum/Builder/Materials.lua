--!strict
--[[
	Materials: what the viewer's textures are in Roblox: its own materials, tinted
	the same, as nothing is uploaded.

	  Materials.Look = { color, material, clear? (its transparency) }
	  Materials.Of(texture, "#rrggbb") -> Look     Finishes' and Trim's { texture, tone }
	  Materials.Plain(color, material?) -> Look    color: "#rrggbb" or { r, g, b }, 0 to 1
	Shared and frozen: the same call gives the same table.
]]

export type Look = { color: Color3, material: Enum.Material, clear: number? }

local M = Enum.Material
local OF: { [string]: Enum.Material } = {
	MarbleFloor = M.Marble,
	StoneFloor = M.Slate,
	Tatami = M.Fabric,
	Parquet = M.WoodPlanks,
	Concrete = M.Concrete,
	SteelPlate = M.Metal,
	Plaster = M.Plaster,
	CheckerTile = M.CeramicTiles,
	WallTile = M.CeramicTiles,
	FloorTile = M.CeramicTiles,
	WallCloth = M.Fabric,
	Carpet = M.Carpet,
	WoodPanel = M.Wood,
	Cedar = M.WoodPlanks,
	RedBrick = M.Brick,
	SandBlocks = M.Limestone,
	PaleBrick = M.Brick,
	RoofSlate = M.RoofShingles,
	RoofClay = M.ClayRoofTiles,
	Corrugated = M.Metal,
	PatternedPaving = M.Pavement,
	ConcreteWall = M.Concrete,
	Granite = M.Granite,
	WoodFloor = M.WoodPlanks,
	TreadPlate = M.DiamondPlate,
	Rubber = M.Rubber,
	Glass = M.Glass,
}

local Materials = {}
local known: { [string]: Look } = {}

local function colorOf(color: any): Color3
	if type(color) == "string" then
		return Color3.fromHex(color)
	end
	return Color3.new(math.clamp(color[1], 0, 1), math.clamp(color[2], 0, 1), math.clamp(color[3], 0, 1))
end

local function look(color: Color3, material: Enum.Material): Look
	local name = color:ToHex() .. material.Name
	local found = known[name]
	if not found then
		found = table.freeze({ color = color, material = material })
		known[name] = found
	end
	return found
end

function Materials.Of(texture: string, tone: string): Look
	return look(colorOf(tone), OF[texture] or M.SmoothPlastic)
end

function Materials.Plain(color: any, material: Enum.Material?): Look
	return look(colorOf(color), material or M.SmoothPlastic)
end

return Materials
