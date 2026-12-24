--!strict
--[[
	GridLevel: generates the Chapter 1 level on the tile grid, in place of
	Level/LevelBuilder (LevelConfig.Builder = "Grid"). Rooms and how they
	connect, and the art (GridArt: every catalogue artwork once, in the wall
	grid's painting slots). No other assets, lights or doors yet.

	  GridLayout  the spaces and links, in tiles            (Shared/GridLevel)
	  GridMap     layout -> tile map, walls, doorways, posts (Shared/GridLevel;
	              clients run it too, for the debug grid gizmos)
	  GridBuilder map -> parts, one per tile / tile edge

	GridLevel.Build(settings?, backup?) -> report
	  Replaces Workspace.Level (a Folder with Attribute Grid = true). With
	  backup (the Studio preview), a museum build already there moves to
	  ServerStorage.Level_Backup first, as LevelBuilder's Prepare does; an
	  older grid build is just replaced. Puts the spawn in the lift and fits
	  the Baseplate under the floors.

	From Studio's command bar:
	  require(game.ServerStorage.Source.GridLevel.GridLevel).Build(nil, true)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local GridLayout = require(ReplicatedStorage.Source.Shared.GridLevel.GridLayout)
local GridMap = require(ReplicatedStorage.Source.Shared.GridLevel.GridMap)
local GridBuilder = require(script.Parent.GridBuilder)
local GridArt = require(script.Parent.GridArt)

local GridLevel = {}

-- The last build's map (the debug panel's report reads it).
GridLevel.Map = nil :: GridMap.Map?

-- Clears the level away for a new one; returns its folder, not in Workspace yet. (Museum/Level uses it too.)
function GridLevel.Replace(backup: boolean): Folder
	if not backup then
		-- The running game: Studio backups (Level_Backup, _LevelSnapshot ...) carry
		-- live tags (doors, paintings): drop them so no service sees a second set,
		-- as LevelBuilder.BuildRuntime does. LevelEdits is the saved hand edits.
		for _, child in ServerStorage:GetChildren() do
			if child.Name:match("^_?Level") and child.Name ~= "LevelEdits" then
				child:Destroy()
			end
		end
	end
	local old = Workspace:FindFirstChild("Level")
	if old then
		if backup and old:GetAttribute("Grid") ~= true then
			local existing = ServerStorage:FindFirstChild("Level_Backup")
			if existing then
				existing:Destroy()
			end
			old.Name = "Level_Backup"
			old.Parent = ServerStorage
		else
			old:Destroy()
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Level"
	folder:SetAttribute("Grid", true)
	return folder
end

-- The Baseplate under the floors (its top on their bottoms, so they don't z-fight), covering the plan.
local function fitBaseplate(map: GridMap.Map, settings: any)
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if not (baseplate and baseplate:IsA("BasePart")) then
		return
	end
	local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
	for i, column in map.tiles do
		for j in column do
			x0, x1 = math.min(x0, i), math.max(x1, i + 1)
			z0, z1 = math.min(z0, j), math.max(z1, j + 1)
		end
	end
	local T, margin = settings.Tile, 10
	local size = Vector3.new((x1 - x0 + 2 * margin) * T, baseplate.Size.Y, (z1 - z0 + 2 * margin) * T)
	baseplate.Size = size
	baseplate.CFrame = CFrame.new((x0 + x1) / 2 * T, -settings.FloorThickness - size.Y / 2, (z0 + z1) / 2 * T)
end

-- The spawn: in the middle of the lift, as the museum build has it (no pad, no force field).
local function placeSpawn(folder: Folder, map: GridMap.Map, settings: any)
	local space = map.spaces[GridLayout.Spawn]
	if space == nil then
		return
	end
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "Spawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(4, 1, 4)
	local T = settings.Tile
	spawn.CFrame = CFrame.new((space.x0 + space.x1) / 2 * T, 0.5, (space.z0 + space.z1) / 2 * T)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.CanQuery = false -- rays (floor checks, cameras) pass through it
	spawn.Neutral = true
	spawn.Duration = 0
	for _, child in spawn:GetChildren() do
		child:Destroy() -- the default decal
	end
	spawn.Parent = folder
end

function GridLevel.Build(settings: { [string]: any }?, backup: boolean?): string
	local s = settings or GridConfig
	local started = os.clock()
	local map = GridMap.Build(GridLayout, s :: any)
	GridLevel.Map = map
	local folder = GridLevel.Replace(backup == true)
	local _, parts = GridBuilder.Build(folder, map, s :: any)
	local _, artLines = GridArt.Build(folder, map, s)
	placeSpawn(folder, map, s)
	folder.Parent = Workspace
	fitBaseplate(map, s)

	local spaces = #map.order
	local report = {
		string.format(
			"Grid level: %d spaces, %d tiles, %d wall edges, %d doorways, %d posts, %d parts in %.2fs",
			spaces,
			map.tileCount,
			#map.edges,
			#map.openings,
			#map.posts,
			parts,
			os.clock() - started
		),
	}
	table.insert(report, string.format("%d problems, %d doors off-centre", #map.problems, #map.warnings))
	table.move(artLines, 1, #artLines, #report + 1, report)
	for _, p in map.problems do
		table.insert(report, "  PROBLEM " .. p)
	end
	for _, w in map.warnings do
		table.insert(report, "  off-centre " .. w)
	end
	if #map.problems > 0 then
		warn("[GridLevel] " .. table.concat(map.problems, "\n  "))
	end
	return table.concat(report, "\n")
end

return GridLevel
