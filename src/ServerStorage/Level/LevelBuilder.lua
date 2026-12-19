--!strict
--[[
	LevelBuilder

	Builds the chase level into Workspace.Level of the "Chapter: 1" place.

	In the game: LevelService calls BuildRuntime() when the server starts, with
	the latest version of every package (UseTemplates), so the level is always
	built from what was last published in the Assets place. The level saved in
	the place is only a Studio preview and is replaced on start.

	In Studio (the preview, and Check/Audit), from the command bar or the MCP,
	one section per call:

		local B = require(game.ServerStorage.Source.Level.LevelBuilder)
		B.Build("All") -- Prepare, then every section below in order
		B.Build("Prepare") -- moves an old Workspace.Level to ServerStorage as a backup
		B.Build("Core") ; B.Build("Hall") ; B.Build("Warehouse") ; B.Build("Offices")
		B.Build("Loops") ; B.Build("Atrium") ; B.Build("Bridge") ; B.Build("Doors") ; B.Build("Paintings") ; B.Build("Museum") ; B.Build("Landmarks") ; B.Build("Exhibits") ; B.Build("Wings") ; B.Build("Plaques") ; B.Build("Alcoves") ; B.Build("HidingSpots") ; B.Build("Cameras") ; B.Build("Art") ; B.Build("Materials") ; B.Build("Lighting") ; B.Build("Audio") ; B.Build("Elevator") ; B.Build("Dock") ; B.Build("Organize") ; B.Build("Finish")
		B.Build("Check") -- read-only: reports paintings off their wall or in a doorway (e.g. a room dragged in Studio)
		B.Build("PropCheck") -- read-only: plaques facing walls or in doorways, props clipping/floating/facing walls, exhibits without plaques
		B.Build("AuditPrep") then, in a separate call, B.Build("Audit") -- read-only level design metrics (/level-iterate)

	Standards (so the crawler's senses read every space the same way):
	  walls 2 thick, storeys 22 clear, upper floor top at y = 24
	  corridors 14 wide (brain: CorridorWidth 16)
	  room doors 10 wide x 14 tall (brain: DoorwayWidth 12), corridor
	  openings 14 wide; every opening has a Doorway-tagged marker
	  floors change by ramps (24 up over 60), never steps
	  nothing in corridors; props stand against walls

	Layout (ground floor; x east, z south), about 480 x 400 studs:

	          [Offices D]--loop--[Great Hall B]--loop--+
	              |                    |               |
	          west corridor      north corridor   [Warehouse C] ramp -> mezzanine
	              +----------[ Lobby A ]--east corridor--+          |
	                               |               |            upper bridge
	                         south corridor   [Flight & Space]       |
	                          [Atrium E]----link---+  (under the     |
	                           mezzanine <-------------bridge)-------+
	   [Egyptian Hall]---link---  ramp down
	   (south of the Offices, loop corridor up to the east office)

	Wings (SECTIONS.Wings): Hall of Fossils north of the Great Hall, Arms & Armour
	and the East Asian Gallery either side of it, the Egyptian Hall west of the Atrium,
	the Hall of Flight & Space east of it (craft hang on cables from its 44-high ceiling),
	and the Greenhouse south of the Atrium and the Egyptian Hall (glass roof, raised beds).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local PathfindingService = game:GetService("PathfindingService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

-- Studio's command context caches modules, so an older Tags may lack Doorway.
local DOORWAY_TAG: string = (Tags :: any).Doorway or "Doorway"
local DOOR_TAG: string = (Tags :: any).Door or "Door"
local DOOR_BUTTON_TAG: string = (Tags :: any).DoorButton or "DoorButton"
local PAINTING_TAG: string = (Tags :: any).Painting or "Painting"
local GOLD_BAR_TAG: string = (Tags :: any).GoldBar or "GoldBar"
local FLICKER_TAG: string = (Tags :: any).FlickerLight or "FlickerLight"
local CHANDELIER_TAG: string = (Tags :: any).Chandelier or "Chandelier"

local T = 2 -- wall thickness
local H = 22 -- storey clear height
local UPPER = 24 -- upper floor top
local DOOR_H = 14
local WIDE = 14 -- corridor / corridor-opening width
local DOOR = 10 -- room door width
local LIGHT_SPACING = 28

local FLOOR_COLOR = Color3.fromRGB(58, 56, 54)
local TRIM_COLOR = Color3.fromRGB(38, 38, 42)
local RAMP_COLOR = Color3.fromRGB(70, 72, 76)

type Door = { side: string, at: number, width: number?, bottom: number?, height: number? }
type Room = {
	name: string,
	x0: number,
	x1: number,
	z0: number,
	z1: number,
	y: number?,
	height: number?,
	doors: { Door }?,
	open: { string }?,
	slab: boolean?,
	color: Color3,
}

local LevelBuilder = {}

local function level(): Folder
	local folder = Workspace:FindFirstChild("Level")
	assert(folder and folder:IsA("Folder"), "run Build(\"Prepare\") first")
	return folder
end

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.Concrete
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function box(parent: Instance, name: string, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, color: Color3, material: Enum.Material?)
	if x1 - x0 < 0.05 or y1 - y0 < 0.05 or z1 - z0 < 0.05 then
		return
	end
	part(parent, name, Vector3.new(x1 - x0, y1 - y0, z1 - z0), CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), color, material)
end

---------------------------------------------------------------------------
-- Templates: the normalised models from the Assets place, which arrive here
-- as package copies in ReplicatedStorage.Assets.<set> (MuseumProps,
-- LevelObjects; see the /asset-normalize skill). Each has a Root PrimaryPart
-- whose pivot is its mount point (Floor: bottom centre, Wall: back plane,
-- Ceiling: top) with the model's front along -Z, so a copy goes in with
-- PivotTo(CFrame.lookAt(spot, spot + facing)).
-- Templates are inert so the game never wires up the copies in
-- ReplicatedStorage: their tags live in a TemplateTags attribute, and their
-- CFrame attributes are relative to the pivot (CFrameAttrsLocal). template()
-- turns both back into live data on the copy and drops its PackageLink, so
-- per-instance attributes never mark the package as modified.
---------------------------------------------------------------------------
local AUTHORING_ATTRIBUTES = { "Normalized", "NormCounts", "FrontYaw", "RootAnchor", "CFrameAttrsLocal", "DisplayName", "Flavor" }

-- Templates given by UseTemplates (the latest packages, at runtime) win over
-- the copies saved in ReplicatedStorage.Assets.
local overrides: { [string]: { [string]: Model } } = {}

local function findTemplate(set: string, name: string): Model?
	local given = overrides[set] and overrides[set][name]
	if given then
		return given
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(set)
	local source = folder and folder:FindFirstChild(name)
	return if source and source:IsA("Model") then source else nil
end

-- Exhibits live in one set per collection (one per era): the first set holding the name.
local EXHIBIT_SETS = { "MuseumProps", "NaturalHistory", "ArmsArmour", "EastAsian", "Egyptian", "Space", "Legends" }

local function exhibitSet(name: string): string
	for _, set in EXHIBIT_SETS do
		if findTemplate(set, name) then
			return set
		end
	end
	return "MuseumProps"
end

local function template(set: string, name: string, cframe: CFrame, parent: Instance?): Model?
	local source = findTemplate(set, name)
	if not source then
		warn(string.format("template missing: ReplicatedStorage.Assets.%s.%s (insert its package from the Assets place)", set, name))
		return nil
	end
	local model = source:Clone()
	local localAttributes = model:GetAttribute("CFrameAttrsLocal") == true
	model:PivotTo(cframe)
	local instances = model:GetDescendants()
	table.insert(instances, model)
	for _, instance in instances do
		if instance:IsA("PackageLink") then
			instance:Destroy()
			continue
		end
		local tags = instance:GetAttribute("TemplateTags")
		if typeof(tags) == "string" then
			for _, tag in string.split(tags, ",") do
				if tag ~= "" then
					CollectionService:AddTag(instance, tag)
				end
			end
			instance:SetAttribute("TemplateTags", nil)
		end
		if localAttributes then
			for key, value in instance:GetAttributes() do
				if typeof(value) == "CFrame" then
					instance:SetAttribute(key, cframe * value)
				end
			end
		end
	end
	for _, key in AUTHORING_ATTRIBUTES do
		model:SetAttribute(key, nil)
	end
	if parent then
		model.Parent = parent
	end
	return model
end

-- An attribute of a template itself (e.g. its Footprint), without copying it.
local function templateAttribute(set: string, name: string, key: string): any
	local source = findTemplate(set, name)
	return source and source:GetAttribute(key)
end

-- The first instance in `root` (or root itself) carrying `tag`.
local function tagged(root: Instance, tag: string): Instance?
	if CollectionService:HasTag(root, tag) then
		return root
	end
	for _, d in root:GetDescendants() do
		if CollectionService:HasTag(d, tag) then
			return d
		end
	end
	return nil
end

-- Scale a template copy (about its pivot, so it stays on its mount) to a height.
local function scaleToHeight(model: Model, height: number)
	local current = model:GetAttribute("Height")
	if typeof(current) == "number" and current > 0 then
		model:ScaleTo(model:GetScale() * height / current)
	end
end

-- Invisible marker the crawler reads (CrawlerDoorway.FromTags): X = width, LookVector through the opening.
local function marker(parent: Instance, center: Vector3, width: number, height: number, alongX: boolean)
	local rotation = if alongX then CFrame.identity else CFrame.Angles(0, math.pi / 2, 0)
	local p = part(parent, "DoorwayMarker", Vector3.new(width, height, T), CFrame.new(center) * rotation, Color3.new(1, 0, 1))
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	CollectionService:AddTag(p, DOORWAY_TAG)
end

-- A straight wall from a0 to a1 (along X if alongX, else along Z), thickness f0..f1,
-- with openings cut for each door (lintel above, sill below raised doors).
local function wallLine(model: Instance, alongX: boolean, f0: number, f1: number, a0: number, a1: number, y0: number, y1: number, doors: { Door }, color: Color3)
	local function seg(b0: number, b1: number, yy0: number, yy1: number, name: string, segColor: Color3)
		if alongX then
			box(model, name, b0, yy0, f0, b1, yy1, f1, segColor)
		else
			box(model, name, f0, yy0, b0, f1, yy1, b1, segColor)
		end
	end
	table.sort(doors, function(a, b)
		return a.at < b.at
	end)
	local cursor = a0
	for _, door in doors do
		local width = door.width or WIDE
		local bottom = door.bottom or 0
		local height = door.height or DOOR_H
		local g0, g1 = door.at - width / 2, door.at + width / 2
		seg(cursor, g0, y0, y1, "Wall", color)
		seg(g0, g1, y0, y0 + bottom, "Sill", color)
		seg(g0, g1, y0 + bottom + height, y1, "Lintel", TRIM_COLOR)
		local middle = (f0 + f1) / 2
		local center = if alongX
			then Vector3.new(door.at, y0 + bottom + height / 2, middle)
			else Vector3.new(middle, y0 + bottom + height / 2, door.at)
		marker(model, center, width, height, alongX)
		cursor = g1
	end
	seg(cursor, a1, y0, y1, "Wall", color)
end

local function addLights(model: Instance, x0: number, x1: number, z0: number, z1: number, y: number)
	local nx = math.max(1, math.floor((x1 - x0) / LIGHT_SPACING))
	local nz = math.max(1, math.floor((z1 - z0) / LIGHT_SPACING))
	for i = 1, nx do
		for j = 1, nz do
			local x = x0 + (x1 - x0) * (i - 0.5) / nx
			local z = z0 + (z1 - z0) * (j - 0.5) / nz
			template("LevelObjects", "CeilingLamp", CFrame.new(x, y, z), model) -- Section Lighting picks which flicker
		end
	end
end

local function room(parent: Instance, spec: Room): Model
	local model = Instance.new("Model")
	model.Name = spec.name
	local y0 = spec.y or 0
	local height = spec.height or H
	local y1 = y0 + height
	local open: { [string]: boolean } = {}
	for _, side in spec.open or {} do
		open[side] = true
	end
	local bySide: { [string]: { Door } } = { N = {}, S = {}, E = {}, W = {} }
	for _, door in spec.doors or {} do
		table.insert(bySide[door.side], door)
	end
	local x0, x1, z0, z1 = spec.x0, spec.x1, spec.z0, spec.z1
	model:SetAttribute("RoomMin", Vector3.new(x0, y0, z0)) -- the lighting pass reads the room box
	model:SetAttribute("RoomMax", Vector3.new(x1, y1, z1))

	-- Walls close the corners only where the neighbouring side is closed, so an
	-- open corridor end never pokes a wall stub into the next space.
	local westEnd = if open.W then x0 else x0 - T
	local eastEnd = if open.E then x1 else x1 + T
	local northEnd = if open.N then z0 else z0 - T
	local southEnd = if open.S then z1 else z1 + T
	if not open.N then
		wallLine(model, true, z0 - T, z0, westEnd, eastEnd, y0, y1, bySide.N, spec.color)
	end
	if not open.S then
		wallLine(model, true, z1, z1 + T, westEnd, eastEnd, y0, y1, bySide.S, spec.color)
	end
	-- The side walls stop at the room's own ends: the corner blocks belong to the
	-- N/S walls (two walls filling one corner z-fight on its faces).
	if not open.W then
		wallLine(model, false, x0 - T, x0, z0, z1, y0, y1, bySide.W, spec.color)
	end
	if not open.E then
		wallLine(model, false, x1, x1 + T, z0, z1, y0, y1, bySide.E, spec.color)
	end

	box(model, "Ceiling", westEnd, y1, northEnd, eastEnd, y1 + T, southEnd, TRIM_COLOR)
	if spec.slab then
		box(model, "Floor", westEnd, y0 - T, northEnd, eastEnd, y0, southEnd, FLOOR_COLOR)
	end
	addLights(model, x0, x1, z0, z1, y1)
	model.Parent = parent
	return model
end

-- Ramp rising `rise` from (lowX..highX) along X, `width` across Z centred on zMid.
local function ramp(parent: Instance, name: string, lowX: number, highX: number, zMid: number, width: number, baseY: number, rise: number)
	local run = math.abs(highX - lowX)
	local up = if highX > lowX then Vector3.xAxis else -Vector3.xAxis
	local mid = Vector3.new((lowX + highX) / 2, baseY + rise / 2, zMid)
	-- WedgePart: low edge at local -Z (front), high edge at local +Z.
	local wedge = Instance.new("WedgePart")
	wedge.Name = name
	wedge.Anchored = true
	wedge.Size = Vector3.new(width, rise, run)
	wedge.CFrame = CFrame.lookAt(mid, mid - up)
	wedge.Color = RAMP_COLOR
	wedge.Material = Enum.Material.DiamondPlate
	wedge.Parent = parent
	return wedge
end

-- A low rail riding 3 studs above a ramp's open edge.
local function rampRail(parent: Instance, lowX: number, highX: number, z: number, baseY: number, rise: number)
	local rail = ramp(parent, "RampRail", lowX, highX, z, 1, baseY + 3, rise)
	rail.Color = TRIM_COLOR
	rail.Material = Enum.Material.Metal
end

local function crate(parent: Instance, x: number, z: number, size: number, y: number?)
	local model = template("LevelObjects", "Crate", CFrame.new(x, y or 0, z), parent)
	if model then
		scaleToHeight(model, size)
	end
end

local SECTIONS: { [string]: (Folder) -> () } = {}

SECTIONS.Core = function(folder)
	local core = Instance.new("Folder")
	core.Name = "Core"
	-- Ground: the place's Baseplate (top at y = 0), stretched under both the old
	-- layout (the galleries are built there first) and the new plan; else our own slab.
	local g = (require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any).GROUND
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Size = Vector3.new(g.x1 - g.x0, baseplate.Size.Y, g.z1 - g.z0)
		baseplate.CFrame = CFrame.new((g.x0 + g.x1) / 2, -baseplate.Size.Y / 2, (g.z0 + g.z1) / 2)
	else
		box(core, "Ground", g.x0, -2, g.z0, g.x1, 0, g.z1, FLOOR_COLOR)
	end
	local lobby = Color3.fromRGB(95, 90, 85)
	local hallway = Color3.fromRGB(80, 85, 90)
	room(core, {
		name = "Lobby",
		x0 = -40, x1 = 40, z0 = -40, z1 = 40,
		color = lobby,
		doors = { { side = "N", at = 0 }, { side = "S", at = 0 }, { side = "E", at = 0 }, { side = "W", at = 0 } },
	})
	room(core, { name = "NorthCorridor", x0 = -7, x1 = 7, z0 = -108, z1 = -42, color = hallway, open = { "N", "S" } })
	room(core, {
		name = "SouthCorridor",
		x0 = -7, x1 = 7, z0 = 42, z1 = 108,
		color = hallway,
		open = { "N", "S" },
		doors = { { side = "E", at = 62, width = DOOR, height = 10 } }, -- the start elevator (section Elevator)
	})
	room(core, {
		name = "EastCorridor",
		x0 = 42, x1 = 128, z0 = -7, z1 = 7,
		color = hallway,
		open = { "E", "W" },
		doors = { { side = "S", at = 115, width = DOOR } }, -- the Hall of Flight & Space (section Wings)
	})
	room(core, { name = "WestCorridor", x0 = -128, x1 = -42, z0 = -7, z1 = 7, color = hallway, open = { "E", "W" } })
	-- Benches against the lobby walls, clear of the doors.
	for _, x in { -28, 28 } do
		template("LevelObjects", "LobbyBench", CFrame.lookAt(Vector3.new(x, 0, -37.5), Vector3.new(x, 0, 0)), core)
		template("LevelObjects", "LobbyBench", CFrame.lookAt(Vector3.new(x, 0, 37.5), Vector3.new(x, 0, 0)), core)
	end
	core.Parent = folder
end

SECTIONS.Hall = function(folder)
	local model = room(folder, {
		name = "GreatHall",
		x0 = -60, x1 = 60, z0 = -170, z1 = -110,
		color = Color3.fromRGB(90, 80, 75),
		doors = { { side = "S", at = 0 }, { side = "E", at = -140 }, { side = "W", at = -140 }, { side = "N", at = 0 } }, -- N: Hall of Fossils
	})
	for _, x in { -54, -46, 46, 54 } do
		crate(model, x, -164, 6)
	end
	crate(model, -54, -164, 4, 6)
end

SECTIONS.Warehouse = function(folder)
	local model = room(folder, {
		name = "Warehouse",
		x0 = 130, x1 = 230, z0 = -50, z1 = 50,
		height = 46,
		color = Color3.fromRGB(85, 88, 80),
		doors = {
			{ side = "W", at = 0 },
			{ side = "N", at = 170 },
			{ side = "S", at = 215, bottom = UPPER, height = 16 }, -- mezzanine -> upper bridge
		},
	})
	-- Mezzanine on the east side, reached by a ramp along the south wall.
	box(model, "Mezzanine", 200, UPPER - T, -50, 230, UPPER, 50, FLOOR_COLOR)
	box(model, "MezzanineRail", 199, UPPER, -50, 200, UPPER + 3, 36, TRIM_COLOR, Enum.Material.Metal)
	ramp(model, "Ramp", 140, 200, 43, WIDE, 0, UPPER)
	rampRail(model, 140, 200, 35.5, 0, UPPER)
	addLights(model, 200, 230, -50, 50, UPPER - T) -- under the mezzanine
	-- Shelving against the north wall, leaving the north door clear.
	for _, x in { 140, 152, 188 } do
		template("LevelObjects", "WarehouseShelf", CFrame.lookAt(Vector3.new(x, 0, -48), Vector3.new(x, 0, 0)), model)
	end
end

SECTIONS.Offices = function(folder)
	local color = Color3.fromRGB(100, 95, 85)
	local model = room(folder, {
		name = "Offices",
		x0 = -210, x1 = -130, z0 = -50, z1 = 50,
		color = color,
		doors = { { side = "E", at = 0 }, { side = "N", at = -190, width = DOOR }, { side = "S", at = -150, width = DOOR } },
	})
	-- Partition into two offices, two doors through it.
	wallLine(model, false, -171, -169, -50, 50, 0, H, {
		{ side = "E", at = -25, width = DOOR },
		{ side = "E", at = 25, width = DOOR },
	}, color)
	for _, z in { -44, 44 } do
		template("LevelObjects", "OfficeDesk", CFrame.lookAt(Vector3.new(-202, 0, z), Vector3.new(-170, 0, z)), model)
		template("LevelObjects", "OfficeDesk", CFrame.lookAt(Vector3.new(-138, 0, z), Vector3.new(-170, 0, z)), model)
	end
end

SECTIONS.Loops = function(folder)
	local color = Color3.fromRGB(80, 85, 90)
	local loops = Instance.new("Folder")
	loops.Name = "Loops"
	-- Great Hall east -> Warehouse north
	room(loops, {
		name = "LoopEastA",
		x0 = 62, x1 = 163, z0 = -147, z1 = -133,
		color = color,
		open = { "W", "E" },
		doors = { { side = "N", at = 150 } }, -- East Asian Gallery (section Wings)
	})
	room(loops, {
		name = "LoopEastB",
		x0 = 163, x1 = 177, z0 = -147, z1 = -52,
		color = color,
		open = { "S" },
		doors = { { side = "W", at = -140 } },
	})
	-- Offices north -> Great Hall west
	room(loops, {
		name = "LoopWestA",
		x0 = -197, x1 = -183, z0 = -147, z1 = -52,
		color = color,
		open = { "S" },
		doors = { { side = "E", at = -140 } },
	})
	room(loops, {
		name = "LoopWestB",
		x0 = -183, x1 = -62, z0 = -147, z1 = -133,
		color = color,
		open = { "W", "E" },
		doors = { { side = "N", at = -150 } }, -- Arms & Armour (section Wings)
	})
	loops.Parent = folder
end

SECTIONS.Atrium = function(folder)
	local model = room(folder, {
		name = "Atrium",
		x0 = -50, x1 = 50, z0 = 110, z1 = 190,
		height = 46,
		color = Color3.fromRGB(75, 80, 95),
		doors = {
			{ side = "N", at = 0 },
			{ side = "W", at = 150 }, -- the Egyptian Hall
			{ side = "E", at = 116, width = DOOR }, -- the Hall of Flight & Space
			{ side = "S", at = 40 }, -- the Greenhouse (under the mezzanine; the ramp runs along this wall from x -30 to 30)
			{ side = "E", at = 133, bottom = UPPER, height = 16 }, -- upper bridge -> mezzanine
		},
	})
	box(model, "Mezzanine", 30, UPPER - T, 110, 50, UPPER, 190, FLOOR_COLOR)
	box(model, "MezzanineRail", 29, UPPER, 110, 30, UPPER + 3, 176, TRIM_COLOR, Enum.Material.Metal)
	ramp(model, "Ramp", -30, 30, 183, WIDE, 0, UPPER)
	rampRail(model, -30, 30, 175.5, 0, UPPER)
	addLights(model, 30, 50, 110, 190, UPPER - T)
	for _, x in { -44, -36 } do
		crate(model, x, 116, 6)
	end
end

SECTIONS.Bridge = function(folder)
	local color = Color3.fromRGB(70, 75, 82)
	local bridge = Instance.new("Folder")
	bridge.Name = "UpperBridge"
	room(bridge, {
		name = "BridgeA",
		x0 = 208, x1 = 222, z0 = 52, z1 = 140,
		y = UPPER, height = 20, slab = true,
		color = color,
		open = { "N" },
		doors = { { side = "W", at = 133, height = 16 } },
	})
	room(bridge, {
		name = "BridgeB",
		x0 = 52, x1 = 206, z0 = 126, z1 = 140,
		y = UPPER, height = 20, slab = true,
		color = color,
		open = { "W", "E" },
	})
	-- Supports down to the ground (outside the building, out of the way).
	for z = 60, 120, 30 do
		box(bridge, "Support", 206, 0, z - 1, 208, UPPER - T, z + 1, TRIM_COLOR)
		box(bridge, "Support", 222, 0, z - 1, 224, UPPER - T, z + 1, TRIM_COLOR)
	end
	for x = 70, 190, 30 do
		box(bridge, "Support", x - 1, 0, 124, x + 1, UPPER - T, 126, TRIM_COLOR)
		box(bridge, "Support", x - 1, 0, 140, x + 1, UPPER - T, 142, TRIM_COLOR)
	end
	bridge.Parent = folder
end

-- A door panel sitting closed in an opening, plus a wall button on each side.
-- `along` is the wall's direction (panel X axis). The panel and buttons are
-- templates (LevelObjects Door_Slide: 10 wide, Door_Lift: 14 wide, both 14
-- tall; DoorButton); the style picks the panel.
type DoorSpec = {
	id: string,
	label: string,
	center: Vector3, -- middle of the opening at floor level
	along: Vector3,
	style: string,
	slideSign: number?,
	buttons: { { position: Vector3, facing: Vector3 } }, -- position: on the wall face, facing: out of the wall
}

local function installDoor(parent: Instance, spec: DoorSpec)
	local model = Instance.new("Model")
	model.Name = "Door_" .. spec.id
	local normal = spec.along:Cross(Vector3.yAxis) -- right x up = back (right-handed)
	local door = template("LevelObjects", if spec.style == "Lift" then "Door_Lift" else "Door_Slide", CFrame.fromMatrix(spec.center, spec.along, Vector3.yAxis, normal), model)
	local panel = door and tagged(door, DOOR_TAG)
	if panel then
		panel:SetAttribute("DoorId", spec.id)
		panel:SetAttribute("Style", spec.style)
		panel:SetAttribute("SlideSign", spec.slideSign or 1)
	end
	for i, button in spec.buttons do
		-- The button template's pivot is its back plate's wall side, 0.2 behind the face point.
		local back = button.position - button.facing * 0.2
		local copy = template("LevelObjects", "DoorButton", CFrame.lookAt(back, back + button.facing), model)
		local knob = copy and tagged(copy, DOOR_BUTTON_TAG)
		if copy and knob then
			copy.Name = "Button" .. i
			knob:SetAttribute("DoorId", spec.id)
			knob:SetAttribute("Label", spec.label)
		end
	end
	model.Parent = parent
end

SECTIONS.Doors = function(folder)
	local doors = Instance.new("Folder")
	doors.Name = "Doors"
	local BUTTON_Y = 4.5
	local X, Z = Vector3.xAxis, Vector3.zAxis
	-- Offices: partition doors (wall x[-171,-169]) slide; buttons on both faces, beside the door.
	for _, z in { -25, 25 } do
		installDoor(doors, {
			id = "Office" .. (if z < 0 then "North" else "South"),
			label = "Office door",
			center = Vector3.new(-170, 0, z),
			along = Z,
			style = "Slide",
			slideSign = -1, -- toward -Z... into the partition wall beside it
			buttons = {
				{ position = Vector3.new(-171.05, BUTTON_Y, z + DOOR / 2 + 2), facing = -X },
				{ position = Vector3.new(-168.95, BUTTON_Y, z + DOOR / 2 + 2), facing = X },
			},
		})
	end
	-- Offices north door (wall z[-52,-50]) into the west loop corridor.
	installDoor(doors, {
		id = "OfficeExit",
		label = "Office exit",
		center = Vector3.new(-190, 0, -51),
		along = X,
		style = "Slide",
		slideSign = 1,
		buttons = {
			{ position = Vector3.new(-196.3, BUTTON_Y, -52.05), facing = -Z }, -- corridor side
			{ position = Vector3.new(-197, BUTTON_Y, -49.95), facing = Z }, -- office side
		},
	})
	-- Great Hall east and west openings (14 wide) lift like shutters.
	for _, side in { 1, -1 } do
		local wallX = 61 * side
		installDoor(doors, {
			id = if side > 0 then "HallEast" else "HallWest",
			label = "Shutter",
			center = Vector3.new(wallX, 0, -140),
			along = Z,
			style = "Lift",
			buttons = {
				{ position = Vector3.new(wallX - 1.05 * side, BUTTON_Y, -149), facing = Vector3.new(-side, 0, 0) }, -- hall side
				{ position = Vector3.new(64 * side, BUTTON_Y, -146.95), facing = Z }, -- corridor side wall
			},
		})
	end
	doors.Parent = folder
end

-- Painting spots: a point on a wall's room-facing surface and the direction out of the wall.
local PAINTING_Y = 8
local PAINTING_SPOTS: { { Vector3 } } = {
	-- Lobby (doors in the middle of each wall)
	{ Vector3.new(-22, PAINTING_Y, -40), Vector3.zAxis }, { Vector3.new(22, PAINTING_Y, -40), Vector3.zAxis },
	{ Vector3.new(-22, PAINTING_Y, 40), -Vector3.zAxis }, { Vector3.new(22, PAINTING_Y, 40), -Vector3.zAxis },
	{ Vector3.new(-40, PAINTING_Y, -22), Vector3.xAxis }, { Vector3.new(-40, PAINTING_Y, 22), Vector3.xAxis },
	{ Vector3.new(40, PAINTING_Y, -22), -Vector3.xAxis }, { Vector3.new(40, PAINTING_Y, 22), -Vector3.xAxis },
	-- Great Hall
	{ Vector3.new(-40, PAINTING_Y, -170), Vector3.zAxis }, { Vector3.new(-14, PAINTING_Y, -170), Vector3.zAxis },
	{ Vector3.new(14, PAINTING_Y, -170), Vector3.zAxis }, { Vector3.new(40, PAINTING_Y, -170), Vector3.zAxis },
	{ Vector3.new(-30, PAINTING_Y, -110), -Vector3.zAxis }, { Vector3.new(30, PAINTING_Y, -110), -Vector3.zAxis },
	-- Warehouse
	{ Vector3.new(130, PAINTING_Y, -26), Vector3.xAxis }, { Vector3.new(130, PAINTING_Y, 26), Vector3.xAxis },
	-- Offices
	{ Vector3.new(-210, PAINTING_Y, -20), Vector3.xAxis }, { Vector3.new(-210, PAINTING_Y, 20), Vector3.xAxis },
	{ Vector3.new(-130, PAINTING_Y, -26), -Vector3.xAxis }, { Vector3.new(-130, PAINTING_Y, 26), -Vector3.xAxis },
	-- Atrium
	{ Vector3.new(-50, PAINTING_Y, 130), Vector3.xAxis }, -- (z 150 is the Egyptian Hall door)
	{ Vector3.new(-25, PAINTING_Y, 110), Vector3.zAxis }, { Vector3.new(18, PAINTING_Y, 110), Vector3.zAxis },
	-- Corridors
	{ Vector3.new(70, PAINTING_Y, -7), Vector3.zAxis }, { Vector3.new(100, PAINTING_Y, 7), -Vector3.zAxis },
	{ Vector3.new(-70, PAINTING_Y, 7), -Vector3.zAxis }, { Vector3.new(-100, PAINTING_Y, -7), Vector3.zAxis },
	{ Vector3.new(-7, PAINTING_Y, -75), Vector3.xAxis }, { Vector3.new(7, PAINTING_Y, -90), -Vector3.xAxis },
	{ Vector3.new(7, PAINTING_Y, 80), -Vector3.xAxis }, { Vector3.new(-7, PAINTING_Y, 90), Vector3.xAxis },
	{ Vector3.new(110, PAINTING_Y, -133), -Vector3.zAxis }, { Vector3.new(-120, PAINTING_Y, -147), Vector3.zAxis },
}
local HIDING_COUNT = 7
local PAINTING_SCALES = { 0.8, 1, 1.3, 1.6 } -- small, medium, large, extra large
local NOOK_SIZE = Vector3.new(3.2, 2.4, 1.3) -- width, height, depth into the wall

-- Cut a recess into whatever wall is behind `face` (CSG), returning the new wall.
local function cutNook(face: Vector3, normal: Vector3, levelFolder: Instance): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { levelFolder }
	local hit = Workspace:Raycast(face + normal * 0.5, -normal * 2, params)
	local wall = hit and hit.Instance
	if not (wall and wall:IsA("BasePart")) then
		return false
	end
	local center = face - normal * (NOOK_SIZE.Z / 2) + Vector3.new(0, -0.5, 0)
	local cutter = Instance.new("Part")
	cutter.Size = Vector3.new(NOOK_SIZE.X, NOOK_SIZE.Y, NOOK_SIZE.Z + 0.02)
	cutter.CFrame = CFrame.lookAt(center, center + normal)
	cutter.Anchored = true
	local ok, result = pcall(function()
		return wall:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
	end)
	cutter:Destroy()
	if not ok or result == nil then
		warn("nook cut failed:", result)
		return false
	end
	local union = result :: UnionOperation
	union.Name = wall.Name
	union.Anchored = true
	union.UsePartColor = true
	union.Color = wall.Color
	union.Material = wall.Material
	union.Parent = wall.Parent
	wall:Destroy()
	return true
end

-- Plaque text under each painting: { title, credit } by decal name.
local PLAQUE_TITLES: { [string]: { string } } = {
	Abramowicz_StudyOfAWoman = { "Study of a Woman in a Bonnet", "Bronisław Abramowicz, 1885" },
	Ajdukiewicz_PortraitOfMaria = { "Portrait of Maria", "Zygmunt Ajdukiewicz, 1903" },
	Grutzner_Falstaff = { "Falstaff", "Eduard von Grützner" },
	Landscape_AbstractK13 = { "Abstract Landscape", "Oil on canvas" },
	Landscape_Antique = { "Pastoral Landscape", "Unknown artist" },
	Landscape_FoggyTrees = { "Trees in Fog", "Oil on canvas" },
	Matejko_MariaWaleria = { "Portrait of Maria Waleria", "Jan Matejko, 1882" },
	Matejko_OldMan = { "Head of an Old Man", "Jan Matejko, 1858" },
	Rembrandt_1 = { "Study of a Man", "After Rembrandt" },
	Rembrandt_3 = { "Portrait Study", "After Rembrandt" },
	Rembrandt_SelfPortrait1660 = { "Self-Portrait", "Rembrandt, 1660" },
	YoungWoman1884 = { "Young Woman", "1884" },
}

-- Make one framed artwork carryable (Simulation/Carry): weld its parts to `root`, give
-- every part the same CarryId, collide in the "Carryable" group (never with characters,
-- see CarryService), and tag the root. It stays anchored on the wall until lifted.
local function makeCarryable(holder: Instance, root: BasePart, id: string, size: number)
	local physics = game:GetService("PhysicsService")
	if not physics:IsCollisionGroupRegistered("Carryable") then
		physics:RegisterCollisionGroup("Carryable")
	end
	for _, p in holder:GetDescendants() do
		if p:IsA("BasePart") then
			p.CanCollide = true
			p.CanQuery = true
			p.CollisionGroup = "Carryable"
			p:SetAttribute("CarryId", id)
			if p ~= root then
				local weld = Instance.new("WeldConstraint")
				weld.Part0 = root
				weld.Part1 = p
				weld.Parent = p
			end
		end
	end
	root:SetAttribute("CarrySize", math.floor(size * 10 + 0.5) / 10)
	root:SetAttribute("CarriedBy", 0)
	root:SetAttribute("Lifted", false)
	CollectionService:AddTag(root, (Tags :: any).Carryable or "Carryable")
end

-- A framed painting (LevelObjects Painting_Portrait / Painting_Landscape:
-- frame and canvas in an inner "Painting" model that PaintingService drops,
-- plus the brass plaque and picture light), hung on the wall at `face`.
local function hangPainting(parent: Instance, index: number, face: Vector3, normal: Vector3, decal: Decal, hides: boolean, scale: number)
	local landscape = string.sub(decal.Name, 1, 10) == "Landscape_"
	local model = template("LevelObjects", if landscape then "Painting_Landscape" else "Painting_Portrait", CFrame.lookAt(face, face + normal), nil)
	local frame = model and tagged(model, PAINTING_TAG)
	local canvas = model and model:FindFirstChild("Canvas", true)
	if not (model and frame and canvas) then
		return
	end
	model.Name = string.format("Painting_%02d", index)
	if scale ~= 1 then
		model:ScaleTo(model:GetScale() * scale) -- about its pivot on the wall face
	end
	for _, old in canvas:GetChildren() do
		if old:IsA("Decal") then
			old:Destroy()
		end
	end
	local image = decal:Clone()
	image.Face = Enum.NormalId.Front
	image.Parent = canvas
	-- Every painting has its own title (ArtTitles): a repeat of a decal becomes a workshop piece.
	local Titles = require((ServerStorage:FindFirstChild("Source") :: any).Level.ArtTitles) :: any
	local known = PLAQUE_TITLES[decal.Name] or { decal.Name, "" }
	local credit = known[2] or ""
	local shown = Titles.Unique(known[1], string.match(credit, "^(.-),") or credit, string.match(credit, ",%s*(.+)$") or "")
	local creditLine = shown.Artist .. (if shown.Date ~= "" then ", " .. shown.Date else "")
	frame:SetAttribute("Title", string.sub(shown.Title, 1, 48))
	frame:SetAttribute("Artist", string.sub(shown.Artist, 1, 48))
	if hides then
		frame:SetAttribute("HidesNook", true)
		frame:SetAttribute("NookId", string.format("Nook%02d", index))
	end
	if frame:IsA("BasePart") and frame.Parent then
		for _, old in frame.Parent:GetDescendants() do -- the template's own welds: makeCarryable rewelds everything to the frame
			if old:IsA("WeldConstraint") then
				old:Destroy()
			end
		end
		makeCarryable(frame.Parent, frame, string.format("Painting%02d", index), math.max(frame.Size.X, frame.Size.Y))
	end
	local title = { shown.Title, creditLine }
	local plaque = model:FindFirstChild("Plaque")
	local gui = plaque and plaque:FindFirstChildWhichIsA("SurfaceGui")
	if gui then
		for i, labelName in { "Title", "Credit" } do
			local label = gui:FindFirstChild(labelName)
			if label and label:IsA("TextLabel") then
				label.Text = title[i] or ""
			end
		end
	end
	model.Parent = parent
end

-- The nook's dark lining stays here (it lines this wall's CSG cut); the bars are
-- LevelObjects GoldBar templates standing on the nook floor, fronts out of the wall.
local function fillNook(parent: Instance, index: number, face: Vector3, normal: Vector3, bars: number)
	local model = Instance.new("Model")
	model.Name = string.format("Nook_%02d", index)
	local back = face - normal * (NOOK_SIZE.Z - 0.03) + Vector3.new(0, -0.5, 0)
	local lining = part(model, "Back", Vector3.new(NOOK_SIZE.X, NOOK_SIZE.Y, 0.05), CFrame.lookAt(back, back + normal), Color3.fromRGB(30, 26, 24), Enum.Material.Fabric)
	lining.CanCollide = false
	local floorY = face.Y - 0.5 - NOOK_SIZE.Y / 2
	local across = normal:Cross(Vector3.yAxis)
	for i = 1, bars do
		local offset = (i - (bars + 1) / 2) * 0.95
		local foot = Vector3.new(face.X, floorY, face.Z) - normal * (NOOK_SIZE.Z / 2) + across * offset
		local copy = template("LevelObjects", "GoldBar", CFrame.lookAt(foot, foot + normal), model)
		local bar = copy and tagged(copy, GOLD_BAR_TAG)
		if bar then
			bar:SetAttribute("NookId", string.format("Nook%02d", index))
		end
	end
	model.Parent = parent
end

SECTIONS.Paintings = function(folder)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local library = assets and assets:FindFirstChild("Paintings")
	assert(library, "ReplicatedStorage.Assets.Paintings (painting decals) is missing")
	local decals: { Decal } = {}
	for _, child in library:GetChildren() do
		if child:IsA("Decal") then
			table.insert(decals, child)
		end
	end
	table.sort(decals, function(a, b)
		return a.Name < b.Name
	end)
	assert(#decals > 0, "no painting decals")
	;(require((ServerStorage:FindFirstChild("Source") :: any).Level.ArtTitles) :: any).Reset()

	-- Only walls that survive the relayout (MuseumPlan): the old corridors are gone,
	-- so their spots would take gold nooks with them.
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local spots: { { Vector3 } } = {}
	for _, spot in PAINTING_SPOTS do
		if Plan.MoveOf(spot[1]) then
			table.insert(spots, spot)
		end
	end
	local rng = Random.new(7) -- same layout every build
	local order = {}
	for i = 1, #spots do
		order[i] = i
	end
	rng:Shuffle(order)
	local hiding: { [number]: boolean } = {}
	for i = 1, math.min(HIDING_COUNT, #order) do
		hiding[order[i]] = true
	end

	local paintings = Instance.new("Folder")
	paintings.Name = "Paintings"
	paintings.Parent = folder
	local sizes = Random.new(11) -- its own stream, so the layout above stays the same
	local gold = (require((ServerStorage:FindFirstChild("Source") :: any).Level.LevelFeatures:Clone()) :: any).GoldNooks == true
	for index, spot in spots do
		local face, normal = spot[1], spot[2]
		local hides = gold and hiding[index] == true and cutNook(face, normal, folder)
		-- Small, medium or large; a hiding painting is never small (it must cover its nook).
		local scale = PAINTING_SCALES[sizes:NextInteger(if hiding[index] then 2 else 1, #PAINTING_SCALES)]
		hangPainting(paintings, index, face, normal, decals[(index - 1) % #decals + 1], hides, scale)
		if hiding[index] then
			local bars = rng:NextInteger(1, 3) -- drawn either way, so the layout stays the same
			if hides then
				fillNook(paintings, index, face, normal, bars)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Museum: plaques and picture lights for every painting, the Great Hall as
-- the main gallery (statues, busts, display cases, benches, rope lines, a
-- runner), and a few pieces in the Lobby, Atrium and Offices. Props are
-- solid (plinths, cases, benches, posts) but stay off doorway lanes and the
-- hall's E-W and N-S aisles. Statue meshes are non-colliding; their plinth
-- is the collider. Models come from ReplicatedStorage.Assets.MuseumProps
-- (Creator Store, checked: no scripts; plus CC0 props from Poly Haven and
-- Poly Pizza uploaded by the team, listed with their asset ids in
-- assets/models/museum/CREDITS.md).
---------------------------------------------------------------------------
local BRASS = Color3.fromRGB(176, 140, 72)
local MARBLE = Color3.fromRGB(222, 219, 210)
local DARK_WOOD = Color3.fromRGB(60, 40, 26)
local VELVET = Color3.fromRGB(120, 20, 28)

local function worldBounds(root: Instance): (Vector3, Vector3)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	local parts = root:GetDescendants()
	table.insert(parts, root)
	for _, d in parts do
		if d:IsA("BasePart") and d.Name ~= "Root" and d.Name ~= "PromptLocation" then -- a template's helper parts aren't its shape
			local half = d.Size / 2
			for _, corner in { Vector3.new(-1, -1, -1), Vector3.new(-1, -1, 1), Vector3.new(-1, 1, -1), Vector3.new(-1, 1, 1), Vector3.new(1, -1, -1), Vector3.new(1, -1, 1), Vector3.new(1, 1, -1), Vector3.new(1, 1, 1) } do
				local point = d.CFrame:PointToWorldSpace(half * corner)
				lo = lo:Min(point)
				hi = hi:Max(point)
			end
		end
	end
	return lo, hi
end

-- Horizontal unit direction from (x, z) toward (tx, tz): which way a prop should face.
local function toward(x: number, z: number, tx: number, tz: number): Vector3
	return Vector3.new(tx - x, 0, tz - z).Unit
end

-- `direction` turned by `degrees` about the vertical (positive = counter-clockwise seen from above).
local function turned(direction: Vector3, degrees: number): Vector3
	return CFrame.Angles(0, math.rad(degrees), 0):VectorToWorldSpace(direction)
end

-- A MuseumProps template with its front toward `facing`, scaled to `height`
-- (and to fit `maxFootprint`), standing centred on `top`.
local function placeProp(parent: Instance, name: string, top: Vector3, height: number, facing: Vector3, maxFootprint: number?): Vector3?
	local model = template(exhibitSet(name), name, CFrame.lookAt(top, top + facing), nil)
	if not model then
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
		end
	end
	local lo, hi = worldBounds(model)
	local factor = height / (hi.Y - lo.Y)
	if maxFootprint then
		factor = math.min(factor, maxFootprint / math.max(hi.X - lo.X, hi.Z - lo.Z))
	end
	model:ScaleTo(model:GetScale() * factor)
	lo, hi = worldBounds(model)
	model:PivotTo(model:GetPivot() + Vector3.new(top.X - (lo.X + hi.X) / 2, top.Y - lo.Y, top.Z - (lo.Z + hi.Z) / 2))
	model.Parent = parent
	return hi - lo
end

-- Returns the plinth's half-width at its base (it grows to fit the prop).
local function plinth(parent: Instance, x: number, z: number, height: number, prop: string, propHeight: number, facing: Vector3): number
	local group = Instance.new("Model")
	group.Name = "Plinth_" .. prop
	group.Parent = parent
	local size = placeProp(group, prop, Vector3.new(x, height, z), propHeight, facing) or Vector3.new(2, 0, 2)
	local w = math.max(2.4, math.max(size.X, size.Z) + 0.8)
	box(group, "Base", x - w / 2 - 0.3, 0, z - w / 2 - 0.3, x + w / 2 + 0.3, 0.4, z + w / 2 + 0.3, MARBLE, Enum.Material.Marble)
	box(group, "Column", x - w / 2, 0.4, z - w / 2, x + w / 2, height - 0.3, z + w / 2, MARBLE, Enum.Material.Marble)
	box(group, "Cap", x - w / 2 - 0.2, height - 0.3, z - w / 2 - 0.2, x + w / 2 + 0.2, height, z + w / 2 + 0.2, MARBLE, Enum.Material.Marble)
	if propHeight >= 6 then
		-- Big statues get an uplight from small brass lamps at the plinth's front corners.
		local across = facing:Cross(Vector3.yAxis)
		for _, s in { -1, 1 } do
			local lampPos = Vector3.new(x, 0.3, z) + (facing + across * s) * (w / 2 + 0.9)
			local lamp = part(group, "Uplight", Vector3.new(0.6, 0.6, 0.6), CFrame.lookAt(lampPos, Vector3.new(x, height + propHeight * 0.6, z)), BRASS, Enum.Material.Metal)
			lamp.CanCollide = false
			local light = Instance.new("SpotLight")
			light.Face = Enum.NormalId.Front
			light.Angle = 60
			light.Range = propHeight + 8
			light.Brightness = 8
			light.Color = Color3.fromRGB(255, 225, 185)
			light.Shadows = true
			light.Parent = lamp
		end
	end
	return w / 2 + 0.3
end

local function displayCase(parent: Instance, x: number, z: number, prop: string, propHeight: number, facing: Vector3)
	local group = Instance.new("Model")
	group.Name = "Case_" .. prop
	group.Parent = parent
	box(group, "Cabinet", x - 1.6, 0, z - 1.6, x + 1.6, 3, z + 1.6, DARK_WOOD, Enum.Material.Wood)
	box(group, "Trim", x - 1.7, 2.9, z - 1.7, x + 1.7, 3.1, z + 1.7, BRASS, Enum.Material.Metal)
	placeProp(group, prop, Vector3.new(x, 3.1, z), propHeight, facing, 2.3)
	local glass = part(group, "Glass", Vector3.new(3, 2.8, 3), CFrame.new(x, 4.5, z), Color3.fromRGB(200, 225, 230), Enum.Material.Glass)
	glass.Transparency = 0.75
	glass.CastShadow = false
	box(group, "Lid", x - 1.6, 5.9, z - 1.6, x + 1.6, 6.05, z + 1.6, BRASS, Enum.Material.Metal)
end

-- A gallery bench (LevelObjects GalleryBench, 8 long across its front).
local function bench(parent: Instance, x: number, z: number, facing: Vector3)
	local at = Vector3.new(x, 0, z)
	template("LevelObjects", "GalleryBench", CFrame.lookAt(at, at + facing), parent)
end

-- Brass posts with a velvet rope between them (posts solid, rope not).
local function ropeLine(parent: Instance, from: Vector3, to: Vector3, spacing: number)
	local group = Instance.new("Model")
	group.Name = "RopeLine"
	group.Parent = parent
	local count = math.max(1, math.round((to - from).Magnitude / spacing))
	local last: Vector3? = nil
	for i = 0, count do
		local at = from:Lerp(to, i / count)
		local base = part(group, "PostBase", Vector3.new(0.2, 1.2, 1.2), CFrame.new(at.X, 0.1, at.Z) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal)
		base.Shape = Enum.PartType.Cylinder
		local pole = part(group, "Post", Vector3.new(3, 0.3, 0.3), CFrame.new(at.X, 1.7, at.Z) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal)
		pole.Shape = Enum.PartType.Cylinder
		local knob = part(group, "Knob", Vector3.new(0.5, 0.5, 0.5), CFrame.new(at.X, 3.3, at.Z), BRASS, Enum.Material.Metal)
		knob.Shape = Enum.PartType.Ball
		local top = Vector3.new(at.X, 3, at.Z)
		if last then
			local mid = (last + top) / 2 - Vector3.new(0, 0.25, 0)
			local rope = part(group, "Rope", Vector3.new((top - last).Magnitude, 0.22, 0.22), CFrame.lookAt(mid, mid + (top - last)) * CFrame.Angles(0, math.pi / 2, 0), VELVET, Enum.Material.Fabric)
			rope.Shape = Enum.PartType.Cylinder
			rope.CanCollide = false
			rope.CastShadow = false
		end
		last = top
	end
end

SECTIONS.Museum = function(folder)
	local old = folder:FindFirstChild("Museum")
	if old then
		old:Destroy()
	end
	local museum = Instance.new("Folder")
	museum.Name = "Museum"

	-- Great Hall gallery: x[-60,60] z[-170,-110]; doors S (x=0) and E/W (z=-140).
	-- Aisles left clear: N-S x[-7,7] and E-W z[-148,-132].
	local hall = Instance.new("Model")
	hall.Name = "GreatHallGallery"
	hall.Parent = museum
	box(hall, "Runner", -4, 0, -166, 4, 0.06, -111, VELVET, Enum.Material.Fabric)
	local runner = hall:FindFirstChild("Runner") :: BasePart
	runner.CanCollide = false
	runner.CanQuery = false
	plinth(hall, -30, -157, 1.6, "Statue_ParthenonScan", 11, Vector3.zAxis) -- facing the south door
	plinth(hall, 30, -157, 1.6, "Statue_Aphrodite", 9, Vector3.zAxis)
	plinth(hall, -12, -114, 4, "Bust_Greek", 2.6, -Vector3.zAxis) -- facing into the hall
	plinth(hall, 12, -114, 4, "Bust_Marble", 2.6, -Vector3.zAxis)
	displayCase(hall, -30, -123, "Vase_Ancient", 2.2, -Vector3.zAxis) -- facing the E-W aisle
	displayCase(hall, 30, -123, "Vase_Chinese", 2.2, -Vector3.zAxis)
	displayCase(hall, -46, -123, "Vase_Tall", 2.2, -Vector3.zAxis)
	displayCase(hall, 46, -123, "Vase_Brass02", 2.2, -Vector3.zAxis)
	bench(hall, -18, -152, Vector3.zAxis)
	bench(hall, 18, -152, Vector3.zAxis)
	ropeLine(hall, Vector3.new(-40, 0, -165.5), Vector3.new(-7, 0, -165.5), 6)
	ropeLine(hall, Vector3.new(7, 0, -165.5), Vector3.new(40, 0, -165.5), 6)

	-- Lobby corners (clear of the four doors and the benches).
	local lobby = Instance.new("Model")
	lobby.Name = "LobbyPieces"
	lobby.Parent = museum
	plinth(lobby, -35, -32, 3, "Vase_Tall", 3, toward(-35, -32, 0, 0)) -- facing the island
	plinth(lobby, 35, -32, 3, "Vase_Chinese", 2.6, toward(35, -32, 0, 0))
	plinth(lobby, -35, 32, 3, "Statue_Cat", 2.6, toward(-35, 32, 0, 0))
	plinth(lobby, 35, 32, 3, "Vase_Tall", 3, toward(35, 32, 0, 0))

	-- Atrium: one big statue under the open ceiling, one case.
	local atrium = Instance.new("Model")
	atrium.Name = "AtriumPieces"
	atrium.Parent = museum
	plinth(atrium, -22, 150, 2, "Statue_RomanticWealth", 10, toward(-22, 150, 0, 110)) -- facing the north door
	displayCase(atrium, 14, 140, "Vase_Brass03", 2.2, toward(14, 140, 0, 110))

	-- Offices: a case in the east one (the west office is the curator's study, section Exhibits).
	local offices = Instance.new("Model")
	offices.Name = "OfficePieces"
	offices.Parent = museum
	displayCase(offices, -150, -32, "Vase_Chinese", 2.2, toward(-150, -32, -130, 0)) -- facing the east door

	museum.Parent = folder
end

---------------------------------------------------------------------------
-- Landmarks (level design pass 1): rooms that had no hero prop get one, built
-- so it also gives hiding spots.
--   Lobby: a reception island (half-height desks, E/W gaps wide enough for the
--          ball) around a clock column under a downlight; it also breaks the
--          straight lines between the four doors.
--   Warehouse: a rusted shipping container under a cold work lamp, plus crate
--          clusters (full and half height) with ball-sized gaps between them.
---------------------------------------------------------------------------
local CRATE_COLOR = Color3.fromRGB(110, 85, 60)

-- Both are LevelObjects templates (edit them in the Assets place). Placed where
-- the pass-1 versions stood: the island around the lobby's centre, the yard's
-- container and crate clusters in the warehouse clear of its doors and ramp foot.
local LOBBY_ISLAND_AT = CFrame.new(0, 0, 0)
local WAREHOUSE_YARD_AT = CFrame.new(180, 0, -4)

SECTIONS.Landmarks = function(folder)
	local old = folder:FindFirstChild("Landmarks")
	if old then
		old:Destroy()
	end
	local landmarks = Instance.new("Folder")
	landmarks.Name = "Landmarks"
	template("LevelObjects", "LobbyIsland", LOBBY_ISLAND_AT, landmarks)
	template("LevelObjects", "WarehouseYard", WAREHOUSE_YARD_AT, landmarks)
	landmarks.Parent = folder
end

---------------------------------------------------------------------------
-- Exhibits (level design pass 2): the CC0 museum props (assets/models/museum)
-- give three rooms a sub-theme and a hero piece.
--   Offices: the curator's study. A desk island under a green banker's lamp
--            (half-height hiding, the room's landmark) with the curator's
--            curios on it, and two trophy heads on tall plinths by the west wall.
--   Atrium: a bronze sculpture court. Three low plinths (half-height hiding)
--           with the ray, whale and shark, ball-sized gaps between them, and
--           a vase on a round column under the mezzanine.
--   Warehouse: the deaccessioned store. Statues on pallets waiting to be
--              shipped (full-height cover), a crate of framed paintings, and
--              one statue knocked over (a trace that something came through).
-- Statue meshes never collide (placeProp); plinths, pallets and invisible
-- colliders do. Everything stays clear of doorway lanes, ramps, paintings
-- and the hiding spots.
---------------------------------------------------------------------------
local CURATOR_DESK_AT = CFrame.new(-191, 0, 2)
local BRONZE_BASE = Color3.fromRGB(48, 44, 40)

-- A prop facing `facing` on a box plinth; `front` (unit, horizontal) adds a brass uplight on that side.
local function exhibitBase(parent: Instance, x: number, z: number, height: number, prop: string, propHeight: number, facing: Vector3, maxFootprint: number?, front: Vector3?, color: Color3?, material: Enum.Material?): Model
	local group = Instance.new("Model")
	group.Name = "Base_" .. prop
	group.Parent = parent
	local size = placeProp(group, prop, Vector3.new(x, height, z), propHeight, facing, maxFootprint) or Vector3.new(2, 0, 2)
	local w = math.max(2.4, math.max(size.X, size.Z) + 0.8)
	local c, m = color or MARBLE, material or Enum.Material.Marble
	box(group, "Base", x - w / 2 - 0.3, 0, z - w / 2 - 0.3, x + w / 2 + 0.3, 0.4, z + w / 2 + 0.3, c, m)
	box(group, "Column", x - w / 2, 0.4, z - w / 2, x + w / 2, height - 0.3, z + w / 2, c, m)
	box(group, "Cap", x - w / 2 - 0.2, height - 0.3, z - w / 2 - 0.2, x + w / 2 + 0.2, height, z + w / 2 + 0.2, c, m)
	if front then
		local lampPos = Vector3.new(x, 0.3, z) + front * (w / 2 + 1.4)
		local lamp = part(group, "Uplight", Vector3.new(0.6, 0.6, 0.6), CFrame.lookAt(lampPos, Vector3.new(x, height + propHeight * 0.6, z)), BRASS, Enum.Material.Metal)
		lamp.CanCollide = false
		lamp.CastShadow = false
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Angle = 55
		light.Range = height + propHeight + 8
		light.Brightness = 6
		light.Color = Color3.fromRGB(255, 225, 185)
		light.Shadows = true
		light.Parent = lamp
	end
	return group
end

-- An invisible solid block standing in for a non-colliding statue mesh.
local function collider(parent: Instance, x: number, z: number, w: number, d: number, y0: number, y1: number)
	local c = part(parent, "Collider", Vector3.new(math.max(w, 0.5), math.max(y1 - y0, 0.5), math.max(d, 0.5)), CFrame.new(x, (y0 + y1) / 2, z), Color3.new(1, 1, 1))
	c.Transparency = 1
	c.CastShadow = false
end

-- A clip lamp (LevelObjects ClipLamp) centred on `at`, its front aimed at
-- `target`: a small warm pool, so the store reads in the dark.
local function clipLamp(parent: Instance, at: Vector3, target: Vector3)
	local model = template("LevelObjects", "ClipLamp", CFrame.lookAt(at, target), nil)
	if model then
		local box_ = model:GetBoundingBox()
		model:PivotTo(CFrame.lookAt(at, target) * box_:ToObjectSpace(model:GetPivot()))
		model.Parent = parent
	end
end

-- A statue standing on a shipping pallet (the warehouse's waiting exhibits).
local function palletStatue(parent: Instance, x: number, z: number, prop: string, propHeight: number, facing: Vector3, maxFootprint: number)
	local group = Instance.new("Model")
	group.Name = "Pallet_" .. prop
	group.Parent = parent
	box(group, "Pallet", x - 3, 0, z - 3, x + 3, 0.6, z + 3, CRATE_COLOR, Enum.Material.WoodPlanks)
	local size = placeProp(group, prop, Vector3.new(x, 0.6, z), propHeight, facing, maxFootprint) or Vector3.new(2, propHeight, 2)
	collider(group, x, z, math.min(size.X, 5) * 0.7, math.min(size.Z, 5) * 0.7, 0.6, 0.6 + size.Y * 0.9)
end

-- The same, knocked onto its side off its pallet.
local function toppledStatue(parent: Instance, x: number, z: number, prop: string, propHeight: number, facing: Vector3)
	local group = Instance.new("Model")
	group.Name = "Toppled_" .. prop
	group.Parent = parent
	box(group, "Pallet", x - 3, 0, z - 9, x + 3, 0.6, z - 3, CRATE_COLOR, Enum.Material.WoodPlanks)
	placeProp(group, prop, Vector3.new(x, 0, z), propHeight, facing)
	local statue = group:FindFirstChild(prop)
	if statue and statue:IsA("Model") then
		local lo, hi = worldBounds(statue)
		local centre = (lo + hi) / 2
		statue:PivotTo(CFrame.new(centre) * CFrame.Angles(0, 0, math.rad(84)) * CFrame.new(-centre) * statue:GetPivot())
		lo, hi = worldBounds(statue)
		statue:PivotTo(statue:GetPivot() + Vector3.new(x - (lo.X + hi.X) / 2, -lo.Y, z - (lo.Z + hi.Z) / 2))
		lo, hi = worldBounds(statue)
		collider(group, x, z, (hi.X - lo.X) * 0.8, (hi.Z - lo.Z) * 0.6, 0, (hi.Y - lo.Y) * 0.8)
	end
end

local function curatorStudy(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "CuratorStudy"
	model.Parent = parent
	-- West office x[-210,-171]. The desk island (LevelObjects CuratorDesk: desk,
	-- blotter, banker's lamp and the curator's curios, the room's landmark) stands
	-- clear of the crawlspace (z -15..-9) and both partition doors.
	template("LevelObjects", "CuratorDesk", CURATOR_DESK_AT, model)
	-- Trophy heads on tall plinths by the west wall, between the paintings and the desks.
	exhibitBase(model, -207, -30, 4.5, "Head_Bull", 2.6, Vector3.xAxis, 3, Vector3.xAxis, DARK_WOOD, Enum.Material.Wood)
	exhibitBase(model, -207, 30, 4.5, "Head_Horse", 2.6, Vector3.xAxis, 3, Vector3.xAxis, DARK_WOOD, Enum.Material.Wood)
end

local function bronzeCourt(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "BronzeCourt"
	model:SetAttribute("Landmark", true)
	model.Parent = parent
	-- Between the N door lane and the ramp (rail at z 175.5); gaps of 8+ for the ball.
	-- All three face the north door, the whale and shark turned a little as if swimming past.
	exhibitBase(model, -10, 162, 2.8, "Statue_BronzeRay", 3.2, -Vector3.zAxis, 5, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(model, 8, 163, 2.8, "Statue_BronzeWhale", 5, turned(-Vector3.zAxis, 25), 7.5, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(model, 28, 161, 2.8, "Statue_BronzeShark", 3.2, turned(-Vector3.zAxis, -25), 6, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	-- A vase on a round column under the mezzanine.
	local pedestal = Instance.new("Model")
	pedestal.Name = "ColumnVase"
	pedestal.Parent = model
	local colSize = placeProp(pedestal, "Column_Round", Vector3.new(40, 0, 124), 3.4, toward(40, 124, 0, 110), 2.6) or Vector3.new(2.6, 3.4, 2.6)
	collider(pedestal, 40, 124, colSize.X * 0.8, colSize.Z * 0.8, 0, colSize.Y)
	placeProp(pedestal, "Vase_Ceramic", Vector3.new(40, colSize.Y, 124), 2.4, toward(40, 124, 0, 110), 1.8)
end

local function deaccessionStore(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "DeaccessionStore"
	model.Parent = parent
	-- South-west, clear of the west door lane, cabinet 6 and the ramp foot (x 140, z 36..50).
	-- The waiting statues all face the west door: the first thing a player meets coming in.
	palletStatue(model, 148, 24, "Statue_StagLow", 7, toward(148, 24, 130, 0), 5)
	-- A crate of framed paintings beside it, two frames leaning on its east face.
	box(model, "Crate", 154, 0, 22, 158, 4, 28, CRATE_COLOR, Enum.Material.WoodPlanks)
	local frames = Instance.new("Model")
	frames.Name = "LeaningFrames"
	frames.Parent = model
	for i, spec in { { "Frame_Hanging", 23.5, 3.6 }, { "Frame_Fancy", 26.5, 3.2 } } do
		placeProp(frames, spec[1], Vector3.new(158.6 + i * 0.25, 0, spec[2]), spec[3], Vector3.xAxis, 3) -- faces out from the crate
		local f = frames:FindFirstChild(spec[1])
		if f and f:IsA("Model") then
			local lo, hi = worldBounds(f)
			local foot = Vector3.new((lo.X + hi.X) / 2, lo.Y, (lo.Z + hi.Z) / 2)
			f:PivotTo(CFrame.new(foot) * CFrame.Angles(0, 0, math.rad(-12)) * CFrame.new(-foot) * f:GetPivot())
		end
	end
	-- Centre east, between the container and the mezzanine crates.
	palletStatue(model, 188, -8, "Statue_HorseLow", 7, toward(188, -8, 130, 0), 6)
	toppledStatue(model, 197, -1, "Statue_FoxLow", 4.5, -Vector3.zAxis)
	clipLamp(model, Vector3.new(154.4, 4.3, 22.4), Vector3.new(148, 5, 24))
	clipLamp(model, Vector3.new(185.4, 0.9, -10.6), Vector3.new(190, 5, -6))
end

SECTIONS.Exhibits = function(folder)
	local old = folder:FindFirstChild("Exhibits")
	if old then
		old:Destroy()
	end
	local exhibits = Instance.new("Folder")
	exhibits.Name = "Exhibits"
	curatorStudy(exhibits)
	bronzeCourt(exhibits)
	deaccessionStore(exhibits)
	exhibits.Parent = folder
end

---------------------------------------------------------------------------
-- Alcoves (level design pass 1): long corridors were single sightlines with
-- nowhere to duck. Each alcove is a recess cut into a corridor wall (outside
-- the 14-wide corridor, so the corridor stays clear) with a dim, dying sconce.
-- The cuts are CSG and permanent: Build("Alcoves") skips if they exist (a full
-- rebuild from Prepare starts clean).
---------------------------------------------------------------------------
local ALCOVE_SIZE = Vector3.new(8, 10, 4) -- width, height, depth beyond the wall face
-- { point on the corridor's wall face at floor level, direction out of the wall into the corridor }
local ALCOVE_SPOTS: { { Vector3 } } = {
	{ Vector3.new(100, 0, -7), Vector3.zAxis }, { Vector3.new(70, 0, 7), -Vector3.zAxis }, -- east corridor
	{ Vector3.new(-70, 0, -7), Vector3.zAxis }, { Vector3.new(-100, 0, 7), -Vector3.zAxis }, -- west corridor
	{ Vector3.new(7, 0, -62), -Vector3.xAxis }, { Vector3.new(-7, 0, -95), Vector3.xAxis }, -- north corridor
	{ Vector3.new(-7, 0, 62), Vector3.xAxis }, { Vector3.new(7, 0, 95), -Vector3.xAxis }, -- south corridor
	{ Vector3.new(85, 0, -147), Vector3.zAxis }, { Vector3.new(140, 0, -133), -Vector3.zAxis }, -- loop east
	{ Vector3.new(-100, 0, -133), -Vector3.zAxis }, { Vector3.new(-168, 0, -147), Vector3.zAxis }, -- loop west (x -150 is the Arms & Armour door)
	{ Vector3.new(177, 0, -100), -Vector3.xAxis }, { Vector3.new(-197, 0, -100), Vector3.xAxis }, -- loop legs
}

local function alcove(parent: Instance, index: number, face: Vector3, normal: Vector3, levelFolder: Instance): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { levelFolder }
	local probe = face + Vector3.new(0, 4.5, 0)
	local hit = Workspace:Raycast(probe + normal * 0.5, -normal * 2, params)
	local wall = hit and hit.Instance
	if not (wall and wall:IsA("BasePart")) then
		warn("alcove " .. index .. ": no wall at", face)
		return false
	end
	local w, h, d = ALCOVE_SIZE.X, ALCOVE_SIZE.Y, ALCOVE_SIZE.Z
	local across = normal:Cross(Vector3.yAxis) -- along the wall
	local cutCenter = face + Vector3.new(0, h / 2, 0) - normal * (T / 2)
	local cutter = Instance.new("Part")
	cutter.Size = Vector3.new(w, h, T + 0.2)
	cutter.CFrame = CFrame.fromMatrix(cutCenter, across, Vector3.yAxis, -normal)
	cutter.Anchored = true
	local ok, result = pcall(function()
		return wall:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
	end)
	cutter:Destroy()
	if not ok or result == nil then
		warn("alcove " .. index .. " cut failed:", result)
		return false
	end
	local union = result :: UnionOperation
	union.Name = wall.Name
	union.Anchored = true
	union.UsePartColor = true
	union.Color = wall.Color
	union.Material = wall.Material
	union.Parent = wall.Parent
	wall:Destroy()

	-- The pocket behind the cut: back wall, two side walls, a lid.
	local model = Instance.new("Model")
	model.Name = string.format("Alcove_%02d", index)
	model.Parent = parent
	local color = union.Color
	local depthTotal = T + d
	local function slab(name: string, center: Vector3, size: Vector3)
		part(model, name, size, CFrame.fromMatrix(center, across, Vector3.yAxis, -normal), color)
	end
	slab("Back", face - normal * (depthTotal + T / 2) + Vector3.new(0, (h + T) / 2, 0), Vector3.new(w + 2 * T, h + T, T))
	for _, side in { -1, 1 } do
		slab("Side", face - normal * (depthTotal / 2) + across * side * (w / 2 + T / 2) + Vector3.new(0, (h + T) / 2, 0), Vector3.new(T, h + T, depthTotal))
	end
	slab("Lid", face - normal * (depthTotal / 2) + Vector3.new(0, h + T / 2, 0), Vector3.new(w, T, depthTotal))
	-- Dim sconce on the back wall: tagged to flicker (LightingController), named so Lighting leaves it alone.
	local sconcePos = face - normal * (depthTotal - 0.2) + Vector3.new(0, 7, 0)
	local sconce = part(model, "Sconce", Vector3.new(0.8, 0.8, 0.4), CFrame.lookAt(sconcePos, sconcePos + normal), Color3.fromRGB(255, 190, 120), Enum.Material.Neon)
	sconce.CanCollide = false
	sconce.CastShadow = false
	local light = Instance.new("PointLight")
	light.Range = 10
	light.Brightness = 0.6
	light.Color = Color3.fromRGB(255, 180, 110)
	light.Shadows = true
	light.Parent = sconce
	sconce:SetAttribute("FlickerStyle", if index % 3 == 0 then "Dying" else "Stutter")
	sconce:SetAttribute("FlickerSeed", 500 + index * 29)
	CollectionService:AddTag(sconce, FLICKER_TAG)
	return true
end

---------------------------------------------------------------------------
-- Wings: one gallery per era, north of the Great Hall (more to the south in
-- later passes). Each wing has its own palette, a sign over its entrance, and
-- a plaque in front of every exhibit, filled from the prop's DisplayName
-- attribute and Flavor StringValue (set in the Assets place, /asset-normalize).
--
--   [Arms & Armour]--[Hall of Fossils]--[East Asian Gallery]
--         |                  |                  |
--     LoopWestB         Great Hall          LoopEastA
---------------------------------------------------------------------------
local FOSSIL_WALL = Color3.fromRGB(150, 140, 120)
local FOSSIL_FLOOR = Color3.fromRGB(92, 84, 72)
local ARMOUR_WALL = Color3.fromRGB(70, 74, 82)
local LACQUER_WALL = Color3.fromRGB(104, 42, 36)
local SANDSTONE_WALL = Color3.fromRGB(176, 148, 104)
local FLIGHT_WALL = Color3.fromRGB(70, 74, 82)
local SIGN_PLATE = Color3.fromRGB(28, 30, 38)
local SIGN_SERIF = "rbxasset://fonts/families/Balthazar.json"

-- A lectern plaque (LevelObjects Plaque) at `foot`, its face toward `facing`,
-- describing `prop`: title from DisplayName, text from the Flavor StringValue.
local function plaque(parent: Instance, prop: string, foot: Vector3, facing: Vector3, kicker: string)
	local source = findTemplate(exhibitSet(prop), prop)
	local model = template("LevelObjects", "Plaque", CFrame.lookAt(foot, foot + facing), nil)
	if not (model and source) then
		return
	end
	model.Name = "Plaque_" .. prop
	local flavor = source:FindFirstChild("Flavor")
	local title = source:GetAttribute("DisplayName")
	for _, label in model:GetDescendants() do
		if label:IsA("TextLabel") then
			if label.Name == "Title" then
				label.Text = if typeof(title) == "string" then title else prop
			elseif label.Name == "Flavor" then
				label.Text = if flavor and flavor:IsA("StringValue") then flavor.Value else ""
			elseif label.Name == "Kicker" then
				label.Text = string.upper(kicker)
			end
		end
	end
	model.Parent = parent
end

-- A sign plate over a doorway: `center` on the wall face, text facing `facing`.
local function wingSign(parent: Instance, center: Vector3, facing: Vector3, title: string, subtitle: string)
	local plate = part(parent, "WingSign", Vector3.new(20, 3.4, 0.2), CFrame.lookAt(center, center + facing), SIGN_PLATE, Enum.Material.SmoothPlastic)
	plate.CanCollide = false
	plate.CanQuery = false
	local trim = part(parent, "WingSignTrim", Vector3.new(20.4, 3.8, 0.1), CFrame.lookAt(center - facing * 0.12, center), BRASS, Enum.Material.Metal)
	trim.CanCollide = false
	trim.CanQuery = false
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 50
	gui.LightInfluence = 0.2
	gui.Parent = plate
	local function line(name: string, text: string, y: number, h: number, size: number, color: Color3)
		local label = Instance.new("TextLabel")
		label.Name = name
		label.BackgroundTransparency = 1
		label.Position = UDim2.fromScale(0, y)
		label.Size = UDim2.fromScale(1, h)
		label.FontFace = Font.new(SIGN_SERIF, Enum.FontWeight.Bold)
		label.TextSize = size
		label.TextColor3 = color
		label.Text = text
		label.Parent = gui
	end
	line("Title", string.upper(title), 0.08, 0.55, 78, BRASS)
	line("Subtitle", subtitle, 0.62, 0.3, 34, Color3.fromRGB(220, 212, 196))
end

-- A low dais sized to its prop (a long skeleton gets a long one), with two uplights in front.
local function dais(parent: Instance, x: number, z: number, height: number, prop: string, propHeight: number, facing: Vector3, maxFootprint: number, color: Color3?): Vector3
	local group = Instance.new("Model")
	group.Name = "Dais_" .. prop
	group:SetAttribute("Landmark", propHeight >= 6) -- the skeletons read as the room's landmarks (Audit)
	group.Parent = parent
	local size = placeProp(group, prop, Vector3.new(x, height, z), propHeight, facing, maxFootprint) or Vector3.new(4, propHeight, 4)
	local hx, hz = size.X / 2 + 1.2, size.Z / 2 + 1.2
	box(group, "Base", x - hx - 0.3, 0, z - hz - 0.3, x + hx + 0.3, 0.3, z + hz + 0.3, TRIM_COLOR, Enum.Material.Slate)
	box(group, "Dais", x - hx, 0.3, z - hz, x + hx, height, z + hz, color or FOSSIL_FLOOR, Enum.Material.Slate)
	local across = facing:Cross(Vector3.yAxis)
	local reach = math.abs(facing.X) * hx + math.abs(facing.Z) * hz
	local spread = math.abs(across.X) * hx + math.abs(across.Z) * hz
	for _, s in { -0.6, 0.6 } do
		local lampPos = Vector3.new(x, height + 0.3, z) + facing * (reach - 0.6) + across * (spread * s)
		local lamp = part(group, "Uplight", Vector3.new(0.6, 0.6, 0.6), CFrame.lookAt(lampPos, Vector3.new(x, height + propHeight * 0.6, z)), BRASS, Enum.Material.Metal)
		lamp.CanCollide = false
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Angle = 60
		light.Range = propHeight + 14
		light.Brightness = 7
		light.Color = Color3.fromRGB(255, 230, 196)
		light.Shadows = true
		light.Parent = lamp
	end
	return Vector3.new(reach, size.Y, spread)
end

-- The Hall of Fossils' exhibits: data per exhibit so later passes only edit the table.
-- kind: "dais" (big skeletons), "case" (small finds), "plinth" (mid pieces).
type Exhibit = { kind: string, prop: string, x: number, z: number, h: number, facing: Vector3, base: number?, max: number? }
local FOSSIL_EXHIBITS: { Exhibit } = {
	-- Centre: the T-Rex on its diagonal, facing the entrance; a skeleton either side of the aisle.
	{ kind = "dais", prop = "Skeleton_TRex", x = 0, z = -218, h = 12, base = 1.2, max = 30, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Skeleton_Triceratops", x = -34, z = -200, h = 6.5, base = 0.8, max = 15, facing = toward(-34, -200, 0, -186) },
	{ kind = "dais", prop = "Skeleton_Mammoth", x = 34, z = -200, h = 9, base = 0.8, max = 14, facing = toward(34, -200, 0, -186) },
	{ kind = "dais", prop = "Fossil_IrishDeer", x = -34, z = -236, h = 6.5, base = 0.8, max = 10, facing = toward(-34, -236, 0, -217) },
	{ kind = "dais", prop = "Fossil_LowpolySet", x = 34, z = -236, h = 1.4, base = 1, max = 12, facing = toward(34, -236, 0, -217) },
	-- Behind the T-Rex: the meteorites.
	{ kind = "plinth", prop = "Meteorite_VacaMuerta", x = -14, z = -245, h = 2.2, base = 2.4, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Meteorite_Set", x = 14, z = -245.5, h = 1.2, base = 1, max = 13, facing = Vector3.zAxis },
	-- Wall cases and plinths, clear of the side doors (z -222..-212).
	{ kind = "plinth", prop = "Skull_Dinosaur", x = -55, z = -192, h = 2.6, base = 3.4, facing = Vector3.xAxis },
	{ kind = "case", prop = "Skull_Lion", x = -55, z = -202, h = 1.6, facing = Vector3.xAxis },
	{ kind = "case", prop = "Skull_Tiger", x = -55, z = -234, h = 1.6, facing = Vector3.xAxis },
	{ kind = "plinth", prop = "Fossil_Archaeopteryx", x = 55, z = -192, h = 2.6, base = 3.4, facing = -Vector3.xAxis },
	{ kind = "case", prop = "Fossil_Seashell", x = 55, z = -202, h = 1.2, facing = -Vector3.xAxis },
	{ kind = "case", prop = "Skull_Spoonbill", x = 55, z = -234, h = 1.4, facing = -Vector3.xAxis },
}

-- Arms & Armour: the king's armour faces the loop door; knights along the north
-- wall, the rack and shields on the west wall, helmets in cases by the south wall.
local ARMOUR_DAIS = Color3.fromRGB(52, 54, 60)
local ARMOUR_EXHIBITS: { Exhibit } = {
	{ kind = "dais", prop = "Armour_HenryII", x = -150, z = -205, h = 6.5, base = 1.2, max = 4, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Armour_Medieval", x = -175, z = -240, h = 6.2, base = 0.8, max = 5, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Armour_GermanHalf", x = -150, z = -243, h = 4, base = 3, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_Knight", x = -125, z = -240, h = 6.5, base = 0.8, max = 4, facing = Vector3.zAxis },
	{ kind = "dais", prop = "WeaponRack", x = -184, z = -205, h = 6, base = 0.5, max = 6, facing = Vector3.xAxis },
	{ kind = "plinth", prop = "Shield_Heater", x = -186, z = -188, h = 3.2, base = 3, facing = Vector3.xAxis },
	{ kind = "plinth", prop = "Shield_Round", x = -186, z = -224, h = 3, base = 3, facing = Vector3.xAxis },
	{ kind = "case", prop = "Helmet_BeakedVisor", x = -175, z = -170, h = 1.6, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Helmet_Medieval", x = -125, z = -170, h = 1.5, facing = -Vector3.zAxis },
	{ kind = "dais", prop = "Sword_Arming", x = -100, z = -200, h = 0.12, base = 2.8, max = 4.5, facing = -Vector3.xAxis },
}

-- East Asian Gallery (mirrors Arms & Armour): the seated Buddha faces the loop door
-- down a red runner, flanked by bonsai; the terracotta army west of it, samurai
-- armour on the east wall, guardian lions inside the loop door, stone lanterns at
-- the link door, small pieces by the south wall.
local EAST_DAIS = Color3.fromRGB(40, 30, 28)
local EAST_RUNNER = Color3.fromRGB(110, 26, 22)
local EAST_EXHIBITS: { Exhibit } = {
	{ kind = "dais", prop = "Statue_Buddha", x = 150, z = -240, h = 7.5, base = 1.5, max = 6, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Bonsai_Sakura", x = 139, z = -244, h = 2.2, base = 3.2, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Bonsai_Sakura", x = 161, z = -244, h = 2.2, base = 3.2, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_TerracottaHorse", x = 117, z = -236, h = 6.5, base = 0.8, max = 8, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_TerracottaWarrior", x = 104, z = -238, h = 6, base = 0.8, max = 4, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_TerracottaArcher", x = 128, z = -238, h = 6.5, base = 0.8, max = 5, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Armour_SamuraiScan", x = 178, z = -205, h = 5.5, base = 1.2, max = 4, facing = -Vector3.xAxis },
	{ kind = "dais", prop = "Armour_Samurai", x = 178, z = -232, h = 6, base = 0.8, max = 5, facing = -Vector3.xAxis },
	{ kind = "plinth", prop = "Statue_WarDrummer", x = 184, z = -186, h = 4.5, base = 2.6, facing = -Vector3.xAxis },
	{ kind = "dais", prop = "Statue_GuardianLion", x = 139, z = -172, h = 5.5, base = 0.6, max = 7, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_GuardianLion", x = 161, z = -172, h = 5.5, base = 0.6, max = 7, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Lantern_Stone", x = 80, z = -228, h = 6, base = 0.3, max = 3.5, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Lantern_Stone", x = 80, z = -206, h = 6, base = 0.3, max = 3.5, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Sword_Katana", x = 100, z = -196, h = 0.45, base = 2.8, max = 4.5, facing = Vector3.xAxis },
	{ kind = "plinth", prop = "Stand_Katana", x = 100, z = -184, h = 1.1, base = 3, facing = Vector3.xAxis },
	{ kind = "case", prop = "Mask_Menpo", x = 100, z = -170, h = 1.6, facing = -Vector3.zAxis },
	{ kind = "plinth", prop = "Head_Buddha", x = 116, z = -171, h = 2.5, base = 3.4, facing = -Vector3.zAxis },
	{ kind = "plinth", prop = "Vase_Porcelain", x = 172, z = -171, h = 3, base = 3.2, facing = -Vector3.zAxis },
	{ kind = "plinth", prop = "Vase_Baluster", x = 184, z = -171, h = 3, base = 3.2, facing = -Vector3.zAxis },
}

-- Egyptian Hall: the gilded coffin faces the Atrium door down a sand runner,
-- between the painted and wooden coffins; Thutmose and the sphinx north of the
-- aisle, the colossal head and seated Anubis south of it; Anubis guardians inside
-- the Atrium door, obelisks inside the Offices door, small finds along the walls.
local EGYPT_DAIS = Color3.fromRGB(122, 98, 64)
local EGYPT_RUNNER = Color3.fromRGB(196, 170, 120)
local EGYPT_EXHIBITS: { Exhibit } = {
	{ kind = "dais", prop = "Sarcophagus_Gold", x = -182, z = 150, h = 7, base = 1.5, max = 4, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Sarcophagus_Painted", x = -182, z = 132, h = 7, base = 0.8, max = 4, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Sarcophagus_Wooden", x = -182, z = 168, h = 7, base = 0.8, max = 4, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Statue_Thutmose", x = -150, z = 123, h = 9, base = 1, max = 6, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_Sphinx", x = -118, z = 122, h = 6, base = 1, max = 11, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Statue_Amenhotep", x = -150, z = 177, h = 9, base = 1, max = 10, facing = -Vector3.zAxis },
	{ kind = "dais", prop = "Statue_AnubisSeated", x = -118, z = 177, h = 7, base = 1, max = 5, facing = -Vector3.zAxis },
	{ kind = "dais", prop = "Statue_Anubis", x = -82, z = 136, h = 6, base = 0.8, max = 5, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Statue_Anubis", x = -82, z = 164, h = 6, base = 0.8, max = 5, facing = Vector3.xAxis },
	{ kind = "dais", prop = "Obelisk", x = -165, z = 107, h = 14, base = 0.5, max = 5, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Obelisk", x = -135, z = 107, h = 14, base = 0.5, max = 5, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Statue_Bastet", x = -100, z = 105, h = 4, base = 2.6, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Statue_SacredCat", x = -90, z = 105, h = 2.5, base = 3, facing = Vector3.zAxis },
	{ kind = "plinth", prop = "Bust_Nefertiti", x = -110, z = 105, h = 2.5, base = 3.4, facing = Vector3.zAxis },
	{ kind = "case", prop = "Jar_Canopic", x = -174, z = 185, h = 1.6, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Jar_CanopicFalcon", x = -164, z = 185, h = 1.6, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Mask_CoffinLid", x = -134, z = 185, h = 3, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Figure_Ushabti", x = -102, z = 185, h = 1.2, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Scarab_Heart", x = -92, z = 185, h = 0.5, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Regalia_CaneFlail", x = -82, z = 185, h = 2.5, facing = -Vector3.zAxis },
}

local function placeExhibits(parent: Instance, exhibits: { Exhibit }, kicker: string, daisColor: Color3?)
	for _, e in exhibits do
		local reach = 2
		if e.kind == "dais" then
			reach = dais(parent, e.x, e.z, e.base or 0.8, e.prop, e.h, e.facing, e.max or 12, daisColor).X
		elseif e.kind == "case" then
			displayCase(parent, e.x, e.z, e.prop, e.h, e.facing)
			reach = 1.7
		else
			-- The plinth's square base reaches further along a diagonal facing.
			local half = plinth(parent, e.x, e.z, e.base or 3, e.prop, e.h, e.facing)
			reach = math.max(1.6, half * (math.abs(e.facing.X) + math.abs(e.facing.Z)) + 0.1)
		end
		plaque(parent, e.prop, Vector3.new(e.x, 0, e.z) + e.facing * (reach + 2.2), e.facing, kicker)
	end
end

-- Hall of Flight & Space: aviation at the west (Atrium) end, space at the east.
-- Floor pieces stand on daises and in cases; aircraft and spacecraft hang on
-- steel cables (hangFromCeiling). No agency name or insignia on signs or plaques.
local SPACE_DAIS = Color3.fromRGB(120, 118, 112) -- grey regolith
local SPACE_FLOOR = Color3.fromRGB(22, 24, 36)
local SPACE_EXHIBITS: { Exhibit } = {
	{ kind = "dais", prop = "Craft_LunarModule", x = 160, z = 92, h = 9, base = 1, max = 10, facing = -Vector3.xAxis },
	{ kind = "dais", prop = "Rocket_SaturnV", x = 192, z = 92, h = 26, base = 1, max = 6, facing = -Vector3.xAxis },
	{ kind = "dais", prop = "Capsule_Apollo11", x = 178, z = 70, h = 5, base = 0.8, max = 7, facing = Vector3.zAxis },
	{ kind = "dais", prop = "Rover_Curiosity", x = 178, z = 113, h = 5, base = 0.8, max = 10, facing = -Vector3.zAxis },
	{ kind = "plinth", prop = "Figure_Astronaut", x = 146, z = 68, h = 6, base = 2, facing = Vector3.zAxis },
	{ kind = "case", prop = "Helmet_Space", x = 132, z = 118, h = 1.5, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Gloves_Apollo11", x = 140, z = 118, h = 1.2, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Rock_Lunar10022", x = 148, z = 118, h = 0.9, facing = -Vector3.zAxis },
	{ kind = "case", prop = "Rock_Lunar12019", x = 156, z = 118, h = 0.9, facing = -Vector3.zAxis },
}
-- y: the craft's lowest point. h / max as for Exhibit (height cap, footprint cap).
-- plaque: { x, z, facing x, facing z } where its label stands (by a wall), facing the room.
type Hanging = { prop: string, x: number, z: number, y: number, h: number, max: number, facing: Vector3, plaque: { number }, kicker: string }
local SPACE_HANGING: { Hanging } = {
	{ prop = "Craft_Shuttle", x = 128, z = 92, y = 24, h = 16, max = 30, facing = -Vector3.xAxis, plaque = { 122, 66, 0, 1 }, kicker = "Space Flight" },
	{ prop = "Plane_WrightFlyer", x = 80, z = 84, y = 18, h = 5, max = 16, facing = Vector3.xAxis, plaque = { 76, 66, 0, 1 }, kicker = "Flight" },
	{ prop = "Plane_SpiritStLouis", x = 100, z = 104, y = 20, h = 5, max = 18, facing = toward(100, 104, 70, 90), plaque = { 100, 118.5, 0, -1 }, kicker = "Flight" },
	{ prop = "Plane_Stearman", x = 78, z = 110, y = 23, h = 5, max = 12, facing = Vector3.xAxis, plaque = { 84, 118.5, 0, -1 }, kicker = "Flight" },
	{ prop = "Plane_BellX1", x = 104, z = 74, y = 27, h = 5, max = 13, facing = toward(104, 74, 70, 100), plaque = { 98, 66, 0, 1 }, kicker = "Flight" },
	{ prop = "Craft_Hubble", x = 166, z = 76, y = 28, h = 13, max = 10, facing = -Vector3.xAxis, plaque = { 162, 66, 0, 1 }, kicker = "Space Flight" },
	{ prop = "Craft_Voyager", x = 160, z = 110, y = 30, h = 8, max = 12, facing = -Vector3.xAxis, plaque = { 166, 118.5, 0, -1 }, kicker = "Space Flight" },
	{ prop = "Craft_Sputnik", x = 146, z = 84, y = 32, h = 5, max = 6, facing = -Vector3.xAxis, plaque = { 138, 66, 0, 1 }, kicker = "Space Flight" },
	{ prop = "Craft_GOES", x = 186, z = 112, y = 30, h = 9, max = 10, facing = -Vector3.xAxis, plaque = { 192, 118.5, 0, -1 }, kicker = "Space Flight" },
}
local CABLE_COLOR = Color3.fromRGB(150, 152, 156)

-- A MuseumProps craft hanging from the ceiling at `ceilingY` on 2-4 steel cables.
-- Cables start where a ray from above meets the craft (nose/tail, and wingtips
-- when it is wider than long), so they never float in the air. No collision.
-- The rays need the craft in Workspace, so this returns a function that adds the
-- cables, to call once the section's folder is parented.
local function hangFromCeiling(parent: Instance, h: Hanging, ceilingY: number): () -> ()
	local group = Instance.new("Model")
	group.Name = "Hanging_" .. h.prop
	group.Parent = parent
	local size = placeProp(group, h.prop, Vector3.new(h.x, h.y, h.z), h.h, h.facing, h.max)
	local spot = h.plaque
	plaque(parent, h.prop, Vector3.new(spot[1], 0, spot[2]), Vector3.new(spot[3], 0, spot[4]), h.kicker)
	local craft = group:FindFirstChildWhichIsA("Model")
	if not (size and craft) then
		return function() end
	end
	return function()
		local params = RaycastParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { craft }
		local across = h.facing:Cross(Vector3.yAxis)
		local long = math.abs(h.facing.X) * size.X + math.abs(h.facing.Z) * size.Z
		local wide = math.abs(across.X) * size.X + math.abs(across.Z) * size.Z
		local center = Vector3.new(h.x, 0, h.z)
		local anchors = { center + h.facing * long * 0.3, center - h.facing * long * 0.3 }
		if wide > long * 0.8 then
			table.insert(anchors, center + across * wide * 0.3)
			table.insert(anchors, center - across * wide * 0.3)
		end
		local made = 0
		for _, a in anchors do
			local hit: RaycastResult? = nil
			for _, t in { 1, 0.75, 0.5, 0.25 } do -- a thin fuselage: slide toward the centre until the ray lands
				local p = center:Lerp(a, t)
				hit = Workspace:Raycast(Vector3.new(p.X, ceilingY, p.Z), Vector3.new(0, -(ceilingY - h.y + 1), 0), params)
				if hit then
					break
				end
			end
			if hit then
				local top = hit.Position
				local length = ceilingY - top.Y
				local cable = part(group, "Cable", Vector3.new(0.12, length, 0.12), CFrame.new(top.X, top.Y + length / 2, top.Z), CABLE_COLOR, Enum.Material.Metal)
				local plate = part(group, "CablePlate", Vector3.new(1, 0.2, 1), CFrame.new(top.X, ceilingY - 0.1, top.Z), CABLE_COLOR, Enum.Material.Metal)
				for _, p in { cable, plate } do
					p.CanCollide = false
					p.CanQuery = false
					p.CanTouch = false
					p.CastShadow = false
				end
				made += 1
			end
		end
		if made == 0 then
			warn(string.format("Hanging %s: no cable found a surface", h.prop))
		end
	end
end

---------------------------------------------------------------------------
-- Greenhouse: south of the Atrium and the Egyptian Hall, joined to both (a new
-- loop). Brick to 6 studs, glass and iron above, a glass roof; gravel paths
-- around three raised beds planted from the Greenhouse set (seeded, so every
-- build is the same). Palms and money trees break the ball's line of sight;
-- bushes on the 1.2 bed edges hide a crouching player.
---------------------------------------------------------------------------
local GH: { [string]: any } = {} -- the Greenhouse's data and helpers (one local: the module is near Luau's 200-local limit)
GH.BOX = { x0 = -110, x1 = 50, z0 = 200, z1 = 280, height = 30 }
GH.BRICK = Color3.fromRGB(122, 64, 50)
GH.GLASS = Color3.fromRGB(176, 205, 210)
GH.IRON = Color3.fromRGB(34, 40, 38)
GH.SOIL = Color3.fromRGB(58, 42, 30)
GH.PATH = Color3.fromRGB(128, 122, 110)
GH.BRICK_HEIGHT = 6
GH.BED_EDGE = 1.2

type Bed = { x0: number, x1: number, z0: number, z1: number, feature: { { any } }, fill: { string }, count: number }
GH.BEDS = {
	{ -- centre: the palms, visible from both doors
		x0 = -48, x1 = -6, z0 = 228, z1 = 256,
		feature = { { "Palm_A", -38, 236 }, { "Palm_B", -27, 248 }, { "Palm_C", -15, 235 } },
		fill = { "Bush_Green", "Bush_Flowering", "Bush_Leafy", "Fern", "Bush_Berry", "FernSmall" },
		count = 18,
	},
	{ -- west: money trees and ferns, the shady side
		x0 = -98, x1 = -66, z0 = 228, z1 = 256,
		feature = { { "Tree_Pachira", -88, 236 }, { "Tree_Pachira", -75, 249 }, { "Pot_PlantLarge", -90, 251 } },
		fill = { "Fern", "FernSmall", "Bush_Berry", "Pot_Calathea", "Bush_Low", "Bush_Leafy" },
		count = 16,
	},
	{ -- east: flowers by the Atrium door
		x0 = 14, x1 = 38, z0 = 228, z1 = 256,
		feature = { { "Tree_PachiraSmall", 22, 236 }, { "Pot_PlantLarge", 32, 250 } },
		fill = { "Bush_FlowerSmall", "Bush_Flowering", "Pot_Anthurium", "FernSmall", "Bush_Low", "Bush_Green" },
		count = 13,
	},
}
-- { name, x, z, facing }: pots and dressing against the brick walls.
GH.DRESSING = {
	{ "PlanterBox", -70, 203.6, Vector3.zAxis }, { "PlanterBox", -50, 203.6, Vector3.zAxis },
	{ "PlanterBox", -10, 203.6, Vector3.zAxis }, { "PlanterBox", 10, 203.6, Vector3.zAxis },
	{ "Pot_Plant02", -106, 210, Vector3.xAxis }, { "Houseplant_A", -106, 262, Vector3.xAxis },
	{ "Pot_Plant04", -40, 277, -Vector3.zAxis }, { "Houseplant_B", -30, 277, -Vector3.zAxis },
	{ "Pot_AnthuriumSmall", 28, 277, -Vector3.zAxis }, { "Pot_CalatheaSmall", -84, 277, -Vector3.zAxis },
	{ "Pot_Plant02", 46, 234, -Vector3.xAxis }, { "CompostBags", 46, 256, -Vector3.xAxis },
}

-- A Greenhouse plant at its baked size, standing on `y`, turned to `facing`.
-- Plants never collide (no snagging); they still block sight rays.
function GH.plant(parent: Instance, name: string, x: number, y: number, z: number, facing: Vector3): Model?
	local spot = Vector3.new(x, y, z)
	local model = template("Greenhouse", name, CFrame.lookAt(spot, spot + facing), nil)
	if not model then
		return nil
	end
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
		end
	end
	local lo, hi = worldBounds(model)
	model:PivotTo(model:GetPivot() + Vector3.new(x - (lo.X + hi.X) / 2, y - lo.Y, z - (lo.Z + hi.Z) / 2))
	model.Parent = parent
	return model
end

-- Brick below GH.BRICK_HEIGHT, glass above with iron mullions; the roof turns to
-- glass with iron ribs. Keeps the names (Wall, Ceiling) the other passes read.
function GH.glassHouse(model: Model, spec: { [string]: number })
	for _, p in model:GetChildren() do
		if p:IsA("BasePart") and (p.Name == "Wall" or p.Name == "Lintel") then
			local lo, hi = p.Position - p.Size / 2, p.Position + p.Size / 2
			if p.Name == "Wall" then
				box(model, "Wall", lo.X, lo.Y, lo.Z, hi.X, GH.BRICK_HEIGHT, hi.Z, GH.BRICK, Enum.Material.Brick)
			end
			local glassLo = if p.Name == "Wall" then GH.BRICK_HEIGHT else lo.Y
			if hi.Y - glassLo > 0.05 then
				local glass = part(model, "Glass", Vector3.new(hi.X - lo.X, hi.Y - glassLo, hi.Z - lo.Z), CFrame.new(p.Position.X, (glassLo + hi.Y) / 2, p.Position.Z), GH.GLASS, Enum.Material.Glass)
				glass.Transparency = 0.55
				glass.CastShadow = false
			end
			local alongX = p.Size.X > p.Size.Z
			local length = if alongX then p.Size.X else p.Size.Z
			for i = 0, math.floor(length / 8) do
				local a = (if alongX then lo.X else lo.Z) + math.min(i * 8, length)
				local c = if alongX then Vector3.new(a, (glassLo + hi.Y) / 2, p.Position.Z) else Vector3.new(p.Position.X, (glassLo + hi.Y) / 2, a)
				local bar = part(model, "Mullion", Vector3.new(0.3, hi.Y - glassLo, 0.3), CFrame.new(c), GH.IRON, Enum.Material.Metal)
				bar.CanCollide = false
				bar.CanQuery = false
			end
			p:Destroy()
		end
	end
	local roof = model:FindFirstChild("Ceiling") :: BasePart
	roof.Material = Enum.Material.Glass
	roof.Color = GH.GLASS
	roof.Transparency = 0.6
	roof.CastShadow = false
	local y = spec.height
	for x = spec.x0, spec.x1, 10 do
		local rib = part(model, "RoofRib", Vector3.new(0.4, 0.6, spec.z1 - spec.z0 + 4), CFrame.new(x, y - 0.3, (spec.z0 + spec.z1) / 2), GH.IRON, Enum.Material.Metal)
		rib.CanCollide = false
		rib.CanQuery = false
	end
	local spine = part(model, "RoofSpine", Vector3.new(spec.x1 - spec.x0 + 4, 0.8, 0.6), CFrame.new((spec.x0 + spec.x1) / 2, y - 0.4, (spec.z0 + spec.z1) / 2), GH.IRON, Enum.Material.Metal)
	spine.CanCollide = false
	spine.CanQuery = false
	-- Moonlight through the glass: a few cool spots from the roof.
	for _, at in { Vector3.new(-80, y - 1, 242), Vector3.new(-27, y - 1, 242), Vector3.new(26, y - 1, 242) } do
		local holder = part(model, "Moonlight", Vector3.new(1, 0.2, 1), CFrame.new(at) * CFrame.Angles(-math.pi / 2, 0, 0), GH.GLASS)
		holder.Transparency = 1
		holder.CanCollide = false
		holder.CanQuery = false
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Color = Color3.fromRGB(150, 175, 230)
		spot.Brightness = 1.2
		spot.Range = 40
		spot.Angle = 70
		spot.Shadows = true
		spot.Parent = holder
	end
end

-- A raised bed: brick edging around soil, planted with its features and a
-- seeded scatter of `fill` plants kept 4 studs apart.
function GH.raisedBed(parent: Instance, bed: Bed, rng: Random)
	local group = Instance.new("Model")
	group.Name = "Bed"
	group.Parent = parent
	local x0, x1, z0, z1, t = bed.x0, bed.x1, bed.z0, bed.z1, 0.8
	box(group, "BedEdge", x0, 0, z0, x1, GH.BED_EDGE, z0 + t, GH.BRICK, Enum.Material.Brick)
	box(group, "BedEdge", x0, 0, z1 - t, x1, GH.BED_EDGE, z1, GH.BRICK, Enum.Material.Brick)
	box(group, "BedEdge", x0, 0, z0, x0 + t, GH.BED_EDGE, z1, GH.BRICK, Enum.Material.Brick)
	box(group, "BedEdge", x1 - t, 0, z0, x1, GH.BED_EDGE, z1, GH.BRICK, Enum.Material.Brick)
	box(group, "Soil", x0 + t, 0, z0 + t, x1 - t, GH.BED_EDGE - 0.2, z1 - t, GH.SOIL, Enum.Material.Ground)
	local soil = GH.BED_EDGE - 0.2
	local taken: { Vector3 } = {}
	local function facing(): Vector3
		local a = rng:NextNumber(0, math.pi * 2)
		return Vector3.new(math.cos(a), 0, math.sin(a))
	end
	for _, f in bed.feature do
		local m = GH.plant(group, f[1], f[2], soil, f[3], facing())
		if m and string.find(f[1], "^Palm") then
			m:SetAttribute("Landmark", true) -- the palms read as the room's landmark (Audit)
		end
		table.insert(taken, Vector3.new(f[2], 0, f[3]))
	end
	local placed, tries = 0, 0
	while placed < bed.count and tries < bed.count * 30 do
		tries += 1
		local p = Vector3.new(rng:NextNumber(x0 + 3, x1 - 3), 0, rng:NextNumber(z0 + 3, z1 - 3))
		local clear = true
		for _, q in taken do
			if (p - q).Magnitude < 3.5 then
				clear = false
				break
			end
		end
		if clear then
			GH.plant(group, bed.fill[rng:NextInteger(1, #bed.fill)], p.X, soil, p.Z, facing())
			table.insert(taken, p)
			placed += 1
		end
	end
end

SECTIONS.Wings = function(folder)
	local old = folder:FindFirstChild("Wings")
	if old then
		old:Destroy()
	end
	local wings = Instance.new("Folder")
	wings.Name = "Wings"
	local link = Color3.fromRGB(80, 85, 90)

	-- Hall of Fossils: north of the Great Hall, taller (30) for the skeletons.
	local fossils = room(wings, {
		name = "HallOfFossils",
		x0 = -60, x1 = 60, z0 = -250, z1 = -184,
		height = 30,
		color = FOSSIL_WALL,
		doors = { { side = "S", at = 0 }, { side = "W", at = -217 }, { side = "E", at = -217 } },
	})
	box(fossils, "Runner", -60, 0, -250, 60, 0.06, -184, FOSSIL_FLOOR, Enum.Material.Slate)
	room(wings, { name = "FossilCorridor", x0 = -7, x1 = 7, z0 = -182, z1 = -172, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(0, 17.5, -169.85), Vector3.zAxis, "Hall of Fossils", "Natural History")
	placeExhibits(fossils, FOSSIL_EXHIBITS, "Natural History")

	-- Arms & Armour (west) and the East Asian Gallery (east). Each joins the
	-- Hall of Fossils and a loop.
	room(wings, {
		name = "ArmsArmour",
		x0 = -190, x1 = -75, z0 = -250, z1 = -165,
		color = ARMOUR_WALL,
		doors = { { side = "E", at = -217 }, { side = "S", at = -150 } },
	})
	room(wings, { name = "ArmourLinkCorridor", x0 = -73, x1 = -62, z0 = -224, z1 = -210, color = link, open = { "E", "W" } })
	room(wings, { name = "ArmourLoopCorridor", x0 = -157, x1 = -143, z0 = -163, z1 = -149, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(-150, 17.5, -146.85), Vector3.zAxis, "Arms & Armour", "Medieval Europe")
	local armour = wings:FindFirstChild("ArmsArmour") :: Model
	box(armour, "Runner", -154, 0, -200, -146, 0.06, -165, VELVET, Enum.Material.Fabric) -- from the loop door to the king's armour
	for i, bx in { -187.5, -162.5, -137.5, -112.5, -90 } do -- heraldic banners on the north wall
		local colors = { Color3.fromRGB(120, 20, 28), Color3.fromRGB(28, 44, 110), Color3.fromRGB(150, 118, 40) }
		local c = colors[(i - 1) % #colors + 1]
		local banner = part(armour, "Banner", Vector3.new(3.2, 8, 0.1), CFrame.new(bx + 1.6, 15, -249.9), c, Enum.Material.Fabric)
		banner.CanCollide = false
		local pole = part(armour, "BannerPole", Vector3.new(4, 0.25, 0.25), CFrame.new(bx + 1.6, 19.1, -249.8), BRASS, Enum.Material.Metal)
		pole.CanCollide = false
	end
	placeExhibits(armour, ARMOUR_EXHIBITS, "Arms & Armour", ARMOUR_DAIS)
	room(wings, {
		name = "EastAsianGallery",
		x0 = 75, x1 = 190, z0 = -250, z1 = -165,
		color = LACQUER_WALL,
		doors = { { side = "W", at = -217 }, { side = "S", at = 150 } },
	})
	room(wings, { name = "EastLinkCorridor", x0 = 62, x1 = 73, z0 = -224, z1 = -210, color = link, open = { "E", "W" } })
	room(wings, { name = "EastLoopCorridor", x0 = 143, x1 = 157, z0 = -163, z1 = -149, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(150, 17.5, -146.85), Vector3.zAxis, "East Asian Gallery", "Japan & China")
	local eastAsian = wings:FindFirstChild("EastAsianGallery") :: Model
	box(eastAsian, "Runner", 146, 0, -231, 154, 0.06, -165, EAST_RUNNER, Enum.Material.Fabric) -- from the loop door to the Buddha
	placeExhibits(eastAsian, EAST_EXHIBITS, "Japan & China", EAST_DAIS)

	-- Egyptian Hall: south-west of the Offices, joining the Atrium (west door) and
	-- the east office (south door), so Atrium -> Egypt -> Offices is a new loop.
	room(wings, {
		name = "EgyptianHall",
		x0 = -190, x1 = -75, z0 = 100, z1 = 190,
		height = 30,
		color = SANDSTONE_WALL,
		doors = { { side = "E", at = 150 }, { side = "N", at = -150 }, { side = "S", at = -92 } }, -- S: the Greenhouse
	})
	room(wings, { name = "EgyptLinkCorridor", x0 = -73, x1 = -52, z0 = 143, z1 = 157, color = link, open = { "E", "W" } })
	room(wings, { name = "EgyptLoopCorridor", x0 = -157, x1 = -143, z0 = 52, z1 = 98, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(-49.85, 17.5, 150), Vector3.xAxis, "Egyptian Hall", "Ancient Egypt")
	wingSign(wings, Vector3.new(-150, 17.5, 49.85), -Vector3.zAxis, "Egyptian Hall", "Ancient Egypt")
	local egypt = wings:FindFirstChild("EgyptianHall") :: Model
	box(egypt, "Runner", -176, 0, 146, -75, 0.06, 154, EGYPT_RUNNER, Enum.Material.Sandstone) -- from the Atrium door to the gilded coffin
	placeExhibits(egypt, EGYPT_EXHIBITS, "Ancient Egypt", EGYPT_DAIS)

	-- Hall of Flight & Space: east of the Atrium, under the upper bridge's west
	-- end. Joins the Atrium (west door) and the east corridor (north door), so
	-- Lobby -> Atrium -> Flight -> east corridor -> Lobby is a new loop.
	local flight = room(wings, {
		name = "FlightHall",
		x0 = 62, x1 = 200, z0 = 62, z1 = 121.5,
		height = 44,
		color = FLIGHT_WALL,
		doors = { { side = "N", at = 115 }, { side = "W", at = 116 }, { side = "S", at = 115 } }, -- S: Hall of Legends
	})
	room(wings, { name = "FlightLinkCorridor", x0 = 52, x1 = 60, z0 = 109, z1 = 123, color = link, open = { "E", "W" } })
	room(wings, { name = "FlightNorthCorridor", x0 = 108, x1 = 122, z0 = 9, z1 = 60, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(49.85, 17.5, 116), -Vector3.xAxis, "Flight & Space", "Aviation & Spaceflight")
	wingSign(wings, Vector3.new(115, 17.5, 7.15), Vector3.zAxis, "Flight & Space", "Aviation & Spaceflight")
	box(flight, "SpaceFloor", 140, 0, 62, 200, 0.06, 121.5, SPACE_FLOOR, Enum.Material.Slate) -- the space end
	placeExhibits(flight, SPACE_EXHIBITS, "Space Flight", SPACE_DAIS)
	local cables = {}
	for _, h in SPACE_HANGING do
		table.insert(cables, hangFromCeiling(flight, h, 44))
	end

	-- Greenhouse: south of the Atrium (door under the mezzanine) and the Egyptian
	-- Hall, so Atrium -> Greenhouse -> Egypt -> Atrium is a new loop.
	local g = GH.BOX
	local greenhouse = room(wings, {
		name = "Greenhouse",
		x0 = g.x0, x1 = g.x1, z0 = g.z0, z1 = g.z1,
		height = g.height,
		color = GH.BRICK,
		doors = { { side = "N", at = -92 }, { side = "N", at = 40 }, { side = "E", at = 215 } }, -- E: Hall of Legends
	})
	room(wings, { name = "GreenhouseAtriumCorridor", x0 = 33, x1 = 47, z0 = 192, z1 = 198, color = link, open = { "N", "S" } })
	room(wings, { name = "GreenhouseEgyptCorridor", x0 = -99, x1 = -85, z0 = 192, z1 = 198, color = link, open = { "N", "S" } })
	wingSign(wings, Vector3.new(40, 17.5, 189.85), -Vector3.zAxis, "Greenhouse", "Tropical Plants")
	wingSign(wings, Vector3.new(-92, 17.5, 189.85), -Vector3.zAxis, "Greenhouse", "Tropical Plants")
	GH.glassHouse(greenhouse, g)
	box(greenhouse, "Flagstones", g.x0, 0, g.z0, g.x1, 0.05, g.z1, GH.PATH, Enum.Material.Pebble)
	local beds = Instance.new("Folder")
	beds.Name = "Beds"
	beds.Parent = greenhouse
	local grng = Random.new(47)
	for _, bed in GH.BEDS do
		GH.raisedBed(beds, bed, grng)
	end
	for _, d in GH.DRESSING do
		GH.plant(beds, d[1], d[2], 0.05, d[3], d[4])
	end

	-- Hall of Legends: the darkest room, south of the Flight Hall (link under the
	-- upper bridge, between its supports) and east of the Greenhouse, so
	-- Flight -> Legends -> Greenhouse -> Atrium -> Flight is a new loop.
	-- Folklore and public-domain figures only (assets/models/legends/CREDITS.md),
	-- each on a dark dais under a cold spot; Krampus on the centre dais is the landmark.
	local legends = room(wings, {
		name = "HallOfLegends",
		x0 = 62, x1 = 160, z0 = 150, z1 = 230,
		height = 26,
		color = Color3.fromRGB(38, 40, 44),
		doors = { { side = "N", at = 115 }, { side = "W", at = 215 } },
	})
	room(wings, { name = "LegendsFlightCorridor", x0 = 108, x1 = 122, z0 = 123.5, z1 = 148, height = 18, color = link, open = { "N", "S" } })
	room(wings, { name = "LegendsGreenhouseCorridor", x0 = 52, x1 = 60, z0 = 208, z1 = 222, color = link, open = { "E", "W" } })
	wingSign(wings, Vector3.new(115, 17.5, 121.35), -Vector3.zAxis, "Hall of Legends", "Folklore & Monsters")
	wingSign(wings, Vector3.new(49.85, 17.5, 215), -Vector3.xAxis, "Hall of Legends", "Folklore & Monsters")
	box(legends, "Runner", 111, 0, 150, 119, 0.06, 182, Color3.fromRGB(70, 18, 22), Enum.Material.Fabric) -- from the Flight door to Krampus
	local legendExhibits: { Exhibit } = {
		{ kind = "dais", prop = "Krampus", x = 115, z = 192, h = 8, base = 1, max = 11, facing = -Vector3.zAxis },
		-- Gargoyles guard the Flight door, watching the aisle.
		{ kind = "plinth", prop = "Gargoyle", x = 101, z = 158, h = 3, base = 3, facing = Vector3.xAxis },
		{ kind = "plinth", prop = "Gargoyle", x = 129, z = 158, h = 3, base = 3, facing = -Vector3.xAxis },
		-- West wall (the Greenhouse door is at z 215).
		{ kind = "dais", prop = "PlagueDoctor", x = 70, z = 170, h = 6.5, base = 0.8, max = 6, facing = Vector3.xAxis },
		{ kind = "dais", prop = "Scarecrow", x = 70, z = 193, h = 7, base = 0.8, max = 7, facing = Vector3.xAxis },
		-- East wall.
		{ kind = "dais", prop = "Werewolf", x = 151, z = 168, h = 8, base = 0.8, max = 9, facing = -Vector3.xAxis },
		{ kind = "dais", prop = "Wendigo", x = 151, z = 194, h = 9, base = 0.8, max = 8, facing = -Vector3.xAxis },
		-- South wall, facing back up the hall.
		{ kind = "dais", prop = "Mothman", x = 98, z = 222, h = 8.5, base = 0.8, max = 12, facing = -Vector3.zAxis },
		{ kind = "dais", prop = "GrimReaper", x = 122, z = 222, h = 8, base = 0.8, max = 7, facing = -Vector3.zAxis },
		{ kind = "dais", prop = "HeadlessHorseman", x = 143, z = 222, h = 7, base = 0.8, max = 5, facing = -Vector3.zAxis },
	}
	placeExhibits(legends, legendExhibits, "Folklore & Legend", Color3.fromRGB(30, 30, 34))
	for _, d in legends:GetDescendants() do -- single cold spots instead of the warm gallery uplights
		if d:IsA("SpotLight") and d.Parent and d.Parent.Name == "Uplight" then
			d.Color = Color3.fromRGB(170, 196, 255)
			d.Brightness = 5
		end
	end
	for _, e in legendExhibits do -- and one narrow cold spot from the ceiling per exhibit, so each reads from the doors
		local can = part(legends, "ExhibitSpot", Vector3.new(1.2, 1, 1.2), CFrame.new(e.x, 25.5, e.z), Color3.fromRGB(20, 20, 22), Enum.Material.Metal)
		can.CanCollide = false
		can.CanQuery = false
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Angle = 28
		spot.Range = 34
		spot.Brightness = 6
		spot.Color = Color3.fromRGB(180, 204, 255)
		spot.Shadows = true
		spot.Parent = can
	end

	wings.Parent = folder
	for _, addCables in cables do
		addCables()
	end
end

---------------------------------------------------------------------------
-- Plaques: every exhibit gets a label a visitor can read. Runs after Wings, with
-- the whole level in Workspace (it casts rays):
--   * a plaque whose text faces a wall, or that stands in a doorway or on
--     another prop, moves to the first good spot around its exhibit: front,
--     front corners, then the sides (facing the walkway, never the exhibit's back)
--   * an exhibit group without a plaque (the original galleries) gets one,
--     with a kicker for its room
-- Storage props (Warehouse pallets, the curator's desk, leaning frames) stay unlabelled.
---------------------------------------------------------------------------
local PLAQUE_GROUP_PREFIXES = { "Plinth_", "Case_", "Base_", "Dais_" }
local PLAQUE_GROUP_PROPS: { [string]: string } = { ColumnVase = "Vase_Ceramic" } -- groups not named after their prop
local PLAQUE_ROOM_KICKERS: { [string]: string } = {
	GreatHall = "Classical Antiquities",
	Lobby = "Decorative Arts",
	Atrium = "Bronze Court",
	Offices = "Curiosities",
}
local PLAQUE_CLEAR_AHEAD = 4 -- studs free in front of the text
local PLAQUE_DOOR_CLEARANCE = 3
local PLAQUE_SIZE = Vector3.new(5.4, 2, 1.6) -- the stand, with a little margin

local function exhibitProp(group: Instance): string?
	if PLAQUE_GROUP_PROPS[group.Name] then
		return PLAQUE_GROUP_PROPS[group.Name]
	end
	for _, prefix in PLAQUE_GROUP_PREFIXES do
		if group.Name:sub(1, #prefix) == prefix then
			return group.Name:sub(#prefix + 1)
		end
	end
	return nil
end

-- Is `foot` (text facing `dir`) readable: nothing solid just in front of the
-- text or under the stand, and clear of every doorway?
local function plaqueSpotOk(folder: Instance, foot: Vector3, dir: Vector3, ignore: { Instance }): boolean
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	local eye = foot + Vector3.new(0, 1.2, 0)
	if Workspace:Raycast(eye, dir * PLAQUE_CLEAR_AHEAD, params) then
		return false
	end
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = ignore
	for _, hit in Workspace:GetPartBoundsInBox(CFrame.lookAt(eye, eye + dir), PLAQUE_SIZE, overlap) do
		if hit:IsDescendantOf(folder) and (hit.CanCollide or hit:FindFirstAncestorWhichIsA("Model") and (hit:FindFirstAncestorWhichIsA("Model") :: Model).Name:match("^Plaque_")) then
			return false
		end
	end
	for _, door in CollectionService:GetTagged(DOORWAY_TAG) do
		if door:IsA("BasePart") and door:IsDescendantOf(folder) then
			local rel = door.CFrame:PointToObjectSpace(foot)
			if math.abs(rel.X) < door.Size.X / 2 + PLAQUE_DOOR_CLEARANCE and math.abs(rel.Z) < door.Size.Z / 2 + PLAQUE_DOOR_CLEARANCE then
				return false
			end
		end
	end
	return true
end

-- The first readable spot around `group` for a plaque, as (foot, text direction).
local function plaqueSpot(folder: Instance, group: Instance, facing: Vector3, ignore: { Instance }): (Vector3?, Vector3?)
	local lo, hi = worldBounds(group)
	local center = Vector3.new((lo.X + hi.X) / 2, 0, (lo.Z + hi.Z) / 2)
	local hx, hz = (hi.X - lo.X) / 2, (hi.Z - lo.Z) / 2
	local across = facing:Cross(Vector3.yAxis)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = ignore
	params.RespectCanCollide = true
	-- Front first; then the front corners, then the sides, each pair taking the
	-- side with more open floor ahead (the walkway, not a wall or the next exhibit).
	for _, tier in { { facing }, { (facing + across).Unit, (facing - across).Unit }, { across, -across } } do
		local bestFoot, bestDir, bestOpen = nil, nil, -1
		for _, dir in tier do
			local reach = math.abs(dir.X) * hx + math.abs(dir.Z) * hz
			local foot = center + dir * (reach + 2.2)
			foot = Vector3.new(foot.X, lo.Y, foot.Z)
			if plaqueSpotOk(folder, foot, dir, ignore) then
				local hit = Workspace:Raycast(foot + Vector3.new(0, 1.2, 0), dir * 30, params)
				local open = if hit then hit.Distance else 30
				if open > bestOpen then
					bestFoot, bestDir, bestOpen = foot, dir, open
				end
			end
		end
		if bestFoot then
			return bestFoot, bestDir
		end
	end
	return nil, nil
end

local function roomKicker(folder: Instance, at: Vector3): string?
	for roomName, kicker in PLAQUE_ROOM_KICKERS do
		local roomModel = folder:FindFirstChild(roomName, true)
		local ceiling = roomModel and roomModel:FindFirstChild("Ceiling")
		if ceiling and ceiling:IsA("BasePart") then
			local rel = ceiling.CFrame:PointToObjectSpace(at)
			if math.abs(rel.X) < ceiling.Size.X / 2 and math.abs(rel.Z) < ceiling.Size.Z / 2 then
				return kicker
			end
		end
	end
	return nil
end

SECTIONS.Plaques = function(folder)
	local old = folder:FindFirstChild("Plaques")
	if old then
		old:Destroy()
	end
	local added = Instance.new("Folder")
	added.Name = "Plaques"
	added.Parent = folder
	local plaques: { Model } = {}
	local groups: { Instance } = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") then
			if d.Name:match("^Plaque_") then
				table.insert(plaques, d)
			elseif exhibitProp(d) and not (d.Parent and d.Parent:IsA("Model") and exhibitProp(d.Parent)) then
				table.insert(groups, d)
			end
		end
	end
	local moved, made, stuck = 0, 0, {}
	local used: { [Model]: boolean } = {}
	for _, group in groups do
		local prop = exhibitProp(group) :: string
		local model = group:FindFirstChild(prop, true)
		if not (model and model:IsA("Model")) then
			continue
		end
		local look = model:GetPivot().LookVector
		local facing = Vector3.new(look.X, 0, look.Z)
		facing = if facing.Magnitude > 1e-3 then facing.Unit else Vector3.zAxis
		local lo, hi = worldBounds(group)
		local center = (lo + hi) / 2
		-- Its plaque: the nearest unused Plaque_<prop> within 10 studs.
		local mine: Model? = nil
		local best = 10
		for _, plaqueModel in plaques do
			if not used[plaqueModel] and plaqueModel.Name == "Plaque_" .. prop then
				local d = (plaqueModel:GetPivot().Position - center) * Vector3.new(1, 0, 1)
				if d.Magnitude < best then
					best, mine = d.Magnitude, plaqueModel
				end
			end
		end
		if mine then
			used[mine] = true
			local pivot = mine:GetPivot()
			local foot = pivot.Position
			local dir = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z).Unit
			if not plaqueSpotOk(folder, foot, dir, { group, mine }) then
				local spot, spotDir = plaqueSpot(folder, group, facing, { group, mine })
				if spot and spotDir then
					mine:PivotTo(CFrame.lookAt(spot, spot + spotDir))
					moved += 1
				else
					table.insert(stuck, prop)
				end
			end
		else
			local kicker = roomKicker(folder, center)
			if kicker then
				local spot, spotDir = plaqueSpot(folder, group, facing, { group })
				if spot and spotDir then
					plaque(added, prop, spot, spotDir, kicker)
					made += 1
				else
					table.insert(stuck, prop)
				end
			end
		end
	end
	if #stuck > 0 then
		warn("Plaques: no readable spot for " .. table.concat(stuck, ", "))
	end
	return string.format("Plaques: %d moved, %d added, %d without a spot", moved, made, #stuck)
end

SECTIONS.Alcoves = function(folder)
	if folder:FindFirstChild("Alcoves") then
		warn("Alcoves already cut; rebuild the level from Prepare to recut them")
		return
	end
	local alcoves = Instance.new("Folder")
	alcoves.Name = "Alcoves"
	alcoves.Parent = folder
	local made = 0
	for i, spot in ALCOVE_SPOTS do
		if alcove(alcoves, i, spot[1], spot[2], folder) then
			made += 1
		end
	end
	print(string.format("Alcoves: %d of %d cut", made, #ALCOVE_SPOTS))
end

---------------------------------------------------------------------------
-- Hiding spots (Simulation/Hiding, HidingController, CrawlerHide). Two kinds:
--   Cabinet     a wardrobe / locker against a wall: fully hidden, but the ball
--               pries it open if it saw you get in (or its probe finds you)
--   Crawlspace  a cloth-draped exhibit table: you lie under it, hidden unless
--               the ball comes within HideRevealDistance
-- Each candidate snaps to the wall / floor it names and is only built if its
-- footprint and the space in front are clear (no props, paintings, frames) and
-- it is well away from every doorway and door button. Safe to rebuild.
---------------------------------------------------------------------------
local HIDING_SPOT_TAG: string = (Tags :: any).HidingSpot or "HidingSpot"
local HIDE_DOOR_CLEARANCE = 10 -- studs from any doorway marker / door / button
local CABINET = { W = 6, H = 10, D = 4 }
local CRAWL_TABLE = { L = 9, D = 6, Top = 3.4 }
local DIRS = { N = -Vector3.zAxis, S = Vector3.zAxis, E = Vector3.xAxis, W = -Vector3.xAxis }

-- { x, z, dir, y? }: cabinets name the wall they back onto; tables the way their open side faces.
-- (Paintings, plinths, rope lines and doorways rule out most walls; these were
-- picked from the gaps, and the checks below still skip any that collide.)
local CABINET_SPOTS = {
	{ -12, -30, "N" }, { 12, 30, "S" }, -- Lobby (between the door and the paintings)
	{ -52, -122, "W" }, { 52, -122, "E" }, -- Great Hall
	{ 136, -14, "W" }, { 136, 14, "W" }, { 224, 30, "E" }, -- Warehouse lockers (the last under the mezzanine)
	{ -150, -40, "N" }, { -190, 40, "S" }, { -205, 12, "W" }, { -136, 18, "E" }, -- Offices
	{ -40, 182, "S" }, { 46, 160, "E" }, { -44, 172, "W" }, -- Atrium (the east one moved off the Greenhouse door)
	{ -46, -246, "N" }, { 46, -246, "N" }, -- Hall of Fossils
	{ -100, -246, "N" }, { -186, -176, "W" }, -- Arms & Armour
	{ 92, -246, "N" }, { 186, -222, "E" }, -- East Asian Gallery (clear of the east door's surround)
	{ -186, 112, "W" }, { -78, 112, "E" }, -- Egyptian Hall
	{ 66, 70, "W" }, { 196, 70, "E" }, -- Hall of Flight & Space
	{ 46, 268, "E" }, -- Greenhouse (potting shed corner)
	{ 156, 213, "E" }, { 66, 157, "W" }, -- Hall of Legends
}
local CRAWL_SPOTS = {
	{ -22, -16, "E" }, { 22, 16, "W" }, -- Lobby
	{ -40, -138, "E" }, { 40, -138, "W" }, -- Great Hall
	{ 150, -22, "S" }, { 210, 30, "W" }, -- Warehouse
	{ -190, -12, "E" }, { -150, 2, "W" }, -- Offices
	{ 22, 150, "W" }, -- Atrium
	{ -20, -192, "E" }, -- Hall of Fossils
	{ -128, -214, "E" }, -- Arms & Armour
	{ 140, -208, "W" }, -- East Asian Gallery
	{ -96, 124, "E" }, -- Egyptian Hall
	{ 92, 114, "N" }, -- Hall of Flight & Space
	{ -62, 273, "N" }, { 8, 273, "N" }, -- Greenhouse (potting benches on the south wall)
	{ 80, 223, "N" }, -- Hall of Legends (under a display bench, south-west corner)
}
local HIDE_PAINTING_CLEARANCE = 8 -- never hide a painting (or its gold nook) behind a cabinet

local function hideParams(ignore: { Instance }): OverlapParams
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local list = table.clone(ignore)
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		table.insert(list, baseplate)
	end
	params.FilterDescendantsInstances = list
	return params
end

local function nearDoorway(position: Vector3): boolean
	for _, tag in { DOORWAY_TAG, DOOR_TAG, DOOR_BUTTON_TAG } do
		for _, instance in CollectionService:GetTagged(tag) do
			if instance:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
				local offset = instance.Position - position
				if Vector3.new(offset.X, 0, offset.Z).Magnitude < HIDE_DOOR_CLEARANCE and math.abs(offset.Y) < 16 then
					return true
				end
			end
		end
	end
	return false
end

local function floorAt(x: number, z: number, y: number, levelFolder: Instance): (number?, Instance?)
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	local list: { Instance } = { levelFolder }
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		table.insert(list, baseplate)
	end
	params.FilterDescendantsInstances = list
	local hit = Workspace:Raycast(Vector3.new(x, y + 8, z), Vector3.new(0, -16, 0), params)
	if hit then
		return hit.Position.Y, hit.Instance
	end
	return nil, nil
end

local function boxClear(cframe: CFrame, size: Vector3, params: OverlapParams): boolean
	return #Workspace:GetPartBoundsInBox(cframe, size, params) == 0
end

-- A hiding spot template (LevelObjects HidingSpot_Cabinet / HidingSpot_Crawlspace):
-- the furniture with its HideAnchor (HideType, and Pose/Exit/Eye moving with
-- the model) and PromptLocation. Only the id is per instance.
local function hideSpot(parent: Instance, templateName: string, id: string, cframe: CFrame)
	local model = template("LevelObjects", templateName, cframe, nil)
	local anchor = model and tagged(model, HIDING_SPOT_TAG)
	if not (model and anchor) then
		return
	end
	model.Name = id
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- doors, anchor and prompt arrive together
	anchor:SetAttribute("HideId", id)
	local inner = anchor.Parent
	if inner and inner ~= model and inner:IsA("Model") then
		inner.Name = id
	end
	model.Parent = parent
end

local function cabinet(parent: Instance, index: number, spec: { any }, levelFolder: Instance): string?
	local x, z, wallDir = spec[1], spec[2], DIRS[spec[3]]
	local floorY, floorPart = floorAt(x, z, spec[4] or 0, levelFolder)
	if floorY == nil then
		return "no floor"
	end
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Include
	rayParams.FilterDescendantsInstances = { levelFolder }
	local hit = Workspace:Raycast(Vector3.new(x, floorY + 5, z), wallDir * 30, rayParams)
	if hit == nil or hit.Normal:Dot(-wallDir) < 0.95 then
		return "no wall"
	end
	local c = CABINET
	local out = hit.Normal
	local base = Vector3.new(hit.Position.X, floorY, hit.Position.Z) + out * (c.D / 2 + 0.05)
	local frame = CFrame.lookAt(base + Vector3.new(0, c.H / 2, 0), base + Vector3.new(0, c.H / 2, 0) + out)
	if nearDoorway(base) then
		return "near a doorway"
	end
	for _, painting in CollectionService:GetTagged(PAINTING_TAG) do
		if painting:IsA("BasePart") and painting:IsDescendantOf(levelFolder) then
			local offset = painting.Position - base
			if Vector3.new(offset.X, 0, offset.Z).Magnitude < HIDE_PAINTING_CLEARANCE then
				return "in front of a painting"
			end
		end
	end
	local params = hideParams({ hit.Instance, floorPart :: Instance })
	if not boxClear(frame * CFrame.new(0, 0.3, 0), Vector3.new(c.W + 0.6, c.H - 0.4, c.D - 0.2), params) then
		return "blocked"
	end
	if not boxClear(frame * CFrame.new(0, -c.H / 2 + 3.3, -(c.D / 2 + 3)), Vector3.new(c.W, 6, 5.5), params) then
		return "front blocked"
	end

	-- Back against the wall, front (doors) out into the room.
	local footprint = templateAttribute("LevelObjects", "HidingSpot_Cabinet", "Footprint")
	local depth = if typeof(footprint) == "Vector3" then footprint.Z else c.D
	local foot = Vector3.new(hit.Position.X, floorY, hit.Position.Z) + out * (depth / 2)
	hideSpot(parent, "HidingSpot_Cabinet", "Cabinet" .. index, CFrame.lookAt(foot, foot + out))
	return nil
end

local function crawlTable(parent: Instance, index: number, spec: { any }, levelFolder: Instance): string?
	local x, z, out = spec[1], spec[2], DIRS[spec[3]]
	local floorY, floorPart = floorAt(x, z, spec[4] or 0, levelFolder)
	if floorY == nil then
		return "no floor"
	end
	local d = CRAWL_TABLE
	local center = Vector3.new(x, floorY, z)
	local frame = CFrame.lookAt(center, center + out) -- -Z (LookVector) = the open side
	if nearDoorway(center) then
		return "near a doorway"
	end
	local params = hideParams({ floorPart :: Instance })
	if not boxClear(frame * CFrame.new(0, d.Top / 2 + 0.3, 0), Vector3.new(d.L + 2, d.Top, d.D + 2), params) then
		return "blocked"
	end
	if not boxClear(frame * CFrame.new(0, 3.3, -(d.D / 2 + 3.5)), Vector3.new(d.L, 6, 5), params) then
		return "front blocked"
	end

	-- Centred on the spot, open side (valance) toward `out`.
	hideSpot(parent, "HidingSpot_Crawlspace", "Crawlspace" .. index, frame)
	return nil
end

SECTIONS.HidingSpots = function(folder)
	local old = folder:FindFirstChild("HidingSpots")
	if old then
		old:Destroy()
	end
	local spots = Instance.new("Folder")
	spots.Name = "HidingSpots"
	spots.Parent = folder
	if (require((ServerStorage:FindFirstChild("Source") :: any).Level.LevelFeatures:Clone()) :: any).HidingSpots ~= true then
		print("HidingSpots: off (LevelFeatures.HidingSpots)")
		return
	end
	local report = {}
	local made = 0
	for i, spec in CABINET_SPOTS do
		local why = cabinet(spots, i, spec, folder)
		if why then
			table.insert(report, string.format("cabinet %d (%d, %d) skipped: %s", i, spec[1], spec[2], why))
		else
			made += 1
		end
	end
	for i, spec in CRAWL_SPOTS do
		local why = crawlTable(spots, i, spec, folder)
		if why then
			table.insert(report, string.format("table %d (%d, %d) skipped: %s", i, spec[1], spec[2], why))
		else
			made += 1
		end
	end
	print(string.format("HidingSpots: %d of %d built\n%s", made, #CABINET_SPOTS + #CRAWL_SPOTS, table.concat(report, "\n")))
end

---------------------------------------------------------------------------
-- Security cameras (SecurityCameraService, SecurityCameraController). Each
-- camera is a wall-mounted Model (Mount, Arm, Head, Lens) tagged
-- SecurityCamera; its Pivot attribute is the head's hinge (LookVector into the
-- room). Its DockId names the DroneDock its drones launch from, and the
-- DroneArena (the room box the drones stay inside). Data-driven:
-- add rooms by adding rows. Safe to rebuild.
---------------------------------------------------------------------------
local SECURITY_CAMERA_TAG: string = (Tags :: any).SecurityCamera or "SecurityCamera"
local DRONE_DOCK_TAG: string = (Tags :: any).DroneDock or "DroneDock"
local DRONE_ARENA_TAG: string = (Tags :: any).DroneArena or "DroneArena"
local CAMERA_HEIGHT = 17
-- Parked for later: no cameras, docks or arenas are built, so
-- SecurityCameraService / SecurityCameraController find no tags and stay idle.
-- Set true to bring them back.
local SECURITY_ENABLED = false

-- { name, x, z, inward (direction into the room), dockId, phase (0-1) }
local CAMERA_SPOTS = {
	{ "GreatHallCamNW", -35, -170, Vector3.zAxis, "GreatHall", 0 },
	{ "GreatHallCamSE", 35, -110, -Vector3.zAxis, "GreatHall", 0.5 },
}
-- { dockId, x, y, z, inward }
local DRONE_DOCKS = {
	{ "GreatHall", 26, 18, -170, Vector3.zAxis }, -- off centre: the Hall of Fossils sign is over the north door
}
-- The room a dock's drones are kept inside (interior bounds): { dockId, x0, x1, y0, y1, z0, z1 }
local DRONE_ARENAS = {
	{ "GreatHall", -60, 60, 0, 22, -170, -110 },
}

-- LevelObjects SecurityCamera: back plate on the wall at CAMERA_HEIGHT, looking
-- `inward`; its Pivot attribute (the head's hinge) moves with it.
local function securityCamera(parent: Instance, spec: { any })
	local name, x, z, inward, dockId, phase = spec[1], spec[2], spec[3], spec[4], spec[5], spec[6]
	local wall = Vector3.new(x, CAMERA_HEIGHT, z)
	local model = template("LevelObjects", "SecurityCamera", CFrame.lookAt(wall, wall + inward), nil)
	local camera = model and tagged(model, SECURITY_CAMERA_TAG)
	if not (model and camera) then
		return
	end
	model.Name = name
	camera.Name = name
	camera:SetAttribute("DockId", dockId)
	camera:SetAttribute("Phase", phase)
	model.Parent = parent
end

SECTIONS.Cameras = function(folder)
	local old = folder:FindFirstChild("SecurityCameras")
	if old then
		old:Destroy()
	end
	if not SECURITY_ENABLED then
		print("Cameras: security cameras and bots are parked (SECURITY_ENABLED = false)")
		return
	end
	local cameras = Instance.new("Folder")
	cameras.Name = "SecurityCameras"
	for _, spec in CAMERA_SPOTS do
		securityCamera(cameras, spec)
	end
	for _, spec in DRONE_DOCKS do
		local id, x, y, z, inward = spec[1], spec[2], spec[3], spec[4], spec[5]
		local at = Vector3.new(x, y, z) -- on the wall face
		local model = template("LevelObjects", "DroneDock", CFrame.lookAt(at, at + inward), cameras)
		local dock = model and tagged(model, DRONE_DOCK_TAG)
		if model and dock then
			model.Name = "DroneDock_" .. id
			dock.Name = "DroneDock_" .. id
			dock:SetAttribute("DockId", id)
		end
	end
	for _, spec in DRONE_ARENAS do
		local id, x0, x1, y0, y1, z0, z1 = spec[1], spec[2], spec[3], spec[4], spec[5], spec[6], spec[7]
		local arena = part(cameras, "DroneArena_" .. id, Vector3.new(x1 - x0, y1 - y0, z1 - z0), CFrame.new((x0 + x1) / 2, (y0 + y1) / 2, (z0 + z1) / 2), Color3.fromRGB(80, 220, 255))
		arena.Transparency = 1
		arena.CanCollide = false
		arena.CanQuery = false -- the server builds a ZoneRoot zone from its box, outside Workspace
		arena.CanTouch = false
		arena.CastShadow = false
		arena:SetAttribute("DockId", id)
		CollectionService:AddTag(arena, DRONE_ARENA_TAG)
	end
	cameras.Parent = folder
	print(string.format("Cameras: %d cameras, %d drone docks, %d arenas", #CAMERA_SPOTS, #DRONE_DOCKS, #DRONE_ARENAS))
end

---------------------------------------------------------------------------
-- Lighting: about a third of the ceiling lamps flicker (LightingController
-- reads FlickerStyle), and swaying chandeliers hang in the Great Hall and the
-- Atrium. Chandeliers hang well above head height and don't collide, so they
-- never touch navigation.
---------------------------------------------------------------------------
local FLICKER_SHARE = 0.65
local FLICKER_STYLES = { { "Buzz", 0.35 }, { "Stutter", 0.4 }, { "Dying", 0.25 } }
---------------------------------------------------------------------------
-- Art: fills the free wall space of every room with framed public-domain art
-- (Level/ArtCatalog) in five sizes, plus one mural high on each big wall.
-- Runs after every prop, hiding spot and camera is placed: a frame only goes
-- where the wall face is solid behind all of it (no door, alcove or nook) and
-- nothing stands within ART_CLEARANCE in front of it. Salon rooms hang two
-- staggered rows; other rooms one row under a mural; corridors a few small
-- frames. ART_GOLD_FRAMES of the frames also hide a gold nook (Painting tag,
-- pulled off the wall by PaintingService like the original 34).
---------------------------------------------------------------------------
local ArtCatalog = require(ServerStorage.Source.Level.ArtCatalog)

type ArtPiece = { Id: number, Title: string, Artist: string, Date: string, Aspect: number, Mural: boolean }
type ArtStyle = { Frame: Color3, Material: Enum.Material }

local ART_STYLES: { ArtStyle } = {
	{ Frame = Color3.fromRGB(181, 145, 72), Material = Enum.Material.Metal }, -- gilt
	{ Frame = Color3.fromRGB(64, 42, 28), Material = Enum.Material.Wood }, -- dark wood
	{ Frame = Color3.fromRGB(22, 22, 24), Material = Enum.Material.SmoothPlastic }, -- black
}
-- Width ranges (studs) by size class, and the chance of each in a normal row.
local ART_SIZES = { S = { 2.5, 3.5 }, M = { 4, 6 }, L = { 7, 10 }, XL = { 12, 16 } }
local ART_ROW_WEIGHTS = { { "M", 0.45 }, { "L", 0.35 }, { "S", 0.12 }, { "XL", 0.08 } }
local ART_CLEARANCE = 3 -- nothing may stand this close in front of a frame
local ART_GAP = { 1.5, 3 } -- space between frames
local ART_CORRIDOR_GAP = { 10, 16 } -- corridors stay light: a frame every 15-20 studs
local ART_MARGIN = 2.5 -- from the ends of a wall segment
local ART_GOLD_FRAMES = 6
local ART_ROOM_SETS: { [string]: { string } } = {
	GreatHall = { "OldMasters", "Landscapes" },
	Lobby = { "OldMasters", "StillLife" },
	Offices = { "StillLife", "OldMasters" },
	Atrium = { "Landscapes", "Nature" },
	Warehouse = { "Landscapes" },
	HallOfFossils = { "Nature" },
	ArmsArmour = { "Medieval" },
	EastAsianGallery = { "EastAsian" },
	EgyptianHall = { "OldMasters" },
	FlightHall = { "Landscapes" },
	AssyrianRooms = { "OldMasters" },
	GreekRooms = { "OldMasters", "Landscapes" },
}
local ART_CORRIDOR_SETS = { "Landscapes", "StillLife", "OldMasters" }
local ART_SALON = { GreatHall = true, Lobby = true }
local ART_SKIP = { Elevator = true, BridgeA = true, BridgeB = true, Greenhouse = true, GreenhouseAtriumCorridor = true, GreenhouseEgyptCorridor = true, HallOfLegends = true, LegendsFlightCorridor = true, LegendsGreenhouseCorridor = true }
-- Parts an art frame may overlap: the room's own shell.
local ART_STRUCTURE = { Wall = true, Lintel = true, Sill = true, Ceiling = true, Floor = true, Runner = true, Baseplate = true }

-- A framed artwork on the wall face at `center` (canvas centre), looking along `normal`.
-- gold: the frame and canvas sit in an inner "Painting" model with the Painting tag, so
-- PaintingService can pull them off the wall.
local function frameArt(parent: Instance, art: ArtPiece, center: Vector3, normal: Vector3, width: number, height: number, style: ArtStyle, gold: string?): Model
	local model = Instance.new("Model")
	model.Name = "Art_" .. tostring(art.Id)
	model:SetAttribute("ArtTitle", string.sub(art.Title, 1, 48))
	-- Frame and canvas always sit in an inner "Painting" model: it's what a player carries.
	local holder = Instance.new("Model")
	holder.Name = "Painting"
	holder.Parent = model
	local look = CFrame.lookAt(center, center + normal)
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material): BasePart
		local p = part(holder, name, size, look * CFrame.new(offset), color, material)
		p.CanCollide = false
		p.CanTouch = false
		p.CastShadow = false
		return p
	end
	-- Canvas slightly off the wall; its Front face (-Z of the CFrame) looks along `normal`.
	local canvas = piece("Canvas", Vector3.new(width, height, 0.08), Vector3.new(0, 0, -0.12), Color3.new(1, 1, 1), Enum.Material.SmoothPlastic)
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Front
	decal.Texture = "rbxassetid://" .. tostring(art.Id)
	decal.Parent = canvas
	local bar = math.clamp(width * 0.05, 0.15, 0.55)
	local frame = piece("Frame", Vector3.new(width + bar * 2, bar, 0.3), Vector3.new(0, height / 2 + bar / 2, -0.15), style.Frame, style.Material)
	piece("FrameBottom", Vector3.new(width + bar * 2, bar, 0.3), Vector3.new(0, -height / 2 - bar / 2, -0.15), style.Frame, style.Material)
	piece("FrameLeft", Vector3.new(bar, height, 0.3), Vector3.new(-width / 2 - bar / 2, 0, -0.15), style.Frame, style.Material)
	piece("FrameRight", Vector3.new(bar, height, 0.3), Vector3.new(width / 2 + bar / 2, 0, -0.15), style.Frame, style.Material)
	-- Title and artist on the carried frame (heist labels and toasts).
	frame:SetAttribute("Title", string.sub(art.Title, 1, 48))
	frame:SetAttribute("Artist", string.sub(art.Artist, 1, 48))
	if gold then
		frame:SetAttribute("HidesNook", true)
		frame:SetAttribute("NookId", gold)
		CollectionService:AddTag(frame, PAINTING_TAG)
		-- The Pull prompt sits at the canvas centre, not on the top bar (out of reach
		-- on tall frames). In the outer model, so it stays put when the frame drops.
		local location = part(model, "PromptLocation", Vector3.new(1, 1, 0.2), look * CFrame.new(0, 0, -0.5), Color3.new(1, 1, 1))
		location.Transparency = 1
		location.CanCollide = false
		location.CanTouch = false
		location.CanQuery = false
		location:SetAttribute("ActionText", "Pull")
		location:SetAttribute("ObjectText", "Painting")
	end
	if width < 12 then -- murals stay on the wall
		makeCarryable(holder, frame, string.format("Art%d_%d_%d", math.round(center.X), math.round(center.Y * 10), math.round(center.Z)), math.max(width, height) + bar * 2)
	end
	-- Title plate under every frame (stays on the wall when a gold frame drops).
	do
		local plateCF = look * CFrame.new(0, -height / 2 - bar - 0.45, -0.08)
		local plate = part(model, "TitlePlate", Vector3.new(math.min(width, 3.2), 0.5, 0.06), plateCF, BRASS, Enum.Material.Metal)
		plate.CanCollide = false
		plate.CanTouch = false
		local gui = Instance.new("SurfaceGui")
		gui.Face = Enum.NormalId.Front
		gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
		gui.PixelsPerStud = 80
		gui.LightInfluence = 0.6
		gui.Parent = plate
		for i, line in { art.Title, art.Artist .. (if art.Date ~= "" then ", " .. art.Date else "") } do
			local label = Instance.new("TextLabel")
			label.Name = if i == 1 then "Title" else "Credit"
			label.BackgroundTransparency = 1
			label.Position = UDim2.fromScale(0.04, if i == 1 then 0.04 else 0.55)
			label.Size = UDim2.fromScale(0.92, if i == 1 then 0.5 else 0.38)
			label.TextScaled = true
			label.TextTruncate = Enum.TextTruncate.AtEnd
			label.TextColor3 = Color3.fromRGB(30, 24, 16)
			label.FontFace = Font.new("rbxasset://fonts/families/Balthazar.json", if i == 1 then Enum.FontWeight.Bold else Enum.FontWeight.Regular)
			label.Text = line
			label.Parent = gui
		end
	end
	-- Frames from L up and murals get a picture light washing down over them (the
	-- Art section's wall washers light the rest).
	if width >= 7 then
		local lamp = part(model, "PictureLight", Vector3.new(math.min(width * 0.5, 6), 0.25, 0.4), look * CFrame.new(0, height / 2 + bar + 0.4, -0.6), BRASS, Enum.Material.Metal)
		lamp.CanCollide = false
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Bottom
		light.Angle = 100
		light.Range = height + 4
		light.Brightness = 2.2
		light.Color = Color3.fromRGB(255, 226, 180)
		light.Parent = lamp
	end
	model.Parent = parent
	return model
end

-- The interior face of one wall segment: its centre line at floor level, the
-- direction into the room, the axis along the wall, its usable length and height.
type WallFace = { Origin: Vector3, Normal: Vector3, Along: Vector3, Length: number, Bottom: number, Top: number, Wall: BasePart }

local function wallFace(wall: BasePart, roomCenter: Vector3): WallFace?
	-- World-axis extents: rooms the relayout turned 90 degrees have walls whose local
	-- X runs along world Z.
	local cf = wall.CFrame
	local half = wall.Size / 2
	local function extent(axis: Vector3): number
		return 2 * (math.abs(cf.RightVector:Dot(axis)) * half.X + math.abs(cf.UpVector:Dot(axis)) * half.Y + math.abs(cf.LookVector:Dot(axis)) * half.Z)
	end
	local size = Vector3.new(extent(Vector3.xAxis), extent(Vector3.yAxis), extent(Vector3.zAxis))
	local alongX = size.X > size.Z
	if math.min(size.X, size.Z) > T + 0.5 or math.max(size.X, size.Z) < 6 then
		return nil -- not a straight wall segment, or too short for art
	end
	local p = wall.Position
	local normal = if alongX then Vector3.new(0, 0, if roomCenter.Z > p.Z then 1 else -1) else Vector3.new(if roomCenter.X > p.X then 1 else -1, 0, 0)
	local thickness = if alongX then size.Z else size.X
	return {
		Origin = Vector3.new(p.X, p.Y - size.Y / 2, p.Z) + normal * (thickness / 2),
		Normal = normal,
		Along = if alongX then Vector3.xAxis else Vector3.zAxis,
		Length = if alongX then size.X else size.Z,
		Bottom = p.Y - size.Y / 2,
		Top = p.Y + size.Y / 2,
		Wall = wall,
	}
end

-- True when a frame of `width` x `height` centred at `center` on `face` has solid wall
-- behind every part of it and nothing but the room shell within ART_CLEARANCE in front.
local function artFits(face: WallFace, center: Vector3, width: number, height: number, levelFolder: Instance): boolean
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Include
	rays.FilterDescendantsInstances = { levelFolder }
	local up = Vector3.yAxis
	for _, offset in { Vector3.zero, face.Along * (width / 2 - 0.2) + up * (height / 2 - 0.2), face.Along * -(width / 2 - 0.2) + up * (height / 2 - 0.2),
		face.Along * (width / 2 - 0.2) - up * (height / 2 - 0.2), face.Along * -(width / 2 - 0.2) - up * (height / 2 - 0.2) } do
		local start = center + offset + face.Normal * 0.6
		local hit = Workspace:Raycast(start, -face.Normal * 1.2, rays)
		if not hit or not ART_STRUCTURE[hit.Instance.Name] or hit.Distance > 0.75 then
			return false -- an opening, a recess, or something hanging there already
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { levelFolder }
	-- Windows sit inside the wall, where the clearance box below doesn't reach.
	local planeCF = CFrame.lookAt(center - face.Normal * (T / 2), center + face.Normal)
	for _, hit in Workspace:GetPartBoundsInBox(planeCF, Vector3.new(width + 1, height + 1, T), params) do
		if hit.Name == "WindowGlass" then
			return false
		end
	end
	local boxSize = Vector3.new(width + 1, height + 1, ART_CLEARANCE)
	local boxCF = CFrame.lookAt(center + face.Normal * (ART_CLEARANCE / 2 + 0.05), center + face.Normal * 5)
	for _, hit in Workspace:GetPartBoundsInBox(boxCF, boxSize, params) do
		-- Another wall standing in front of this one (a partition meeting it) blocks the
		-- frame; only the wall it hangs on doesn't (the box starts just off its face).
		local otherWall = (hit.Name == "Wall" or hit.Name == "Lintel" or hit.Name == "Sill") and hit ~= face.Wall
		if not ART_STRUCTURE[hit.Name] or otherWall then
			return false
		end
	end
	return true
end

-- Gold frames keep the same distance from doors and door buttons that Check asks of paintings.
local function nearDoor(center: Vector3, width: number): boolean
	for _, doorway in CollectionService:GetTagged(DOORWAY_TAG) do
		if doorway:IsA("BasePart") then
			local p = doorway.CFrame:PointToObjectSpace(center)
			if math.abs(p.X) < (doorway.Size.X + width) / 2 + 5 and math.abs(p.Z) < 4 then
				return true
			end
		end
	end
	for _, tag in { DOOR_TAG, DOOR_BUTTON_TAG } do
		for _, instance in CollectionService:GetTagged(tag) do
			local pos = if instance:IsA("BasePart") then instance.Position elseif instance:IsA("Model") then instance:GetPivot().Position else nil
			if pos and (pos - center).Magnitude < width / 2 + 6 then
				return true
			end
		end
	end
	return false
end

-- Artworks for a room from its sets, shuffled. peek() is the next one; take() uses it.
-- When the pool runs out it is reshuffled, so a big room with a small set repeats
-- pieces rather than leaving walls bare (never the same piece twice in a row).
type ArtPicker = { peek: () -> ArtPiece?, take: () -> () }
local function artPicker(sets: { string }, rng: Random, murals: boolean): ArtPicker
	local pool: { ArtPiece } = {}
	for _, setName in sets do
		for _, art in (ArtCatalog :: any)[setName] or {} do
			if art.Mural == murals then
				table.insert(pool, art)
			end
		end
	end
	rng:Shuffle(pool)
	local i = 1
	local last: ArtPiece? = nil
	return {
		peek = function()
			return pool[i]
		end,
		take = function()
			last = pool[i]
			i += 1
			if i > #pool and #pool > 1 and not murals then
				rng:Shuffle(pool)
				if pool[1] == last then
					pool[1], pool[#pool] = pool[#pool], pool[1]
				end
				i = 1
			end
		end,
	}
end

local function pickSize(rng: Random, weights: { { any } }): string
	local roll = rng:NextNumber()
	for _, entry in weights do
		roll -= entry[2]
		if roll <= 0 then
			return entry[1]
		end
	end
	return "M"
end

SECTIONS.Art = function(folder)
	local old = folder:FindFirstChild("Art")
	if old then
		old:Destroy()
	end
	local artFolder = Instance.new("Folder")
	artFolder.Name = "Art"
	artFolder.Parent = folder -- placed frames count as obstacles for the next ones
	local rng = Random.new(31)
	local counts = { S = 0, M = 0, L = 0, XL = 0, Mural = 0 }
	local perRoom: { [string]: number } = {}
	local goldLeft = ART_GOLD_FRAMES
	local goldOn = (require((ServerStorage:FindFirstChild("Source") :: any).Level.LevelFeatures:Clone()) :: any).GoldNooks == true
	local goldIndex = 100 -- NookIds Nook101.. stay clear of the original 34
	-- Titles stay unique across the whole level: the Paintings section's frames keep theirs.
	local Titles = require((ServerStorage:FindFirstChild("Source") :: any).Level.ArtTitles) :: any
	Titles.Reset()
	for _, frame in CollectionService:GetTagged(PAINTING_TAG) do
		local hung = frame:GetAttribute("Title")
		if typeof(hung) == "string" and frame:IsDescendantOf(folder) and not frame:IsDescendantOf(artFolder) then
			Titles.Claim(hung)
		end
	end
	local washed: { [BasePart]: boolean } = {}
	-- The Paintings section's frames (wall positions) get washed walls too.
	local hungAt: { Vector3 } = {}
	local hungFolder = folder:FindFirstChild("Paintings")
	for _, m in if hungFolder then hungFolder:GetChildren() else {} do
		if m:IsA("Model") and string.match(m.Name, "^Painting_") then
			table.insert(hungAt, m:GetPivot().Position)
		end
	end

	local rooms = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") and d:FindFirstChild("Ceiling") and not ART_SKIP[d.Name] and not d:IsDescendantOf(artFolder) then
			table.insert(rooms, d)
		end
	end
	table.sort(rooms, function(a, b)
		return a.Name < b.Name
	end)

	for _, roomModel in rooms do
		local ceiling = roomModel:FindFirstChild("Ceiling") :: BasePart
		local roomCenter = ceiling.Position
		local corridor = string.find(roomModel.Name, "Corridor") ~= nil or string.find(roomModel.Name, "Loop") ~= nil
		local sets = ART_ROOM_SETS[roomModel.Name] or ART_CORRIDOR_SETS
		-- Each room draws from its own seed, so adding or changing one room never
		-- reshuffles the art (and the sconces that fill the gaps) in the others.
		local seed = 31
		for i = 1, #roomModel.Name do
			seed = (seed * 31 + string.byte(roomModel.Name, i)) % 2147483647
		end
		rng = Random.new(seed)
		local nextArt = artPicker(sets, rng, false)
		local nextMural = artPicker(sets, rng, true)
		local salon = ART_SALON[roomModel.Name] == true
		local placed = 0

		local function hang(face: WallFace, art: ArtPiece, along: number, centerY: number, width: number, height: number, sizeName: string, canGold: boolean): boolean
			local center = face.Origin + face.Along * along + Vector3.new(0, centerY - face.Bottom, 0)
			if not artFits(face, center, width + 0.8, height + 1.2, folder) then
				return false
			end
			local gold: string? = nil
			if canGold and goldLeft > 0 and width >= 4.5 and height >= 3.6 and rng:NextNumber() < 0.35 and not nearDoor(center, width) then
				goldIndex += 1
				local nook = Vector3.new(center.X, centerY, center.Z)
				if not goldOn then
					-- Gold is off: draw what a nook would, so the layout stays the same.
					rng:NextInteger(1, 3)
					goldLeft -= 1
				elseif cutNook(nook, face.Normal, folder) then
					gold = string.format("Nook%02d", goldIndex)
					fillNook(artFolder, goldIndex, nook, face.Normal, rng:NextInteger(1, 3))
					goldLeft -= 1
				end
			end
			local shown = Titles.Unique(art.Title, art.Artist, art.Date)
			local label = table.clone(art)
			label.Title, label.Artist, label.Date = shown.Title, shown.Artist, shown.Date
			frameArt(artFolder, label, center + face.Normal * 0.02, face.Normal, width, height, ART_STYLES[rng:NextInteger(1, #ART_STYLES)], gold)
			washed[face.Wall] = true
			counts[sizeName] += 1
			placed += 1
			return true
		end

		-- Pack one row along a wall face: frames of random sizes centred at centerY, at most maxHeight tall.
		local function row(face: WallFace, centerY: number, maxHeight: number, weights: { { any } }, canGold: boolean, gap: { number })
			local cursor = ART_MARGIN
			local limit = face.Length - ART_MARGIN
			local misses = 0
			while cursor < limit and misses < 40 do
				local art = nextArt.peek()
				if not art then
					return
				end
				local sizeName = pickSize(rng, weights)
				local range = ART_SIZES[sizeName]
				local width = rng:NextNumber(range[1], range[2])
				local height = width / art.Aspect
				if height > maxHeight then
					height = maxHeight
					width = height * art.Aspect
				end
				if cursor + width > limit then
					return
				end
				local along = -face.Length / 2 + cursor + width / 2
				if hang(face, art, along, centerY, width, height, sizeName, canGold) then
					nextArt.take()
					cursor += width + rng:NextNumber(gap[1], gap[2])
				else
					cursor += 2 -- blocked: step past it and try the next piece here
					misses += 1
				end
			end
		end

		for _, child in roomModel:GetChildren() do
			if child:IsA("BasePart") and child.Name == "Wall" then
				local face = wallFace(child, roomCenter)
				local wallHeight = face and face.Top - face.Bottom or 0
				if face and wallHeight >= 12 then
					local base = face.Bottom
					if corridor then
						if face.Length >= 14 then
							row(face, base + 8, 4, { { "S", 0.4 }, { "M", 0.6 } }, false, ART_CORRIDOR_GAP)
						end
					elseif salon then
						row(face, base + 7.5, 6.5, { { "M", 0.5 }, { "L", 0.35 }, { "S", 0.15 } }, true, ART_GAP)
						row(face, base + 14.5, 5, { { "S", 0.45 }, { "M", 0.55 } }, false, ART_GAP)
					else
						local muralTop = math.min(face.Top - 1.9, base + 21.5) -- under the cornice (Portals trim)
						if face.Length >= 40 and muralTop - (base + 13.5) >= 5 then
							local art = nextMural.peek()
							if art then
								nextMural.take()
								local height = math.min(muralTop - (base + 13.5), 9)
								local width = math.min(height * art.Aspect, face.Length * 0.7)
								height = width / art.Aspect
								hang(face, art, 0, base + 13.5 + height / 2, width, height, "Mural", false)
							end
						end
						row(face, base + 8, 9.5, ART_ROW_WEIGHTS, true, ART_GAP)
					end
				end
			end
		end
		-- Gallery wash: one warm SurfaceLight per wall that carries art, from an invisible
		-- strip near the ceiling angled down at the frames. One light lights a whole wall
		-- evenly, where a lamp per frame would add hundreds.
		for _, child in roomModel:GetChildren() do
			local face = if child:IsA("BasePart") and child.Name == "Wall" then wallFace(child, roomCenter) else nil
			local holds = face ~= nil and washed[child] == true
			if face and not holds then
				for _, at in hungAt do
					local rel = at - face.Origin
					if math.abs(rel:Dot(face.Normal)) < 1.5 and math.abs(rel:Dot(face.Along)) < face.Length / 2 and at.Y > face.Bottom and at.Y < face.Top then
						holds = true
						break
					end
				end
			end
			if face and holds then
				local mountY = math.min(face.Top - 1, face.Bottom + (if corridor then 13 else 17))
				local out = if corridor then 4 else 6
				local at = face.Origin + face.Normal * out + Vector3.new(0, mountY - face.Origin.Y, 0)
				local aim = face.Origin + Vector3.new(0, face.Bottom + 8 - face.Origin.Y, 0)
				-- A bronze linear wash bar hung from the ceiling on two brass rods; its lens
				-- (Fixtures.glow) lights up with the room's switch.
				local length = math.max(face.Length - 2, 2)
				local strip = part(roomModel, "PaintingWash", Vector3.new(length, 0.6, 0.8), CFrame.lookAt(at, aim), Color3.fromRGB(58, 50, 42), Enum.Material.Metal)
				strip.CanCollide = false
				strip.CanTouch = false
				strip.CastShadow = false
				local roomTop = roomModel:GetAttribute("RoomMax")
				if typeof(roomTop) == "Vector3" and roomTop.Y > at.Y + 0.6 then
					for _, side in { -1, 1 } do
						local foot = at + face.Along * side * math.max(length / 2 - 1.5, 0)
						local rod = part(roomModel, "WashRod", Vector3.new(0.16, roomTop.Y - foot.Y, 0.16), CFrame.new(foot.X, (roomTop.Y + foot.Y) / 2, foot.Z), BRASS, Enum.Material.Metal)
						rod.CanCollide = false
						rod.CanTouch = false
						rod.CastShadow = false
					end
				end
				local wash = Instance.new("SurfaceLight")
				wash.Face = Enum.NormalId.Front
				wash.Angle = 75
				wash.Range = if corridor then 16 else 24
				wash.Brightness = if corridor then 1.8 else 2.6
				wash.Color = Color3.fromRGB(255, 230, 196)
				wash.Shadows = false
				wash.Parent = strip
			end
		end
		perRoom[roomModel.Name] = placed
	end

	local roomsLine = {}
	for name, n in perRoom do
		if n > 0 then
			table.insert(roomsLine, name .. " " .. n)
		end
	end
	table.sort(roomsLine)
	print(string.format("Art: %d S, %d M, %d L, %d XL, %d murals; %d hide gold; %s",
		counts.S, counts.M, counts.L, counts.XL, counts.Mural, if goldOn then ART_GOLD_FRAMES - goldLeft else 0, table.concat(roomsLine, ", ")))
end

-- Rooms lit mainly by chandeliers: every ceiling lamp there flickers (never just
-- Buzz), so the chandeliers' swinging shadows read clearly.
local CHANDELIER_ROOMS: { [string]: boolean } = { GreatHall = true, Lobby = true, Atrium = true }

-- A chandelier template hung from a ceiling point: LightingFixtures
-- Chandelier_Brass01..03 (CC0 brass) or LevelObjects Chandelier_Atrium (18 chain).
local function chandelier(parent: Instance, name: string, set: string, variant: string, ceiling: Vector3)
	local model = template(set, variant, CFrame.new(ceiling), nil)
	if not model then
		return
	end
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- mount and body stream together
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.CastShadow = false -- its own arms would hide its light core
		end
	end
	model:SetAttribute("FlickerSeed", math.floor(math.abs(ceiling.X * 13 + ceiling.Z * 7)) % 997 + 11)
	model.Parent = parent
end

---------------------------------------------------------------------------
-- Lighting recipes. Every room's ceiling grid (addLights) is re-dressed from
-- ROOM_LIGHTING: one fixture per grid point, a colour, a low fill and a cap
-- on shadow-casting lights, so light pools on the exhibits with dark gaps
-- between (good for hiding). Extras per room: wall sconces, track spots aimed
-- at the exhibits, chandeliers. Every fixture keeps a part named "Lamp" with a
-- PointLight, so the flicker pick and LightingController work unchanged, and
-- stays a Model named CeilingLamp pivoted on its ceiling point, so re-running
-- Lighting re-dresses the same points. Found fixtures are the LightingFixtures
-- set (assets/models/lighting/CREDITS.md); Lantern, OilLamp, IronRing, Track
-- and Tube are built here.
---------------------------------------------------------------------------
type LightRecipe = {
	fixture: string,
	color: Color3,
	brightness: number,
	range: number,
	drop: number?, -- studs a built fixture hangs below the ceiling
	sconce: string?, -- LightingFixtures wall template set along the walls
	sconceSpacing: number?,
	flicker: number?, -- share of lamps that misbehave (default FLICKER_SHARE)
}
local LIGHT_WARM = Color3.fromRGB(255, 206, 150)
local LIGHT_AMBER = Color3.fromRGB(255, 170, 92)
local LIGHT_LANTERN = Color3.fromRGB(255, 104, 56)
local LIGHT_FLAME = Color3.fromRGB(255, 140, 60)
local LIGHT_COOL = Color3.fromRGB(205, 222, 255)
local LIGHT_SODIUM = Color3.fromRGB(255, 176, 84)
local LIGHT_TUBE = Color3.fromRGB(226, 240, 255)
local LIGHT_CORRIDOR = Color3.fromRGB(186, 200, 232)
local LIGHT_EXIT = Color3.fromRGB(60, 255, 130)
local IRON = Color3.fromRGB(34, 32, 30)
local BRONZE = Color3.fromRGB(140, 96, 48)

local ROOM_LIGHTING: { [string]: LightRecipe } = {
	GreatHall = { fixture = "Lamp_Ceiling", color = LIGHT_WARM, brightness = 0.5, range = 34, sconce = "Sconce_Brass", sconceSpacing = 22 },
	Lobby = { fixture = "Lamp_Ceiling", color = LIGHT_WARM, brightness = 0.5, range = 34, sconce = "Sconce_Brass", sconceSpacing = 24 },
	Atrium = { fixture = "Lamp_Ceiling", color = LIGHT_WARM, brightness = 0.6, range = 40, sconce = "Sconce_Brass", sconceSpacing = 26 },
	ArmsArmour = { fixture = "IronRing", color = LIGHT_AMBER, brightness = 0.8, range = 32, drop = 6, sconce = "Sconce_Candle", sconceSpacing = 20 },
	EastAsianGallery = { fixture = "Lantern", color = LIGHT_LANTERN, brightness = 0.9, range = 32, drop = 5 },
	EgyptianHall = { fixture = "OilLamp", color = LIGHT_FLAME, brightness = 0.85, range = 34, drop = 9, sconce = "Sconce_Arandela", sconceSpacing = 24 },
	HallOfFossils = { fixture = "Track", color = LIGHT_COOL, brightness = 0.35, range = 40 },
	FlightHall = { fixture = "Track", color = LIGHT_COOL, brightness = 0.35, range = 50 },
	Greenhouse = { fixture = "Pendant_Caged", color = LIGHT_COOL, brightness = 0.35, range = 30 }, -- plus moonlight spots (glassHouse)
	HallOfLegends = { fixture = "Pendant_Caged", color = Color3.fromRGB(255, 70, 60), brightness = 0.35, range = 28, flicker = 0.9 }, -- the darkest room: red emergency glow, exhibits lit by their own cold spots
	Warehouse = { fixture = "Pendant_Caged", color = LIGHT_SODIUM, brightness = 0.8, range = 34 },
	Offices = { fixture = "Tube", color = LIGHT_TUBE, brightness = 0.7, range = 30, flicker = 0.85 },
	AssyrianRooms = { fixture = "OilLamp", color = LIGHT_FLAME, brightness = 0.75, range = 30, drop = 6 },
	GreekRooms = { fixture = "Lamp_Ceiling", color = LIGHT_WARM, brightness = 0.5, range = 30, sconce = "Sconce_Brass", sconceSpacing = 22 },
	-- The long front hall to the Greenhouse: corridor domes, much brighter (3 x BrightnessBoost 1.5 = 4.5).
	FrontHallWestCorridor = { fixture = "Lamp_Ceiling", color = LIGHT_CORRIDOR, brightness = 3, range = 28 },
}
-- Corridors and loop links: dim cold domes and exit signs.
local CORRIDOR_LIGHTING: LightRecipe = { fixture = "Lamp_Ceiling", color = LIGHT_CORRIDOR, brightness = 0.4, range = 28 }
local TRACK_SPOT = { Brightness = 4, Angle = 34, Color = Color3.fromRGB(240, 244, 255), Reach = 30 }

-- Post-processing: darker fill, a little contrast and a cool tint, so warm
-- fixtures and neon read as the light sources.
local GRADE = table.freeze({
	Ambient = Color3.fromRGB(12, 12, 16), -- near black: the fixtures do the lighting, so their shadows read
	OutdoorAmbient = Color3.fromRGB(24, 24, 30),
	EnvironmentDiffuseScale = 0.22,
	EnvironmentSpecularScale = 0.5,
	Bloom = { Intensity = 0.75, Size = 30, Threshold = 1.35 },
	Atmosphere = { Density = 0.42, Offset = 0.2, Haze = 0.15, Glare = 0, Color = Color3.fromRGB(150, 156, 172), Decay = Color3.fromRGB(58, 62, 74) },
	ColorCorrection = { Brightness = -0.02, Contrast = 0.12, Saturation = -0.1, TintColor = Color3.fromRGB(236, 240, 255) },
})

local BUILT_FIXTURES: { [string]: boolean } = { Lantern = true, OilLamp = true, IronRing = true, Track = true, Tube = true }

local function isCorridor(name: string): boolean
	return name:find("Corridor") ~= nil or name:match("^Loop") ~= nil
end

local function recipeFor(name: string): LightRecipe?
	return ROOM_LIGHTING[name] or (if isCorridor(name) then CORRIDOR_LIGHTING else nil)
end

local function fixturePart(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
	local p = part(parent, name, size, cframe, color, material)
	if shape then
		p.Shape = shape
	end
	return p
end

-- A built fixture hanging from `point` (the ceiling underside), pivoted there.
local function builtFixture(kind: string, point: Vector3, drop: number): Model
	local model = Instance.new("Model")
	local down = -Vector3.yAxis
	local function cord(length: number)
		fixturePart(model, "Cord", Vector3.new(0.14, length, 0.14), CFrame.new(point + down * (length / 2)), IRON, Enum.Material.Metal)
	end
	local sideways = CFrame.Angles(0, 0, math.pi / 2) -- a Cylinder's axis is X: stand it up
	if kind == "Lantern" then
		cord(drop)
		local top = point + down * drop
		fixturePart(model, "Cap", Vector3.new(0.35, 1.5, 1.5), CFrame.new(top + down * 0.17) * sideways, IRON, Enum.Material.Wood, Enum.PartType.Cylinder)
		fixturePart(model, "Lamp", Vector3.new(3, 2.4, 2.4), CFrame.new(top + down * 1.85) * sideways, Color3.fromRGB(190, 58, 32), Enum.Material.Neon, Enum.PartType.Cylinder)
		fixturePart(model, "Base", Vector3.new(0.3, 1.5, 1.5), CFrame.new(top + down * 3.5) * sideways, IRON, Enum.Material.Wood, Enum.PartType.Cylinder)
		fixturePart(model, "Tassel", Vector3.new(0.2, 1.2, 0.2), CFrame.new(top + down * 4.25), Color3.fromRGB(150, 30, 24), Enum.Material.Fabric)
	elseif kind == "OilLamp" then
		cord(drop)
		local bowl = point + down * (drop + 0.3)
		fixturePart(model, "Bowl", Vector3.new(0.6, 2.4, 2.4), CFrame.new(bowl) * sideways, BRONZE, Enum.Material.Metal, Enum.PartType.Cylinder)
		fixturePart(model, "Rim", Vector3.new(0.15, 2.7, 2.7), CFrame.new(bowl - down * 0.3) * sideways, BRONZE, Enum.Material.Metal, Enum.PartType.Cylinder)
		fixturePart(model, "Lamp", Vector3.new(0.6, 0.6, 0.6), CFrame.new(bowl - down * 0.6), LIGHT_FLAME, Enum.Material.Neon, Enum.PartType.Ball)
	elseif kind == "IronRing" then
		cord(drop)
		local ring = point + down * drop
		fixturePart(model, "Hoop", Vector3.new(0.25, 4.2, 4.2), CFrame.new(ring) * sideways, IRON, Enum.Material.Metal, Enum.PartType.Cylinder)
		for i = 0, 5 do
			local a = i * math.pi / 3
			local at = ring + Vector3.new(math.cos(a) * 1.7, 0, math.sin(a) * 1.7)
			fixturePart(model, "Candle", Vector3.new(0.7, 0.3, 0.3), CFrame.new(at - down * 0.47) * sideways, Color3.fromRGB(232, 222, 196), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
			fixturePart(model, "Flame", Vector3.new(0.18, 0.32, 0.18), CFrame.new(at - down * 0.98), LIGHT_AMBER, Enum.Material.Neon)
		end
		fixturePart(model, "Lamp", Vector3.new(0.45, 0.45, 0.45), CFrame.new(ring + down * 0.4), LIGHT_AMBER, Enum.Material.Neon, Enum.PartType.Ball)
	elseif kind == "Tube" then
		fixturePart(model, "Housing", Vector3.new(1.4, 0.3, 5.2), CFrame.new(point + down * 0.15), Color3.fromRGB(170, 172, 168), Enum.Material.Metal)
		fixturePart(model, "Lamp", Vector3.new(0.5, 0.2, 4.8), CFrame.new(point + down * 0.4), LIGHT_TUBE, Enum.Material.Neon)
	else -- Track: a rail with two adjustable heads (aimed later) and a dim lens
		fixturePart(model, "Rail", Vector3.new(0.3, 0.25, 8), CFrame.new(point + down * 0.125), IRON, Enum.Material.Metal)
		fixturePart(model, "Lamp", Vector3.new(0.4, 0.1, 0.4), CFrame.new(point + down * 0.3), LIGHT_COOL, Enum.Material.Neon)
		for _, dz in { -3, 3 } do
			local head = fixturePart(model, "TrackHead", Vector3.new(0.7, 0.7, 1.1), CFrame.new(point + Vector3.new(0, -0.8, dz)), IRON, Enum.Material.Metal)
			local spot = Instance.new("SpotLight")
			spot.Face = Enum.NormalId.Front
			spot.Brightness = TRACK_SPOT.Brightness
			spot.Angle = TRACK_SPOT.Angle
			spot.Color = TRACK_SPOT.Color
			spot.Shadows = false
			spot.Parent = head
		end
	end
	model.WorldPivot = CFrame.new(point)
	return model
end

-- Dress one ceiling point with the room's recipe. Returns the fixture's Lamp.
local function placeFixture(parent: Instance, roomName: string, recipe: LightRecipe, point: Vector3): BasePart?
	local model: Model?
	if BUILT_FIXTURES[recipe.fixture] then
		model = builtFixture(recipe.fixture, point, recipe.drop or 3)
	else
		model = template("LightingFixtures", recipe.fixture, CFrame.new(point), nil)
	end
	if not model then
		return nil
	end
	model.Name = "CeilingLamp"
	model:SetAttribute("Fixture", recipe.fixture)
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end
	local lamp = model:FindFirstChild("Lamp", true)
	if not (lamp and lamp:IsA("BasePart")) then
		model.Parent = parent
		return nil
	end
	local light = lamp:FindFirstChildWhichIsA("PointLight") or Instance.new("PointLight")
	light.Color = recipe.color
	light.Brightness = recipe.brightness
	light.Range = recipe.range
	light.Shadows = false
	light.Parent = lamp
	lamp:SetAttribute("Room", roomName)
	model.Parent = parent
	return lamp
end

local function levelRooms(folder: Instance): { Model }
	local rooms = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") and typeof(d:GetAttribute("RoomMin")) == "Vector3" then
			table.insert(rooms, d)
		end
	end
	return rooms
end

-- The room whose box holds `p` (the smallest, so a link beats a hall).
local function roomAt(rooms: { Model }, p: Vector3): Model?
	local best, bestArea = nil, math.huge
	for _, r in rooms do
		local lo, hi = r:GetAttribute("RoomMin") :: Vector3, r:GetAttribute("RoomMax") :: Vector3
		if p.X >= lo.X and p.X <= hi.X and p.Z >= lo.Z and p.Z <= hi.Z and p.Y >= lo.Y - 1 and p.Y <= hi.Y + 1 then
			local area = (hi.X - lo.X) * (hi.Z - lo.Z)
			if area < bestArea then
				best, bestArea = r, area
			end
		end
	end
	return best
end

-- Clear spots on a room's own walls, `height` above its floor, every `spacing`
-- studs: the wall must be there, no doorway within 3 studs, nothing in front.
local function wallSpots(roomModel: Model, spacing: number, height: number, doorways: { BasePart }): { CFrame }
	local lo, hi = roomModel:GetAttribute("RoomMin") :: Vector3, roomModel:GetAttribute("RoomMax") :: Vector3
	local y = lo.Y + height
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = { roomModel }
	local overlap = OverlapParams.new()
	local sides = {
		{ Vector3.new(lo.X, y, lo.Z), Vector3.xAxis, Vector3.zAxis, hi.X - lo.X },
		{ Vector3.new(lo.X, y, hi.Z), Vector3.xAxis, -Vector3.zAxis, hi.X - lo.X },
		{ Vector3.new(lo.X, y, lo.Z), Vector3.zAxis, Vector3.xAxis, hi.Z - lo.Z },
		{ Vector3.new(hi.X, y, lo.Z), Vector3.zAxis, -Vector3.xAxis, hi.Z - lo.Z },
	}
	local spots = {}
	for _, side in sides do
		local start, along, inward, length = side[1], side[2], side[3], side[4]
		local count = math.floor(length / spacing)
		for i = 1, count do
			local guess = start + along * (length * (i - 0.5) / count)
			local hit = Workspace:Raycast(guess + inward * 1.5, -inward * 3, ray)
			if not hit or hit.Instance.Name ~= "Wall" then
				continue -- an open corridor end, or a lintel over a door
			end
			local face = hit.Position
			local blocked = false
			for _, d in doorways do
				local rel = d.CFrame:PointToObjectSpace(face)
				if math.abs(rel.X) < d.Size.X / 2 + 3 and math.abs(rel.Z) < 4 and math.abs(rel.Y) < d.Size.Y / 2 + 4 then
					blocked = true
					break
				end
			end
			local cf = CFrame.lookAt(face, face + inward)
			if not blocked and boxClear(cf * CFrame.new(0, 0, -1.4), Vector3.new(2.6, 3.4, 2.4), overlap) then
				table.insert(spots, cf)
			end
		end
	end
	return spots
end

-- Aim each track head at the nearest exhibit group (plinth, case, dais) in
-- its room within reach, each group lit by at most two heads.
local function aimTracks(heads: { BasePart }, targets: { Vector3 })
	local used: { [number]: number } = {}
	for _, head in heads do
		local best, bestDist = nil, TRACK_SPOT.Reach
		for i, t in targets do
			local flat = Vector3.new(t.X - head.Position.X, 0, t.Z - head.Position.Z).Magnitude
			if (used[i] or 0) < 2 and flat < bestDist then
				best, bestDist = i, flat
			end
		end
		local aim = if best then targets[best] else head.Position - Vector3.new(0, 10, 0.01)
		if best then
			used[best] = (used[best] or 0) + 1
		end
		head.CFrame = CFrame.lookAt(head.Position, aim)
		local spot = head:FindFirstChildWhichIsA("SpotLight")
		if spot then
			spot.Range = math.min(60, (aim - head.Position).Magnitude + 12)
		end
	end
end

local function applyGrade()
	local lighting = game:GetService("Lighting")
	lighting.Ambient = GRADE.Ambient
	lighting.OutdoorAmbient = GRADE.OutdoorAmbient
	lighting.EnvironmentDiffuseScale = GRADE.EnvironmentDiffuseScale
	lighting.EnvironmentSpecularScale = GRADE.EnvironmentSpecularScale
	local bloom = lighting:FindFirstChildOfClass("BloomEffect") or Instance.new("BloomEffect")
	bloom.Intensity = GRADE.Bloom.Intensity
	bloom.Size = GRADE.Bloom.Size
	bloom.Threshold = GRADE.Bloom.Threshold
	bloom.Parent = lighting
	local atmosphere = lighting:FindFirstChildOfClass("Atmosphere") or Instance.new("Atmosphere")
	for key, value in GRADE.Atmosphere do
		(atmosphere :: any)[key] = value
	end
	atmosphere.Parent = lighting
	local grade = lighting:FindFirstChild("LevelGrade") or Instance.new("ColorCorrectionEffect")
	grade.Name = "LevelGrade"
	for key, value in GRADE.ColorCorrection do
		(grade :: any)[key] = value
	end
	grade.Parent = lighting
end

local function lightCounts(folder: Instance): string
	local point, spot, surface, shadowed = 0, 0, 0, 0
	for _, d in folder:GetDescendants() do
		if d:IsA("Light") then
			if d:IsA("PointLight") then
				point += 1
			elseif d:IsA("SpotLight") then
				spot += 1
			else
				surface += 1
			end
			if d.Shadows then
				shadowed += 1
			end
		end
	end
	return string.format("%d point, %d spot, %d surface, %d with shadows", point, spot, surface, shadowed)
end

---------------------------------------------------------------------------
-- Materials: CC0 PBR MaterialVariants (assets/materials/CREDITS.md), made in
-- MaterialService when the level builds, so they arrive with the level like
-- every package. Each room gets a floor finish (a thin, non-colliding,
-- non-queryable overlay, so the Ground stays the physics floor) and its walls
-- re-skinned; plinths and display cabinets get marble and dark wood. A part's
-- Color tints its variant, so walls keep their room colours.
---------------------------------------------------------------------------
type MaterialSpec = { base: Enum.Material, color: number, normal: number, roughness: number, metalness: number?, tile: number }
local MATERIALS: { [string]: MaterialSpec } = {
	SB_MarbleFloor = { base = Enum.Material.Marble, color = 76321400274220, normal = 107389084061983, roughness = 121694669763043, tile = 12 },
	SB_StoneFloor = { base = Enum.Material.Slate, color = 137327352746886, normal = 130928112691764, roughness = 73561130432184, tile = 10 },
	SB_Tatami = { base = Enum.Material.Fabric, color = 128769570724241, normal = 118267864829357, roughness = 110324590845769, tile = 10 },
	SB_Sandstone = { base = Enum.Material.Sandstone, color = 116333470625044, normal = 121129789382636, roughness = 110936026641862, tile = 12 },
	SB_Parquet = { base = Enum.Material.WoodPlanks, color = 134914757740040, normal = 122696555242016, roughness = 76129438009274, tile = 8 },
	SB_Concrete = { base = Enum.Material.Concrete, color = 93830991900784, normal = 123600306895984, roughness = 127947209203672, tile = 14 },
	SB_SteelPlate = { base = Enum.Material.Metal, color = 71737045006735, normal = 102006546756017, roughness = 112399137358023, metalness = 127672029875188, tile = 10 },
	SB_Plaster = { base = Enum.Material.Plaster, color = 128983908203965, normal = 109749162801478, roughness = 131295319516983, tile = 12 },
	SB_DarkWood = { base = Enum.Material.Wood, color = 115699309875400, normal = 71367213820942, roughness = 135321716464165, tile = 8 },
}
-- floor variant, its tint, wall variant (nil keeps the wall as built)
type RoomFinish = { floor: string, tint: Color3, walls: string? }
local FLOOR_LIGHT = Color3.fromRGB(235, 232, 226)
local ROOM_FINISH: { [string]: RoomFinish } = {
	GreatHall = { floor = "SB_MarbleFloor", tint = Color3.fromRGB(190, 184, 176), walls = "SB_Plaster" },
	Lobby = { floor = "SB_MarbleFloor", tint = Color3.fromRGB(190, 184, 176), walls = "SB_Plaster" },
	Atrium = { floor = "SB_MarbleFloor", tint = Color3.fromRGB(170, 170, 176), walls = "SB_Plaster" },
	ArmsArmour = { floor = "SB_StoneFloor", tint = FLOOR_LIGHT, walls = "SB_StoneFloor" },
	EastAsianGallery = { floor = "SB_Tatami", tint = FLOOR_LIGHT, walls = "SB_Plaster" },
	EgyptianHall = { floor = "SB_Sandstone", tint = FLOOR_LIGHT, walls = "SB_Sandstone" },
	HallOfFossils = { floor = "SB_Concrete", tint = Color3.fromRGB(150, 146, 140), walls = "SB_Plaster" },
	FlightHall = { floor = "SB_SteelPlate", tint = Color3.fromRGB(150, 154, 160), walls = "SB_Concrete" },
	HallOfLegends = { floor = "SB_StoneFloor", tint = Color3.fromRGB(90, 88, 92), walls = "SB_Plaster" },
	Warehouse = { floor = "SB_Concrete", tint = FLOOR_LIGHT, walls = "SB_Concrete" },
	Offices = { floor = "SB_Parquet", tint = FLOOR_LIGHT, walls = "SB_Plaster" },
	AssyrianRooms = { floor = "SB_Sandstone", tint = FLOOR_LIGHT, walls = "SB_Sandstone" },
	GreekRooms = { floor = "SB_MarbleFloor", tint = Color3.fromRGB(190, 184, 176), walls = "SB_Plaster" },
}
local CORRIDOR_FINISH: RoomFinish = { floor = "SB_Concrete", tint = Color3.fromRGB(130, 128, 124), walls = "SB_Plaster" }
local WALL_PARTS: { [string]: boolean } = { Wall = true, Lintel = true, Sill = true }

-- MaterialVariant maps can only be written by Studio and plugins (the build
-- from the command bar), not by game scripts. So the Studio build creates the
-- variants in MaterialService and the place saves them; the runtime build
-- (LevelService) only checks they are there. Returns the usable names.
local function makeVariants(): { [string]: boolean }
	local service = game:GetService("MaterialService")
	local usable: { [string]: boolean } = {}
	for name, spec in MATERIALS do
		local existing = service:FindFirstChild(name)
		local ok = pcall(function()
			local variant = existing or Instance.new("MaterialVariant")
			variant.Name = name
			variant.BaseMaterial = spec.base
			variant.ColorMap = "rbxassetid://" .. spec.color
			variant.NormalMap = "rbxassetid://" .. spec.normal
			variant.RoughnessMap = "rbxassetid://" .. spec.roughness
			variant.MetalnessMap = if spec.metalness then "rbxassetid://" .. spec.metalness else ""
			variant.StudsPerTile = spec.tile
			variant.Parent = service
		end)
		usable[name] = ok or (existing ~= nil and existing:IsA("MaterialVariant"))
		if not usable[name] then
			warn("Materials: MaterialVariant " .. name .. " is missing; build the level in Studio and save the place")
		end
	end
	return usable
end

local usableVariants: { [string]: boolean } = {}

local function skin(p: BasePart, variant: string)
	if not usableVariants[variant] then
		return
	end
	p.Material = MATERIALS[variant].base
	p.MaterialVariant = variant
end

SECTIONS.Materials = function(folder)
	usableVariants = makeVariants()
	local old = folder:FindFirstChild("FloorFinish")
	if old then
		old:Destroy()
	end
	local floors = Instance.new("Folder")
	floors.Name = "FloorFinish"
	local rooms, walls, cases = 0, 0, 0
	for _, roomModel in levelRooms(folder) do
		local finish = ROOM_FINISH[roomModel.Name] or (if isCorridor(roomModel.Name) then CORRIDOR_FINISH else nil)
		if not finish then
			continue
		end
		local lo, hi = roomModel:GetAttribute("RoomMin") :: Vector3, roomModel:GetAttribute("RoomMax") :: Vector3
		if roomModel:GetAttribute("Round") == true then -- the drum lays its own round floor
			for _, d in roomModel:GetDescendants() do
				if d:IsA("BasePart") and WALL_PARTS[d.Name] and finish.walls then
					skin(d, finish.walls)
					walls += 1
				end
			end
			continue
		end
		local p = part(floors, "Floor_" .. roomModel.Name, Vector3.new(hi.X - lo.X, 0.04, hi.Z - lo.Z), CFrame.new((lo.X + hi.X) / 2, lo.Y + 0.02, (lo.Z + hi.Z) / 2), finish.tint)
		skin(p, finish.floor)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		rooms += 1
		if finish.walls then
			for _, d in roomModel:GetDescendants() do
				if d:IsA("BasePart") and WALL_PARTS[d.Name] then
					skin(d, finish.walls)
					walls += 1
				end
			end
		end
	end
	-- Thresholds: each finish stops at its room's inner wall face, so the floor under
	-- a doorway (the wall's thickness, and any space between back-to-back walls)
	-- would show the baseplate. A stone sill runs from one room's floor to the next,
	-- a hair below the finishes so they never z-fight.
	local boxes: { { Vector3 } } = {}
	for _, roomModel in levelRooms(folder) do
		local lo, hi = roomModel:GetAttribute("RoomMin"), roomModel:GetAttribute("RoomMax")
		if typeof(lo) == "Vector3" and typeof(hi) == "Vector3" then
			table.insert(boxes, { lo, hi })
		end
	end
	local function onFloor(p: Vector3): boolean
		for _, b in boxes do
			if p.X > b[1].X and p.X < b[2].X and p.Z > b[1].Z and p.Z < b[2].Z and math.abs(p.Y - b[1].Y) < 1 then
				return true
			end
		end
		return false
	end
	local thresholds = 0
	for _, doorway in CollectionService:GetTagged(DOORWAY_TAG) do
		if doorway:IsA("BasePart") and doorway:IsDescendantOf(folder) then
			local look = doorway.CFrame.LookVector
			local n = Vector3.new(look.X, 0, look.Z)
			local floorY = doorway.Position.Y - doorway.Size.Y / 2
			if n.Magnitude > 0.5 then
				n = n.Unit
				local c = Vector3.new(doorway.Position.X, floorY, doorway.Position.Z)
				local function reach(dir: Vector3): number?
					for d = 0, 10, 0.25 do
						if onFloor(c + dir * d) then
							return d
						end
					end
					return nil
				end
				local ahead, behind = reach(n), reach(-n)
				if (ahead == nil) ~= (behind == nil) then -- a door onto no room (the lift cab): cover the wall
					ahead, behind = ahead or T + 0.3, behind or T + 0.3
				end
				if ahead and behind and ahead + behind > 0 then
					local length = ahead + behind + 0.6
					local mid = c + n * ((ahead - behind) / 2) + Vector3.new(0, 0.015, 0)
					local sill = part(floors, "Threshold", Vector3.new(doorway.Size.X, 0.03, length), CFrame.lookAt(mid, mid + n), Color3.fromRGB(150, 144, 134))
					skin(sill, "SB_MarbleFloor")
					sill.CanCollide = false
					sill.CanQuery = false
					sill.CanTouch = false
					thresholds += 1
				end
			end
		end
	end
	floors.Parent = folder
	-- Exhibit furniture: marble plinths, dark wood cabinets.
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and d.Parent and d.Parent:IsA("Model") then
			local group = d.Parent.Name
			if group:sub(1, 7) == "Plinth_" or group:sub(1, 5) == "Base_" then
				if d.Material == Enum.Material.Marble then
					skin(d, "SB_MarbleFloor")
					cases += 1
				elseif d.Material == Enum.Material.Wood then
					skin(d, "SB_DarkWood")
					cases += 1
				end
			elseif group:sub(1, 5) == "Case_" and d.Material == Enum.Material.Wood then
				skin(d, "SB_DarkWood")
				cases += 1
			end
		end
	end
	print(string.format("Materials: %d variants; %d room floors, %d thresholds, %d wall parts, %d plinth and case parts", #game:GetService("MaterialService"):GetChildren(), rooms, thresholds, walls, cases))
end

---------------------------------------------------------------------------
-- Fixture lights. Every light fixture's light may cast shadows: the part
-- holding it is tagged LightFixture (with its Room, and Emergency for exit
-- signs, which a switch never turns off) and its lights
-- get WantsShadow. Built with Shadows on, so the Studio preview shows them;
-- in the game each client's LightingController lets only the nearest few
-- cast (ShadowBudget). Fixture geometry never shadows its own light.
-- Not fixtures: storm flash sources, gold bars, the grounds' lamp heads,
-- the crypt portal lamps and the elevator shaft.
---------------------------------------------------------------------------
-- (One table, not separate locals: this module is near Luau's 200-local limit.)
local Fixtures = {
	FixtureTag = (Tags :: any).LightFixture or "LightFixture",
	SwitchTag = (Tags :: any).LightSwitch or "LightSwitch",
	SwitchHeight = 4.5,
}
Fixtures.LightParts = {
	Lamp = true, -- ceiling lamps, pendants, lanterns, oil lamps, iron rings, tubes, sconces, exit signs
	TrackHead = true,
	LightCore = true, -- chandeliers
	PictureLight = true,
	PaintingWash = true,
	Uplight = true,
	ExhibitSpot = true,
	Downlight = true,
	LampShade = true,
	Moonlight = true,
	ClipLamp = true,
	Bulb = true,
	CabLight = true,
}
Fixtures.Emergency = { Sign_Exit = true }

-- Brighter and further-reaching than the recipes, now that the rooms are lit
-- only by their fixtures.
Fixtures.BrightnessBoost = 1.5
Fixtures.RangeBoost = 1.25
-- Corridors this long or shorter (studs, along their run) have no switch of
-- their own: their lights follow the larger room they open into.
Fixtures.ShortCorridor = 20

-- Parts that are the glass, shade, bulb or flame of a fixture model, by
-- model name pattern -> part name patterns (plain find). Their bulbs are
-- inside them, so these glow instead (FixtureGlow).
Fixtures.GlowParts = {
	CeilingLamp = { "Light_Ceiling23", "NauticalLamp_Lamp" }, -- the ceiling globe; the warehouse lantern's glass
	Sconce_Brass = { "Light Bulb", "WallLampCloth" },
	Sconce_Arandela = { "Glass" },
	Sconce_Candle = { "Object_22" },
	Chandelier = { "Line008.0002", "Cylinder010.0022" }, -- the shade rings
}

function Fixtures.markGlow(glowPart: BasePart, onColor: Color3)
	if glowPart:GetAttribute("Glow") == true then
		return
	end
	glowPart:SetAttribute("Glow", true)
	glowPart:SetAttribute("GlowColor", onColor)
	glowPart:SetAttribute("OffColor", glowPart.Color)
	glowPart:SetAttribute("OffMaterial", if glowPart.Material == Enum.Material.Neon then "SmoothPlastic" else glowPart.Material.Name)
	glowPart.Material = Enum.Material.Neon
	if glowPart.Transparency > 0 and glowPart.Transparency < 1 then
		glowPart.Transparency = 0
	end
end

-- A glowing lens on the face a spotlight shines from: 70% of that face,
-- 0.06 thick, just proud of it.
function Fixtures.addLens(holder: BasePart, light: Light, color: Color3)
	local face = if light:IsA("SpotLight") then light.Face elseif light:IsA("SurfaceLight") then light.Face else Enum.NormalId.Bottom
	local n = Vector3.FromNormalId(face)
	local a = Vector3.new(math.abs(n.X), math.abs(n.Y), math.abs(n.Z))
	local size = holder.Size * (Vector3.one - a) * 0.7 + a * 0.06
	local depth = (holder.Size * a).Magnitude / 2 + 0.03
	local lens = Instance.new("Part")
	lens.Name = "Lens"
	lens.Anchored = true
	lens.CanCollide = false
	lens.CanQuery = false
	lens.CanTouch = false
	lens.CastShadow = false
	lens.Size = size
	lens.CFrame = holder.CFrame * CFrame.new(n * depth)
	lens.Color = Color3.fromRGB(40, 40, 38)
	lens.Material = Enum.Material.SmoothPlastic
	lens.Parent = holder
	Fixtures.markGlow(lens, color)
end

function Fixtures.glow(holder: BasePart, light: Light)
	local color = light.Color:Lerp(Color3.new(1, 1, 1), 0.35)
	if holder.Transparency < 1 and holder.Material == Enum.Material.Neon then
		Fixtures.markGlow(holder, holder.Color)
		holder:SetAttribute("GlowColor", holder.Color)
	end
	local model = holder.Parent
	if model and model:IsA("Model") and model:GetAttribute("RoomMin") == nil then
		if model.Name == "CeilingLamp" then
			-- Built fixtures' own neon (the iron ring's flames, a track's rail lamp).
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") and d.Material == Enum.Material.Neon and d.Transparency < 1 then
					Fixtures.markGlow(d, d.Color)
				end
			end
		end
		for modelPattern, names in Fixtures.GlowParts do
			if not string.find(model.Name, modelPattern, 1, true) then
				continue
			end
			for _, d in model:GetDescendants() do
				if d:IsA("BasePart") and d.Transparency < 1 then
					for _, name in names do
						if string.find(d.Name, name, 1, true) then
							Fixtures.markGlow(d, color)
						end
					end
				end
			end
		end
	end
	-- A solid light head (picture lights, uplights, track heads, wash bars...) gets a lens.
	if (light:IsA("SpotLight") or light:IsA("SurfaceLight")) and holder.Transparency < 1 and holder.Material ~= Enum.Material.Neon then
		Fixtures.addLens(holder, light, color)
	end
end

function Fixtures.mark(folder: Instance, rooms: { Model }): (number, number)
	local fixtures, lights = 0, 0
	local seen: { [BasePart]: boolean } = {}
	for _, d in folder:GetDescendants() do
		if not d:IsA("Light") then
			continue
		end
		local holder = d.Parent
		if not (holder and holder:IsA("BasePart") and Fixtures.LightParts[holder.Name]) then
			continue
		end
		d.Shadows = true
		d:SetAttribute("WantsShadow", true)
		d.Brightness *= Fixtures.BrightnessBoost
		if d:IsA("PointLight") or d:IsA("SpotLight") or d:IsA("SurfaceLight") then
			(d :: any).Range = math.min(60, (d :: any).Range * Fixtures.RangeBoost)
		end
		lights += 1
		if seen[holder] then
			continue
		end
		seen[holder] = true
		fixtures += 1
		Fixtures.glow(holder, d)
		holder.CastShadow = false
		CollectionService:AddTag(holder, Fixtures.FixtureTag)
		if typeof(holder:GetAttribute("Room")) ~= "string" then
			local owner = roomAt(rooms, holder.Position)
			if owner then
				holder:SetAttribute("Room", owner.Name)
			end
		end
		local model = holder:FindFirstAncestorWhichIsA("Model")
		while model do
			if Fixtures.Emergency[model.Name] then
				holder:SetAttribute("Emergency", true)
				break
			end
			model = model:FindFirstAncestorWhichIsA("Model")
		end
	end
	return fixtures, lights
end

---------------------------------------------------------------------------
-- Light switches: one per lit room and corridor (anything with a recipe),
-- on the room side of a doorway, just past its jamb at hand height.
-- A brass plate (tagged LightSwitch, Room) with a toggle and a
-- PromptLocation; LightSwitchService adds the prompt and keeps each room's
-- state, LightSwitchController turns that room's fixtures on and off.
---------------------------------------------------------------------------
-- A big wall lever: an iron backplate, a brass hub, a lever arm with a
-- crossbar grip that swings up (on) or down (off) through the front, and an
-- indicator lamp (red off, green on) so the switch can be found in the dark.
-- Built in the off pose; LightSwitchController swings it and colours the lamp.
-- The lever's pose is Fixtures.leverPose, shared with the client by geometry:
-- hub = Plate.CFrame * (0, 0, -0.25), arm turned about the plate's X axis.
Fixtures.LeverOff = math.rad(-150)
function Fixtures.leverPose(hub: CFrame, angle: number, along: number): CFrame
	return hub * CFrame.Angles(angle, 0, 0) * CFrame.new(0, along, 0)
end

function Fixtures.switch(parent: Instance, roomName: string, cf: CFrame)
	local model = Instance.new("Model")
	model.Name = "LightSwitch"
	-- Streams in and out whole, so the plate never arrives without its
	-- Indicator and lever (LightSwitchController finds them when it does).
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local iron = Color3.fromRGB(46, 44, 42)
	local plate = part(model, "Plate", Vector3.new(1.5, 2.8, 0.2), cf * CFrame.new(0, 0, -0.1), iron, Enum.Material.DiamondPlate)
	local hub = plate.CFrame * CFrame.new(0, 0, -0.25)
	local hubPart = part(model, "Hub", Vector3.new(0.5, 0.55, 0.55), hub, BRASS, Enum.Material.Metal)
	hubPart.Shape = Enum.PartType.Cylinder
	part(model, "Lever", Vector3.new(0.22, 1.3, 0.22), Fixtures.leverPose(hub, Fixtures.LeverOff, 0.65), Color3.fromRGB(70, 66, 62), Enum.Material.Metal)
	local grip = part(model, "Grip", Vector3.new(0.95, 0.32, 0.32), Fixtures.leverPose(hub, Fixtures.LeverOff, 1.35), Color3.fromRGB(150, 32, 28), Enum.Material.SmoothPlastic)
	grip.Shape = Enum.PartType.Cylinder
	local lamp = part(model, "Indicator", Vector3.one * 0.28, plate.CFrame * CFrame.new(0.55, 0.6, -0.2), Color3.fromRGB(255, 40, 30), Enum.Material.Neon)
	lamp.Shape = Enum.PartType.Ball
	local glow = Instance.new("PointLight")
	glow.Name = "Glow"
	glow.Color = lamp.Color
	glow.Brightness = 0.8
	glow.Range = 5
	glow.Shadows = false
	glow.Parent = lamp
	local prompt = part(model, "PromptLocation", Vector3.one * 0.5, cf * CFrame.new(0, 0, -1), BRASS)
	prompt.Transparency = 1
	prompt:SetAttribute("ActionText", "Pull")
	prompt:SetAttribute("ObjectText", "Lights")
	for _, p in model:GetChildren() do
		local bp = p :: BasePart
		bp.CanCollide = false
		bp.CanTouch = false
		bp.CanQuery = false
		bp.CastShadow = p.Name == "Lever" or p.Name == "Grip"
	end
	plate:SetAttribute("Room", roomName)
	CollectionService:AddTag(plate, Fixtures.SwitchTag)
	model.PrimaryPart = plate
	model.Parent = parent
end

function Fixtures.placeSwitches(parent: Instance, rooms: { Model }, doorways: { BasePart }, tied: { [string]: string }): { string }
	local placed = {}
	local overlap = OverlapParams.new()
	for _, roomModel in rooms do
		if not recipeFor(roomModel.Name) or tied[roomModel.Name] then
			continue
		end
		local lo = roomModel:GetAttribute("RoomMin") :: Vector3?
		if not lo then
			continue
		end
		local ray = RaycastParams.new()
		ray.FilterType = Enum.RaycastFilterType.Include
		ray.FilterDescendantsInstances = { roomModel }
		local done = false
		for _, d in doorways do
			local look = d.CFrame.LookVector
			local reach = d.Size.Z / 2 + 3
			local inward: Vector3? = nil
			if roomAt(rooms, d.Position + look * reach) == roomModel then
				inward = look
			elseif roomAt(rooms, d.Position - look * reach) == roomModel then
				inward = -look
			end
			if not inward then
				continue
			end
			local flatIn = Vector3.new(inward.X, 0, inward.Z).Unit
			-- Past the jamb (3 studs from the opening), else further along.
			for _, offset in { 3, 4.5, 6 } do
				for _, side in { 1, -1 } do
					local along = d.CFrame.RightVector * side * (d.Size.X / 2 + offset)
					local base = Vector3.new(d.Position.X, lo.Y + Fixtures.SwitchHeight, d.Position.Z) + along
					local hit = Workspace:Raycast(base + flatIn * 2, -flatIn * 4, ray)
					if hit and hit.Instance.Name == "Wall" then
						local cf = CFrame.lookAt(hit.Position, hit.Position + flatIn)
						if boxClear(cf * CFrame.new(0, 0, -0.9), Vector3.new(1.9, 3.2, 1.7), overlap) then
							Fixtures.switch(parent, roomModel.Name, cf)
							table.insert(placed, roomModel.Name)
							done = true
							break
						end
					end
				end
				if done then
					break
				end
			end
			if done then
				break
			end
		end
		if not done then
			done = Fixtures.wallSwitch(parent, roomModel, lo, ray, overlap)
			if done then
				table.insert(placed, roomModel.Name)
			end
		end
	end
	table.sort(placed)
	return placed
end

-- Short connector corridors share the switch of the larger room beside them
-- (by floor area, rooms before corridors). Their fixtures' Room becomes that
-- room, so the room's lever lights them too. Returns { [corridor] = room }.
function Fixtures.tieShort(folder: Instance, rooms: { Model }, doorways: { BasePart }): { [string]: string }
	local function area(m: Model): number
		local size = (m:GetAttribute("RoomMax") :: Vector3) - (m:GetAttribute("RoomMin") :: Vector3)
		return size.X * size.Z + (if isCorridor(m.Name) then 0 else 1e6)
	end
	local tied: { [string]: string } = {}
	local best: { [string]: Model } = {}
	for _, d in doorways do
		local look = d.CFrame.LookVector
		local reach = d.Size.Z / 2 + 3
		local a, b = roomAt(rooms, d.Position + look * reach), roomAt(rooms, d.Position - look * reach)
		if not (a and b) or a == b then
			continue
		end
		for _, pair in { { a, b }, { b, a } } do
			local corridor, other = pair[1], pair[2]
			if not isCorridor(corridor.Name) then
				continue
			end
			local size = (corridor:GetAttribute("RoomMax") :: Vector3) - (corridor:GetAttribute("RoomMin") :: Vector3)
			if math.max(size.X, size.Z) > Fixtures.ShortCorridor then
				continue
			end
			local current = best[corridor.Name]
			if not current or area(other) > area(current) or (area(other) == area(current) and other.Name < current.Name) then
				best[corridor.Name] = other
			end
		end
	end
	for name, owner in best do
		-- A short corridor tied to another short corridor would have no switch.
		if not tied[owner.Name] then
			tied[name] = owner.Name
		end
	end
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and CollectionService:HasTag(d, Fixtures.FixtureTag) then
			local owner = tied[d:GetAttribute("Room") :: any]
			if owner then
				d:SetAttribute("Room", owner)
			end
		end
	end
	return tied
end

-- No clear spot beside a doorway (short connector corridors open across
-- their whole width): the nearest clear wall seen from the room's centre.
function Fixtures.wallSwitch(parent: Instance, roomModel: Model, lo: Vector3, ray: RaycastParams, overlap: OverlapParams): boolean
	local hi = roomModel:GetAttribute("RoomMax") :: Vector3?
	if not hi then
		return false
	end
	local centre = Vector3.new((lo.X + hi.X) / 2, lo.Y + Fixtures.SwitchHeight, (lo.Z + hi.Z) / 2)
	local reach = math.max(hi.X - lo.X, hi.Z - lo.Z)
	-- Walls only, so exhibits in the middle (the Hall of Legends' statues) don't stop the rays.
	local walls = {}
	for _, c in roomModel:GetChildren() do
		if c.Name == "Wall" then
			table.insert(walls, c)
		end
	end
	ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	ray.FilterDescendantsInstances = walls
	local spots = {}
	for _, dir in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local side = Vector3.new(dir.Z, 0, dir.X)
		for _, offset in { 0, 4, -4, 8, -8, 12, -12, 16, -16, 20, -20 } do
			local from = centre + side * offset
			local hit = Workspace:Raycast(from, dir * reach, ray)
			local out = if hit then Vector3.new(hit.Normal.X, 0, hit.Normal.Z) else Vector3.zero
			if hit and out.Magnitude > 0.5 then
				table.insert(spots, { Position = hit.Position, Out = out.Unit, Distance = hit.Distance + math.abs(offset) * 0.1 })
			end
		end
	end
	table.sort(spots, function(a, b)
		return a.Distance < b.Distance
	end)
	for _, spot in spots do
		local cf = CFrame.lookAt(spot.Position, spot.Position + spot.Out)
		if boxClear(cf * CFrame.new(0, 0, -0.9), Vector3.new(1.9, 3.2, 1.7), overlap) then
			Fixtures.switch(parent, roomModel.Name, cf)
			return true
		end
	end
	return false
end

SECTIONS.Lighting = function(folder)
	for _, name in { "Chandeliers", "LightFixtures" } do
		local old = folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local before = lightCounts(folder)
	local rooms = levelRooms(folder)
	local doorways: { BasePart } = {}
	for _, d in CollectionService:GetTagged(DOORWAY_TAG) do
		if d:IsA("BasePart") and d:IsDescendantOf(folder) then
			table.insert(doorways, d)
		end
	end
	local exhibits: { Vector3 } = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") then
			for _, prefix in PLAQUE_GROUP_PREFIXES do
				if d.Name:sub(1, #prefix) == prefix then
					local cf, size = d:GetBoundingBox()
					table.insert(exhibits, cf.Position + Vector3.new(0, size.Y / 2, 0))
					break
				end
			end
		end
	end

	-- 1. Re-dress every ceiling point with its room's fixture.
	local roomLamps: { [string]: { BasePart } } = {}
	local heads: { [string]: { BasePart } } = {}
	for _, roomModel in rooms do
		local recipe = recipeFor(roomModel.Name)
		if not recipe then
			continue
		end
		local points = {}
		for _, child in roomModel:GetChildren() do
			if child:IsA("Model") and child.Name == "CeilingLamp" then
				table.insert(points, child:GetPivot().Position)
				child:Destroy()
			end
		end
		table.sort(points, function(a, b)
			return if a.X == b.X then a.Z < b.Z else a.X < b.X
		end)
		local lamps = {}
		for _, point in points do
			local lamp = placeFixture(roomModel, roomModel.Name, recipe, point)
			if lamp then
				table.insert(lamps, lamp)
				local fixture = lamp:FindFirstAncestorWhichIsA("Model")
				for _, head in if fixture then fixture:GetChildren() else {} do
					if head:IsA("BasePart") and head.Name == "TrackHead" then
						heads[roomModel.Name] = heads[roomModel.Name] or {}
						table.insert(heads[roomModel.Name], head)
					end
				end
			end
		end
		roomLamps[roomModel.Name] = lamps
	end
	for roomName, list in heads do
		local targets = {}
		for _, t in exhibits do
			local r = roomAt(rooms, t)
			if r and r.Name == roomName then
				table.insert(targets, t)
			end
		end
		aimTracks(list, targets)
	end

	-- 2. Wall sconces and exit signs.
	local fixtures = Instance.new("Folder")
	fixtures.Name = "LightFixtures"
	fixtures.Parent = folder -- in Workspace, so the clearance queries see what's placed
	local sconces, exits = 0, 0
	for _, roomModel in rooms do
		local recipe = recipeFor(roomModel.Name)
		if recipe and recipe.sconce then
			for _, cf in wallSpots(roomModel, recipe.sconceSpacing or 24, 9, doorways) do
				local model = template("LightingFixtures", recipe.sconce, cf, nil)
				local lamp = model and model:FindFirstChild("Lamp", true)
				if model and lamp and lamp:IsA("BasePart") then
					local light = lamp:FindFirstChildWhichIsA("PointLight")
					if light then
						light.Color = recipe.color
						light.Brightness = 0.9
						light.Range = 12
						light.Shadows = false
					end
					lamp:SetAttribute("Room", roomModel.Name)
					model.Parent = fixtures
					sconces += 1
				end
			end
		end
	end
	-- An exit sign over every opening from a room into a corridor, on the room side.
	local placedExits: { Model } = {}
	for _, d in doorways do
		local look = d.CFrame.LookVector
		local reach = d.Size.Z / 2 + 3
		local a, b = roomAt(rooms, d.Position + look * reach), roomAt(rooms, d.Position - look * reach)
		if not (a and b) or isCorridor(a.Name) == isCorridor(b.Name) then
			continue
		end
		local inward = if isCorridor(a.Name) then -look else look
		local roomSide = if isCorridor(a.Name) then b else a
		local portalTop = d:GetAttribute("PortalTop")
		local top = math.max(d.Position.Y + d.Size.Y / 2, if typeof(portalTop) == "number" then portalTop - 0.6 else 0)
		if top + 2 > (roomSide:GetAttribute("RoomMax") :: Vector3).Y then
			continue -- no lintel to hang it on
		end
		local face = Vector3.new(d.Position.X, top + 1.1, d.Position.Z) + inward * (d.Size.Z / 2)
		local sign = template("LightingFixtures", "Sign_Exit", CFrame.lookAt(face, face + inward), nil)
		if sign then
			local light = sign:FindFirstChildWhichIsA("SurfaceLight", true)
			if light then
				light.Color = LIGHT_EXIT
			end
			-- The doorway's surround (Portals: a pediment, battlements, a
			-- cornice) can rise past PortalTop and stand proud of the wall:
			-- lift the sign clear above it, or if the ceiling is too close,
			-- bring it out in front of it.
			local portals = folder:FindFirstChild("Portals")
			local signCf, signSize = sign:GetBoundingBox()
			if portals then
				local params = OverlapParams.new()
				params.FilterType = Enum.RaycastFilterType.Include
				params.FilterDescendantsInstances = { portals }
				local high, proud = -math.huge, 0
				for _, p in Workspace:GetPartBoundsInBox(signCf, signSize + Vector3.new(0.2, 0.2, 1), params) do
					local r = p.CFrame
					local half = p.Size / 2
					local function extent(axis: Vector3): number
						return math.abs(r.RightVector:Dot(axis)) * half.X + math.abs(r.UpVector:Dot(axis)) * half.Y + math.abs(r.LookVector:Dot(axis)) * half.Z
					end
					high = math.max(high, p.Position.Y + extent(Vector3.yAxis))
					proud = math.max(proud, (p.Position - face):Dot(inward) + extent(inward))
				end
				if high > -math.huge then
					local lift = high + 0.15 - (signCf.Position.Y - signSize.Y / 2)
					local ceiling = (roomSide:GetAttribute("RoomMax") :: Vector3).Y
					if signCf.Position.Y + signSize.Y / 2 + lift < ceiling - 0.2 then
						-- Up onto the surround's top and out to its front, so its lip can't hide the sign's lower half.
						sign:PivotTo(sign:GetPivot() + Vector3.new(0, math.max(lift, 0), 0) + inward * math.max(proud, 0))
					else
						sign:PivotTo(sign:GetPivot() + inward * (proud + 0.05))
					end
				end
			end
			-- A doorway marked on both faces of its wall gets one sign: keep the
			-- one further out into the room (the other is buried in the wall).
			local at = sign:GetPivot()
			local keep = true
			for i, other in placedExits do
				local o = other:GetPivot()
				local apart = (o.Position - at.Position) * Vector3.new(1, 0, 1)
				if apart.Magnitude < 3.5 and o.LookVector:Dot(at.LookVector) > 0.9 then
					if (at.Position - o.Position):Dot(at.LookVector) > 0 then
						other:Destroy()
						table.remove(placedExits, i)
						exits -= 1
					else
						keep = false
					end
					break
				end
			end
			if keep then
				sign.Parent = fixtures
				table.insert(placedExits, sign)
				exits += 1
			else
				sign:Destroy()
			end
		end
	end
	for _, d in fixtures:GetDescendants() do
		if d:IsA("BasePart") then
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
			d.CastShadow = false
		end
	end

	-- 3. Chandeliers.
	local chandeliers = Instance.new("Folder")
	chandeliers.Name = "Chandeliers"
	chandelier(chandeliers, "HallChandelierNorth", "LightingFixtures", "Chandelier_Brass01", Vector3.new(-282, H, -30))
	chandelier(chandeliers, "HallChandelierSouth", "LightingFixtures", "Chandelier_Brass01", Vector3.new(-282, H, 30))
	-- Over the open floor between the clock column (Lobby centre, z 123) and the entrance.
	chandelier(chandeliers, "LobbyChandelier", "LightingFixtures", "Chandelier_Brass02", Vector3.new(0, H, 143))
	chandeliers.Parent = folder

	-- 4. Flicker: a seeded pick of lamps, so rebuilds choose the same ones.
	local rng = Random.new(42)
	local lamps = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "Lamp" and d:FindFirstChildWhichIsA("PointLight") then
			table.insert(lamps, d)
		end
	end
	table.sort(lamps, function(a, b)
		return if a.Position.X == b.Position.X then a.Position.Z < b.Position.Z else a.Position.X < b.Position.X
	end)
	local flickering = 0
	for i, lamp in lamps do
		CollectionService:RemoveTag(lamp, FLICKER_TAG)
		local roomName = lamp:GetAttribute("Room")
		local recipe = if typeof(roomName) == "string" then recipeFor(roomName) else nil
		local inChandelierRoom = typeof(roomName) == "string" and CHANDELIER_ROOMS[roomName] == true
		local roll = rng:NextNumber()
		if inChandelierRoom or roll < (if recipe and recipe.flicker then recipe.flicker else FLICKER_SHARE) then
			local pick, style = rng:NextNumber(), "Buzz"
			for _, entry in FLICKER_STYLES do
				if pick < entry[2] then
					style = entry[1]
					break
				end
				pick -= entry[2]
			end
			if inChandelierRoom and style == "Buzz" then
				style = "Stutter"
			end
			lamp:SetAttribute("FlickerStyle", style)
			lamp:SetAttribute("FlickerSeed", i * 37 + 5)
			CollectionService:AddTag(lamp, FLICKER_TAG)
			flickering += 1
		end
	end

	-- 5. Every fixture light may cast shadows; a light switch in each lit room.
	local fixtureCount, fixtureLights = Fixtures.mark(folder, rooms)
	local tied = Fixtures.tieShort(folder, rooms, doorways)
	local switched = Fixtures.placeSwitches(fixtures, rooms, doorways, tied)
	local tiedList = {}
	for corridor, owner in tied do
		table.insert(tiedList, corridor .. " -> " .. owner)
	end
	table.sort(tiedList)

	applyGrade()
	print(string.format("Lighting: %d sconces, %d exit signs; %d of %d lamps flicker", sconces, exits, flickering, #lamps))
	print(string.format("Fixtures: %d fixtures with %d shadow lights; %d light switches (%s)", fixtureCount, fixtureLights, #switched, table.concat(switched, ", ")))
	print(string.format("Short corridors on their room's switch (%d): %s", #tiedList, table.concat(tiedList, ", ")))
	print("Lights before: " .. before .. "\nLights after:  " .. lightCounts(folder))
end

---------------------------------------------------------------------------
-- Elevator: where every round starts (GameFlowService / ElevatorController).
-- A cab off the south corridor's east wall (doors at z 62), 22 x 20 inside
-- and 12 tall, with a window in its back wall onto a small dark fake shaft
-- whose light bars (Tags.ShaftLight) the client scrolls past during the ride.
-- The cab never moves. Its two door panels are ordinary Tags.Door panels
-- (DoorId "Elevator", Locked: no buttons), opened by GameFlowService.
---------------------------------------------------------------------------
local ELEVATOR = {
	DoorZ = 62, -- middle of the opening in the corridor wall (x 7..9)
	DoorWidth = DOOR,
	DoorHeight = 10,
	Cab = { x0 = 9, x1 = 31, z0 = 52, z1 = 72, height = 12 }, -- inside
	ShaftX1 = 41, -- the fake shaft runs x 33..41 behind the cab's back wall
	Window = { z0 = 56, z1 = 68, y0 = 3.5, y1 = 10.5 },
	SpawnAt = Vector3.new(20, 0, 62),
	DoorOpenTime = 2.2,
}
-- The cab, its doors, display, lights, fake shaft and zones are the
-- LevelObjects Elevator template, its open side (the doors) facing -X into the
-- south corridor; the opening in the corridor wall is cut here.
local ELEVATOR_AT = CFrame.lookAt(Vector3.new(25, 0, ELEVATOR.DoorZ), Vector3.new(0, 0, ELEVATOR.DoorZ))

-- Cut the door opening into the corridor wall (older builds were made
-- before the Core spec had it). Does nothing when it's already open.
local function cutElevatorOpening(levelFolder: Instance, keep: Instance)
	local e = ELEVATOR
	local cutCFrame = CFrame.new(8, e.DoorHeight / 2, e.DoorZ)
	local cutSize = Vector3.new(2.4, e.DoorHeight, e.DoorWidth)
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { keep }
	for _, wall in Workspace:GetPartBoundsInBox(cutCFrame, cutSize - Vector3.new(0.2, 0.2, 0.2), params) do
		if not wall:IsDescendantOf(levelFolder) or wall.Name ~= "Wall" or CollectionService:HasTag(wall, DOORWAY_TAG) then
			continue
		end
		local cutter = Instance.new("Part")
		cutter.Size = cutSize
		cutter.CFrame = cutCFrame
		cutter.Anchored = true
		local ok, result = pcall(function()
			return wall:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
		end)
		cutter:Destroy()
		if ok and result then
			local union = result :: UnionOperation
			union.Name = wall.Name
			union.Anchored = true
			union.UsePartColor = true
			union.Color = wall.Color
			union.Material = wall.Material
			union.Parent = wall.Parent
			wall:Destroy()
		else
			warn("elevator opening cut failed:", result)
		end
	end
	-- Lintel and doorway marker, unless the wall already had this opening.
	local hasMarker = false
	for _, m in CollectionService:GetTagged(DOORWAY_TAG) do
		if m:IsA("BasePart") and (m.Position - Vector3.new(8, e.DoorHeight / 2, e.DoorZ)).Magnitude < 2 then
			hasMarker = true
		end
	end
	if not hasMarker then
		marker(keep, Vector3.new(8, e.DoorHeight / 2, e.DoorZ), e.DoorWidth, e.DoorHeight, false)
	end
end

SECTIONS.Elevator = function(folder)
	local old = folder:FindFirstChild("Elevator")
	if old then
		old:Destroy()
	end
	local e = ELEVATOR
	local model = template("LevelObjects", "Elevator", ELEVATOR_AT, folder)
	if not model then
		return
	end
	model.Name = "Elevator"
	cutElevatorOpening(folder, model) -- after the template: it brings its own doorway marker

	-- Spawn in the cab (Finish does the same for fresh builds).
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawn then
		spawn.CFrame = CFrame.new(e.SpawnAt + Vector3.new(0, spawn.Size.Y / 2, 0))
		spawn.Transparency = 1
		spawn.CanCollide = false
		spawn.Neutral = true
		for _, child in spawn:GetChildren() do
			if child:IsA("Decal") then
				child:Destroy()
			end
		end
	end
	print("Elevator: built off the south corridor (doors at z " .. e.DoorZ .. ")")
end

SECTIONS.Finish = function(folder)
	-- Spawn in the lobby: reuse the old one from the backup if it went there.
	local spawn = Workspace:FindFirstChildWhichIsA("SpawnLocation", true)
	if spawn == nil then
		local backup = ServerStorage:FindFirstChild("Level_Backup")
		local old = backup and backup:FindFirstChildWhichIsA("SpawnLocation", true)
		spawn = if old then old:Clone() else Instance.new("SpawnLocation")
	end
	local spawnPart = spawn :: SpawnLocation
	spawnPart.Anchored = true
	-- ELEVATOR is in the old coordinates: the elevator now stands where Relayout put it.
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local spawnAt = Plan.MapPoint(ELEVATOR.SpawnAt) or ELEVATOR.SpawnAt
	spawnPart.CFrame = CFrame.new(spawnAt + Vector3.new(0, spawnPart.Size.Y / 2, 0))
	spawnPart.Transparency = 1 -- the round starts in the elevator; no pad on its floor
	spawnPart.CanCollide = false
	spawnPart.Neutral = true
	spawnPart.Duration = 0 -- no spawn force field (the sparkly bubble) on players
	for _, child in spawnPart:GetChildren() do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end
	spawnPart.Parent = folder
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
			ball.CFrame = CFrame.new(-282, 4, 0) -- the Parthenon gallery (Great Hall)
			ball.AssemblyLinearVelocity = Vector3.zero
		end
	end
end

-- Read-only audit. A room model dragged in Studio leaves the paintings, plaques
-- and props that were built for it hanging in mid-air or in its doorways.
local function check(folder: Folder): string
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	local exclude: { Instance } = {}
	for _, name in { "Paintings", "Museum", "Chandeliers", "Art", "Rooms" } do
		local child = folder:FindFirstChild(name)
		if child then
			table.insert(exclude, child)
		end
	end
	for _, doorway in CollectionService:GetTagged(DOORWAY_TAG) do
		table.insert(exclude, doorway)
	end
	params.FilterDescendantsInstances = exclude
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	-- Doorway markers have CanQuery off, so test those with plain bounds maths.
	local doorways: { BasePart } = {}
	for _, doorway in CollectionService:GetTagged(DOORWAY_TAG) do
		if doorway:IsA("BasePart") then
			table.insert(doorways, doorway)
		end
	end
	local doors: { Instance } = {}
	for _, tag in { DOOR_TAG, DOOR_BUTTON_TAG } do
		for _, instance in CollectionService:GetTagged(tag) do
			table.insert(doors, instance)
		end
	end
	overlap.FilterDescendantsInstances = doors

	local problems: { string } = {}
	local count = 0
	for _, frame in CollectionService:GetTagged(PAINTING_TAG) do
		if not (frame:IsA("BasePart") and frame:IsDescendantOf(folder)) or frame:GetAttribute("Dropped") == true then
			continue
		end
		count += 1
		local normal = frame.CFrame.LookVector
		local back = frame.CFrame * CFrame.new(0, 0, frame.Size.Z / 2)
		local missing = 0
		for _, corner in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
			local point = (back * CFrame.new(corner.X * frame.Size.X * 0.47, corner.Y * frame.Size.Y * 0.47, 0)).Position
			local hit = Workspace:Raycast(point + normal * 0.3, -normal * 1.2, params)
			if not hit or (hit.Position - point).Magnitude > 0.15 then
				missing += 1
			end
		end
		local name = (frame.Parent :: Instance).Name
		if missing > 0 then
			table.insert(problems, string.format("%s at (%.0f, %.0f): no wall behind %d of 4 corners", name, frame.Position.X, frame.Position.Z, missing))
		end
		local inDoorway = false
		for _, doorway in doorways do
			local p = doorway.CFrame:PointToObjectSpace(frame.Position)
			if math.abs(p.X) < (doorway.Size.X + frame.Size.X) / 2 + 2 and math.abs(p.Y) < (doorway.Size.Y + frame.Size.Y) / 2 and math.abs(p.Z) < 3 then
				inDoorway = true
			end
		end
		if inDoorway or #Workspace:GetPartBoundsInBox(frame.CFrame, frame.Size + Vector3.new(6, 2, 3), overlap) > 0 then
			table.insert(problems, string.format("%s at (%.0f, %.0f): in or next to a doorway", name, frame.Position.X, frame.Position.Z))
		end
	end
	if #problems == 0 then
		return string.format("Check: all %d paintings are on a wall and clear of doors", count)
	end
	return string.format("Check: %d problem(s) in %d paintings\n%s", #problems, count, table.concat(problems, "\n"))
end

---------------------------------------------------------------------------
-- Level design audit (read-only; the /level-iterate skill scores the level
-- from this). Run AuditPrep first, in its own call: it turns door panels
-- non-solid so the navigation mesh can rebuild with every door open; Audit
-- then measures and puts the doors back.
---------------------------------------------------------------------------
local MAIN_ROOMS = { "Lobby", "GreatHall", "Warehouse", "Offices", "Atrium", "HallOfFossils", "ArmsArmour", "EastAsianGallery", "EgyptianHall", "FlightHall", "Greenhouse", "HallOfLegends", "AssyrianRooms", "GreekRooms" }
-- Raised places a player can stand (mezzanines, bridge) that the ball must reach too.
local RAISED_SPOTS: { { any } } = {
	{ "Warehouse mezzanine", Vector3.new(-35, UPPER + 3, -230) },
	{ "Upper ring (north)", Vector3.new(0, UPPER + 3, -49) },
	{ "Upper ring (south)", Vector3.new(0, UPPER + 3, 49) },
}
local AUDIT_SKIP = {
	Wall = true, Sill = true, Lintel = true, Ceiling = true, Floor = true, Lamp = true, DoorwayMarker = true,
	Mezzanine = true, MezzanineRail = true, Ramp = true, RampRail = true, Runner = true, Ground = true,
	CeilingLamp = true, Root = true, PromptLocation = true,
}

type AuditRoom = { Name: string, Model: Model, Min: Vector3, Max: Vector3, Main: boolean, Corridor: boolean }

local function auditRooms(folder: Folder): { AuditRoom }
	local rooms = {}
	local main: { [string]: boolean } = {}
	for _, name in MAIN_ROOMS do
		main[name] = true
	end
	for _, model in folder:GetDescendants() do
		if model:IsA("Model") and model:FindFirstChild("Ceiling") then
			-- The room's own box (walls included) when it has one: a model turned
			-- by Relayout reports its bounding box in its own, turned, axes.
			local lo, hi = model:GetAttribute("RoomMin"), model:GetAttribute("RoomMax")
			local min, max
			if typeof(lo) == "Vector3" and typeof(hi) == "Vector3" then
				min, max = lo - Vector3.new(T, 0, T), hi + Vector3.new(T, T, T)
			else
				local cf, size = model:GetBoundingBox()
				min, max = cf.Position - size / 2, cf.Position + size / 2
			end
			table.insert(rooms, {
				Name = model.Name,
				Model = model,
				Min = min,
				Max = max,
				Main = main[model.Name] == true,
				Corridor = string.find(model.Name, "Corridor") ~= nil or string.find(model.Name, "Loop") ~= nil or string.find(model.Name, "Bridge") ~= nil,
			})
		end
	end
	table.sort(rooms, function(a, b)
		return a.Name < b.Name
	end)
	return rooms
end

local function inside(space: AuditRoom, point: Vector3, margin: number): boolean
	return point.X >= space.Min.X - margin and point.X <= space.Max.X + margin
		and point.Y >= space.Min.Y - margin and point.Y <= space.Max.Y + margin
		and point.Z >= space.Min.Z - margin and point.Z <= space.Max.Z + margin
end

local function floorPoint(space: AuditRoom): Vector3
	local c = (space.Min + space.Max) / 2
	return Vector3.new(c.X, space.Min.Y + 3, c.Z)
end

local function auditPrep(): string
	local count = 0
	for _, door in CollectionService:GetTagged(DOOR_TAG) do
		if door:IsA("BasePart") and door:GetAttribute("AuditWasCollide") == nil then
			door:SetAttribute("AuditWasCollide", door.CanCollide)
			door.CanCollide = false
			count += 1
		end
	end
	return string.format("AuditPrep: %d door panels non-solid; run Audit in the next call", count)
end

local function audit(folder: Folder): string
	local lines: { string } = {}
	local rooms = auditRooms(folder)
	local doorways: { BasePart } = {}
	for _, d in CollectionService:GetTagged(DOORWAY_TAG) do
		if d:IsA("BasePart") and d:IsDescendantOf(folder) then
			table.insert(doorways, d)
		end
	end

	-- Graph: two spaces are linked by a doorway marker that sits in both.
	local exits: { [string]: number } = {}
	local edges, seen = 0, {}
	for _, doorway in doorways do
		local touching = {}
		for _, space in rooms do
			if inside(space, doorway.Position, 1.5) then
				table.insert(touching, space)
			end
		end
		for i = 1, #touching do
			exits[touching[i].Name] = (exits[touching[i].Name] or 0) + (if #touching > 1 then 1 else 0)
			for j = i + 1, #touching do
				local key = touching[i].Name .. "|" .. touching[j].Name
				if not seen[key] then
					seen[key] = true
					edges += 1
				end
			end
		end
	end
	-- Components (for the loop count: cycles = edges - nodes + components).
	local parent: { [string]: string } = {}
	local function find(x: string): string
		while parent[x] and parent[x] ~= x do
			x = parent[x]
		end
		return x
	end
	for _, space in rooms do
		parent[space.Name] = space.Name
	end
	for key in seen do
		local a, b = string.match(key, "^(.-)|(.+)$")
		if a and b then
			parent[find(a)] = find(b)
		end
	end
	local components = 0
	for _, space in rooms do
		if find(space.Name) == space.Name then
			components += 1
		end
	end
	local deadEnds = {}
	table.insert(lines, "Rooms (exits = openings into another space):")
	for _, space in rooms do
		local n = exits[space.Name] or 0
		if n <= 1 then
			table.insert(deadEnds, space.Name)
		end
		if space.Main then
			table.insert(lines, string.format("  %s: %d exits", space.Name, n))
		end
	end
	table.insert(lines, string.format("Graph: %d spaces, %d links, %d loop(s), %d component(s); dead ends: %s",
		#rooms, edges, edges - #rooms + components, components, if #deadEnds > 0 then table.concat(deadEnds, ", ") else "none"))

	-- Reachability from the lobby, for a player and for the ball.
	local lobby
	for _, space in rooms do
		if space.Name == "Lobby" then
			lobby = space
		end
	end
	local targets: { { any } } = {}
	for _, space in rooms do
		if space.Main and space.Name ~= "Lobby" then
			table.insert(targets, { space.Name, floorPoint(space) })
		end
	end
	for _, spot in RAISED_SPOTS do
		table.insert(targets, spot)
	end
	local doorsOpen = true
	for _, door in CollectionService:GetTagged(DOOR_TAG) do
		if door:IsA("BasePart") and door.CanCollide then
			doorsOpen = false
		end
	end
	table.insert(lines, string.format("Reach from Lobby (doors %s):", if doorsOpen then "open" else "AS THEY ARE: run AuditPrep first"))
	if lobby then
		local from = floorPoint(lobby)
		local agents = { { "player", 2, 5 }, { "ball", 3.5, 6 } }
		local playerOnly = {}
		for _, target in targets do
			local results = {}
			for _, agent in agents do
				local path = PathfindingService:CreatePath({ AgentRadius = agent[2], AgentHeight = agent[3], AgentCanJump = true, WaypointSpacing = 5 })
				local ok = pcall(function()
					path:ComputeAsync(from, target[2])
				end)
				results[agent[1]] = ok and path.Status == Enum.PathStatus.Success
			end
			if results.player and not results.ball then
				table.insert(playerOnly, target[1])
			end
			table.insert(lines, string.format("  %s: player %s, ball %s", target[1], if results.player then "yes" else "NO", if results.ball then "yes" else "NO"))
		end
		table.insert(lines, "Player-only spots: " .. (if #playerOnly > 0 then table.concat(playerOnly, ", ") else "none"))
	end
	for _, door in CollectionService:GetTagged(DOOR_TAG) do
		local was = door:GetAttribute("AuditWasCollide")
		if door:IsA("BasePart") and typeof(was) == "boolean" then
			door.CanCollide = was
			door:SetAttribute("AuditWasCollide", nil)
		end
	end

	-- Straight sightlines down corridors (no breaks = nowhere to duck out of sight).
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	local ignore: { Instance } = {}
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		table.insert(ignore, ball)
	end
	rayParams.FilterDescendantsInstances = ignore
	table.insert(lines, "Corridor sightlines (longest clear straight run):")
	for _, space in rooms do
		if space.Corridor then
			local size = space.Max - space.Min
			local alongX = size.X > size.Z
			local c = floorPoint(space)
			local axis = if alongX then Vector3.xAxis else Vector3.zAxis
			local half = (if alongX then size.X else size.Z) / 2 - 0.5
			local start = c - axis * half
			local hit = Workspace:Raycast(start, axis * half * 2, rayParams)
			local alcoveCount = 0
			local alcoves = folder:FindFirstChild("Alcoves")
			for _, a in if alcoves then alcoves:GetChildren() else {} do
				if a:IsA("Model") and inside(space, a:GetPivot().Position, 7) then
					alcoveCount += 1
				end
			end
			table.insert(lines, string.format("  %s: %.0f of %.0f studs, %d alcove(s) to duck into", space.Name, if hit then hit.Distance else half * 2, half * 2, alcoveCount))
		end
	end

	-- Hiding: solid props that block sight (full >= 5 tall, half 2.5..5), and landmarks.
	local objects: { { any } } = {} -- { position, size, name }
	local function addObject(inst: Instance)
		if inst:IsA("BasePart") then
			if inst.CanCollide and not AUDIT_SKIP[inst.Name] and inst.Transparency < 0.9 then
				table.insert(objects, { inst.Position, inst.Size, inst.Name })
			end
		elseif inst:IsA("Model") and not AUDIT_SKIP[inst.Name] then
			local cf, size = inst:GetBoundingBox()
			table.insert(objects, { cf.Position, size, inst.Name })
		end
	end
	for _, space in rooms do
		for _, child in space.Model:GetChildren() do
			addObject(child)
		end
	end
	for _, name in { "Core", "Museum", "Landmarks", "Exhibits" } do
		local group = folder:FindFirstChild(name)
		if group then
			for _, piece in group:GetChildren() do
				if piece:IsA("Model") and piece:FindFirstChild("Ceiling") == nil then
					-- A template copy wraps its body in an inner model beside its Root: count the body's pieces.
					local body: Instance = piece
					local inner = piece:FindFirstChildWhichIsA("Model")
					if piece:FindFirstChild("Root") and inner and #piece:GetChildren() <= 3 then
						body = inner
					end
					for _, child in body:GetChildren() do
						addObject(child)
					end
				elseif piece:IsA("BasePart") then
					addObject(piece)
				end
			end
		end
	end
	table.insert(lines, "Main rooms: hiding (full / half), landmarks, lamps flickering:")
	for _, space in rooms do
		if not space.Main then
			continue
		end
		local full, half = 0, 0
		for _, object in objects do
			local position: Vector3, size: Vector3 = object[1], object[2]
			if inside(space, position, 0) and math.min(size.X, size.Z) >= 2 then
				local top = position.Y + size.Y / 2 - space.Min.Y + 0.01 -- template copies land within float noise of a whole number
				if top >= 5 then
					full += 1
				elseif top >= 2.5 then
					half += 1
				end
			end
		end
		local landmarks = {}
		for _, chandelierModel in CollectionService:GetTagged(CHANDELIER_TAG) do
			if chandelierModel:IsA("Model") and chandelierModel:IsDescendantOf(folder) and inside(space, chandelierModel:GetPivot().Position, 0) then
				table.insert(landmarks, "chandelier")
			end
		end
		for _, d in folder:GetDescendants() do
			if d:IsA("Model") and d:GetAttribute("Landmark") == true and inside(space, d:GetPivot().Position, 0) then
				table.insert(landmarks, d.Name)
			end
		end
		for _, museum in { folder:FindFirstChild("Museum"), folder:FindFirstChild("Rooms") } do
			for _, d in museum:GetDescendants() do
				if d:IsA("Model") and (string.find(d.Name, "^Statue") or string.find(d.Name, "^Bust")) and inside(space, d:GetPivot().Position, 0) then
					table.insert(landmarks, d.Name)
				end
			end
		end
		local lamps, flicker = 0, 0
		local organized = folder:FindFirstChild("Rooms")
		local roomLights = organized and organized:FindFirstChild(space.Name)
		local lampScope = space.Model:GetDescendants()
		for _, d in if roomLights then roomLights:GetDescendants() else {} do
			table.insert(lampScope, d)
		end
		for _, d in lampScope do
			if d:IsA("BasePart") and d.Name == "Lamp" then
				lamps += 1
				if CollectionService:HasTag(d, FLICKER_TAG) then
					flicker += 1
				end
			end
		end
		table.insert(lines, string.format("  %s: hiding %d / %d; landmarks: %s; flicker %d of %d lamps", space.Name, full, half,
			if #landmarks > 0 then table.concat(landmarks, ", ") else "NONE", flicker, lamps))
	end

	-- Rewards: gold nooks per area.
	local nooks: { [string]: number } = {}
	for _, bar in CollectionService:GetTagged(GOLD_BAR_TAG) do
		if bar:IsA("BasePart") and bar:IsDescendantOf(folder) then
			local where = "elsewhere"
			for _, space in rooms do
				if inside(space, bar.Position, 2) then
					where = space.Name
				end
			end
			nooks[where] = (nooks[where] or 0) + 1
		end
	end
	local rewardParts = {}
	for where, n in nooks do
		table.insert(rewardParts, where .. " " .. n)
	end
	table.sort(rewardParts)
	table.insert(lines, "Gold bars by space: " .. (if #rewardParts > 0 then table.concat(rewardParts, ", ") else "none"))
	return "Audit\n" .. table.concat(lines, "\n")
end

---------------------------------------------------------------------------
-- Audio: an invisible AmbienceZone box per room/corridor (its interior), for
-- AmbienceController (room bed crossfades, reverb, random one-shots). Zones
-- are never queryable: the client builds ZoneRoot zones from their boxes.
---------------------------------------------------------------------------
local AMBIENCE_ZONE_TAG: string = (Tags :: any).AmbienceZone or "AmbienceZone"
-- Room model name -> { bed sound key, reverb preset }; anything else by kind.
local AMBIENCE_ROOMS: { [string]: { string } } = {
	Lobby = { "Ambience.Lobby", "Room" },
	GreatHall = { "Ambience.GreatHall", "Hall" },
	Warehouse = { "Ambience.Warehouse", "Warehouse" },
	Offices = { "Ambience.Offices", "Room" },
	Atrium = { "Ambience.Atrium", "Hall" },
	HallOfFossils = { "Ambience.Fossils", "Hall" },
	ArmsArmour = { "Ambience.ArmsArmour", "Hall" },
	EastAsianGallery = { "Ambience.EastAsian", "Room" },
	EgyptianHall = { "Ambience.Egypt", "Hall" },
	FlightHall = { "Ambience.Flight", "Hall" },
	Greenhouse = { "Ambience.Greenhouse", "Room" },
	HallOfLegends = { "Ambience.Legends", "Room" }, -- no music: the quiet room
	AssyrianRooms = { "Ambience.Assyrian", "Hall" },
	GreekRooms = { "Ambience.Greek", "Hall" },
}
-- Every main room has its own bed: no two rooms share a recording (Build("Check")
-- reports any that do).
local AMBIENCE_CORRIDOR = { "Ambience.Corridor", "Corridor" }

-- Ceiling speakers: { SoundConfig key, where along the room's long axis (0..1) }.
-- One track per speaker, one speaker per track, so music never plays twice
-- out of sync. Service rooms and corridors stay silent.
local SPEAKER_TAG: string = (Tags :: any).Speaker or "Speaker"
local ROOM_MUSIC: { [string]: { { any } } } = {
	GreatHall = { { "Music.GreatHall", 0.3 } },
	Lobby = { { "Music.Lobby", 0.3 } },
	Atrium = { { "Music.Atrium", 0.3 } },
	ArmsArmour = { { "Music.ArmsArmour", 0.5 } },
	EastAsianGallery = { { "Music.EastAsian", 0.5 } },
	EgyptianHall = { { "Music.Egypt", 0.5 } },
	FlightHall = { { "Music.FlightJazz", 0.18 }, { "Music.Space", 0.82 } }, -- aviation west, space east
}

-- A round grille speaker under the ceiling, with an Emitter attachment below it.
local function speaker(parent: Instance, roomName: string, key: string, at: Vector3): Model
	local model = Instance.new("Model")
	model.Name = "Speaker_" .. key
	local can = part(model, "Speaker", Vector3.new(0.5, 2.6, 2.6), CFrame.new(at - Vector3.new(0, 0.25, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(38, 38, 42), Enum.Material.Metal)
	can.Shape = Enum.PartType.Cylinder
	local grille = part(model, "Grille", Vector3.new(0.08, 2.2, 2.2), CFrame.new(at - Vector3.new(0, 0.54, 0)) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(70, 70, 76), Enum.Material.DiamondPlate)
	grille.Shape = Enum.PartType.Cylinder
	for _, p in { can, grille } do
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
	end
	local emitter = Instance.new("Attachment")
	emitter.Name = "Emitter"
	emitter.Position = Vector3.new(-1, 0, 0) -- 1 below (the part is rolled onto its side)
	emitter.Parent = can
	can:SetAttribute("Room", roomName)
	can:SetAttribute("SoundKey", key)
	CollectionService:AddTag(can, SPEAKER_TAG)
	model.PrimaryPart = can
	model.Parent = parent
	return model
end

SECTIONS.Audio = function(folder)
	for _, name in { "Ambience", "Speakers" } do
		local old = folder:FindFirstChild(name)
		if old then
			old:Destroy()
		end
	end
	local zones = Instance.new("Folder")
	zones.Name = "Ambience"
	for _, space in auditRooms(folder) do
		local spec = AMBIENCE_ROOMS[space.Name] or (if space.Corridor then AMBIENCE_CORRIDOR else AMBIENCE_ROOMS.Lobby)
		local size = space.Max - space.Min - Vector3.new(2, 0, 2) -- inside the walls
		local zone = part(zones, "AmbienceZone_" .. space.Name, size, CFrame.new((space.Min + space.Max) / 2), Color3.fromRGB(120, 200, 255))
		zone.Transparency = 1
		zone.CanCollide = false
		zone.CanQuery = false
		zone.CanTouch = false
		zone.CastShadow = false
		zone:SetAttribute("Room", space.Name)
		zone:SetAttribute("Bed", spec[1])
		zone:SetAttribute("Reverb", spec[2])
		CollectionService:AddTag(zone, AMBIENCE_ZONE_TAG)
	end
	zones.Parent = folder

	-- Speakers, under the ceiling at a point along each room's long axis.
	local speakers = Instance.new("Folder")
	speakers.Name = "Speakers"
	local ray = RaycastParams.new()
	ray.FilterType = Enum.RaycastFilterType.Include
	for _, space in auditRooms(folder) do
		local list = ROOM_MUSIC[space.Name]
		if list then
			ray.FilterDescendantsInstances = { space.Model }
			local size = space.Max - space.Min
			local alongX = size.X >= size.Z
			for _, entry in list do
				local t = entry[2] :: number
				local x = if alongX then space.Min.X + size.X * t else (space.Min.X + space.Max.X) / 2
				local z = if alongX then (space.Min.Z + space.Max.Z) / 2 else space.Min.Z + size.Z * t
				local from = Vector3.new(x, space.Min.Y + 8, z)
				local hit = Workspace:Raycast(from, Vector3.new(0, size.Y + 4, 0), ray)
				local y = if hit then hit.Position.Y else space.Max.Y - 2
				speaker(speakers, space.Name, entry[1] :: string, Vector3.new(x, y, z))
			end
		end
	end
	speakers.Parent = folder
	print(string.format("Audio: %d ambience zones, %d speakers", #zones:GetChildren(), #speakers:GetChildren()))
end

-- The order "All" builds in: later sections cut into or dress earlier ones.
---------------------------------------------------------------------------
-- Relayout: the British Museum plan (MuseumPlan.lua, docs/MuseumPlan.svg).
-- The sections before this one build every gallery where it used to stand.
-- Relayout lifts each one whole (walls, exhibits, paintings and their gold
-- nooks, hiding spots, doors, cameras, the elevator) into its place in the
-- new plan, drops what belonged to spaces that are gone (the old corridors,
-- loops, bridge, Atrium and Hall of Legends), closes the doorways the plan
-- no longer uses and cuts the ones it adds, then builds the new spaces: the
-- Great Court with the Reading Room drum (the Hall of Legends) and the ramps
-- to its upper ring, the Assyrian and Greek rooms, and the links.
---------------------------------------------------------------------------
SECTIONS.Relayout = function(folder)
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local report = {}
	local dropped: { [string]: number } = {}
	local function drop(instance: Instance)
		dropped[instance.Name] = (dropped[instance.Name] or 0) + 1
		instance:Destroy()
	end

	-- 1. Old wing signs hang over doorways that may be gone; new ones go up at the end.
	for _, d in folder:GetDescendants() do
		if d.Parent and (d.Name == "WingSign" or d.Name == "WingSignTrim") then
			d:Destroy()
		end
	end

	-- 2. Lift every gallery into place. An instance wholly inside one old room
	-- box moves with that room; a folder or a model spanning rooms is split into
	-- its children; a part in no moved room belonged to a space that is gone.
	local LIFT_MARGIN = 4.5 -- door buttons on the corridor side of a wall come along
	local function aabb(instance: Instance): (Vector3?, Vector3?)
		local ok, cf, size = pcall(function()
			if instance:IsA("Model") then
				return instance:GetBoundingBox()
			end
			return (instance :: BasePart).CFrame, (instance :: BasePart).Size
		end)
		if not ok then
			return nil, nil
		end
		local r, u, l = cf.RightVector * size.X / 2, cf.UpVector * size.Y / 2, cf.LookVector * size.Z / 2
		local half = Vector3.new(
			math.abs(r.X) + math.abs(u.X) + math.abs(l.X),
			math.abs(r.Y) + math.abs(u.Y) + math.abs(l.Y),
			math.abs(r.Z) + math.abs(u.Z) + math.abs(l.Z)
		)
		return cf.Position - half, cf.Position + half
	end
	local function regionOf(instance: Instance): string?
		local lo, hi = aabb(instance)
		if lo == nil or hi == nil then
			return nil
		end
		for name, m in Plan.MOVES do
			local margin = (m :: any).margin or LIFT_MARGIN
			if lo.X >= m.x0 - margin and hi.X <= m.x1 + margin and lo.Z >= m.z0 - margin and hi.Z <= m.z1 + margin then
				return name
			end
		end
		return nil
	end
	local function shift(instance: Instance, frame: CFrame)
		if instance:IsA("Model") then
			instance:PivotTo(frame * instance:GetPivot())
		elseif instance:IsA("BasePart") then
			for _, d in instance:GetDescendants() do -- parts parented to a part don't follow it
				if d:IsA("BasePart") then
					d.CFrame = frame * d.CFrame
				end
			end
			instance.CFrame = frame * instance.CFrame
		end
		local all = instance:GetDescendants()
		table.insert(all, instance)
		for _, d in all do
			for key, value in d:GetAttributes() do -- hiding anchors' Exit/Eye, cameras' Pivot: world CFrames
				if typeof(value) == "CFrame" then
					d:SetAttribute(key, frame * value)
				end
			end
		end
	end
	local movedRooms: { [string]: Model } = {}
	local liftedCount = 0
	local function lift(instance: Instance)
		if instance:IsA("SpawnLocation") then
			return -- Finish places it
		end
		if instance:IsA("Folder") then
			for _, child in instance:GetChildren() do
				lift(child)
			end
			return
		end
		if not (instance:IsA("Model") or instance:IsA("BasePart")) then
			return
		end
		if instance.Name == "Elevator" and instance.Parent == folder then
			-- Its doors sit in the old corridor wall, just outside its box: it goes whole.
			shift(instance, Plan.Frame("Elevator"))
			liftedCount += 1
			return
		end
		local name = regionOf(instance)
		if name then
			shift(instance, Plan.Frame(name))
			liftedCount += 1
			if instance:IsA("Model") and instance.Name == name and typeof(instance:GetAttribute("RoomMin")) == "Vector3" then
				movedRooms[name] = instance
			end
			return
		end
		if instance:IsA("Model") and #instance:GetChildren() > 0 then
			for _, child in instance:GetChildren() do
				lift(child)
			end
			if instance:FindFirstChildWhichIsA("BasePart", true) == nil then
				instance:Destroy() -- only values left (a prop's Flavor text)
			elseif typeof(instance:GetAttribute("RoomMin")) == "Vector3" then
				-- What is left of a space that is gone must not count as a room.
				instance:SetAttribute("RoomMin", nil)
				instance:SetAttribute("RoomMax", nil)
			end
			return
		end
		drop(instance)
	end
	for _, child in folder:GetChildren() do
		lift(child)
	end
	-- Folders left empty (the old Loops, UpperBridge, Alcoves).
	for _, child in folder:GetChildren() do
		if child:IsA("Folder") and #child:GetDescendants() == 0 then
			child:Destroy()
		end
	end

	-- 3. Doorways: keep the ones the plan uses, wall up the rest, cut the new ones.
	local specs: { [string]: any } = {}
	for _, spec in Plan.ROOMS do
		specs[spec.name] = spec
	end
	local structure = { Wall = true, Lintel = true, Sill = true, Ceiling = true, Floor = true, Runner = true, Mezzanine = true, MezzanineRail = true, Ramp = true, RampRail = true, SpaceFloor = true, Flagstones = true, DoorwayMarker = true, CeilingLamp = true }
	local function isRoom(instance: Instance?): boolean
		return instance ~= nil and instance:IsA("Model") and typeof(instance:GetAttribute("RoomMin")) == "Vector3"
	end
	-- The loose piece a part belongs to (its exhibit, painting, door...): the
	-- largest model round it that is still one piece (under 16 studs across), never
	-- a room, a room's own structure, a gallery's whole collection, or the elevator.
	local function onePiece(model: Instance): boolean
		if not model:IsA("Model") or isRoom(model) then
			return false
		end
		local ok, extents = pcall(function()
			return model:GetExtentsSize()
		end)
		return ok and extents.X < 16 and extents.Z < 16
	end
	local function contentUnit(hitPart: Instance): Instance?
		local unit = hitPart
		while unit.Parent and unit.Parent ~= folder and onePiece(unit.Parent) do
			unit = unit.Parent
		end
		if isRoom(unit) or unit.Name == "Elevator" or (isRoom(unit.Parent) and structure[unit.Name]) then
			return nil
		end
		return unit
	end
	-- Clear a box of loose content: props, ropes, paintings, hiding spots that would block a doorway.
	local function clearBox(cframe: CFrame, size: Vector3)
		local params = OverlapParams.new()
		params.FilterType = Enum.RaycastFilterType.Include
		params.FilterDescendantsInstances = { folder }
		local elevator = folder:FindFirstChild("Elevator")
		for _, hit in Workspace:GetPartBoundsInBox(cframe, size, params) do
			if hit.Parent and not (elevator and hit:IsDescendantOf(elevator)) then -- its doors fill the lifts' doorway
				local unit = contentUnit(hit)
				if unit and unit.Parent and not unit:IsA("Folder") then
					drop(unit)
				end
			end
		end
	end
	local function wallGeometry(spec: any, side: string, at: number, width: number, y0: number, y1: number): (CFrame, Vector3, boolean)
		local alongX = side == "N" or side == "S"
		local f = if side == "N" then spec.z0 - T / 2 elseif side == "S" then spec.z1 + T / 2 elseif side == "W" then spec.x0 - T / 2 else spec.x1 + T / 2
		local center = if alongX then Vector3.new(at, (y0 + y1) / 2, f) else Vector3.new(f, (y0 + y1) / 2, at)
		local size = if alongX then Vector3.new(width, y1 - y0, T) else Vector3.new(T, y1 - y0, width)
		return CFrame.new(center), size, alongX
	end
	local closed, cut = 0, 0
	for name, roomModel in movedRooms do
		local spec = specs[name]
		if not spec then
			continue
		end
		local x0, x1, z0, z1 = spec.x0, spec.x1, spec.z0, spec.z1
		local y0 = 0
		local y1 = y0 + (spec.height or H)
		roomModel:SetAttribute("RoomMin", Vector3.new(x0, y0, z0))
		roomModel:SetAttribute("RoomMax", Vector3.new(x1, y1, z1))
		local wanted = table.clone(spec.doors or {})
		local matched: { [any]: boolean } = {}
		for _, m in roomModel:GetDescendants() do
			if not (m:IsA("BasePart") and m.Name == "DoorwayMarker") then
				continue
			end
			local p = m.Position
			local side = if math.abs(p.Z - (z0 - T / 2)) < 1.5 then "N"
				elseif math.abs(p.Z - (z1 + T / 2)) < 1.5 then "S"
				elseif math.abs(p.X - (x0 - T / 2)) < 1.5 then "W"
				elseif math.abs(p.X - (x1 + T / 2)) < 1.5 then "E"
				else nil
			if side == nil then
				continue -- an inner doorway (the office partition, the warehouse mezzanine)
			end
			local at = if side == "N" or side == "S" then p.X else p.Z
			local alongX = side == "N" or side == "S"
			local width = if alongX then math.abs(m.CFrame.RightVector.X) * m.Size.X + math.abs(m.CFrame.LookVector.X) * m.Size.Z else math.abs(m.CFrame.RightVector.Z) * m.Size.X + math.abs(m.CFrame.LookVector.Z) * m.Size.Z
			local top = p.Y + m.Size.Y / 2
			local keep = nil
			for _, door in wanted do
				if not matched[door] and door.side == side and math.abs(door.at - at) < 0.25 and math.abs((door.width or WIDE) - width) < 0.5 and math.abs((door.bottom or 0) + (door.height or DOOR_H) - top) < 0.5 then
					keep = door
					break
				end
			end
			if keep then
				matched[keep] = true
				continue
			end
			-- Wall it up: a wall box filling the opening, from the floor to the lintel.
			local cf, size = wallGeometry(spec, side, at, width + 0.02, y0, top)
			clearBox(cf, size + Vector3.new(0.5, -0.5, 0.5))
			local sillParams = OverlapParams.new()
			sillParams.FilterType = Enum.RaycastFilterType.Include
			sillParams.FilterDescendantsInstances = { roomModel }
			for _, sill in Workspace:GetPartBoundsInBox(cf, size - Vector3.new(0.1, 0.1, 0.1), sillParams) do
				if sill.Name == "Sill" then
					sill:Destroy() -- the fill replaces it (a raised doorway's sill would share its faces)
				end
			end
			local fill = part(roomModel, "Wall", size, cf, spec.color)
			fill.Material = Enum.Material.Concrete
			m:Destroy()
			closed += 1
		end
		for _, door in wanted do
			if matched[door] then
				continue
			end
			local width, bottom, height = door.width or WIDE, door.bottom or 0, door.height or DOOR_H
			local cf, size, alongX = wallGeometry(spec, door.side, door.at, width, bottom, bottom + height)
			-- Room to walk through: 5 studs either side of the wall.
			local lane = if alongX then Vector3.new(width, height - 0.5, T + 10) else Vector3.new(T + 10, height - 0.5, width)
			clearBox(cf, lane)
			local cutter = Instance.new("Part")
			cutter.Anchored = true
			cutter.CFrame = cf
			cutter.Size = size + (if alongX then Vector3.new(0, 0, 0.4) else Vector3.new(0.4, 0, 0))
			local params = OverlapParams.new()
			params.FilterType = Enum.RaycastFilterType.Include
			params.FilterDescendantsInstances = { roomModel }
			for _, wall in Workspace:GetPartBoundsInBox(cf, size - Vector3.new(0.1, 0.1, 0.1), params) do
				if wall.Parent and (wall.Name == "Wall" or wall.Name == "Lintel" or wall.Name == "Sill") then
					local ok, result = pcall(function()
						-- Precise collision, so the opening's edge is exactly where it looks.
						return wall:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
					end)
					if ok and result then
						result.Name = wall.Name
						result.UsePartColor = true
						result.Color = wall.Color
						result.Material = wall.Material
						result.Anchored = true
						result.Parent = wall.Parent
						wall:Destroy()
					else
						table.insert(report, "could not cut " .. name .. " " .. door.side .. " " .. door.at .. ": " .. tostring(result))
					end
				end
			end
			cutter:Destroy()
			marker(roomModel, cf.Position, width, height, alongX)
			cut += 1
		end
	end
	table.insert(report, string.format("lifted %d pieces into %d rooms; walled up %d doorways, cut %d", liftedCount, #(function()
		local list = {}
		for n in movedRooms do
			table.insert(list, n)
		end
		return list
	end)(), closed, cut))

	-- 4. The new spaces.
	local plan = Instance.new("Folder")
	plan.Name = "Plan"
	plan.Parent = folder
	local built: { [string]: Model } = {}
	for _, spec in Plan.ROOMS do
		if movedRooms[spec.name] == nil then
			local model = room(plan, spec)
			built[spec.name] = model
			-- Wall stubs where an open end is wider than the room it opens into.
			local top = (model:GetAttribute("RoomMax") :: Vector3).Y
			for _, fill in spec.fills or {} do
				box(model, "Wall", fill.x0, 0, fill.z0, fill.x1, top, fill.z1, spec.color)
			end
		end
	end

	-- 4a. The Great Court's glass roof (its ceiling becomes glass on a steel grid).
	local court = built.Atrium
	if court then
		local ceiling = court:FindFirstChild("Ceiling") :: BasePart?
		if ceiling then
			ceiling.Material = Enum.Material.Glass
			ceiling.Transparency = 0.55
			ceiling.Color = Color3.fromRGB(190, 210, 220) -- still named Ceiling: plaques find the room by it
			local c = Plan.COURT
			local y = c.height
			for x = c.x0 + 23, c.x1 - 1, 23 do
				local rib = part(court, "RoofRib", Vector3.new(0.8, 1.2, c.z1 - c.z0), CFrame.new(x, y - 0.6, (c.z0 + c.z1) / 2), TRIM_COLOR, Enum.Material.Metal)
				rib.CastShadow = true
			end
			for z = c.z0 + 18.25, c.z1 - 1, 18.25 do -- a little lower and slimmer, so the crossings don't z-fight
				part(court, "RoofRib", Vector3.new(c.x1 - c.x0, 1.1, 0.7), CFrame.new((c.x0 + c.x1) / 2, y - 0.7, z), TRIM_COLOR, Enum.Material.Metal)
			end
		end
	end

	-- 4b. The Reading Room drum: the Hall of Legends.
	local D = Plan.DRUM
	local drum = Instance.new("Model")
	drum.Name = "HallOfLegends"
	drum:SetAttribute("RoomMin", Vector3.new(D.center.X - D.radius, 0, D.center.Z - D.radius))
	drum:SetAttribute("RoomMax", Vector3.new(D.center.X + D.radius, D.height, D.center.Z + D.radius))
	drum:SetAttribute("Round", true)
	local DRUM_WALL = Color3.fromRGB(46, 44, 50)
	local SEGMENTS = 48
	local doorAngles = { math.pi / 2, -math.pi / 2 } -- S (+Z) and N (-Z)
	local doorHalf = math.asin((WIDE / 2 + 1) / D.radius) + math.pi / SEGMENTS
	for i = 0, SEGMENTS - 1 do
		local a = (i + 0.5) / SEGMENTS * 2 * math.pi
		local radial = Vector3.new(math.cos(a), 0, math.sin(a))
		local len = 2 * (D.radius + T) * math.sin(math.pi / SEGMENTS) + 0.4
		local mid = D.center + radial * (D.radius + T / 2)
		local inDoor = false
		for _, da in doorAngles do
			local diff = math.abs(math.atan2(math.sin(a - da), math.cos(a - da)))
			if diff < doorHalf then
				inDoor = true
			end
		end
		local y0 = if inDoor then DOOR_H else 0
		part(drum, if inDoor then "Lintel" else "Wall", Vector3.new(len, D.height - y0, T), CFrame.lookAt(mid + Vector3.new(0, (y0 + D.height) / 2, 0), mid + Vector3.new(0, (y0 + D.height) / 2, 0) + radial), DRUM_WALL)
	end
	-- The door segments leave an opening wider than the doorway (whole segments come
	-- out): flat piers close it down to WIDE, floor to lintel, and give the portal a
	-- flat face. They reach a little into the first full segment, so no slit shows.
	for _, da in doorAngles do
		local axis = Vector3.new(math.cos(da), 0, math.sin(da))
		local tangent = Vector3.new(-axis.Z, 0, axis.X)
		local reach = (D.radius + T) * math.sin(doorHalf) + 1
		for _, sign in { -1, 1 } do
			local t0, t1 = WIDE / 2, reach
			local mid = D.center + axis * (D.radius + T / 2) + tangent * (sign * (t0 + t1) / 2) + Vector3.new(0, DOOR_H / 2, 0)
			part(drum, "Wall", Vector3.new(t1 - t0, DOOR_H, T), CFrame.lookAt(mid, mid + axis), DRUM_WALL)
		end
	end
	for _, da in doorAngles do
		local at = D.center + Vector3.new(math.cos(da), 0, math.sin(da)) * (D.radius + T / 2)
		marker(drum, at + Vector3.new(0, DOOR_H / 2, 0), WIDE, DOOR_H, true)
	end
	local roof = part(drum, "Ceiling", Vector3.new(T, 2 * (D.radius + T), 2 * (D.radius + T)), CFrame.new(D.center + Vector3.new(0, D.height + T / 2, 0)) * CFrame.Angles(0, 0, math.pi / 2), TRIM_COLOR)
	roof.Shape = Enum.PartType.Cylinder
	local floorDisc = part(drum, "DrumFloor", Vector3.new(0.05, 2 * D.radius, 2 * D.radius), CFrame.new(D.center + Vector3.new(0, 0.025, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(58, 56, 60), Enum.Material.Slate) -- top 0.05: under the plaque bases and runner (0.1)
	floorDisc.Shape = Enum.PartType.Cylinder
	floorDisc.CanCollide = false
	floorDisc.CanQuery = false
	for _, p in { Vector3.zero, Vector3.new(24, 0, 0), Vector3.new(-24, 0, 0), Vector3.new(12, 0, 21), Vector3.new(-12, 0, 21), Vector3.new(12, 0, -21), Vector3.new(-12, 0, -21) } do
		template("LevelObjects", "CeilingLamp", CFrame.new(D.center + p + Vector3.new(0, D.height, 0)), drum)
	end
	drum.Parent = plan

	-- The upper ring round the drum (y 24), its rail, and two ramps curling up to it.
	local ring = Instance.new("Model")
	ring.Name = "UpperRing"
	ring.Parent = plan
	local ringInner, ringOuter, ringY = D.radius + T, D.ring, D.ringY
	local RING_SEGMENTS = 64
	local RAMP_R0, RAMP_R1 = ringOuter, ringOuter + WIDE
	-- Ramps: west from 100 to 165 degrees (+Z is south), east mirrored (80..15), both rising to the ring.
	local ramps = { { from = math.rad(100), to = math.rad(165) }, { from = math.rad(80), to = math.rad(15) } }
	local landings = {}
	for _, r in ramps do
		table.insert(landings, r.to)
	end
	for i = 0, RING_SEGMENTS - 1 do
		local a = (i + 0.5) / RING_SEGMENTS * 2 * math.pi
		local radial = Vector3.new(math.cos(a), 0, math.sin(a))
		local rMid = (ringInner + ringOuter) / 2
		local len = 2 * ringOuter * math.sin(math.pi / RING_SEGMENTS) + 0.4
		-- Neighbouring segments overlap: every other one sits 0.03 lower so their tops never share a plane.
		local mid = D.center + radial * rMid + Vector3.new(0, ringY - T / 2 - (i % 2) * 0.03, 0)
		part(ring, "Floor", Vector3.new(len, T, ringOuter - ringInner), CFrame.lookAt(mid, mid + radial), FLOOR_COLOR)
		local open = false
		for _, la in landings do
			if math.abs(math.atan2(math.sin(a - la), math.cos(a - la))) < math.rad(9) then
				open = true
			end
		end
		if not open then
			local railMid = D.center + radial * (ringOuter - 0.5) + Vector3.new(0, ringY + 1.5, 0)
			part(ring, "RampRail", Vector3.new(len, 3, 1), CFrame.lookAt(railMid, railMid + radial), TRIM_COLOR, Enum.Material.Metal)
		end
	end
	-- Each ramp: short tilted slabs along the arc on a solid base (nobody walks under it).
	local STEPS = 24
	for _, r in ramps do
		local landingStart = r.to - (if r.to > r.from then 1 else -1) * math.rad(9)
		for i = 0, STEPS - 1 do
			local t0, t1 = i / STEPS, (i + 1) / STEPS
			local a0 = r.from + (landingStart - r.from) * t0
			local a1 = r.from + (landingStart - r.from) * t1
			local rMid = (RAMP_R0 + RAMP_R1) / 2
			local p0 = D.center + Vector3.new(math.cos(a0), 0, math.sin(a0)) * rMid + Vector3.new(0, ringY * t0, 0)
			local p1 = D.center + Vector3.new(math.cos(a1), 0, math.sin(a1)) * rMid + Vector3.new(0, ringY * t1, 0)
			local mid = (p0 + p1) / 2
			local run = (p1 - p0).Magnitude + 0.3
			local slab = part(ring, "Ramp", Vector3.new(RAMP_R1 - RAMP_R0, 1, run), CFrame.lookAt(mid, p1) * CFrame.new(0, -0.5, 0), RAMP_COLOR, Enum.Material.DiamondPlate)
			slab.Name = "Ramp"
			local baseTop = math.max(0.2, mid.Y - 1.2)
			local flat = Vector3.new(mid.X, baseTop / 2, mid.Z)
			part(ring, "RampBase", Vector3.new(RAMP_R1 - RAMP_R0 - 0.4, baseTop, run - 0.2), CFrame.lookAt(flat, Vector3.new(p1.X, baseTop / 2, p1.Z)), Color3.fromRGB(170, 164, 150), Enum.Material.Concrete)
		end
		-- The landing: flat at ring height from the ramp's top to the ring's edge.
		local a = r.to
		local la = landingStart
		for _, ang in { (a + la) / 2 } do
			local radial = Vector3.new(math.cos(ang), 0, math.sin(ang))
			local mid = D.center + radial * ((RAMP_R0 + RAMP_R1) / 2) + Vector3.new(0, ringY - T / 2 - 0.06, 0) -- under the ring segments' tops
			local arc = math.abs(a - la) * RAMP_R1 + 6
			part(ring, "Floor", Vector3.new(arc, T, RAMP_R1 - RAMP_R0), CFrame.lookAt(mid, mid + radial), FLOOR_COLOR)
			local baseMid = Vector3.new(mid.X, (ringY - T) / 2, mid.Z)
			part(ring, "RampBase", Vector3.new(arc, ringY - T, RAMP_R1 - RAMP_R0 - 0.4), CFrame.lookAt(baseMid, baseMid + radial), Color3.fromRGB(170, 164, 150), Enum.Material.Concrete)
		end
	end

	-- Legends: Krampus in the middle facing the south door, the figures round the
	-- wall facing him, the gargoyles flanking the north door.
	local function around(deg: number, radius: number): (number, number)
		local a = math.rad(deg)
		return D.center.X + math.cos(a) * radius, D.center.Z + math.sin(a) * radius
	end
	local function facingCentre(x: number, z: number): Vector3
		return toward(x, z, D.center.X, D.center.Z)
	end
	local legendExhibits: { Exhibit } = {
		{ kind = "dais", prop = "Krampus", x = D.center.X, z = D.center.Z, h = 8, base = 1, max = 11, facing = Vector3.zAxis },
	}
	for _, f in {
		{ "Werewolf", 0, 8, 9 }, { "Wendigo", 35, 9, 8 }, { "Mothman", -35, 8.5, 12 },
		{ "PlagueDoctor", 180, 6.5, 6 }, { "Scarecrow", 145, 7, 7 }, { "GrimReaper", -145, 8, 7 },
		{ "HeadlessHorseman", 62, 7, 5 },
	} do
		local x, z = around(f[2], 31)
		table.insert(legendExhibits, { kind = "dais", prop = f[1], x = x, z = z, h = f[3], base = 0.8, max = f[4], facing = facingCentre(x, z) })
	end
	for _, deg in { -62, -118 } do
		local x, z = around(deg, 30)
		table.insert(legendExhibits, { kind = "plinth", prop = "Gargoyle", x = x, z = z, h = 3, base = 3, facing = facingCentre(x, z) })
	end
	placeExhibits(drum, legendExhibits, "Folklore & Legend", Color3.fromRGB(30, 30, 34))
	for _, d in drum:GetDescendants() do -- cold spots instead of the warm gallery uplights
		if d:IsA("SpotLight") and d.Parent and d.Parent.Name == "Uplight" then
			d.Color = Color3.fromRGB(170, 196, 255)
			d.Brightness = 5
		end
	end
	for _, e in legendExhibits do
		local can = part(drum, "ExhibitSpot", Vector3.new(1.2, 1, 1.2), CFrame.new(e.x, D.height - 0.5, e.z), Color3.fromRGB(20, 20, 22), Enum.Material.Metal)
		can.CanCollide = false
		can.CanQuery = false
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Bottom
		spot.Angle = 28
		spot.Range = 34
		spot.Brightness = 6
		spot.Color = Color3.fromRGB(180, 204, 255)
		spot.Shadows = true
		spot.Parent = can
	end
	box(drum, "Runner", -4, 0, D.radius - 30, 4, 0.13, D.radius, Color3.fromRGB(70, 18, 22), Enum.Material.Fabric)

	-- The court itself: the bronze sculpture court and the old Atrium's pieces in
	-- the four corners, clear of the doors and the ramps.
	local courtPieces = Instance.new("Model")
	courtPieces.Name = "CourtPieces"
	courtPieces.Parent = plan
	exhibitBase(courtPieces, -76, -58, 2.8, "Statue_BronzeRay", 3.2, toward(-76, -58, 0, 0), 5, toward(-76, -58, 0, 0), BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(courtPieces, 76, -58, 2.8, "Statue_BronzeWhale", 5, toward(76, -58, 0, 0), 7.5, toward(76, -58, 0, 0), BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(courtPieces, 76, 58, 2.8, "Statue_BronzeShark", 3.2, toward(76, 58, 0, 0), 6, toward(76, 58, 0, 0), BRONZE_BASE, Enum.Material.Slate)
	plinth(courtPieces, -76, 58, 2, "Statue_RomanticWealth", 10, toward(-76, 58, 0, 0))
	for _, spot in { { -40, -64 }, { 40, -64 }, { -40, 64 }, { 40, 64 } } do
		bench(courtPieces, spot[1], spot[2], toward(spot[1], spot[2], spot[1], 0))
	end

	for _, room_ in Plan.EXHIBITS do
		local roomModel = built[room_.room]
		if roomModel then
			placeExhibits(roomModel, room_.list, room_.kicker)
		end
	end

	-- 5. Signs over the main doors.
	local signs = Instance.new("Folder")
	signs.Name = "WingSigns"
	signs.Parent = plan
	for _, s in Plan.SIGNS do
		wingSign(signs, s.at, s.facing, s.title, s.subtitle)
	end

	-- 6. Hiding spots in the new spaces (numbered after the lifted ones).
	local hiding = folder:FindFirstChild("HidingSpots") or plan
	local made, skipped = 0, {}
	for i, spec in Plan.CABINETS do
		local why = cabinet(hiding, 100 + i, spec, folder)
		if why then
			table.insert(skipped, string.format("cabinet (%d, %d): %s", spec[1], spec[2], why))
		else
			made += 1
		end
	end
	for i, spec in Plan.CRAWLS do
		local why = crawlTable(hiding, 100 + i, spec, folder)
		if why then
			table.insert(skipped, string.format("table (%d, %d): %s", spec[1], spec[2], why))
		else
			made += 1
		end
	end
	table.insert(report, string.format("new hiding spots: %d of %d%s", made, #Plan.CABINETS + #Plan.CRAWLS, if #skipped > 0 then "\n  " .. table.concat(skipped, "\n  ") else ""))

	local list = {}
	for n, count in dropped do
		table.insert(list, n .. (if count > 1 then " x" .. count else ""))
	end
	table.sort(list)
	table.insert(report, "dropped: " .. table.concat(list, ", "))
	print("Relayout: " .. table.concat(report, "\n"))
end

---------------------------------------------------------------------------
-- Portals: a surround on each face of every ground-floor doorway, styled by
-- the room on that side (Portland stone in the Front Hall, red lacquer in Asia,
-- steel in the Flight Hall...), the opening lined in the same material, and the
-- band over the door names the room beyond it, like a carved inscription.
-- Decorative only: no collision, so neither players nor the ball snag on it.
-- Each marker gets PortalTop (the surround's top) so exit signs hang above it.
---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Windows: tall sash windows in every main room's outside walls, so players see
-- the storm (StormController flashes them, rain runs down outside). A window goes
-- where a ray out of the wall meets nothing for 120 studs, clear of doorways and
-- of anything standing at the wall. Each one: an opening cut through the wall
-- (CSG), glass (tagged StormWindow: Room, Kind) holding a Flash attachment with
-- a SpotLight aimed into the room and a Rain attachment for the rain-on-glass
-- loop, an iron frame and bars (their shadows fall across the floor on a
-- flash), a stone sill, and a RainEmitter outside. Glass roofs (the Greenhouse)
-- get sky points above the glass instead. Runs right after Relayout, so the
-- trim, art and lighting passes all see the openings.
SECTIONS.Windows = function(folder)
	local old = folder:FindFirstChild("Windows")
	if old then
		old:Destroy()
	end
	local windows = Instance.new("Folder")
	windows.Name = "Windows"
	windows.Parent = folder
	local STORM_WINDOW: string = (Tags :: any).StormWindow or "StormWindow"
	local RAIN_EMITTER: string = (Tags :: any).RainEmitter or "RainEmitter"
	local WIDTH, SPACING, END_MARGIN, DOOR_CLEAR = 6, 16, 5, 4
	local SILL, TOP, MIN_HEIGHT = 4.5, 16, 8
	local GLASS = Color3.fromRGB(120, 140, 160)
	local FRAME_IRON = Color3.fromRGB(38, 36, 34)
	local STONE = Color3.fromRGB(190, 184, 172)
	local SKIP = { Greenhouse = true, HallOfLegends = true, Elevator = true }
	local WALLISH = { Wall = true, Lintel = true, Sill = true, Floor = true, Ceiling = true, Runner = true, Baseplate = true, FloorFinish = true }

	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Include
	rays.FilterDescendantsInstances = { folder }
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = { folder }
	local doorways: { BasePart } = {}
	for _, d in CollectionService:GetTagged(DOORWAY_TAG) do
		if d:IsA("BasePart") and d:IsDescendantOf(folder) then
			table.insert(doorways, d)
		end
	end
	local function doorClose(p: Vector3, reach: number): boolean
		for _, d in doorways do
			local rel = d.CFrame:PointToObjectSpace(p)
			if math.abs(rel.X) < d.Size.X / 2 + reach and math.abs(rel.Z) < d.Size.Z / 2 + reach + 2 and p.Y < d.Position.Y + d.Size.Y / 2 + 2 then
				return true
			end
		end
		return false
	end
	local function invisible(p: BasePart)
		p.Transparency = 1
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		p.CastShadow = false
	end
	-- The flash lives on its own invisible part (a light attached to the glass is
	-- shadowed by the glass itself); the tagged part points at it with an
	-- ObjectValue "Flash". The window Model streams atomically, so both arrive.
	local function flashLight(owner: BasePart, model: Model, cf: CFrame, range: number, angle: number)
		local source = part(model, "FlashSource", Vector3.new(0.2, 0.2, 0.2), cf, GLASS)
		invisible(source)
		local link = Instance.new("ObjectValue")
		link.Name = "Flash"
		link.Value = source
		link.Parent = owner
		local spot = Instance.new("SpotLight")
		spot.Face = Enum.NormalId.Front
		spot.Color = Color3.fromRGB(205, 218, 255)
		spot.Brightness = 0
		spot.Range = range
		spot.Angle = angle
		spot.Shadows = false
		spot.Enabled = false
		spot.Parent = source
	end
	-- `fall`: studs the drops may fall before they die. Particles pass through
	-- everything, so rain over a glass roof has to stop just above the glass.
	local function rainEmitter(parent: Instance, cf: CFrame, size: Vector3, roomName: string, fall: number?)
		local p = part(parent, "RainEmitter", size, cf, GLASS)
		invisible(p)
		p:SetAttribute("Room", roomName)
		local e = Instance.new("ParticleEmitter")
		e.Name = "Rain"
		e.Enabled = false
		e.EmissionDirection = Enum.NormalId.Bottom
		e.Speed = NumberRange.new(42, 52)
		e.Lifetime = NumberRange.new(0.8, 1.1)
		e.Rate = 320
		e.Texture = "rbxassetid://118141077671559" -- Storm Rain Streak (assets/textures/RainStreak.png)
		e.Size = NumberSequence.new(0.35)
		e.Squash = NumberSequence.new(-3) -- negative stretches it tall, along the fall
		e.Orientation = Enum.ParticleOrientation.VelocityParallel
		e.Color = ColorSequence.new(Color3.fromRGB(215, 228, 248))
		e.Transparency = NumberSequence.new(0.1)
		e.LightEmission = 0.7 -- visible at night, brighter in the flashes
		e.Brightness = 2.5
		e.Acceleration = Vector3.new(0, -20, 0)
		if fall then
			local speed = 46
			e.Speed = NumberRange.new(speed)
			e.Acceleration = Vector3.zero
			e.Lifetime = NumberRange.new(fall / speed * 0.85, fall / speed)
		end
		e.Parent = p
		CollectionService:AddTag(p, RAIN_EMITTER)
	end

	-- Cut a window-sized hole through `wall` (CSG), keeping its look.
	local function cut(wall: BasePart, cf: CFrame, size: Vector3): boolean
		local cutter = Instance.new("Part")
		cutter.Size = size
		cutter.CFrame = cf
		cutter.Anchored = true
		local ok, result = pcall(function()
			return wall:SubtractAsync({ cutter }, Enum.CollisionFidelity.PreciseConvexDecomposition)
		end)
		cutter:Destroy()
		if not ok or result == nil then
			warn("window cut failed:", result)
			return false
		end
		local union = result :: UnionOperation
		union.Name = wall.Name
		union.Anchored = true
		union.UsePartColor = true
		union.Color = wall.Color
		union.Material = wall.Material
		union.MaterialVariant = wall.MaterialVariant
		for k, v in wall:GetAttributes() do
			union:SetAttribute(k, v)
		end
		union.Parent = wall.Parent
		wall:Destroy()
		return true
	end

	local count, perRoom = 0, {}
	for _, roomModel in levelRooms(folder) do
		local roomName = roomModel.Name
		if SKIP[roomName] or not table.find(MAIN_ROOMS, roomName) then
			continue
		end
		local lo, hi = roomModel:GetAttribute("RoomMin") :: Vector3, roomModel:GetAttribute("RoomMax") :: Vector3
		local center = (lo + hi) / 2
		local walls = {}
		for _, child in roomModel:GetChildren() do
			if child:IsA("BasePart") and child.Name == "Wall" then
				table.insert(walls, child)
			end
		end
		for _, wall in walls do
			local face = wallFace(wall, center)
			if not face or face.Length < WIDTH + 2 * END_MARGIN then
				continue
			end
			local sill = face.Bottom + SILL
			local top = math.min(face.Bottom + TOP, face.Top - 4)
			local height = top - sill
			if height < MIN_HEIGHT then
				continue
			end
			local slots = math.max(1, math.floor((face.Length - 2 * END_MARGIN) / SPACING))
			local step = (face.Length - 2 * END_MARGIN) / slots
			local current: BasePart = wall
			for i = 1, slots do
				local along = -face.Length / 2 + END_MARGIN + step * (i - 0.5)
				local mid = face.Origin + face.Along * along + Vector3.new(0, sill + height / 2 - face.Origin.Y, 0)
				local outer = mid - face.Normal * (T + 0.1)
				-- Outside: nothing out there at the window's middle and both edges.
				local outside = true
				for _, a in { -WIDTH / 2, 0, WIDTH / 2 } do
					for _, dy in { -height / 3, height / 3 } do
						if Workspace:Raycast(outer + face.Along * a + Vector3.new(0, dy, 0), -face.Normal * 120, rays) then
							outside = false
						end
					end
				end
				if not outside or doorClose(mid, WIDTH / 2 + DOOR_CLEAR) then
					continue
				end
				-- One wall behind the whole opening, and nothing standing in front of it.
				local solid = true
				for _, a in { -WIDTH / 2 - 0.5, WIDTH / 2 + 0.5 } do
					for _, dy in { -height / 2 - 0.5, height / 2 + 0.5 } do
						local hit = Workspace:Raycast(mid + face.Normal * 0.4 + face.Along * a + Vector3.new(0, dy, 0), -face.Normal * 1, rays)
						if not hit or hit.Instance ~= current then
							solid = false
						end
					end
				end
				local frontCF = CFrame.lookAt(mid + face.Normal * 1.6, mid + face.Normal * 3)
				for _, hit in Workspace:GetPartBoundsInBox(frontCF, Vector3.new(WIDTH + 2, height + 1.5, 3), overlap) do
					if not WALLISH[hit.Name] then
						solid = false
					end
				end
				if not solid then
					continue
				end
				local plane = mid - face.Normal * (T / 2)
				local facing = CFrame.lookAt(plane, plane + face.Normal) -- LookVector = into the room
				if not cut(current, facing, Vector3.new(WIDTH, height, T + 0.4)) then
					continue
				end
				-- The cut made a new wall part: carry on cutting that one.
				local again = Workspace:Raycast(mid + face.Normal * 0.4 + face.Along * (WIDTH / 2 + 1), -face.Normal * 1, rays)
				if again and again.Instance:IsA("BasePart") then
					current = again.Instance :: BasePart
				end

				local model = Instance.new("Model")
				model.Name = "Window_" .. roomName
				model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
				model.Parent = windows
				-- SmoothPlastic, not the Glass material: Glass hides particles behind it,
				-- and the rain outside would vanish.
				local glass = part(model, "WindowGlass", Vector3.new(WIDTH, height, 0.15), facing, GLASS, Enum.Material.SmoothPlastic)
				glass.Transparency = 0.8
				glass.Reflectance = 0.08
				glass.CastShadow = false
				glass:SetAttribute("Room", roomName)
				glass:SetAttribute("Kind", "Window")
				flashLight(glass, model, facing * CFrame.new(0, height * 0.15, 6), 46, 75) -- 6 studs outside, aimed in
				local rain = Instance.new("Attachment")
				rain.Name = "Rain"
				rain.Parent = glass
				CollectionService:AddTag(glass, STORM_WINDOW)
				-- Frame in the reveal, at the glass, and the glazing bars.
				local frame = 0.35
				for _, f in {
					{ Vector3.new(WIDTH, frame, 0.6), CFrame.new(0, height / 2 - frame / 2, 0) },
					{ Vector3.new(WIDTH, frame, 0.6), CFrame.new(0, -height / 2 + frame / 2, 0) },
					{ Vector3.new(frame, height - 2 * frame, 0.6), CFrame.new(WIDTH / 2 - frame / 2, 0, 0) },
					{ Vector3.new(frame, height - 2 * frame, 0.6), CFrame.new(-WIDTH / 2 + frame / 2, 0, 0) },
					{ Vector3.new(0.2, height - 2 * frame, 0.32), CFrame.new(0, 0, 0.12) },
					{ Vector3.new(WIDTH - 2 * frame, 0.2, 0.3), CFrame.new(0, height / 6, 0.13) },
					{ Vector3.new(WIDTH - 2 * frame, 0.2, 0.3), CFrame.new(0, -height / 6, 0.13) },
				} do
					local bar = part(model, "WindowFrame", f[1], facing * f[2], FRAME_IRON, Enum.Material.Metal)
					bar.CanQuery = false
				end
				-- Stone sill inside, proud of the wall.
				local sillCF = CFrame.lookAt(mid + face.Normal * 0.35 + Vector3.new(0, -height / 2 - 0.18, 0), mid + face.Normal * 2 + Vector3.new(0, -height / 2 - 0.18, 0))
				local stone = part(model, "WindowSill", Vector3.new(WIDTH + 1, 0.36, 0.7 + T), sillCF * CFrame.new(0, 0, (T) / 2), STONE, Enum.Material.Marble)
				stone.CanQuery = false
				-- Rain outside, falling past the glass.
				rainEmitter(model, facing * CFrame.new(0, height / 2 + 5, 9), Vector3.new(WIDTH + 18, 0.2, 16), roomName)
				count += 1
				perRoom[roomName] = (perRoom[roomName] or 0) + 1
			end
		end
	end

	-- Glass roofs: sky points over the glass, flashing down, and rain falling on it.
	local roofs = 0
	local walls = 0
	for _, roomModel in levelRooms(folder) do
		local roof = roomModel:FindFirstChild("Ceiling")
		if roof and roof:IsA("BasePart") and roof.Material == Enum.Material.Glass then
			-- The Glass material hides the rain behind it: glaze the roof and the
			-- room's glass walls with clear SmoothPlastic instead.
			for _, pane in roomModel:GetChildren() do
				if pane:IsA("BasePart") and (pane == roof or pane.Name == "Glass") then
					pane.Material = Enum.Material.SmoothPlastic
					pane.Transparency = math.max(pane.Transparency, 0.75)
					pane.Reflectance = 0.08
				end
			end
			local cf, size = roof.CFrame, roof.Size
			local top = roof.Position.Y + size.Y / 2
			local holder = Instance.new("Model")
			holder.Name = "Skylight_" .. roomModel.Name
			holder.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
			holder.Parent = windows
			for _, u in { -0.25, 0.25 } do
				for _, v in { -0.25, 0.25 } do
					local at = (cf * CFrame.new(size.X * u, 0, size.Z * v)).Position
					local sky = part(holder, "StormSky", Vector3.new(1, 0.2, 1), CFrame.lookAt(Vector3.new(at.X, top + 12, at.Z), Vector3.new(at.X, top - 10, at.Z + 0.01)), GLASS)
					invisible(sky)
					sky:SetAttribute("Room", roomModel.Name)
					sky:SetAttribute("Kind", "Roof")
					flashLight(sky, holder, sky.CFrame, 70, 90)
					local rain = Instance.new("Attachment")
					rain.Name = "Rain"
					rain.Parent = sky -- parent first: WorldPosition on a loose attachment lands at double the offset
					rain.WorldPosition = Vector3.new(at.X, top - 1, at.Z)
					CollectionService:AddTag(sky, STORM_WINDOW)
					roofs += 1
				end
			end
			local ex = Vector3.new(math.abs(cf.RightVector.X) * size.X + math.abs(cf.LookVector.X) * size.Z, 0, math.abs(cf.RightVector.Z) * size.X + math.abs(cf.LookVector.Z) * size.Z)
			rainEmitter(holder, CFrame.new(roof.Position.X, top + 14, roof.Position.Z), Vector3.new(ex.X, 0.2, ex.Z), roomModel.Name, 13.6)
			-- Splashes where the drops hit the glass: tiny droplets kicked up and falling back.
			local splashPart = part(holder, "RainSplash", Vector3.new(ex.X, 0.1, ex.Z), CFrame.new(roof.Position.X, top + 0.15, roof.Position.Z), GLASS)
			invisible(splashPart)
			splashPart:SetAttribute("Room", roomModel.Name)
			local splash = Instance.new("ParticleEmitter")
			splash.Name = "Splash"
			splash.Enabled = false
			splash.EmissionDirection = Enum.NormalId.Top
			splash.Speed = NumberRange.new(3, 7)
			splash.SpreadAngle = Vector2.new(55, 55)
			splash.Lifetime = NumberRange.new(0.15, 0.3)
			splash.Rate = 260
			splash.Texture = "rbxassetid://118141077671559" -- the rain streak, squat: a droplet
			splash.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.03) })
			splash.Color = ColorSequence.new(Color3.fromRGB(200, 215, 235))
			splash.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
			splash.LightEmission = 0.3 -- dim, so bloom doesn't turn them into stars
			splash.Brightness = 1
			splash.Acceleration = Vector3.new(0, -50, 0)
			splash.Parent = splashPart
			CollectionService:AddTag(splashPart, RAIN_EMITTER)

			-- Glass walls (the Greenhouse): rain falls outside them like outside a
			-- window, in ~24-stud sections, each with its own storm point (flash
			-- through the glass, rain-on-glass sound). Only panes that face out:
			-- a ray from the outer face must meet nothing for 120 studs.
			local wallRays = RaycastParams.new()
			wallRays.FilterType = Enum.RaycastFilterType.Exclude
			wallRays.FilterDescendantsInstances = { roomModel, windows }
			local centre = roof.Position
			for _, pane in roomModel:GetChildren() do
				if not (pane:IsA("BasePart") and pane.Name == "Glass") then
					continue
				end
				local thinX = pane.Size.X < pane.Size.Z
				local outward = if thinX
					then Vector3.new(math.sign(pane.Position.X - centre.X), 0, 0)
					else Vector3.new(0, 0, math.sign(pane.Position.Z - centre.Z))
				local along = if thinX then Vector3.new(0, 0, 1) else Vector3.new(1, 0, 0)
				local length = if thinX then pane.Size.Z else pane.Size.X
				local thick = if thinX then pane.Size.X else pane.Size.Z
				local paneTop = pane.Position.Y + pane.Size.Y / 2
				local sections = math.max(1, math.round(length / 24))
				local width = length / sections
				for i = 1, sections do
					local offset = -length / 2 + width * (i - 0.5)
					local at = pane.Position + along * offset
					local outer = at + outward * (thick / 2 + 0.2)
					if Workspace:Raycast(outer, outward * 120, wallRays) then
						continue -- faces another building, not the street
					end
					-- +Z of `facing` points outside, as for the windows.
					local facing = CFrame.lookAt(at, at - outward)
					local point = part(holder, "StormWall", Vector3.new(math.max(width - 1, 1), 0.2, 0.2), facing, GLASS)
					invisible(point)
					point:SetAttribute("Room", roomModel.Name)
					point:SetAttribute("Kind", "Window")
					flashLight(point, holder, facing * CFrame.new(0, pane.Size.Y * 0.15, 6), 46, 75)
					local rainAt = Instance.new("Attachment")
					rainAt.Name = "Rain"
					rainAt.Parent = point
					CollectionService:AddTag(point, STORM_WINDOW)
					rainEmitter(holder, facing * CFrame.new(0, paneTop - at.Y + 5, 9), Vector3.new(width + 4, 0.2, 14), roomModel.Name)
					walls += 1
				end
			end
		end
	end

	local list = {}
	for name, n in perRoom do
		table.insert(list, name .. " " .. n)
	end
	table.sort(list)
	return string.format("Windows: %d windows (%s); %d sky points over glass roofs; %d glass-wall sections", count, table.concat(list, ", "), roofs, walls)
end

---------------------------------------------------------------------------
-- Grounds: what you see out of the windows on a stormy night. The baseplate
-- becomes wet tarmac; an iron railing and sodium street lamps ring the museum
-- about 30 studs out; dark city blocks stand in the fog beyond. Built in code,
-- no models.
SECTIONS.Grounds = function(folder)
	local old = folder:FindFirstChild("Grounds")
	if old then
		old:Destroy()
	end
	local grounds = Instance.new("Folder")
	grounds.Name = "Grounds"
	grounds.Parent = folder
	local RAIL_IRON = Color3.fromRGB(26, 26, 28)
	-- The outdoor ground (top at y = 0) under the plan: the place's Baseplate if
	-- it has one, else the level's own slab (Relayout drops Core's early one).
	local base: Instance? = Workspace:FindFirstChild("Baseplate")
	if base == nil then
		local g = (require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any).GROUND
		local ground = part(grounds, "Ground", Vector3.new(g.x1 - g.x0, 20, g.z1 - g.z0), CFrame.new((g.x0 + g.x1) / 2, -10, (g.z0 + g.z1) / 2), FLOOR_COLOR)
		ground.Locked = true
		base = ground
	end
	if base and base:IsA("BasePart") then
		base.Material = Enum.Material.Asphalt
		base.Color = Color3.fromRGB(30, 32, 35)
		base.Reflectance = 0.06
	end
	-- The museum's footprint.
	local lo, hi = Vector3.new(math.huge, 0, math.huge), Vector3.new(-math.huge, 0, -math.huge)
	for _, r in levelRooms(folder) do
		local a, b = r:GetAttribute("RoomMin") :: Vector3, r:GetAttribute("RoomMax") :: Vector3
		lo = Vector3.new(math.min(lo.X, a.X), 0, math.min(lo.Z, a.Z))
		hi = Vector3.new(math.max(hi.X, b.X), 0, math.max(hi.Z, b.Z))
	end
	local margin = 30
	local x0, x1, z0, z1 = lo.X - margin, hi.X + margin, lo.Z - margin, hi.Z + margin
	if base and base:IsA("BasePart") then -- keep the railing on the ground
		local bl, bh = base.Position - base.Size / 2, base.Position + base.Size / 2
		x0, x1, z0, z1 = math.max(x0, bl.X + 4), math.min(x1, bh.X - 4), math.max(z0, bl.Z + 4), math.min(z1, bh.Z - 4)
	end
	local posts, lamps = 0, 0
	local function run(a: Vector3, b: Vector3)
		local length = (b - a).Magnitude
		local dir = (b - a).Unit
		local mid = (a + b) / 2
		local rail = part(grounds, "Railing", Vector3.new(0.25, 0.25, length), CFrame.lookAt(mid + Vector3.new(0, 4.2, 0), mid + Vector3.new(0, 4.2, 0) + dir), RAIL_IRON, Enum.Material.Metal)
		rail.CanQuery = false
		local low = part(grounds, "Railing", Vector3.new(0.2, 0.2, length), CFrame.lookAt(mid + Vector3.new(0, 0.8, 0), mid + Vector3.new(0, 0.8, 0) + dir), RAIL_IRON, Enum.Material.Metal)
		low.CanQuery = false
		for d = 0, length, 2.5 do
			local p = a + dir * d
			local post = part(grounds, "RailPost", Vector3.new(0.14, 4.6, 0.14), CFrame.new(p + Vector3.new(0, 2.3, 0)), RAIL_IRON, Enum.Material.Metal)
			post.CanQuery = false
			post.CastShadow = false
			posts += 1
		end
		for d = 20, length - 10, 60 do
			local p = a + dir * d
			local pole = part(grounds, "LampPost", Vector3.new(0.5, 14, 0.5), CFrame.new(p + Vector3.new(0, 7, 0)), RAIL_IRON, Enum.Material.Metal)
			pole.CanQuery = false
			local head = part(grounds, "LampHead", Vector3.new(1.4, 1.6, 1.4), CFrame.new(p + Vector3.new(0, 14.6, 0)), Color3.fromRGB(255, 170, 80), Enum.Material.Neon)
			head.CanQuery = false
			local light = Instance.new("PointLight")
			light.Color = Color3.fromRGB(255, 160, 70)
			light.Brightness = 1.2
			light.Range = 28
			light.Shadows = false
			light.Parent = head
			lamps += 1
		end
	end
	local c = { Vector3.new(x0, 0, z0), Vector3.new(x1, 0, z0), Vector3.new(x1, 0, z1), Vector3.new(x0, 0, z1) }
	for i = 1, 4 do
		run(c[i], c[i % 4 + 1])
	end
	-- City blocks in the fog, on their own ground beyond the baseplate.
	local rng = Random.new(1888)
	local centre = (lo + hi) / 2
	local blocks = 0
	for i = 0, 35 do
		local angle = i / 36 * math.pi * 2 + rng:NextNumber(-0.05, 0.05)
		local dist = rng:NextNumber(420, 560)
		local w, d, h = rng:NextNumber(40, 90), rng:NextNumber(40, 90), rng:NextNumber(35, 140)
		local at = centre + Vector3.new(math.cos(angle) * dist, h / 2 - 12, math.sin(angle) * dist)
		local b = part(grounds, "CityBlock", Vector3.new(w, h, d), CFrame.lookAt(at, Vector3.new(centre.X, at.Y, centre.Z)), Color3.fromRGB(16, 17, 20), Enum.Material.Concrete)
		b.CanQuery = false
		b.CastShadow = false
		blocks += 1
	end
	return string.format("Grounds: railing %d posts, %d street lamps, %d city blocks (fence x %.0f..%.0f, z %.0f..%.0f)", posts, lamps, blocks, x0, x1, z0, z1)
end

SECTIONS.Portals = function(folder)
	local old = folder:FindFirstChild("Portals")
	if old then
		old:Destroy()
	end
	local portals = Instance.new("Folder")
	portals.Name = "Portals"

	local NAMES: { [string]: string } = {
		Lobby = "Front Hall", Atrium = "Great Court", HallOfLegends = "Reading Room",
		EgyptianHall = "Egyptian Sculpture", AssyrianRooms = "Assyria", GreekRooms = "Ancient Greece",
		GreatHall = "Parthenon Gallery", EastAsianGallery = "Asia", FlightHall = "Flight & Space",
		Warehouse = "Stores · Staff Only", Offices = "Curatorial Offices", HallOfFossils = "Enlightenment",
		ArmsArmour = "Arms & Armour", Greenhouse = "Glasshouse",
	}
	type Style = { kind: string, color: Color3, material: Enum.Material, accent: Color3, accentMaterial: Enum.Material, text: Color3, font: Enum.Font }
	local function style(kind: string, color: Color3, material: Enum.Material, accent: Color3, accentMaterial: Enum.Material, text: Color3, font: Enum.Font): Style
		return { kind = kind, color = color, material = material, accent = accent, accentMaterial = accentMaterial, text = text, font = font }
	end
	local GOLD = Color3.fromRGB(196, 158, 82)
	local PORTLAND = style("Portland", Color3.fromRGB(226, 220, 204), Enum.Material.Limestone, Color3.fromRGB(205, 198, 182), Enum.Material.Limestone, Color3.fromRGB(70, 62, 52), Enum.Font.Garamond)
	local MARBLE_STYLE = style("Pediment", Color3.fromRGB(236, 233, 226), Enum.Material.Marble, Color3.fromRGB(222, 218, 210), Enum.Material.Marble, Color3.fromRGB(64, 58, 50), Enum.Font.Garamond)
	local STEEL = Color3.fromRGB(120, 124, 130)
	local STYLES: { [string]: Style } = {
		Lobby = PORTLAND,
		Atrium = PORTLAND,
		GreatHall = MARBLE_STYLE,
		GreekRooms = MARBLE_STYLE,
		HallOfFossils = style("Library", Color3.fromRGB(70, 46, 30), Enum.Material.Wood, GOLD, Enum.Material.Foil, GOLD, Enum.Font.Garamond),
		EgyptianHall = style("Cavetto", Color3.fromRGB(212, 178, 120), Enum.Material.Sandstone, Color3.fromRGB(38, 78, 140), Enum.Material.SmoothPlastic, Color3.fromRGB(196, 150, 60), Enum.Font.Fantasy),
		AssyrianRooms = style("Crenel", Color3.fromRGB(168, 118, 78), Enum.Material.Sandstone, Color3.fromRGB(40, 70, 120), Enum.Material.Slate, Color3.fromRGB(236, 214, 160), Enum.Font.Fantasy),
		EastAsianGallery = style("Torii", Color3.fromRGB(168, 32, 26), Enum.Material.Wood, Color3.fromRGB(24, 22, 22), Enum.Material.Wood, GOLD, Enum.Font.Antique),
		ArmsArmour = style("Castle", Color3.fromRGB(104, 102, 98), Enum.Material.Granite, Color3.fromRGB(46, 44, 42), Enum.Material.Metal, Color3.fromRGB(220, 210, 190), Enum.Font.Fantasy),
		FlightHall = style("Hangar", Color3.fromRGB(150, 155, 160), Enum.Material.DiamondPlate, Color3.fromRGB(232, 186, 24), Enum.Material.SmoothPlastic, Color3.fromRGB(232, 232, 236), Enum.Font.Michroma),
		Warehouse = style("Industrial", STEEL, Enum.Material.Metal, Color3.fromRGB(230, 182, 20), Enum.Material.SmoothPlastic, Color3.fromRGB(24, 24, 24), Enum.Font.RobotoMono),
		Offices = style("Industrial", STEEL, Enum.Material.Metal, Color3.fromRGB(230, 182, 20), Enum.Material.SmoothPlastic, Color3.fromRGB(24, 24, 24), Enum.Font.RobotoMono),
		StaffCorridor = style("Industrial", STEEL, Enum.Material.Metal, Color3.fromRGB(230, 182, 20), Enum.Material.SmoothPlastic, Color3.fromRGB(24, 24, 24), Enum.Font.RobotoMono),
		LoadingCorridor = style("Industrial", STEEL, Enum.Material.Metal, Color3.fromRGB(230, 182, 20), Enum.Material.SmoothPlastic, Color3.fromRGB(24, 24, 24), Enum.Font.RobotoMono),
		Greenhouse = style("Ironwork", Color3.fromRGB(36, 66, 46), Enum.Material.Metal, Color3.fromRGB(150, 120, 60), Enum.Material.Metal, Color3.fromRGB(220, 206, 160), Enum.Font.Garamond),
		HallOfLegends = style("Crypt", Color3.fromRGB(34, 32, 36), Enum.Material.Basalt, Color3.fromRGB(70, 22, 20), Enum.Material.Slate, Color3.fromRGB(214, 60, 46), Enum.Font.Fantasy),
	}
	local CORRIDOR_STYLE = style("Architrave", Color3.fromRGB(58, 44, 34), Enum.Material.Wood, GOLD, Enum.Material.Metal, GOLD, Enum.Font.Garamond)

	local rooms = levelRooms(folder)
	local function roomAtPoint(p: Vector3): Model?
		local best, bestArea = nil, math.huge
		for _, r in rooms do
			local lo, hi = r:GetAttribute("RoomMin"), r:GetAttribute("RoomMax")
			if typeof(lo) == "Vector3" and typeof(hi) == "Vector3" and p.X > lo.X and p.X < hi.X and p.Z > lo.Z and p.Z < hi.Z and p.Y > lo.Y - 1 and p.Y < hi.Y then
				local area = (hi.X - lo.X) * (hi.Z - lo.Z)
				if area < bestArea then
					best, bestArea = r, area
				end
			end
		end
		return best
	end

	local built, faces = 0, 0
	local done: { Vector3 } = {}
	-- The lift's opening has its own doors and frame.
	local lift = folder:FindFirstChild("Elevator")
	local liftCF, liftSize
	if lift and lift:IsA("Model") then
		liftCF, liftSize = lift:GetBoundingBox()
	end
	for _, doorway in CollectionService:GetTagged(DOORWAY_TAG) do
		if not (doorway:IsA("BasePart") and doorway:IsDescendantOf(folder)) or doorway:FindFirstAncestor("Elevator") then
			continue
		end
		local w, h = doorway.Size.X, doorway.Size.Y
		local bottom = doorway.Position.Y - h / 2
		if math.abs(bottom) > 1 then
			continue -- ground floor only
		end
		local look = doorway.CFrame.LookVector
		local n = Vector3.new(look.X, 0, look.Z).Unit
		local c = Vector3.new(doorway.Position.X, bottom, doorway.Position.Z)
		-- One portal per opening: two walls built back to back each carry a marker.
		local duplicate = false
		for _, seen in done do
			if (seen - doorway.Position).Magnitude < 2.5 then
				duplicate = true
			end
		end
		if duplicate then
			continue
		end
		table.insert(done, doorway.Position)
		if liftCF then
			local rel = liftCF:PointToObjectSpace(doorway.Position)
			if math.abs(rel.X) < liftSize.X / 2 + 3 and math.abs(rel.Z) < liftSize.Z / 2 + 3 then
				continue
			end
		end
		-- Each side: the wall face (the marker sits in a wall T thick) and the room there.
		-- A side whose face backs onto another wall (no room within reach) gets nothing.
		local sides = {}
		for _, s in { 1, -1 } do
			local out = n * s
			local faceDist = doorway.Size.Z / 2
			local here = roomAtPoint(c + out * (faceDist + 1) + Vector3.new(0, 1, 0))
			if not here then
				faceDist += T -- back-to-back walls: the face is one wall further out
				here = roomAtPoint(c + out * (faceDist + 1) + Vector3.new(0, 1, 0))
			end
			-- A corridor about as wide as the opening: its walls carry straight on from the
			-- jambs' place, so that side gets no surround (it would run into them).
			local narrow = false
			if here and isCorridor(here.Name) then
				local lo, hi = here:GetAttribute("RoomMin") :: Vector3, here:GetAttribute("RoomMax") :: Vector3
				local across = if math.abs(n.X) > 0.5 then hi.Z - lo.Z else hi.X - lo.X
				narrow = across < w + 4
			end
			if here and not narrow then
				table.insert(sides, { out = out, faceDist = faceDist, room = here, wallTop = (here:GetAttribute("RoomMax") :: Vector3).Y })
			end
		end
		if #sides == 0 then
			continue
		end
		local model = Instance.new("Model")
		model.Name = "Portal"
		local portalTop = bottom + h
		for i, side in sides do
			local beyond = if #sides == 2 then sides[3 - i].room else roomAtPoint(c - side.out * 4 + Vector3.new(0, 1, 0))
			-- Through a link corridor: name the room straight ahead at its far end.
			if beyond and isCorridor(beyond.Name) then
				for k = 4, 60, 2 do
					local ahead = roomAtPoint(c - side.out * k + Vector3.new(0, 1, 0))
					if ahead and not isCorridor(ahead.Name) then
						beyond = ahead
						break
					end
				end
			end
			local st = STYLES[side.room.Name] or CORRIDOR_STYLE
			local origin = c + side.out * side.faceDist
			local frame = CFrame.lookAt(origin, origin + side.out) -- x along the wall, y up, -z out of the wall
			local headroom = side.wallTop - (bottom + h)
			local function piece(name: string, sx: number, sy: number, depth: number, x: number, y: number, color: Color3?, material: Enum.Material?, extraOut: number?): BasePart
				-- `depth` out from the wall face; sunk 0.05 into the wall so no face is coplanar with it.
				local p = part(model, name, Vector3.new(sx, sy, depth + 0.05), frame * CFrame.new(x, y, -(depth + 0.05) / 2 + 0.05 - (extraOut or 0)), color or st.color, material or st.material)
				p.CanCollide = false
				p.CanTouch = false
				return p
			end
			local jw = if st.kind == "Industrial" or st.kind == "Hangar" or st.kind == "Ironwork" then 0.8 else 1.2
			local half = w / 2 + jw / 2
			-- Reveal: line the cut faces (sides and soffit) of the opening in the style's material.
			local reveal = side.faceDist -- ends on the wall's centre line, where the other side's begins
			for _, sx in { -1, 1 } do
				local p = part(model, "Reveal", Vector3.new(0.1, h, reveal), frame * CFrame.new(sx * (w / 2 - 0.03), h / 2, reveal / 2), st.color, st.material)
				p.CanCollide = false
				p.CanTouch = false
			end
			local soffit = part(model, "Reveal", Vector3.new(w, 0.1, reveal), frame * CFrame.new(0, h - 0.03, reveal / 2), st.color, st.material)
			soffit.CanCollide = false
			-- Jambs and head.
			local headY = h
			local frieze = 1.2
			if st.kind == "Torii" then
				for _, sx in { -1, 1 } do
					piece("Jamb", jw, h + 2.6, 0.5, sx * half, (h + 2.6) / 2)
					piece("Base", jw + 0.4, 0.8, 0.7, sx * (half + 0.15), 0.4, st.accent, st.accentMaterial)
				end
				piece("Frieze", w - 0.02, frieze, 0.45, 0, h + frieze / 2, st.color) -- between the posts, never through them
				piece("Beam", w + 2 * jw + 3, 0.7, 0.8, 0, h + 2.6 + 0.35, st.accent, st.accentMaterial)
				for _, sx in { -1, 1 } do -- upturned ends
					local tip = piece("BeamTip", 1.2, 0.5, 0.8, sx * (w / 2 + jw + 1.4), h + 2.6 + 0.85, st.accent, st.accentMaterial)
					tip.CFrame = tip.CFrame * CFrame.Angles(0, 0, sx * math.rad(18))
				end
				portalTop = math.max(portalTop, bottom + h + 3.4)
			else
				if st.kind ~= "Castle" then -- the castle's quoins are its jambs
					for _, sx in { -1, 1 } do
						piece("Jamb", jw, h, 0.4, sx * half, h / 2)
					end
				end
				piece("Frieze", w + 2 * jw, frieze, 0.4, 0, h + frieze / 2)
				headY = h + frieze
				if st.kind == "Portland" or st.kind == "Pediment" or st.kind == "Library" or st.kind == "Architrave" or st.kind == "Crypt" or st.kind == "Ironwork" then
					piece("Cornice", w + 2 * jw + 0.8, 0.4, 0.65, 0, headY + 0.2, st.accent, st.accentMaterial)
					headY += 0.4
					for _, sx in { -1, 1 } do
						piece("Plinth", jw + 0.35, 1.3, 0.6, sx * (half + 0.125), 0.65, st.accent, st.accentMaterial)
					end
				end
				if st.kind == "Pediment" and headroom > 5 then
					local span = (w + 2 * jw + 0.8) / 2
					local rise = math.min(2.4, headroom - 2.5)
					local slope = math.sqrt(span * span + rise * rise)
					local angle = math.atan2(rise, span)
					for _, sx in { -1, 1 } do
						local rake = piece("Pediment", slope, 0.4, if sx < 0 then 0.6 else 0.63, sx * span / 2, headY + rise / 2, st.accent, st.accentMaterial)
						rake.CFrame = rake.CFrame * CFrame.Angles(0, 0, -sx * angle)
					end
					headY += rise
				elseif st.kind == "Library" then
					piece("Gilt", w + 2 * jw + 0.06, 0.12, 0.45, 0, h + 0.08, st.accent, st.accentMaterial)
					piece("Gilt", w + 2 * jw + 0.06, 0.12, 0.45, 0, h + frieze - 0.08, st.accent, st.accentMaterial)
				elseif st.kind == "Crypt" then
					for _, sx in { -1, 1 } do
						local lamp = piece("CryptLamp", 0.5, 0.7, 0.5, sx * (half + jw), h * 0.62, Color3.fromRGB(150, 20, 16), Enum.Material.Neon, 0.1)
						local glow = Instance.new("PointLight")
						glow.Color = Color3.fromRGB(255, 50, 30)
						glow.Brightness = 0.6
						glow.Range = 7
						glow.Shadows = false
						glow.Parent = lamp
					end
				elseif st.kind == "Cavetto" then
					piece("Band", w + 2 * jw + 0.06, 0.35, 0.45, 0, h + 0.18, st.accent, st.accentMaterial)
					piece("Band", w + 2 * jw + 0.06, 0.2, 0.47, 0, h + 0.45, GOLD, Enum.Material.Foil)
					local flare = piece("Cornice", w + 2 * jw + 1.2, 0.8, 0.9, 0, headY + 0.4)
					flare.CFrame = flare.CFrame * CFrame.Angles(math.rad(-20), 0, 0)
					headY += 0.9
				elseif st.kind == "Crenel" then
					local span = w + 2 * jw
					local count = math.max(3, math.floor(span / 2.2))
					for k = 0, count - 1 do
						local x = -span / 2 + (k + 0.5) * span / count
						piece("Merlon", span / count * 0.6, 0.9, 0.4, x, headY + 0.45)
						piece("Merlon", span / count * 0.3, 0.45, 0.4, x, headY + 1.1)
					end
					piece("Band", span + 0.06, 0.3, 0.45, 0, h + 0.17, st.accent, st.accentMaterial)
					headY += 1.35
				elseif st.kind == "Castle" then
					for _, sx in { -1, 1 } do
						for k = 0, math.floor(h / 2) - 1 do
							local wide = k % 2 == 0
							piece("Quoin", if wide then jw + 0.7 else jw, 1.9, 0.5, sx * (half + (if wide then 0.35 else 0)), k * 2 + 1)
						end
					end
					for k = -2, 2 do
						piece("Stud", 0.3, 0.3, 0.55, k * (w + 2 * jw) / 5.5, h + frieze / 2 + 0.35, st.accent, st.accentMaterial)
					end
				elseif st.kind == "Hangar" or st.kind == "Industrial" then
					-- Hazard stripes across the head, bump guards at the foot of each jamb.
					local span = w + 2 * jw
					local stripes = math.floor(span / 0.9)
					for k = 0, stripes - 1, 2 do
						local stripe = piece("Hazard", 0.45, frieze * 1.25, 0.42 + (k % 4) * 0.005, -span / 2 + (k + 0.5) * span / stripes, h + frieze / 2, st.accent, st.accentMaterial)
						stripe.CFrame = stripe.CFrame * CFrame.Angles(0, 0, math.rad(35))
						stripe.Size = Vector3.new(0.45, frieze * 0.95, stripe.Size.Z)
					end
					for _, sx in { -1, 1 } do
						piece("Guard", jw + 0.3, 1.6, 0.7, sx * (half + 0.1), 0.8, st.accent, st.accentMaterial)
						if st.kind == "Hangar" then
							for _, y in { 2.5, h / 2, h - 1.5 } do
								piece("Rivet", 0.22, 0.22, 0.5, sx * half, y, Color3.fromRGB(90, 94, 100), Enum.Material.Metal)
							end
						end
					end
				end
			end
			portalTop = math.max(portalTop, bottom + headY)
			-- The inscription: the room beyond, on the frieze.
			local friezePart = model:FindFirstChild("Frieze")
			local label = beyond and beyond ~= side.room and NAMES[beyond.Name]
			for _, p in model:GetChildren() do
				if p.Name == "Frieze" and not p:GetAttribute("Side") then
					p:SetAttribute("Side", i)
					friezePart = p
				end
			end
			if label and friezePart and friezePart:IsA("BasePart") then
				local gui = Instance.new("SurfaceGui")
				gui.Face = Enum.NormalId.Front
				gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
				gui.PixelsPerStud = 60
				gui.LightInfluence = 0.8
				local text = Instance.new("TextLabel")
				text.BackgroundTransparency = 1
				text.Size = UDim2.fromScale(0.9, 0.7)
				text.Position = UDim2.fromScale(0.05, 0.15)
				text.TextScaled = true
				text.Font = st.font
				text.TextColor3 = st.text
				text.Text = string.upper(label)
				text.Parent = gui
				gui.Parent = friezePart
			end
			faces += 1
		end
		doorway:SetAttribute("PortalTop", portalTop)
		model.Parent = portals
		built += 1
	end
	-- Lintels (built in the trim colour) and walled-up doorways (concrete) are wall now
	-- the surrounds frame every door: they take their room's wall colour and material.
	for _, roomModel in rooms do
		local reference: BasePart? = nil
		local biggest = 0
		for _, child in roomModel:GetChildren() do
			if child:IsA("Part") and child.Name == "Wall" then
				local area = child.Size.Y * math.max(child.Size.X, child.Size.Z)
				if area > biggest then
					reference, biggest = child, area
				end
			end
		end
		if reference then
			for _, child in roomModel:GetChildren() do
				if child:IsA("BasePart") and (child.Name == "Lintel" or child.Name == "Wall" or child.Name == "Sill") then
					child.Color = reference.Color
					child.Material = reference.Material
				end
			end
		end
	end

	-- Wall trim in each room's style: skirting (board + bead), a stepped cornice under
	-- the ceiling, and a frieze band in tall rooms, above the murals. Runs follow the
	-- real wall (sampled), so they break at doorways and open corridor ends. No two
	-- faces meet in a plane: every layer has its own depth and height, everything sinks
	-- 0.05 into the wall, and at corners the N/S runs go the full length while the E/W
	-- runs stop on their faces (butted, never overlapping).
	local trim = Instance.new("Folder")
	trim.Name = "Trim"
	trim.Parent = portals
	-- A short ray into the wall: unlike box queries it sees the real (cut) geometry,
	-- so a doorway cut out of a wall reads as open.
	local wallProbe = RaycastParams.new()
	wallProbe.FilterType = Enum.RaycastFilterType.Include
	wallProbe.FilterDescendantsInstances = { folder }
	local function wallAt(from: Vector3, to: Vector3): boolean
		local hit = workspace:Raycast(from, to - from, wallProbe)
		return hit ~= nil and (hit.Instance.Name == "Wall" or hit.Instance.Name == "Lintel" or hit.Instance.Name == "Sill")
	end
	local trimParts = 0
	for _, roomModel in rooms do
		local lo, hi = roomModel:GetAttribute("RoomMin"), roomModel:GetAttribute("RoomMax")
		if typeof(lo) ~= "Vector3" or typeof(hi) ~= "Vector3" or roomModel:GetAttribute("Round") == true then
			continue
		end
		local st = STYLES[roomModel.Name] or CORRIDOR_STYLE
		local plain = st.accentMaterial == Enum.Material.Neon or st.accentMaterial == Enum.Material.Foil
		local trimColor = if plain then st.color else st.accent
		local trimMaterial = if plain then st.material else st.accentMaterial
		local y0, y1 = lo.Y, hi.Y
		-- { name, bottom, height, depth, colour, material }
		local layers = {
			{ "Skirting", y0, 0.9, 0.22, st.color, st.material },
			{ "SkirtingBead", y0 + 0.9, 0.14, 0.3, trimColor, trimMaterial },
			{ "Cornice", y1 - 1.3, 0.5, 0.32, st.color, st.material },
			{ "CorniceCap", y1 - 0.82, 0.8, 0.62, trimColor, trimMaterial }, -- top 0.02 under the wall tops (seen through the court's glass)
		}
		if y1 - y0 >= 30 then
			table.insert(layers, { "FriezeBand", y0 + 22.6, 0.8, 0.26, trimColor, trimMaterial })
			table.insert(layers, { "FriezeBead", y0 + 23.4, 0.16, 0.36, st.color, st.material })
		end
		for _, layer in layers do
			local name, bottom, height, depth = layer[1], layer[2], layer[3], layer[4]
			local midY = bottom + height / 2
			-- sides: wall plane, run axis start/end, outward normal; E/W runs stop at the N/S runs' faces.
			local sides = {
				{ along = "X", fixed = lo.Z, a0 = lo.X, a1 = hi.X, out = -1 },
				{ along = "X", fixed = hi.Z, a0 = lo.X, a1 = hi.X, out = 1 },
				{ along = "Z", fixed = lo.X, a0 = lo.Z + depth, a1 = hi.Z - depth, out = -1 },
				{ along = "Z", fixed = hi.X, a0 = lo.Z + depth, a1 = hi.Z - depth, out = 1 },
			}
			for _, side in sides do
				local function point(a: number, off: number): Vector3
					if side.along == "X" then
						return Vector3.new(a, midY, side.fixed + side.out * off)
					end
					return Vector3.new(side.fixed + side.out * off, midY, a)
				end
				local function solid(a: number): boolean
					return wallAt(point(a, -0.15), point(a, 0.6))
				end
				-- The exact edge between a solid and an open sample.
				local function edge(open: number, closed: number): number
					for _ = 1, 7 do
						local mid = (open + closed) / 2
						if solid(mid) then
							closed = mid
						else
							open = mid
						end
					end
					return closed
				end
				local function emit(b0: number, b1: number)
					if b1 - b0 < 0.6 then
						return
					end
					local center = point((b0 + b1) / 2, -(depth - 0.05) / 2)
					local size = if side.along == "X" then Vector3.new(b1 - b0, height, depth + 0.05) else Vector3.new(depth + 0.05, height, b1 - b0)
					local p = part(trim, name, size, CFrame.new(center), layer[5], layer[6])
					p.CanCollide = false
					p.CanTouch = false
					p.CanQuery = false
					p.CastShadow = name ~= "Skirting" and name ~= "SkirtingBead"
					trimParts += 1
				end
				local step = 0.5
				local runStart: number? = nil
				local prev = side.a0
				local a = side.a0 + 0.01
				while true do
					local here = solid(a)
					if here and not runStart then
						-- 0.1 inside an opening's edge, so the end hides in the jamb; flush at a corner.
						runStart = if a <= side.a0 + 0.02 then side.a0 else edge(prev, a) + 0.1
					elseif not here and runStart then
						emit(runStart, edge(a, prev) - 0.1)
						runStart = nil
					end
					if a >= side.a1 - 0.011 then
						break
					end
					prev = a
					a = math.min(a + step, side.a1 - 0.01)
				end
				if runStart then
					emit(runStart, side.a1)
				end
			end
		end
	end

	-- The lift package's parts run into the Front Hall wall: any face lying exactly on
	-- a wall face (the cab ceiling's front) is pulled 0.1 back into the wall.
	local liftModel = folder:FindFirstChild("Elevator")
	if liftModel then
		local wallsNear = OverlapParams.new()
		wallsNear.FilterType = Enum.RaycastFilterType.Include
		wallsNear.FilterDescendantsInstances = { folder }
		local function worldBox(p: BasePart): (Vector3, Vector3)
			local cf, sz = p.CFrame, p.Size
			local r, u, l = cf.RightVector * sz.X / 2, cf.UpVector * sz.Y / 2, cf.LookVector * sz.Z / 2
			local h = Vector3.new(math.abs(r.X) + math.abs(u.X) + math.abs(l.X), math.abs(r.Y) + math.abs(u.Y) + math.abs(l.Y), math.abs(r.Z) + math.abs(u.Z) + math.abs(l.Z))
			return cf.Position - h, cf.Position + h
		end
		for _, p in liftModel:GetDescendants() do
			if p:IsA("BasePart") and p.Transparency < 0.9 then
				for _, wall in workspace:GetPartBoundsInBox(p.CFrame, p.Size + Vector3.new(0.05, 0.05, 0.05), wallsNear) do
					if (wall.Name == "Wall" or wall.Name == "Lintel") and not wall:IsDescendantOf(liftModel) then
						local plo, phi = worldBox(p)
						local wlo, whi = worldBox(wall)
						for _, axis in { Vector3.xAxis, Vector3.zAxis } do
							for _, dir in { -1, 1 } do
								local pf = (if dir > 0 then phi else plo):Dot(axis)
								local wf = (if dir > 0 then whi else wlo):Dot(axis)
								if math.abs(pf - wf) < 0.02 then
									-- Shrink 0.1 on that face: find the local axis along `axis`.
									local cf = p.CFrame
									local localAxes = { cf.RightVector, cf.UpVector, cf.LookVector }
									for k, v in localAxes do
										if math.abs(v:Dot(axis)) > 0.99 then
											local size = p.Size
											local shrink = Vector3.new(if k == 1 then 0.1 else 0, if k == 2 then 0.1 else 0, if k == 3 then 0.1 else 0)
											p.Size = size - shrink
											p.CFrame = cf - axis * dir * 0.05
										end
									end
								end
							end
						end
					end
				end
			end
		end
	end

	-- Never cut through a fixture already on the wall (door buttons, drone docks,
	-- cabinets...): drop the piece instead. Door panels may pass the reveals.
	portals.Parent = folder
	local STRUCTURE = { Wall = true, Lintel = true, Sill = true, Glass = true, Ceiling = true, Runner = true, Flagstones = true, DoorwayMarker = true, Baseplate = true, Ground = true }
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Include
	overlap.FilterDescendantsInstances = { folder }
	local dropped = 0
	for _, piece in portals:GetDescendants() do
		if piece:IsA("BasePart") and not piece:IsDescendantOf(trim) then
			for _, other in workspace:GetPartsInPart(piece, overlap) do
				local structural = STRUCTURE[other.Name] or string.find(other.Name, "Floor") ~= nil or other.Transparency >= 0.9
				if not other:IsDescendantOf(portals) and not structural and not (piece.Name == "Reveal" and string.find(other.Name, "Door") ~= nil) then
					piece:Destroy()
					dropped += 1
					break
				end
			end
		end
	end
	print(string.format("Portals: %d doorways, %d faces, %d pieces dropped for fixtures; %d trim runs", built, faces, dropped, trimParts))
end

---------------------------------------------------------------------------
-- Dock: the heist's getaway (HeistService). A box truck parked inside the
-- Warehouse under its west mezzanine, nose to a roller shutter opened in the
-- north (outer) wall, rear doors swung open towards the room. Its cargo box is
-- sized from CarryConfig.MaxCarrySize, so every piece a player can carry fits
-- through the doors. Art dropped or thrown into the bed (the DropZone box) is
-- delivered. Props in the truck's way are moved aside (logged). "LOADING DOCK"
-- signs over the Warehouse's doors outside lead the way. Built from the
-- Warehouse's final box (after Relayout), so it follows the room.
---------------------------------------------------------------------------
SECTIONS.Dock = function(folder)
	local old = folder:FindFirstChild("Dock")
	if old then
		old:Destroy()
	end
	local warehouse: Model? = nil
	for _, r in levelRooms(folder) do
		if r.Name == "Warehouse" then
			warehouse = r
		end
	end
	if not warehouse then
		return "Dock: no Warehouse"
	end
	local lo, hi = warehouse:GetAttribute("RoomMin") :: Vector3, warehouse:GetAttribute("RoomMax") :: Vector3
	local dock = Instance.new("Model")
	dock.Name = "Dock"

	-- The truck's size: the cargo box takes the biggest carryable piece with room
	-- to spare (cargoIn = MaxCarrySize + 1.5, square opening).
	local CarryConfig = require(ReplicatedStorage.Source.Shared.CarryConfig) :: any
	local cargoIn = CarryConfig.MaxCarrySize + 1.5
	local wall = 0.4
	local width = cargoIn + 2 * wall -- cargo box, outside
	local boxH = cargoIn
	local boxLen = cargoIn + 10
	local floorY = 3.2 -- cargo bed top
	local cabW, cabLen, cabH = 9, 7, 6.5
	local rampLen = 8

	-- 1. The shutter opening in the north wall, under the west mezzanine.
	local ox = lo.X + 15
	local wallZ = lo.Z - T / 2
	local openW = math.max(16, width + 2)
	local open0, open1, openTop = ox - openW / 2, ox + openW / 2, math.ceil(floorY + boxH + wall + 1)
	local cut = 0
	for _, p in warehouse:GetDescendants() do
		if p:IsA("BasePart") and p.Name == "Wall" and math.abs(p.Position.Z - wallZ) < 0.6 and p.Size.Z <= T + 0.1 then
			local x0, x1 = p.Position.X - p.Size.X / 2, p.Position.X + p.Size.X / 2
			local y0, y1 = p.Position.Y - p.Size.Y / 2, p.Position.Y + p.Size.Y / 2
			if x1 > open0 + 0.05 and x0 < open1 - 0.05 and y0 < openTop then
				local function piece(a0: number, a1: number, b0: number, b1: number)
					if a1 - a0 > 0.05 and b1 - b0 > 0.05 then
						local c = p:Clone()
						c.Size = Vector3.new(a1 - a0, b1 - b0, p.Size.Z)
						c.CFrame = CFrame.new((a0 + a1) / 2, (b0 + b1) / 2, p.Position.Z)
						c.Parent = p.Parent
					end
				end
				piece(x0, math.max(x0, open0), y0, y1) -- left of the opening
				piece(math.min(x1, open1), x1, y0, y1) -- right of it
				piece(math.max(x0, open0), math.min(x1, open1), math.max(y0, openTop), y1) -- above it
				p:Destroy()
				cut += 1
			end
		end
	end
	marker(dock, Vector3.new(ox, openTop / 2, wallZ), openW, openTop, true)
	-- Art hung on the wall that's now the opening comes down (the Art section ran first).
	local removed = 0
	for _, art in CollectionService:GetTagged((Tags :: any).Carryable or "Carryable") do
		if art:IsA("BasePart") and art:IsDescendantOf(folder) then
			local p = art.Position
			if p.X > open0 - 1 and p.X < open1 + 1 and math.abs(p.Z - wallZ) < 3 and p.Y < openTop + 4 then
				local holder = art.Parent
				if holder and holder:IsA("Model") and holder ~= folder then
					holder:Destroy()
				else
					art:Destroy()
				end
				removed += 1
			end
		end
	end
	-- The roller shutter, rolled up: a drum over the opening and its guide rails.
	local steel = Color3.fromRGB(110, 114, 118)
	local drum = part(dock, "ShutterDrum", Vector3.new(openW + 1, 2.2, 2.2), CFrame.new(ox, openTop + 1.4, wallZ + T / 2 + 1.1), steel, Enum.Material.Metal)
	drum.CastShadow = true
	for _, side in { -1, 1 } do
		part(dock, "ShutterRail", Vector3.new(0.5, openTop, 0.6), CFrame.new(ox + (openW / 2 + 0.25) * side, openTop / 2, wallZ + T / 2 + 0.3), steel, Enum.Material.Metal)
	end
	-- Hazard stripes on the floor across the opening.
	local stripes = part(dock, "DockStripes", Vector3.new(openW, 0.06, 3), CFrame.new(ox, 0.03, lo.Z + 1.5), Color3.fromRGB(220, 180, 40), Enum.Material.SmoothPlastic)
	stripes.CanCollide = false

	-- 2. The truck: nose at the shutter, cargo box behind the cab, ramp at the back.
	local van = Instance.new("Model")
	van.Name = "GetawayVan"
	local body = Color3.fromRGB(46, 52, 58)
	local trim = Color3.fromRGB(24, 26, 28)
	local nose = lo.Z + 1.5
	local function vpart(name: string, size: Vector3, at: Vector3, color: Color3, material: Enum.Material?): Part
		local q = part(van, name, size, CFrame.new(at), color, material or Enum.Material.SmoothPlastic)
		q.CastShadow = true
		return q
	end
	local cabZ0, cabZ1 = nose, nose + cabLen
	local boxZ0, boxZ1 = cabZ1 + 0.5, cabZ1 + 0.5 + boxLen
	-- Chassis rails under the box and cab, and three axles.
	vpart("Chassis", Vector3.new(width - 2, 1, boxZ1 - cabZ0), Vector3.new(ox, floorY - 0.9, (cabZ0 + boxZ1) / 2), trim)
	for _, axle in { { cabZ0 + 2.6, cabW }, { boxZ1 - 7, width }, { boxZ1 - 3.4, width } } do
		for _, side in { -1, 1 } do
			local wheel = part(van, "Wheel", Vector3.new(1.6, 3.6, 3.6), CFrame.new(ox + side * (axle[2] / 2 - 0.6), 1.8, axle[1]) * CFrame.Angles(0, 0, math.pi / 2), trim, Enum.Material.SmoothPlastic)
			wheel.Shape = Enum.PartType.Cylinder
		end
	end
	-- Cab.
	vpart("Cab", Vector3.new(cabW, cabH, cabLen), Vector3.new(ox, 0.9 + cabH / 2, (cabZ0 + cabZ1) / 2), body)
	local glass = vpart("Windshield", Vector3.new(cabW - 1, 2.6, 0.2), Vector3.new(ox, 0.9 + cabH - 1.8, cabZ0 - 0.1), Color3.fromRGB(30, 40, 50), Enum.Material.Glass)
	glass.Transparency = 0.35
	vpart("Bumper", Vector3.new(cabW + 0.4, 0.9, 0.6), Vector3.new(ox, 1.5, cabZ0 - 0.2), trim)
	for _, side in { -1, 1 } do
		local head = vpart("Headlight", Vector3.new(1.4, 0.7, 0.2), Vector3.new(ox + side * (cabW / 2 - 1.1), 2.9, cabZ0 - 0.1), Color3.fromRGB(255, 240, 200), Enum.Material.Neon)
		head.CastShadow = false
	end
	-- Cargo box: floor, walls, roof; open at the back.
	vpart("CargoFloor", Vector3.new(width, 0.4, boxLen), Vector3.new(ox, floorY - 0.2, (boxZ0 + boxZ1) / 2), trim, Enum.Material.DiamondPlate)
	vpart("CargoRoof", Vector3.new(width, wall, boxLen), Vector3.new(ox, floorY + boxH + wall / 2, (boxZ0 + boxZ1) / 2), body)
	vpart("CargoFront", Vector3.new(width, boxH, wall), Vector3.new(ox, floorY + boxH / 2, boxZ0 + wall / 2), body)
	for _, side in { -1, 1 } do
		vpart("CargoSide", Vector3.new(wall, boxH, boxLen), Vector3.new(ox + side * (width / 2 - wall / 2), floorY + boxH / 2, (boxZ0 + boxZ1) / 2), body)
		-- Rear doors swung open flat against the sides.
		local door = vpart("RearDoor", Vector3.new(width / 2, boxH, 0.25), Vector3.zero, body)
		door.CFrame = CFrame.new(ox + side * (width / 2 + 0.15), floorY + boxH / 2, boxZ1 - width / 4) * CFrame.Angles(0, math.pi / 2, 0)
		local tail = vpart("TailLight", Vector3.new(0.8, 1.4, 0.2), Vector3.new(ox + side * (width / 2 - 0.7), floorY - 0.4, boxZ1 + 0.1), Color3.fromRGB(200, 20, 20), Enum.Material.Neon)
		tail.CastShadow = false
	end
	-- A dim strip light in the cargo roof, so the open bay reads from across the room.
	local cargoLight = vpart("CargoLight", Vector3.new(1.2, 0.2, boxLen - 4), Vector3.new(ox, floorY + boxH - 0.1, (boxZ0 + boxZ1) / 2), Color3.fromRGB(255, 226, 170), Enum.Material.Neon)
	cargoLight.CastShadow = false
	local glow = Instance.new("PointLight")
	glow.Brightness = 1.2
	glow.Range = 18
	glow.Color = Color3.fromRGB(255, 214, 150)
	glow.Parent = cargoLight
	cargoLight:SetAttribute("Room", "Warehouse")
	cargoLight:SetAttribute("Emergency", true)
	CollectionService:AddTag(cargoLight, (Tags :: any).LightFixture or "LightFixture")
	-- A wide loading ramp from the floor up to the cargo bed.
	local loadRamp = Instance.new("WedgePart")
	loadRamp.Name = "LoadingRamp"
	loadRamp.Anchored = true
	loadRamp.Size = Vector3.new(cargoIn - 0.5, floorY, rampLen)
	loadRamp.CFrame = CFrame.new(ox, floorY / 2, boxZ1 + rampLen / 2) * CFrame.Angles(0, math.pi, 0)
	loadRamp.Color = Color3.fromRGB(90, 92, 90)
	loadRamp.Material = Enum.Material.DiamondPlate
	loadRamp.Parent = van
	-- The drop zone: the cargo bed's cargoIn, from just under its floor (a piece lying
	-- flat has its centre below the floor's top) out to the rear lip.
	local zoneZ0, zoneZ1 = boxZ0 + wall, boxZ1 + 0.6
	local zone = part(van, "DropZone", Vector3.new(width - 2 * wall - 0.2, boxH + 0.6, zoneZ1 - zoneZ0), CFrame.new(ox, floorY - 0.6 + (boxH + 0.6) / 2, (zoneZ0 + zoneZ1) / 2), Color3.fromRGB(80, 220, 120))
	zone.Transparency = 1
	zone.CanCollide = false
	zone.CanQuery = false
	zone.CanTouch = false
	zone.CastShadow = false
	CollectionService:AddTag(zone, (Tags :: any).DropZone or "DropZone")
	-- The van's prompt: by the driver's door.
	local cab = van:FindFirstChild("Cab") :: BasePart
	CollectionService:AddTag(cab, (Tags :: any).GetawayVan or "GetawayVan")
	local prompt = part(van, "PromptLocation", Vector3.new(0.5, 0.5, 0.5), CFrame.new(ox - cabW / 2 - 0.6, 4, (cabZ0 + cabZ1) / 2), Color3.new(1, 1, 1))
	prompt.Transparency = 1
	prompt.CanCollide = false
	prompt.CanQuery = false
	prompt.CanTouch = false
	prompt:SetAttribute("ActionText", "Drive away")
	prompt:SetAttribute("ObjectText", "Getaway van")
	van.PrimaryPart = cab
	van.Parent = dock

	-- 3. A cold work lamp over the van (an emergency fixture: always on).
	local lamp = part(dock, "DockLamp", Vector3.new(2, 0.6, 2), CFrame.new(ox, floorY + boxH + wall + 1.6, boxZ1 + 3), Color3.fromRGB(200, 220, 255), Enum.Material.Neon)
	lamp.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 100
	light.Brightness = 3
	light.Range = 34
	light.Color = Color3.fromRGB(190, 215, 255)
	light.Shadows = true
	light:SetAttribute("WantsShadow", true)
	light.Parent = lamp
	lamp:SetAttribute("Room", "Warehouse")
	lamp:SetAttribute("Emergency", true)
	CollectionService:AddTag(lamp, (Tags :: any).LightFixture or "LightFixture")

	-- 4. "LOADING DOCK" signs over the Warehouse's doors, on the corridor side.
	local signs = 0
	for _, m in CollectionService:GetTagged(DOORWAY_TAG) do
		if m:IsA("BasePart") and m:IsDescendantOf(folder) and not m:IsDescendantOf(dock) then
			local p = m.Position
			if p.X >= lo.X - 3 and p.X <= hi.X + 3 and p.Z >= lo.Z - 3 and p.Z <= hi.Z + 3 and p.Y < 14 then
				for _, dir in { m.CFrame.LookVector, -m.CFrame.LookVector } do
					local probe = p + dir * 4
					local outside = probe.X < lo.X or probe.X > hi.X or probe.Z < lo.Z or probe.Z > hi.Z
					if outside then
						local at = Vector3.new(p.X, m.Size.Y + 1.4, p.Z) + dir * (T / 2 + 0.15)
						local sign = part(dock, "DockSign", Vector3.new(7, 1.4, 0.2), CFrame.lookAt(at, at + dir), Color3.fromRGB(30, 60, 40), Enum.Material.SmoothPlastic)
						sign.CanCollide = false
						local gui = Instance.new("SurfaceGui")
						gui.Face = Enum.NormalId.Front
						gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
						gui.PixelsPerStud = 40
						gui.LightInfluence = 0.2
						gui.Brightness = 1.5
						local label = Instance.new("TextLabel")
						label.Size = UDim2.fromScale(1, 1)
						label.BackgroundTransparency = 1
						label.Font = Enum.Font.GothamBold
						label.TextScaled = true
						label.TextColor3 = Color3.fromRGB(235, 245, 225)
						label.Text = "LOADING DOCK"
						label.Parent = gui
						gui.Parent = sign
						signs += 1
					end
				end
			end
		end
	end

	dock.Parent = folder

	-- 5. Props in the truck's way (crawlspaces, crates...) move aside along X to the
	-- nearest free floor spot in the Warehouse; CFrame attributes (hiding spots'
	-- Exit / Eye) move with them. A prop is removed only if there's no room at all
	-- (hiding spots never are).
	local margin = 2
	local fx0, fx1 = ox - math.max(width, cabW) / 2 - margin, ox + math.max(width, cabW) / 2 + margin
	local fz0, fz1 = cabZ0 - margin, boxZ1 + rampLen + margin
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { folder }
	local function topOf(p: Instance): Instance?
		local top = p
		while top.Parent and top.Parent ~= folder and not top.Parent:IsA("Folder") do
			top = top.Parent :: Instance
		end
		if top == warehouse or top == dock or top:IsDescendantOf(dock) or top:GetAttribute("RoomMin") ~= nil then
			return nil
		end
		if top:IsA("BasePart") and (ART_STRUCTURE[top.Name] or top.Name == "Ramp" or top.Name == "RampRail") then
			return nil
		end
		return top
	end
	local function boxOf(x: Instance): (CFrame, Vector3)
		if x:IsA("Model") then
			return x:GetBoundingBox()
		end
		return (x :: BasePart).CFrame, (x :: BasePart).Size
	end
	local function blocked(cf: CFrame, size: Vector3, ignore: Instance): boolean
		local probe = CFrame.new(cf.Position + Vector3.new(0, 0.3, 0))
		for _, p in Workspace:GetPartBoundsInBox(probe, Vector3.new(size.X, math.max(size.Y - 0.6, 0.2), size.Z), params) do
			if p.CanCollide and not p:IsDescendantOf(ignore) and p.Name ~= "Floor" and p.Name ~= "Runner" then
				return true
			end
		end
		return false
	end
	local movers: { [Instance]: boolean } = {}
	local footprint = CFrame.new((fx0 + fx1) / 2, (floorY + boxH) / 2 + 0.5, (fz0 + fz1) / 2)
	for _, p in Workspace:GetPartBoundsInBox(footprint, Vector3.new(fx1 - fx0, floorY + boxH, fz1 - fz0), params) do
		local top = topOf(p)
		if top then
			movers[top] = true
		end
	end
	local moved, dropped = {}, {}
	for top in movers do
		local cf, size = boxOf(top)
		local found: Vector3? = nil
		for step = 1, 40 do
			for _, dir in { 1, -1 } do
				if not found then
					local offset = Vector3.new(dir * step * 1.5, 0, 0)
					local x, half = cf.Position.X + offset.X, size.X / 2
					local clearOfTruck = x - half > fx1 or x + half < fx0
					local inRoom = x - half > lo.X + 0.5 and x + half < hi.X - 0.5
					if clearOfTruck and inRoom and not blocked(cf + offset, size, top) then
						found = offset
					end
				end
			end
			if found then
				break
			end
		end
		local isHiding = CollectionService:HasTag(top, (Tags :: any).HidingSpot or "HidingSpot")
		for _, d in top:GetDescendants() do
			if CollectionService:HasTag(d, (Tags :: any).HidingSpot or "HidingSpot") then
				isHiding = true
			end
		end
		if found then
			if top:IsA("Model") then
				top:PivotTo(top:GetPivot() + found)
			elseif top:IsA("BasePart") then
				top.CFrame += found
			end
			for _, d in top:GetDescendants() do
				for key, value in d:GetAttributes() do
					if typeof(value) == "CFrame" then
						d:SetAttribute(key, value + found)
					end
				end
			end
			table.insert(moved, string.format("%s %+.0f", top.Name, found.X))
		elseif isHiding then
			table.insert(moved, top.Name .. " (no room, left in place)")
		else
			table.insert(dropped, top.Name)
			top:Destroy()
		end
	end

	local fits = cargoIn >= CarryConfig.MaxCarrySize and openW >= width and openTop >= floorY + boxH
	print(string.format(
		"Dock: truck %.1f wide x %.1f tall x %.1f long, doors %.1f square (max carry %d: %s); shutter %.0f x %.0f at x %.0f (%d wall pieces cut, %d art taken down); moved [%s]; removed [%s]; %d signs",
		width, floorY + boxH + wall, boxZ1 - cabZ0, cargoIn, CarryConfig.MaxCarrySize, if fits then "fits" else "DOES NOT FIT",
		openW, openTop, ox, cut, removed, table.concat(moved, ", "), table.concat(dropped, ", "), signs
	))
	return string.format("Dock: truck doors %.1f square (max carry %d %s), %d moved, %d removed", cargoIn, CarryConfig.MaxCarrySize, if fits then "fits" else "DOES NOT FIT", #moved, #dropped)
end

---------------------------------------------------------------------------
-- Organize (last but Finish): every light fixture and every prop goes into
-- Level.Rooms.<Room>.Lights / .Assets, by the smallest room box (walls
-- included) its pivot is in; anything outside every room goes to
-- Rooms.Outside. Walls, floors, ramps, signs, windows, doors, portals, the
-- elevator and the grounds stay where they are. The game finds everything by
-- tag and attribute, never by folder, so moving them changes nothing in play.
-- Rebuilding one section on its own after this leaves the old copies in
-- Rooms: use Build("All") for the preview.
---------------------------------------------------------------------------
SECTIONS.Organize = function(folder)
	-- Room-shell children that are lights (with their fittings) or structure.
	local SHELL_LIGHTS: { [string]: boolean } = {
		CeilingLamp = true, PaintingWash = true, WashRod = true, ExhibitSpot = true, Moonlight = true,
	}
	local SHELL_STRUCTURE: { [string]: boolean } = {
		Wall = true, Ceiling = true, Floor = true, Lintel = true, DoorwayMarker = true, Ramp = true, RampBase = true,
		RampRail = true, Mezzanine = true, MezzanineRail = true, Mullion = true, Glass = true, RoofRib = true,
		RoofSpine = true, Runner = true, Flagstones = true, DrumFloor = true, SpaceFloor = true, WingSign = true,
		WingSignTrim = true, Sill = true, Root = true, WingSigns = true,
	}
	-- Whole folders: { path under Level, "Lights" | "Assets", dissolve (file each grandchild instead of each child) }
	local ORGANIZE_FOLDERS = {
		{ "LightFixtures", "Lights", false },
		{ "Chandeliers", "Lights", false },
		{ "Paintings", "Assets", false },
		{ "Art", "Assets", false },
		{ "Plaques", "Assets", false },
		{ "HidingSpots", "Assets", false },
		{ "Landmarks", "Assets", false },
		{ "Exhibits", "Assets", false },
		{ "Museum", "Assets", true }, -- GreatHallGallery, LobbyPieces, OfficePieces: groups of loose props
		{ "Plan/CourtPieces", "Assets", false }, -- the Great Court's statues (Plan's own group, not a room)
		{ "Dock", "Assets", false }, -- the getaway van, shutter and signs
	}

	local function pivotOf(instance: Instance): Vector3?
		if instance:IsA("Model") then
			return instance:GetPivot().Position
		elseif instance:IsA("BasePart") then
			return instance.Position
		elseif instance:IsA("Folder") then
			local sum, n = Vector3.zero, 0
			for _, d in instance:GetDescendants() do
				if d:IsA("BasePart") then
					sum += d.Position
					n += 1
				end
			end
			return if n > 0 then sum / n else nil
		end
		return nil
	end

	local spaces = auditRooms(folder)
	local roomsFolder = folder:FindFirstChild("Rooms")
	if roomsFolder == nil then
		roomsFolder = Instance.new("Folder")
		roomsFolder.Name = "Rooms"
		roomsFolder.Parent = folder
	end
	local buckets: { [string]: Folder } = {}
	local counts: { [string]: number } = {}
	local function bucket(roomName: string, kind: string): Folder
		local key = roomName .. "/" .. kind
		local found = buckets[key]
		if found then
			return found
		end
		local roomFolder = roomsFolder:FindFirstChild(roomName)
		if roomFolder == nil then
			roomFolder = Instance.new("Folder")
			roomFolder.Name = roomName
			roomFolder.Parent = roomsFolder
		end
		local kindFolder = roomFolder:FindFirstChild(kind)
		if kindFolder == nil then
			kindFolder = Instance.new("Folder")
			kindFolder.Name = kind
			kindFolder.Parent = roomFolder
		end
		buckets[key] = kindFolder :: Folder
		return kindFolder :: Folder
	end
	local function roomFor(p: Vector3): string
		local best, bestArea = "Outside", math.huge
		for _, space in spaces do
			if inside(space, p, 0.5) then
				local area = (space.Max.X - space.Min.X) * (space.Max.Z - space.Min.Z)
				if area < bestArea then
					best, bestArea = space.Name, area
				end
			end
		end
		return best
	end
	local function file(instance: Instance, kind: string, owner: string?)
		local p = if owner then nil else pivotOf(instance)
		local roomName = owner or (if p then roomFor(p) else "Outside") -- a shell's own things stay with it
		instance.Parent = bucket(roomName, kind)
		counts[kind] = (counts[kind] or 0) + 1
	end

	-- 1. Lights and props inside each room shell (they belong to that room).
	for _, space in spaces do
		for _, child in space.Model:GetChildren() do
			if SHELL_LIGHTS[child.Name] then
				file(child, "Lights", space.Name)
			elseif not SHELL_STRUCTURE[child.Name] and (child:IsA("Model") or child:IsA("Folder") or child.Name == "Banner" or child.Name == "BannerPole") then
				file(child, "Assets", space.Name)
			end
		end
	end
	-- 2. The Lobby's benches sit loose in Core.
	local core = folder:FindFirstChild("Core")
	for _, child in if core then core:GetChildren() else {} do
		if child:IsA("Model") and child.Name == "LobbyBench" then
			file(child, "Assets")
		end
	end
	-- 3. Whole folders, by position.
	for _, spec in ORGANIZE_FOLDERS do
		local source: Instance? = folder
		for _, name in string.split(spec[1], "/") do
			source = source and source:FindFirstChild(name)
		end
		if source then
			for _, child in source:GetChildren() do
				if spec[3] and (child:IsA("Model") or child:IsA("Folder")) then
					for _, piece in child:GetChildren() do
						file(piece, spec[2])
					end
				else
					file(child, spec[2])
				end
			end
			source:Destroy()
		end
	end

	local rooms = 0
	for _ in roomsFolder:GetChildren() do
		rooms += 1
	end
	print(string.format("Organize: %d lights and %d assets into %d room folders", counts.Lights or 0, counts.Assets or 0, rooms))
end

local BUILD_ORDER = {
	-- The galleries are built where they first stood, then Relayout lifts them
	-- into the British Museum plan; everything after it works on the new plan.
	"Core", "Hall", "Warehouse", "Offices", "Doors", "Paintings", "Museum",
	"Landmarks", "Exhibits", "Wings", "HidingSpots", "Cameras", "Elevator", "Relayout",
	"Windows", "Grounds", "Portals", "Plaques", "Art", "Materials", "Lighting", "Audio", "Dock", "Organize", "Finish",
}

-- Templates to build from instead of ReplicatedStorage.Assets: { [set] = { [name] = Model } }.
-- Missing names still fall back to ReplicatedStorage.Assets. nil clears them.
function LevelBuilder.UseTemplates(sets: { [string]: { [string]: Model } }?)
	overrides = sets or {}
end

-- The game's build (LevelService): replaces Workspace.Level (the Studio
-- preview) without a backup, then builds every section in order.
-- The hand edits saved in the place (ServerStorage.LevelEdits, see LevelEdits)
-- on top of a fresh build. Studio builds also stamp every object, so the
-- Rebuild level plugin can tell what you changed next time.
function LevelBuilder.ApplyEdits(folder: Instance, stamp: boolean): string
	-- A fresh copy: Studio caches required modules, so the plugin would keep running an old LevelEdits.
	local ok, LevelEdits = pcall(function()
		return require((ServerStorage:FindFirstChild("Source") :: any).Level.LevelEdits:Clone())
	end)
	if not ok then
		warn("[LevelBuilder] LevelEdits failed to load: " .. tostring(LevelEdits))
		return "Edits: FAILED to load"
	end
	local edits = LevelEdits.Load()
	local applied, missing = LevelEdits.Apply(folder, edits, stamp)
	if #missing > 0 then
		warn(string.format("[LevelBuilder] %d saved edits found nothing to apply to:\n  %s", #missing, table.concat(missing, "\n  ")))
	end
	return string.format("Edits: %d applied, %d not found", applied, #missing)
end

function LevelBuilder.BuildRuntime(): string
	local old = Workspace:FindFirstChild("Level")
	if old then
		old:Destroy()
	end
	-- Studio backups (Level_Backup, _Level_PreTemplates, _LevelSnapshot) carry
	-- live tags too: drop them from the running game so no service sees a
	-- second set of doors or hiding spots.
	for _, child in ServerStorage:GetChildren() do
		if child.Name:match("^_?Level") and child.Name ~= "LevelEdits" then -- LevelEdits is the saved hand edits
			child:Destroy()
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Level"
	folder.Parent = Workspace
	local report = {}
	-- Each section on its own: one failing must not stop the rest (the
	-- elevator and spawn come last).
	for _, name in BUILD_ORDER do
		local ok, result = pcall(LevelBuilder.Build, name)
		if not ok then
			warn("[LevelBuilder] section " .. name .. " failed: " .. tostring(result))
		end
		table.insert(report, if ok then result else name .. ": FAILED")
	end
	table.insert(report, LevelBuilder.ApplyEdits(folder, false))
	return table.concat(report, "\n")
end

-- Read-only: every placed exhibit and plaque against the house rules (run with
-- Check after each new room). Plaques must face open floor and stay out of
-- doorways; props must not clip walls, float or sink (Toppled_ ones may), face
-- a wall or block a doorway; exhibit groups need a plaque.
local function propCheck(folder: Instance): string
	local issues = {}
	local exhibitNames: { [string]: boolean } = {}
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	for _, setName in EXHIBIT_SETS do
		local set = assets and assets:FindFirstChild(setName)
		for _, m in if set then set:GetChildren() else {} do
			exhibitNames[m.Name] = true
		end
	end
	local walls = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "Wall" then
			table.insert(walls, d)
		end
	end
	local wallRay = RaycastParams.new()
	wallRay.FilterType = Enum.RaycastFilterType.Include
	wallRay.FilterDescendantsInstances = walls
	local wallBox = OverlapParams.new()
	wallBox.FilterType = Enum.RaycastFilterType.Include
	wallBox.FilterDescendantsInstances = walls
	local doors = {}
	for _, door in CollectionService:GetTagged(DOORWAY_TAG) do
		if door:IsA("BasePart") and door:IsDescendantOf(folder) then
			table.insert(doors, door)
		end
	end
	local function inDoorway(at: Vector3, pad: number): boolean
		for _, door in doors do
			local rel = door.CFrame:PointToObjectSpace(at)
			if math.abs(rel.X) < door.Size.X / 2 + pad and math.abs(rel.Z) < door.Size.Z / 2 + pad then
				return true
			end
		end
		return false
	end
	local plaqued: { [string]: { Vector3 } } = {}
	local plaques, props, groups = 0, 0, 0
	for _, d in folder:GetDescendants() do
		if not d:IsA("Model") then
			continue
		end
		local at = d:GetPivot().Position
		local where = string.format("%s (%.0f, %.0f)", d.Name, at.X, at.Z)
		if d.Name:match("^Plaque_") then
			plaques += 1
			local prop = d.Name:sub(8)
			plaqued[prop] = plaqued[prop] or {}
			table.insert(plaqued[prop], at)
			local look = d:GetPivot().LookVector
			local dir = Vector3.new(look.X, 0, look.Z)
			if dir.Magnitude > 0.3 and Workspace:Raycast(at + Vector3.new(0, 1.2, 0), dir.Unit * 3, wallRay) then
				table.insert(issues, "PLAQUE faces a wall: " .. where)
			end
			if inDoorway(at, 2) then
				table.insert(issues, "PLAQUE in a doorway: " .. where)
			end
		elseif exhibitNames[d.Name] and not (d.Parent and exhibitNames[d.Parent.Name]) then
			props += 1
			local lo, hi = worldBounds(d)
			local size, center = hi - lo, (lo + hi) / 2
			local inner = size - Vector3.one * 0.8
			if inner.X > 0 and inner.Y > 0 and inner.Z > 0 and #Workspace:GetPartBoundsInBox(CFrame.new(center), inner, wallBox) > 0 then
				table.insert(issues, "PROP clips a wall: " .. where)
			end
			if not (d.Parent and d.Parent.Name:match("^Toppled_")) and not (d.Parent and d.Parent.Name:match("^Hanging_")) then
				local down = RaycastParams.new()
				down.FilterType = Enum.RaycastFilterType.Exclude
				down.FilterDescendantsInstances = { d }
				local hit = Workspace:Raycast(Vector3.new(center.X, lo.Y + 0.5, center.Z), Vector3.new(0, -8, 0), down)
				if not hit or hit.Distance > 1.5 then
					table.insert(issues, "PROP floats: " .. where)
				end
			end
			local look = d:GetPivot().LookVector
			local front = Vector3.new(look.X, 0, look.Z)
			if front.Magnitude > 0.5 then
				front = front.Unit
				local reach = math.abs(front.X) * size.X / 2 + math.abs(front.Z) * size.Z / 2
				if Workspace:Raycast(Vector3.new(center.X, lo.Y + size.Y / 2, center.Z), front * (reach + 3), wallRay) then
					table.insert(issues, "PROP faces a wall: " .. where)
				end
			end
			if inDoorway(center, math.max(size.X, size.Z) / 2 + 2) then
				table.insert(issues, "PROP blocks a doorway: " .. where)
			end
		elseif exhibitProp(d) and not (d.Parent and d.Parent:IsA("Model") and exhibitProp(d.Parent)) then
			groups += 1
		end
	end
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") and exhibitProp(d) and not (d.Parent and d.Parent:IsA("Model") and exhibitProp(d.Parent)) then
			local prop = exhibitProp(d) :: string
			local lo, hi = worldBounds(d)
			local at = (lo + hi) / 2
			local radius = math.max(hi.X - lo.X, hi.Z - lo.Z) / 2 + 6 -- a big dais puts its plaque further out
			local found = false
			for _, p in plaqued[prop] or {} do
				if ((p - at) * Vector3.new(1, 0, 1)).Magnitude < radius then
					found = true
				end
			end
			if not found then
				table.insert(issues, string.format("NO PLAQUE: %s (%.0f, %.0f)", d.Name, at.X, at.Z))
			end
		end
	end
	table.sort(issues)
	return string.format("PropCheck: %d props, %d exhibit groups, %d plaques; %d issue(s)\n%s", props, groups, plaques, #issues, table.concat(issues, "\n"))
end

-- Main rooms that share a room bed (each should have its own recording).
local function sharedBeds(): string
	local byKey: { [string]: { string } } = {}
	for _, name in MAIN_ROOMS do
		local spec = AMBIENCE_ROOMS[name]
		if spec then
			byKey[spec[1]] = byKey[spec[1]] or {}
			table.insert(byKey[spec[1]], name)
		end
	end
	local lines = {}
	for key, rooms in byKey do
		if #rooms > 1 then
			table.sort(rooms)
			table.insert(lines, string.format("  %s is shared by %s", key, table.concat(rooms, ", ")))
		end
	end
	table.sort(lines)
	return if #lines == 0 then "Beds: every main room has its own" else "Beds: " .. #lines .. " shared\n" .. table.concat(lines, "\n")
end

function LevelBuilder.Build(section: string): string
	if section == "Check" then
		return check(level()) .. "\n" .. sharedBeds()
	end
	if section == "PropCheck" then
		return propCheck(level())
	end
	if section == "AuditPrep" then
		return auditPrep()
	end
	if section == "Audit" then
		return audit(level())
	end
	if section == "Prepare" then
		local old = Workspace:FindFirstChild("Level")
		if old then
			local backupName = "Level_Backup"
			local existing = ServerStorage:FindFirstChild(backupName)
			if existing then
				existing:Destroy() -- keep only the newest backup
			end
			old.Name = backupName
			old.Parent = ServerStorage
		end
		local folder = Instance.new("Folder")
		folder.Name = "Level"
		folder.Parent = Workspace
		return "prepared"
	end
	if section == "All" then
		local report = { LevelBuilder.Build("Prepare") }
		for _, name in BUILD_ORDER do
			table.insert(report, LevelBuilder.Build(name))
		end
		table.insert(report, LevelBuilder.ApplyEdits(level(), true))
		return table.concat(report, "\n")
	end
	local build = SECTIONS[section]
	assert(build, "unknown section " .. section)
	local folder = level()
	local before = #folder:GetDescendants()
	build(folder)
	return string.format("%s: +%d instances", section, #folder:GetDescendants() - before)
end

return LevelBuilder
