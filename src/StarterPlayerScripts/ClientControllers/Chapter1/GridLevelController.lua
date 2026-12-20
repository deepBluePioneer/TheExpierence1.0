--!strict
--[[
	GridLevelController (client, Chapter 1): the "Grid level" section of the
	debug window, for the level GridLevel generates on the tile grid
	(LevelConfig.Builder = "Grid").

	  - The server's build report: spaces, tiles, parts, layout problems and
	    doors off the middle of their wall.
	  - Gizmos: the tile grid round you on the floor, each space's box and
	    name (GridRoom models), each doorway (Doorway markers).
	  - Tuning: wall / floor / ceiling thickness, door height and width, how
	    wide a corridor end opens whole. They apply on Rebuild (Studio only:
	    LevelService:RebuildGrid rebuilds Workspace.Level on the server).

	Rooms and doorways are found by tag, so it only draws what's streamed in.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Tags = require(ReplicatedStorage.Source.Tags)

local Tuning = table.clone(GridConfig) :: { [string]: any }
local DebugDraw = { Enabled = false, Grid = true, Rooms = true, Doorways = true, Radius = 12 }
-- key, min, max, step (the server takes the same ranges: LevelService GRID_TUNABLES)
local TUNING_RANGES = {
	{ "WallThickness", 0.2, 4, 0.1 },
	{ "FloorThickness", 0.2, 4, 0.1 },
	{ "CeilingThickness", 0.2, 4, 0.1 },
	{ "DoorHeight", 8, 32, 4 },
	{ "DoorWidth", 1, 6, 1 },
	{ "OpenEnd", 1, 8, 1 },
}

local GRID_COLOR = Color3.fromRGB(90, 220, 120)
local ROOM_COLOR = Color3.fromRGB(80, 150, 255)
local CORRIDOR_COLOR = Color3.fromRGB(170, 170, 190)
local DOOR_COLOR = Color3.fromRGB(255, 160, 40)

local GridLevelController = Knit.CreateController({ Name = "GridLevelController" })

function GridLevelController:KnitInit()
	self._trove = Trove.new()
	self._rooms = {} :: { [Model]: boolean }
	self._doorways = {} :: { [BasePart]: boolean }
	self._report = ""
	self._rebuilding = false
end

-- Tagged instances in and out (streaming-safe).
local function watch(trove: any, tag: string, into: { [any]: boolean }, class: string)
	local function added(inst: Instance)
		if inst:IsA(class) then
			into[inst] = true
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(tag), added)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(tag), function(inst: Instance)
		into[inst] = nil
	end)
	for _, inst in CollectionService:GetTagged(tag) do
		added(inst)
	end
end

function GridLevelController:_drawGrid()
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root == nil then
		return
	end
	local T = GridConfig.Tile
	local r = DebugDraw.Radius
	local ci, cj = math.floor(root.Position.X / T), math.floor(root.Position.Z / T)
	local y = 0.05
	Ceive.PushProperty("Color3", GRID_COLOR)
	Ceive.PushProperty("AlwaysOnTop", false)
	for i = ci - r, ci + r + 1 do
		Ceive.Ray:Draw(Vector3.new(i * T, y, (cj - r) * T), Vector3.new(i * T, y, (cj + r + 1) * T))
	end
	for j = cj - r, cj + r + 1 do
		Ceive.Ray:Draw(Vector3.new((ci - r) * T, y, j * T), Vector3.new((ci + r + 1) * T, y, j * T))
	end
	Ceive.PushProperty("AlwaysOnTop", true)
end

function GridLevelController:_drawGizmos()
	if not DebugDraw.Enabled then
		return
	end
	if DebugDraw.Grid then
		self:_drawGrid()
	end
	if DebugDraw.Rooms then
		for model in self._rooms do
			local lo, hi = model:GetAttribute("RoomMin"), model:GetAttribute("RoomMax")
			if typeof(lo) ~= "Vector3" or typeof(hi) ~= "Vector3" then
				continue
			end
			Ceive.PushProperty(
				"Color3",
				if model:GetAttribute("Kind") == "Corridor" then CORRIDOR_COLOR else ROOM_COLOR
			)
			Ceive.Box:Draw(CFrame.new((lo + hi) / 2), hi - lo, false)
			Ceive.Text:Draw(Vector3.new((lo.X + hi.X) / 2, 6, (lo.Z + hi.Z) / 2), model.Name, 14)
		end
	end
	if DebugDraw.Doorways then
		Ceive.PushProperty("Color3", DOOR_COLOR)
		for marker in self._doorways do
			Ceive.Box:Draw(marker.CFrame, marker.Size, false)
		end
	end
end

function GridLevelController:_rebuild(service: any)
	if self._rebuilding then
		return
	end
	self._rebuilding = true
	local tuning = {}
	for _, e in TUNING_RANGES do
		tuning[e[1]] = Tuning[e[1]]
	end
	self._trove:AddPromise(service
		:RebuildGrid(tuning)
		:andThen(function(report: string)
			self._report = report
		end)
		:catch(warn)
		:finally(function()
			self._rebuilding = false
		end))
end

function GridLevelController:_drawPanel(service: any)
	Iris.Text({ if self._report == "" then "No grid build (LevelConfig.Builder isn't Grid?)" else self._report })
	local rooms, doorways = 0, 0
	for _ in self._rooms do
		rooms += 1
	end
	for _ in self._doorways do
		doorways += 1
	end
	Iris.Text({ string.format("Streamed in: %d spaces, %d doorways", rooms, doorways) })

	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Grid", "Tile grid round you (green)")
	IrisBind.Slider(DebugDraw, "Radius", "Grid radius (tiles)", 2, 40, 1)
	IrisBind.Checkbox(DebugDraw, "Rooms", "Space boxes and names (blue; corridors grey)")
	IrisBind.Checkbox(DebugDraw, "Doorways", "Doorways (orange)")

	Iris.SeparatorText({ "Tuning (applies on Rebuild)" })
	for _, e in TUNING_RANGES do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	Iris.SameLine()
	if Iris.Button({ if self._rebuilding then "Rebuilding..." else "Rebuild (Studio)" }).clicked() then
		self:_rebuild(service)
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in GridConfig do
			Tuning[k] = v
		end
	end
	Iris.End()
end

function GridLevelController:KnitStart()
	local trove = self._trove
	local LevelService = Knit.GetService("LevelService")
	watch(trove, Tags.GridRoom, self._rooms, "Model")
	watch(trove, Tags.Doorway, self._doorways, "BasePart")
	trove:Add(LevelService.GridReport:Observe(function(report: string)
		self._report = report
	end))
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Grid level", function()
		self:_drawPanel(LevelService)
	end))
end

return GridLevelController
