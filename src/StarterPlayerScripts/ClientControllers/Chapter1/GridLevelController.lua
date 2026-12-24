--!strict
--[[
	GridLevelController (client, Chapter 1): the "Grid level" section of the
	debug window, for the level GridLevel generates on the tile grid
	(LevelConfig.Builder = "Grid"). For a generated museum ("Generated") it has
	the report with its seed, the space and doorway gizmos, and a button that
	builds another one (Studio only: LevelService:RebuildMuseum).

	  - The server's build report: spaces, tiles, parts, layout problems and
	    doors off the middle of their wall.
	  - Gizmos: the tile grid projected onto the rooms near you (GridSurfaces):
	    floors (stopping at the inside face of the walls standing on them),
	    walls and ceilings; the painting slots, which are each artwork's block
	    of wall cells as the server hung it (GridArt models, random colours);
	    each space's box and name (GridRoom models); each
	    doorway (Doorway markers). They start off; with
	    GridConfig.ShowGridOnStart they start on, and so does the Debug window's
	    "Gizmos (all)" master switch (Studio and debug users only). Workspace attribute GridLevelDebug =
	    true turns them all on without the panel. The local player's
	    GridGizmoLines attribute is how many lines drew last frame.
	  - Tuning: wall / floor / ceiling thickness, door height and width, how
	    wide a corridor end opens whole. They apply on Rebuild (Studio only:
	    LevelService:RebuildGrid rebuilds Workspace.Level on the server).

	The surface grids are worked out here from the same layout and settings
	the server built with (LevelService.GridSettings), one room at a time the
	first time it's near, so they don't depend on what's streamed in. Space
	boxes and doorways are found by tag, so those only draw what's streamed in.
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
local LevelConfig = require(ReplicatedStorage.Source.Shared.LevelConfig)
local GridLayout = require(ReplicatedStorage.Source.Shared.GridLevel.GridLayout)
local GridMap = require(ReplicatedStorage.Source.Shared.GridLevel.GridMap)
local GridSurfaces = require(ReplicatedStorage.Source.Shared.GridLevel.GridSurfaces)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Tags = require(ReplicatedStorage.Source.Tags)

local Tuning = table.clone(GridConfig) :: { [string]: any }
local Next = { Seed = LevelConfig.Seed, Rooms = LevelConfig.Rooms } -- the museum to build in this one's place
local DebugDraw = {
	Enabled = false,
	Floor = true,
	Walls = true,
	Ceiling = true,
	Paintings = true,
	Rooms = false,
	Doorways = false,
	Range = 60, -- studs: rooms whose box is this close to you get their grids drawn
}
-- key, min, max, step (the server takes the same ranges: LevelService GRID_TUNABLES)
local TUNING_RANGES = {
	{ "WallThickness", 0.2, 4, 0.1 },
	{ "FloorThickness", 0.2, 4, 0.1 },
	{ "CeilingThickness", 0.2, 4, 0.1 },
	{ "DoorHeight", 8, 32, 4 },
	{ "DoorWidth", 1, 6, 1 },
	{ "OpenEnd", 1, 8, 1 },
}

local FLOOR_COLOR = Color3.fromRGB(90, 220, 120)
local WALL_COLOR = Color3.fromRGB(240, 210, 70)
local CEILING_COLOR = Color3.fromRGB(80, 210, 230)
local PAINTING_TRANSPARENCY = 0.15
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
	self._index = nil :: GridSurfaces.Index?
	self._surfaces = {} :: { [string]: GridSurfaces.Surfaces }
	self._lines = 0 -- segments drawn last frame
	self._art = {} :: { [Model]: boolean } -- GridArt models (each painting's block of wall cells)
	self._boxes = 0 -- painting blocks drawn last frame
end

-- The server's grid settings changed (a build or a Studio rebuild): work the map out again.
function GridLevelController:_setSettings(shared: { [string]: any })
	self._surfaces = {}
	if next(shared) == nil then
		self._index = nil -- not built yet, or not a grid build
		return
	end
	local settings = table.clone(GridConfig) :: { [string]: any }
	for key, value in shared do
		if typeof(value) == "number" then
			settings[key] = value
		end
	end
	local map = GridMap.Build(GridLayout, settings :: any)
	self._index = GridSurfaces.Index(map, settings :: any)
	self._surfaces = {}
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

-- Where to draw from: your character, else the camera.
local function focus(): Vector3
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart") :: BasePart?
	if root then
		return root.Position
	end
	local camera = workspace.CurrentCamera
	return if camera then camera.CFrame.Position else Vector3.zero
end

local function drawList(list: { Vector3 }): number
	for k = 1, #list, 2 do
		Ceive.Ray:Draw(list[k], list[k + 1])
	end
	return #list // 2
end

-- The grids on the floors, walls and ceilings of the rooms near you.
function GridLevelController:_drawSurfaces(all: boolean)
	local ix = self._index
	if ix == nil then
		return
	end
	local T, at, range = ix.T, focus(), DebugDraw.Range
	Ceive.PushProperty("AlwaysOnTop", false) -- hidden behind walls, so you see the room you're in
	for _, name in ix.map.order do
		local space = ix.map.spaces[name]
		local dx = math.max(space.x0 * T - at.X, 0, at.X - space.x1 * T)
		local dz = math.max(space.z0 * T - at.Z, 0, at.Z - space.z1 * T)
		if dx * dx + dz * dz > range * range then
			continue
		end
		local surfaces = self._surfaces[name]
		if surfaces == nil then
			surfaces = GridSurfaces.Build(ix, name)
			self._surfaces[name] = surfaces
		end
		if all or DebugDraw.Floor then
			Ceive.PushProperty("Color3", FLOOR_COLOR)
			self._lines += drawList(surfaces.Floor)
		end
		if all or DebugDraw.Walls then
			Ceive.PushProperty("Color3", WALL_COLOR)
			self._lines += drawList(surfaces.Walls)
		end
		if all or DebugDraw.Ceiling then
			Ceive.PushProperty("Color3", CEILING_COLOR)
			self._lines += drawList(surfaces.Ceiling)
		end
	end
	-- Each painting's block of wall cells (the slots are where the art went, server side).
	if all or DebugDraw.Paintings then
		Ceive.PushProperty("Transparency", PAINTING_TRANSPARENCY)
		for model in self._art do
			local centre, size = model:GetAttribute("BlockCenter"), model:GetAttribute("BlockSize")
			if typeof(centre) ~= "Vector3" or typeof(size) ~= "Vector3" or (centre - at).Magnitude > range + 40 then
				continue
			end
			local colour = model:GetAttribute("BlockColor")
			Ceive.PushProperty("Color3", if typeof(colour) == "Color3" then colour else Color3.new(1, 1, 1))
			Ceive.VolumeBox:Draw(CFrame.new(centre), size)
			self._boxes += 1
		end
		Ceive.PushProperty("Transparency", 0)
	end
	Ceive.PushProperty("AlwaysOnTop", true)
end

function GridLevelController:_drawGizmos()
	local player = Players.LocalPlayer
	if player:GetAttribute("GridGizmoLines") ~= self._lines then
		player:SetAttribute("GridGizmoLines", self._lines) -- last frame's (tests read these)
	end
	if player:GetAttribute("GridGizmoPaintings") ~= self._boxes then
		player:SetAttribute("GridGizmoPaintings", self._boxes)
	end
	self._lines, self._boxes = 0, 0
	local forced = workspace:GetAttribute("GridLevelDebug") == true
	if not (DebugDraw.Enabled or forced) then
		return
	end
	self:_drawSurfaces(forced)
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

-- A generated museum: which one this is is in the report; another in its place.
function GridLevelController:_drawMuseum(service: any)
	Iris.SeparatorText({ "Another museum (Studio)" })
	IrisBind.Slider(Next, "Seed", "Seed (0 = any)", 0, 999999, 1)
	IrisBind.Slider(Next, "Rooms", "Rooms", 8, 30, 1)
	if Iris.Button({ if self._rebuilding then "Building..." else "Build it" }).clicked() and not self._rebuilding then
		self._rebuilding = true
		service
			:RebuildMuseum(Next.Seed, Next.Rooms)
			:andThen(function(report: string)
				self._report = report
			end)
			:catch(warn)
			:finally(function()
				self._rebuilding = false
			end)
	end
end

function GridLevelController:_drawPanel(service: any)
	Iris.Text({ if self._report == "" then "No report (LevelConfig.Builder is Museum?)" else self._report })
	local rooms, doorways = 0, 0
	for _ in self._rooms do
		rooms += 1
	end
	for _ in self._doorways do
		doorways += 1
	end
	local worked = 0
	for _ in self._surfaces do
		worked += 1
	end
	Iris.Text({ string.format("Streamed in: %d spaces, %d doorways", rooms, doorways) })
	Iris.Text({
		string.format(
			"Surface grids: %d rooms worked out, %d lines and %d paintings drawn",
			worked,
			self._lines,
			self._boxes
		),
	})

	if LevelConfig.Builder == "Generated" then
		self:_drawMuseum(service)
		Iris.SeparatorText({ "Gizmos" })
		IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
		IrisBind.Checkbox(DebugDraw, "Rooms", "Space boxes and names (blue; corridors grey)")
		IrisBind.Checkbox(DebugDraw, "Doorways", "Doorways (orange)")
		return
	end

	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Floor", "Floor grid, to the walls' inside faces (green)")
	IrisBind.Checkbox(DebugDraw, "Walls", "Wall grid (yellow)")
	IrisBind.Checkbox(DebugDraw, "Ceiling", "Ceiling grid (cyan)")
	IrisBind.Slider(DebugDraw, "Range", "Rooms within (studs)", 0, 300, 10)
	IrisBind.Checkbox(DebugDraw, "Paintings", "Painting slots: each artwork's block of wall cells (random colours)")
	IrisBind.Checkbox(DebugDraw, "Rooms", "Space boxes and names (blue; corridors grey)")
	IrisBind.Checkbox(DebugDraw, "Doorways", "Doorways (orange)")

	Iris.Text({ "Art: a new random layout every build (Rebuild below reshuffles it)" })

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
	watch(trove, (Tags :: any).GridArt or "GridArt", self._art, "Model")
	trove:Add(LevelService.GridReport:Observe(function(report: string)
		self._report = report
	end))
	trove:Add(LevelService.GridSettings:Observe(function(shared: { [string]: any })
		self:_setSettings(shared)
	end))
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	local panel = Knit.GetController("DebugPanelController")
	if GridConfig.ShowGridOnStart then
		DebugDraw.Enabled = true
		panel:SetGizmos(true) -- imgizmo draws nothing while the master switch is off
	end
	trove:Add(panel:Register("Grid level", function()
		self:_drawPanel(LevelService)
	end))
end

return GridLevelController
