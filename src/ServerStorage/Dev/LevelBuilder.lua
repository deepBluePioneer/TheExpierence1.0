--!strict
--[[
	LevelBuilder (dev tool, never required by the game)

	Builds the chase level into Workspace.Level of the "Chapter: 1" place (open
	that place in Studio, not the Hub Place) from the command bar or
	the MCP, one section per call:

		local B = require(game.ServerStorage.Source.Dev.LevelBuilder)
		B.Build("Prepare") -- moves an old Workspace.Level to ServerStorage as a backup
		B.Build("Core") ; B.Build("Hall") ; B.Build("Warehouse") ; B.Build("Offices")
		B.Build("Loops") ; B.Build("Atrium") ; B.Build("Bridge") ; B.Build("Doors") ; B.Build("Paintings") ; B.Build("Museum") ; B.Build("Landmarks") ; B.Build("Exhibits") ; B.Build("Alcoves") ; B.Build("HidingSpots") ; B.Build("Cameras") ; B.Build("Lighting") ; B.Build("Audio") ; B.Build("Elevator") ; B.Build("Finish")
		B.Build("Check") -- read-only: reports paintings off their wall or in a doorway (e.g. a room dragged in Studio)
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
	                               |                          upper bridge
	                         south corridor                        |
	                          [Atrium E] mezzanine <---------------+
	                           ramp down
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
			local lamp = part(model, "Lamp", Vector3.new(3, 0.4, 3), CFrame.new(x, y - 0.2, z), Color3.fromRGB(255, 220, 170), Enum.Material.Neon)
			lamp.CanCollide = false
			lamp.CanQuery = false
			lamp.CastShadow = false
			local light = Instance.new("PointLight")
			light.Range = 30
			light.Brightness = 0.9
			light.Color = Color3.fromRGB(255, 210, 160)
			light.Shadows = true
			light.Parent = lamp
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
	if not open.W then
		wallLine(model, false, x0 - T, x0, northEnd, southEnd, y0, y1, bySide.W, spec.color)
	end
	if not open.E then
		wallLine(model, false, x1, x1 + T, northEnd, southEnd, y0, y1, bySide.E, spec.color)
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
	box(parent, "Crate", x - size / 2, y or 0, z - size / 2, x + size / 2, (y or 0) + size, z + size / 2, Color3.fromRGB(110, 85, 60), Enum.Material.WoodPlanks)
end

local SECTIONS: { [string]: (Folder) -> () } = {}

SECTIONS.Core = function(folder)
	local core = Instance.new("Folder")
	core.Name = "Core"
	-- Ground: the place's Baseplate (top at y = 0, 512 wide) if present, else our own slab.
	if not Workspace:FindFirstChild("Baseplate") then
		box(core, "Ground", -240, -2, -200, 260, 0, 220, FLOOR_COLOR)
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
	room(core, { name = "EastCorridor", x0 = 42, x1 = 128, z0 = -7, z1 = 7, color = hallway, open = { "E", "W" } })
	room(core, { name = "WestCorridor", x0 = -128, x1 = -42, z0 = -7, z1 = 7, color = hallway, open = { "E", "W" } })
	-- Benches against the lobby walls, clear of the doors.
	for _, x in { -28, 28 } do
		box(core, "Bench", x - 6, 0, -39, x + 6, 2.5, -36, TRIM_COLOR, Enum.Material.Wood)
		box(core, "Bench", x - 6, 0, 36, x + 6, 2.5, 39, TRIM_COLOR, Enum.Material.Wood)
	end
	core.Parent = folder
end

SECTIONS.Hall = function(folder)
	local model = room(folder, {
		name = "GreatHall",
		x0 = -60, x1 = 60, z0 = -170, z1 = -110,
		color = Color3.fromRGB(90, 80, 75),
		doors = { { side = "S", at = 0 }, { side = "E", at = -140 }, { side = "W", at = -140 } },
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
		box(model, "Shelf", x - 5, 0, -50, x + 5, 10, -46, Color3.fromRGB(60, 62, 66), Enum.Material.Metal)
	end
end

SECTIONS.Offices = function(folder)
	local color = Color3.fromRGB(100, 95, 85)
	local model = room(folder, {
		name = "Offices",
		x0 = -210, x1 = -130, z0 = -50, z1 = 50,
		color = color,
		doors = { { side = "E", at = 0 }, { side = "N", at = -190, width = DOOR } },
	})
	-- Partition into two offices, two doors through it.
	wallLine(model, false, -171, -169, -50, 50, 0, H, {
		{ side = "E", at = -25, width = DOOR },
		{ side = "E", at = 25, width = DOOR },
	}, color)
	for _, z in { -44, 44 } do
		box(model, "Desk", -206, 0, z - 4, -198, 3, z + 4, Color3.fromRGB(90, 70, 50), Enum.Material.Wood)
		box(model, "Desk", -142, 0, z - 4, -134, 3, z + 4, Color3.fromRGB(90, 70, 50), Enum.Material.Wood)
	end
end

SECTIONS.Loops = function(folder)
	local color = Color3.fromRGB(80, 85, 90)
	local loops = Instance.new("Folder")
	loops.Name = "Loops"
	-- Great Hall east -> Warehouse north
	room(loops, { name = "LoopEastA", x0 = 62, x1 = 163, z0 = -147, z1 = -133, color = color, open = { "W", "E" } })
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
	room(loops, { name = "LoopWestB", x0 = -183, x1 = -62, z0 = -147, z1 = -133, color = color, open = { "W", "E" } })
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
-- `along` is the wall's direction (panel X axis); `out` points to side A.
type DoorSpec = {
	id: string,
	label: string,
	center: Vector3, -- middle of the opening at floor level
	along: Vector3,
	width: number,
	height: number,
	style: string,
	slideSign: number?,
	buttons: { { position: Vector3, facing: Vector3 } },
}

local function installDoor(parent: Instance, spec: DoorSpec)
	local model = Instance.new("Model")
	model.Name = "Door_" .. spec.id
	local center = spec.center + Vector3.new(0, spec.height / 2, 0)
	local normal = spec.along:Cross(Vector3.yAxis) -- right x up = back (right-handed)
	local panel = part(model, "DoorPanel", Vector3.new(spec.width - 0.1, spec.height - 0.05, 1), CFrame.fromMatrix(center, spec.along, Vector3.yAxis, normal), Color3.fromRGB(70, 74, 80), Enum.Material.DiamondPlate)
	panel:SetAttribute("DoorId", spec.id)
	panel:SetAttribute("Style", spec.style)
	panel:SetAttribute("SlideSign", spec.slideSign or 1)
	CollectionService:AddTag(panel, DOOR_TAG)
	for i, button in spec.buttons do
		local position = button.position
		local plate = part(model, "ButtonPlate" .. i, Vector3.new(1.4, 1.8, 0.2), CFrame.lookAt(position - button.facing * 0.1, position + button.facing), TRIM_COLOR, Enum.Material.Metal)
		plate.CanCollide = false
		-- Button faces out of the wall: its LookVector is `facing`, +Z goes into the wall.
		local knob = part(model, "Button", Vector3.new(0.8, 0.8, 0.3), CFrame.lookAt(position + button.facing * 0.1, position + button.facing * 2), Color3.fromRGB(230, 60, 50), Enum.Material.Neon)
		knob.CanCollide = false
		knob:SetAttribute("DoorId", spec.id)
		knob:SetAttribute("Label", spec.label)
		CollectionService:AddTag(knob, DOOR_BUTTON_TAG)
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
			width = DOOR,
			height = DOOR_H,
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
		width = DOOR,
		height = DOOR_H,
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
			width = WIDE,
			height = DOOR_H,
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
	{ Vector3.new(-50, PAINTING_Y, 130), Vector3.xAxis }, { Vector3.new(-50, PAINTING_Y, 150), Vector3.xAxis },
	{ Vector3.new(-25, PAINTING_Y, 110), Vector3.zAxis }, { Vector3.new(18, PAINTING_Y, 110), Vector3.zAxis },
	-- Corridors
	{ Vector3.new(70, PAINTING_Y, -7), Vector3.zAxis }, { Vector3.new(100, PAINTING_Y, 7), -Vector3.zAxis },
	{ Vector3.new(-70, PAINTING_Y, 7), -Vector3.zAxis }, { Vector3.new(-100, PAINTING_Y, -7), Vector3.zAxis },
	{ Vector3.new(-7, PAINTING_Y, -75), Vector3.xAxis }, { Vector3.new(7, PAINTING_Y, -90), -Vector3.xAxis },
	{ Vector3.new(7, PAINTING_Y, 75), -Vector3.xAxis }, { Vector3.new(-7, PAINTING_Y, 90), Vector3.xAxis },
	{ Vector3.new(110, PAINTING_Y, -133), -Vector3.zAxis }, { Vector3.new(-120, PAINTING_Y, -147), Vector3.zAxis },
}
local HIDING_COUNT = 7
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

local function hangPainting(parent: Instance, index: number, face: Vector3, normal: Vector3, decal: Decal, hides: boolean)
	local landscape = string.sub(decal.Name, 1, 10) == "Landscape_"
	local canvasSize = if landscape then Vector2.new(6, 4) else Vector2.new(4, 5)
	local border, depth = 0.5, 0.35
	local model = Instance.new("Model")
	model.Name = string.format("Painting_%02d", index)
	local center = face + normal * (depth / 2 + 0.02)
	local frame = part(model, "Frame", Vector3.new(canvasSize.X + border * 2, canvasSize.Y + border * 2, depth), CFrame.lookAt(center, center + normal), Color3.fromRGB(70, 45, 28), Enum.Material.Wood)
	local canvasCenter = center + normal * (depth / 2 + 0.02)
	local canvas = part(model, "Canvas", Vector3.new(canvasSize.X, canvasSize.Y, 0.04), CFrame.lookAt(canvasCenter, canvasCenter + normal), Color3.fromRGB(40, 35, 30), Enum.Material.SmoothPlastic)
	canvas.CanCollide = false
	canvas.Massless = true
	local image = decal:Clone()
	image.Face = Enum.NormalId.Front
	image.Parent = canvas
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = frame
	weld.Part1 = canvas
	weld.Parent = frame
	frame:SetAttribute("Title", decal.Name)
	if hides then
		frame:SetAttribute("HidesNook", true)
		frame:SetAttribute("NookId", string.format("Nook%02d", index))
	end
	CollectionService:AddTag(frame, PAINTING_TAG)
	model.Parent = parent
end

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
		local position = Vector3.new(face.X, floorY + 0.2, face.Z) - normal * (NOOK_SIZE.Z / 2) + across * offset
		local bar = part(model, "GoldBar", Vector3.new(0.8, 0.4, 0.45), CFrame.lookAt(position, position + normal), Color3.fromRGB(255, 196, 50), Enum.Material.Foil)
		bar.Reflectance = 0.25
		bar.CanCollide = false
		bar:SetAttribute("NookId", string.format("Nook%02d", index))
		CollectionService:AddTag(bar, GOLD_BAR_TAG)
		local light = Instance.new("PointLight")
		light.Color = Color3.fromRGB(255, 200, 90)
		light.Range = 4
		light.Brightness = 0.8
		light.Parent = bar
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

	local rng = Random.new(7) -- same layout every build
	local order = {}
	for i = 1, #PAINTING_SPOTS do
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
	for index, spot in PAINTING_SPOTS do
		local face, normal = spot[1], spot[2]
		local hides = hiding[index] == true and cutNook(face, normal, folder)
		hangPainting(paintings, index, face, normal, decals[(index - 1) % #decals + 1], hides)
		if hides then
			fillNook(paintings, index, face, normal, rng:NextInteger(1, 3))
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

local function worldBounds(root: Instance): (Vector3, Vector3)
	local lo, hi = Vector3.one * math.huge, -Vector3.one * math.huge
	local parts = root:GetDescendants()
	table.insert(parts, root)
	for _, d in parts do
		if d:IsA("BasePart") then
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

-- Clone a prop, turn it, scale it to `height` (and to fit `maxFootprint`), and stand it on `top`.
local function placeProp(parent: Instance, name: string, top: Vector3, height: number, yaw: number, maxFootprint: number?): Vector3?
	local library = ReplicatedStorage:FindFirstChild("Assets")
	library = library and library:FindFirstChild("MuseumProps")
	local source = library and library:FindFirstChild(name)
	if not source then
		warn("museum prop missing:", name)
		return nil
	end
	local model: Model
	if source:IsA("Model") then
		model = source:Clone()
	else
		model = Instance.new("Model")
		source:Clone().Parent = model
	end
	model.Name = name
	for _, d in model:GetDescendants() do
		if d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanTouch = false
		end
	end
	model:PivotTo(CFrame.Angles(0, yaw, 0) * model:GetPivot().Rotation + model:GetPivot().Position)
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

local function plinth(parent: Instance, x: number, z: number, height: number, prop: string, propHeight: number, yaw: number)
	local group = Instance.new("Model")
	group.Name = "Plinth_" .. prop
	group.Parent = parent
	local size = placeProp(group, prop, Vector3.new(x, height, z), propHeight, yaw) or Vector3.new(2, 0, 2)
	local w = math.max(2.4, math.max(size.X, size.Z) + 0.8)
	box(group, "Base", x - w / 2 - 0.3, 0, z - w / 2 - 0.3, x + w / 2 + 0.3, 0.4, z + w / 2 + 0.3, MARBLE, Enum.Material.Marble)
	box(group, "Column", x - w / 2, 0.4, z - w / 2, x + w / 2, height - 0.3, z + w / 2, MARBLE, Enum.Material.Marble)
	box(group, "Cap", x - w / 2 - 0.2, height - 0.3, z - w / 2 - 0.2, x + w / 2 + 0.2, height, z + w / 2 + 0.2, MARBLE, Enum.Material.Marble)
	if propHeight >= 6 then
		-- Big statues get an uplight from small brass lamps at the plinth's front corners.
		for _, s in { -1, 1 } do
			local lampPos = Vector3.new(x + s * (w / 2 + 0.9), 0.3, z + w / 2 + 0.9)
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
end

local function displayCase(parent: Instance, x: number, z: number, prop: string, propHeight: number)
	local group = Instance.new("Model")
	group.Name = "Case_" .. prop
	group.Parent = parent
	box(group, "Cabinet", x - 1.6, 0, z - 1.6, x + 1.6, 3, z + 1.6, DARK_WOOD, Enum.Material.Wood)
	box(group, "Trim", x - 1.7, 2.9, z - 1.7, x + 1.7, 3.1, z + 1.7, BRASS, Enum.Material.Metal)
	placeProp(group, prop, Vector3.new(x, 3.1, z), propHeight, 0, 2.3)
	local glass = part(group, "Glass", Vector3.new(3, 2.8, 3), CFrame.new(x, 4.5, z), Color3.fromRGB(200, 225, 230), Enum.Material.Glass)
	glass.Transparency = 0.75
	glass.CastShadow = false
	box(group, "Lid", x - 1.6, 5.9, z - 1.6, x + 1.6, 6.05, z + 1.6, BRASS, Enum.Material.Metal)
end

local function bench(parent: Instance, x: number, z: number, alongX: boolean)
	local group = Instance.new("Model")
	group.Name = "Bench"
	group.Parent = parent
	local l, w = if alongX then 8 else 2.4, if alongX then 2.4 else 8
	box(group, "Seat", x - l / 2, 1.8, z - w / 2, x + l / 2, 2.4, z + w / 2, DARK_WOOD, Enum.Material.Wood)
	for _, s in { -1, 1 } do
		local lx, lz = if alongX then x + s * (l / 2 - 0.6) else x, if alongX then z else z + s * (w / 2 - 0.6)
		box(group, "Leg", lx - 0.3, 0, lz - (if alongX then w / 2 - 0.2 else 0.3), lx + 0.3, 1.8, lz + (if alongX then w / 2 - 0.2 else 0.3), TRIM_COLOR, Enum.Material.Metal)
		if not alongX then
			box(group, "Leg", lx - (w / 2 - 0.2), 0, lz - 0.3, lx + (w / 2 - 0.2), 1.8, lz + 0.3, TRIM_COLOR, Enum.Material.Metal)
		end
	end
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

-- Brass title plaque under a painting and a picture light above it.
local function dressPainting(parent: Instance, frame: BasePart)
	local normal = frame.CFrame.LookVector
	local wallFace = frame.Position - normal * (frame.Size.Z / 2 + 0.02)
	local half = frame.Size.Y / 2

	local plaqueCenter = wallFace + normal * 0.06 - Vector3.new(0, half + 0.75, 0)
	local plaque = part(parent, "Plaque", Vector3.new(2.8, 0.9, 0.1), CFrame.lookAt(plaqueCenter, plaqueCenter + normal), BRASS, Enum.Material.Metal)
	plaque.CanCollide = false
	local title = PLAQUE_TITLES[tostring(frame:GetAttribute("Title"))] or { tostring(frame:GetAttribute("Title")), "" }
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 80
	gui.LightInfluence = 1
	for i, text in title do
		local label = Instance.new("TextLabel")
		label.BackgroundTransparency = 1
		label.Size = UDim2.fromScale(0.92, if i == 1 then 0.5 else 0.32)
		label.Position = UDim2.fromScale(0.04, if i == 1 then 0.1 else 0.6)
		label.FontFace = Font.new("rbxasset://fonts/families/Balthazar.json", if i == 1 then Enum.FontWeight.Bold else Enum.FontWeight.Regular)
		label.TextScaled = true
		label.TextColor3 = Color3.fromRGB(40, 28, 12)
		label.Text = text
		label.Parent = gui
	end
	gui.Parent = plaque

	local shadeCenter = wallFace + normal * 0.7 + Vector3.new(0, half + 0.5, 0)
	local shade = part(parent, "PictureLight", Vector3.new(math.min(frame.Size.X, 3), 0.3, 0.45), CFrame.lookAt(shadeCenter, shadeCenter + normal), BRASS, Enum.Material.Metal)
	shade.CanCollide = false
	shade.CastShadow = false
	local armCenter = wallFace + normal * 0.35 + Vector3.new(0, half + 0.5, 0)
	local arm = part(parent, "LightArm", Vector3.new(0.15, 0.15, 0.7), CFrame.lookAt(armCenter, armCenter + normal), BRASS, Enum.Material.Metal)
	arm.CanCollide = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 110
	light.Range = 9
	light.Brightness = 1.6
	light.Color = Color3.fromRGB(255, 214, 160)
	light.Shadows = false
	light.Parent = shade
end

SECTIONS.Museum = function(folder)
	local old = folder:FindFirstChild("Museum")
	if old then
		old:Destroy()
	end
	local museum = Instance.new("Folder")
	museum.Name = "Museum"

	local dressing = Instance.new("Folder")
	dressing.Name = "PaintingDressing"
	dressing.Parent = museum
	for _, frame in CollectionService:GetTagged(PAINTING_TAG) do
		if frame:IsA("BasePart") and frame:IsDescendantOf(folder) then
			dressPainting(dressing, frame)
		end
	end

	-- Great Hall gallery: x[-60,60] z[-170,-110]; doors S (x=0) and E/W (z=-140).
	-- Aisles left clear: N-S x[-7,7] and E-W z[-148,-132].
	local hall = Instance.new("Model")
	hall.Name = "GreatHallGallery"
	hall.Parent = museum
	box(hall, "Runner", -4, 0, -166, 4, 0.06, -111, VELVET, Enum.Material.Fabric)
	local runner = hall:FindFirstChild("Runner") :: BasePart
	runner.CanCollide = false
	runner.CanQuery = false
	plinth(hall, -30, -157, 1.6, "Statue_ParthenonScan", 11, 0)
	plinth(hall, 30, -157, 1.6, "Statue_Aphrodite", 9, math.pi)
	plinth(hall, -12, -114, 4, "Bust_Greek", 2.6, math.pi)
	plinth(hall, 12, -114, 4, "Bust_Marble", 2.6, math.pi)
	displayCase(hall, -30, -123, "Vase_Ancient", 2.2)
	displayCase(hall, 30, -123, "Vase_Chinese", 2.2)
	displayCase(hall, -46, -123, "Vase_Tall", 2.2)
	displayCase(hall, 46, -123, "Vase_Brass02", 2.2)
	bench(hall, -18, -152, true)
	bench(hall, 18, -152, true)
	ropeLine(hall, Vector3.new(-40, 0, -165.5), Vector3.new(-7, 0, -165.5), 6)
	ropeLine(hall, Vector3.new(7, 0, -165.5), Vector3.new(40, 0, -165.5), 6)

	-- Lobby corners (clear of the four doors and the benches).
	local lobby = Instance.new("Model")
	lobby.Name = "LobbyPieces"
	lobby.Parent = museum
	plinth(lobby, -35, -32, 3, "Vase_Tall", 3, 0)
	plinth(lobby, 35, -32, 3, "Vase_Chinese", 2.6, 0)
	plinth(lobby, -35, 32, 3, "Statue_Cat", 2.6, 0)
	plinth(lobby, 35, 32, 3, "Vase_Tall", 3, 0)

	-- Atrium: one big statue under the open ceiling, one case.
	local atrium = Instance.new("Model")
	atrium.Name = "AtriumPieces"
	atrium.Parent = museum
	plinth(atrium, -22, 150, 2, "Statue_RomanticWealth", 10, math.pi / 2)
	displayCase(atrium, 14, 140, "Vase_Brass03", 2.2)

	-- Offices: a case in the east one (the west office is the curator's study, section Exhibits).
	local offices = Instance.new("Model")
	offices.Name = "OfficePieces"
	offices.Parent = museum
	displayCase(offices, -150, -32, "Vase_Chinese", 2.2)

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
local CONTAINER_COLOR = Color3.fromRGB(128, 52, 36)
local CRATE_COLOR = Color3.fromRGB(110, 85, 60)
-- Warehouse crate clusters: { x, z, size, stacked size or 0 }. Clear of the west
-- door (z = 0), the ramp foot (x 130..150, z 30..50) and the north door (x = 170).
local WAREHOUSE_CLUSTERS = {
	{ 146, -30, 6, 4 }, { 152, -24, 4, 0 }, { 141, -22, 3, 0 },
	{ 212, -24, 6, 0 }, { 218, -16, 5, 0 }, { 210, -14, 3, 0 }, -- under the mezzanine
	{ 190, 22, 6, 4 }, { 196, 16, 4, 0 },
}

local function lobbyIsland(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "LobbyIsland"
	model:SetAttribute("Landmark", true)
	model.Parent = parent
	local radius, segments = 9, 8
	local chord = 2 * radius * math.sin(math.pi / segments)
	for k = 0, segments - 1 do
		local angle = (k + 0.5) * (2 * math.pi / segments)
		local x, z = math.cos(angle) * radius, math.sin(angle) * radius
		if math.abs(x) > radius * 0.5 then
			continue -- leave the east and west sides open (two segments each)
		end
		local cf = CFrame.new(x, 1.75, z) * CFrame.Angles(0, -angle + math.pi / 2, 0)
		part(model, "Desk", Vector3.new(chord + 0.3, 3.5, 1.4), cf, Color3.fromRGB(70, 45, 30), Enum.Material.Wood)
		part(model, "DeskTop", Vector3.new(chord + 0.5, 0.2, 1.8), cf + Vector3.new(0, 1.85, 0), MARBLE, Enum.Material.Marble)
	end
	box(model, "Column", -1.5, 0, -1.5, 1.5, H, 1.5, MARBLE, Enum.Material.Marble)
	box(model, "ColumnBand", -1.8, 12, -1.8, 1.8, 16, 1.8, BRASS, Enum.Material.Metal)
	for _, normal in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local center = Vector3.new(0, 14, 0) + normal * 1.85
		local face = part(model, "ClockFace", Vector3.new(0.2, 3.2, 3.2), CFrame.lookAt(center, center + normal) * CFrame.Angles(0, math.pi / 2, 0), Color3.fromRGB(235, 225, 195), Enum.Material.SmoothPlastic)
		face.Shape = Enum.PartType.Cylinder
		face.CanCollide = false
		-- Hands at ten to two (they never move: a stopped clock).
		for _, hand in { { 1.2, math.rad(-60) }, { 0.9, math.rad(60) } } do
			local up = CFrame.lookAt(center, center + normal) * CFrame.Angles(0, 0, hand[2])
			local handPart = part(model, "ClockHand", Vector3.new(0.15, hand[1], 0.1), up * CFrame.new(0, hand[1] / 2, -0.12), TRIM_COLOR, Enum.Material.Metal)
			handPart.CanCollide = false
		end
	end
	local fixture = part(model, "Downlight", Vector3.new(2, 0.4, 2), CFrame.new(0, H - 0.2, 0), BRASS, Enum.Material.Metal)
	fixture.CanCollide = false
	fixture.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 70
	light.Range = 26
	light.Brightness = 3
	light.Color = Color3.fromRGB(255, 214, 160)
	light.Shadows = true
	light.Parent = fixture
end

local function warehouseYard(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "WarehouseYard"
	model:SetAttribute("Landmark", true)
	model.Parent = parent
	-- Shipping container: 20 long, 8 wide, 8.5 tall, ribbed sides.
	local x0, x1, z0, z1, top = 158, 178, 4, 12, 8.5
	box(model, "Container", x0, 0, z0, x1, top, z1, CONTAINER_COLOR, Enum.Material.CorrodedMetal)
	for x = x0 + 1, x1 - 1, 2 do
		box(model, "Rib", x - 0.15, 0.3, z0 - 0.2, x + 0.15, top - 0.3, z0, CONTAINER_COLOR, Enum.Material.CorrodedMetal)
		box(model, "Rib", x - 0.15, 0.3, z1, x + 0.15, top - 0.3, z1 + 0.2, CONTAINER_COLOR, Enum.Material.CorrodedMetal)
	end
	box(model, "DoorBar", x1, 0.5, z0 + 2.5, x1 + 0.25, top - 0.5, z0 + 2.8, TRIM_COLOR, Enum.Material.Metal)
	box(model, "DoorBar", x1, 0.5, z1 - 2.8, x1 + 0.25, top - 0.5, z1 - 2.5, TRIM_COLOR, Enum.Material.Metal)
	-- Cold work lamp on a cable above it (reads differently from the warm room lamps).
	local cx, cz = (x0 + x1) / 2, (z0 + z1) / 2
	local lampY = 20 -- below the mezzanine-height gloom, close enough to pool on the container
	local cable = part(model, "Cable", Vector3.new(0.2, 46 - lampY, 0.2), CFrame.new(cx, (46 + lampY) / 2, cz), TRIM_COLOR, Enum.Material.Metal)
	cable.CanCollide = false
	local shade = part(model, "WorkLamp", Vector3.new(3, 1, 3), CFrame.new(cx, lampY, cz), Color3.fromRGB(40, 70, 60), Enum.Material.Metal)
	shade.CanCollide = false
	shade.CastShadow = false -- a light shines from its part's centre: a shadow-casting shade would block it
	local bulb = part(model, "Bulb", Vector3.new(1, 0.4, 1), CFrame.new(cx, lampY - 0.6, cz), Color3.fromRGB(210, 230, 255), Enum.Material.Neon)
	bulb.CanCollide = false
	bulb.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 75
	light.Range = 32
	light.Brightness = 6
	light.Color = Color3.fromRGB(200, 222, 255)
	light.Shadows = true
	light.Parent = bulb
	for _, c in WAREHOUSE_CLUSTERS do
		box(model, "Crate", c[1] - c[3] / 2, 0, c[2] - c[3] / 2, c[1] + c[3] / 2, c[3], c[2] + c[3] / 2, CRATE_COLOR, Enum.Material.WoodPlanks)
		if c[4] > 0 then
			local h = c[3]
			box(model, "Crate", c[1] - c[4] / 2, h, c[2] - c[4] / 2, c[1] + c[4] / 2, h + c[4], c[2] + c[4] / 2, CRATE_COLOR, Enum.Material.WoodPlanks)
		end
	end
end

SECTIONS.Landmarks = function(folder)
	local old = folder:FindFirstChild("Landmarks")
	if old then
		old:Destroy()
	end
	local landmarks = Instance.new("Folder")
	landmarks.Name = "Landmarks"
	lobbyIsland(landmarks)
	warehouseYard(landmarks)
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
local GREEN_SHADE = Color3.fromRGB(30, 90, 55)
local BRONZE_BASE = Color3.fromRGB(48, 44, 40)

-- A prop on a box plinth; `front` (unit, horizontal) adds a brass uplight on that side.
local function exhibitBase(parent: Instance, x: number, z: number, height: number, prop: string, propHeight: number, yaw: number, maxFootprint: number?, front: Vector3?, color: Color3?, material: Enum.Material?): Model
	local group = Instance.new("Model")
	group.Name = "Base_" .. prop
	group.Parent = parent
	local size = placeProp(group, prop, Vector3.new(x, height, z), propHeight, yaw, maxFootprint) or Vector3.new(2, 0, 2)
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

-- A clip lamp on a crate or pallet edge: a small warm pool, so the store reads in the dark.
local function clipLamp(parent: Instance, at: Vector3, target: Vector3)
	local lamp = part(parent, "ClipLamp", Vector3.new(0.45, 0.45, 0.6), CFrame.lookAt(at, target), BRASS, Enum.Material.Metal)
	lamp.CanCollide = false
	lamp.CastShadow = false -- the light shines from the part's centre; a shadow-casting shell would block it
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Front
	light.Angle = 70
	light.Range = 16
	light.Brightness = 2.5
	light.Color = Color3.fromRGB(255, 205, 150)
	light.Shadows = true
	light.Parent = lamp
end

-- A statue standing on a shipping pallet (the warehouse's waiting exhibits).
local function palletStatue(parent: Instance, x: number, z: number, prop: string, propHeight: number, yaw: number, maxFootprint: number)
	local group = Instance.new("Model")
	group.Name = "Pallet_" .. prop
	group.Parent = parent
	box(group, "Pallet", x - 3, 0, z - 3, x + 3, 0.6, z + 3, CRATE_COLOR, Enum.Material.WoodPlanks)
	local size = placeProp(group, prop, Vector3.new(x, 0.6, z), propHeight, yaw, maxFootprint) or Vector3.new(2, propHeight, 2)
	collider(group, x, z, math.min(size.X, 5) * 0.7, math.min(size.Z, 5) * 0.7, 0.6, 0.6 + size.Y * 0.9)
end

-- The same, knocked onto its side off its pallet.
local function toppledStatue(parent: Instance, x: number, z: number, prop: string, propHeight: number, yaw: number)
	local group = Instance.new("Model")
	group.Name = "Toppled_" .. prop
	group.Parent = parent
	box(group, "Pallet", x - 3, 0, z - 9, x + 3, 0.6, z - 3, CRATE_COLOR, Enum.Material.WoodPlanks)
	placeProp(group, prop, Vector3.new(x, 0, z), propHeight, yaw)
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
	-- West office x[-210,-171]. Desk clear of the crawlspace (z -15..-9) and both partition doors.
	local desk = Instance.new("Model")
	desk.Name = "CuratorDesk"
	desk:SetAttribute("Landmark", true)
	desk.Parent = model
	local x0, x1, z0, z1 = -197, -185, -0.5, 4.5
	box(desk, "Desk", x0, 0, z0, x1, 2.8, z1, Color3.fromRGB(70, 45, 30), Enum.Material.Wood)
	box(desk, "DeskTop", x0 - 0.3, 2.8, z0 - 0.3, x1 + 0.3, 3.1, z1 + 0.3, DARK_WOOD, Enum.Material.Wood)
	local blotter = part(desk, "Blotter", Vector3.new(4, 0.05, 2.4), CFrame.new(-191, 3.13, 2), GREEN_SHADE, Enum.Material.Leather)
	blotter.CanCollide = false
	placeProp(desk, "Frame_Standing", Vector3.new(-195.5, 3.1, 3.2), 1.4, math.pi / 2)
	placeProp(desk, "Relic_Bell", Vector3.new(-188.5, 3.1, 0.8), 0.9, 0)
	placeProp(desk, "Relic_Chalice", Vector3.new(-186.6, 3.1, 3.2), 1.2, 0)
	placeProp(desk, "Statue_WoodenElephant", Vector3.new(-191, 3.15, 2.2), 1.1, math.pi / 2, 1.6)
	-- Banker's lamp: brass stem, green glass shade, a small warm pool on the desk.
	local stem = part(desk, "LampStem", Vector3.new(0.2, 1.4, 0.2), CFrame.new(-193.5, 3.8, 0.6), BRASS, Enum.Material.Metal)
	stem.CanCollide = false
	local shade = part(desk, "LampShade", Vector3.new(1.6, 0.35, 0.7), CFrame.new(-193.5, 4.6, 0.9), GREEN_SHADE, Enum.Material.Glass)
	shade.CanCollide = false
	shade.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 100
	light.Range = 10
	light.Brightness = 3
	light.Color = Color3.fromRGB(255, 220, 160)
	light.Shadows = true
	light.Parent = shade
	local glow = Instance.new("PointLight")
	glow.Range = 7
	glow.Brightness = 0.6
	glow.Color = Color3.fromRGB(120, 255, 170)
	glow.Parent = shade
	-- Trophy heads on tall plinths by the west wall, between the paintings and the desks.
	exhibitBase(model, -207, -30, 4.5, "Head_Bull", 2.6, math.pi / 2, 3, Vector3.xAxis, DARK_WOOD, Enum.Material.Wood)
	exhibitBase(model, -207, 30, 4.5, "Head_Horse", 2.6, math.pi / 2, 3, Vector3.xAxis, DARK_WOOD, Enum.Material.Wood)
end

local function bronzeCourt(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "BronzeCourt"
	model:SetAttribute("Landmark", true)
	model.Parent = parent
	-- Between the N door lane and the ramp (rail at z 175.5); gaps of 8+ for the ball.
	exhibitBase(model, -10, 162, 2.8, "Statue_BronzeRay", 3.2, math.pi / 2, 5, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(model, 8, 163, 2.8, "Statue_BronzeWhale", 5, math.pi / 6, 7.5, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	exhibitBase(model, 28, 161, 2.8, "Statue_BronzeShark", 3.2, -math.pi / 8, 6, -Vector3.zAxis, BRONZE_BASE, Enum.Material.Slate)
	-- A vase on a round column under the mezzanine.
	local pedestal = Instance.new("Model")
	pedestal.Name = "ColumnVase"
	pedestal.Parent = model
	local colSize = placeProp(pedestal, "Column_Round", Vector3.new(40, 0, 124), 3.4, 0, 2.6) or Vector3.new(2.6, 3.4, 2.6)
	collider(pedestal, 40, 124, colSize.X * 0.8, colSize.Z * 0.8, 0, colSize.Y)
	placeProp(pedestal, "Vase_Ceramic", Vector3.new(40, colSize.Y, 124), 2.4, 0, 1.8)
end

local function deaccessionStore(parent: Instance)
	local model = Instance.new("Model")
	model.Name = "DeaccessionStore"
	model.Parent = parent
	-- South-west, clear of the west door lane, cabinet 6 and the ramp foot (x 140, z 36..50).
	palletStatue(model, 148, 24, "Statue_StagLow", 7, math.pi / 2, 5)
	-- A crate of framed paintings beside it, two frames leaning on its east face.
	box(model, "Crate", 154, 0, 22, 158, 4, 28, CRATE_COLOR, Enum.Material.WoodPlanks)
	local frames = Instance.new("Model")
	frames.Name = "LeaningFrames"
	frames.Parent = model
	for i, spec in { { "Frame_Hanging", 23.5, 3.6 }, { "Frame_Fancy", 26.5, 3.2 } } do
		placeProp(frames, spec[1], Vector3.new(158.6 + i * 0.25, 0, spec[2]), spec[3], 0, 3)
		local f = frames:FindFirstChild(spec[1])
		if f and f:IsA("Model") then
			local lo, hi = worldBounds(f)
			local foot = Vector3.new((lo.X + hi.X) / 2, lo.Y, (lo.Z + hi.Z) / 2)
			f:PivotTo(CFrame.new(foot) * CFrame.Angles(0, 0, math.rad(-12)) * CFrame.new(-foot) * f:GetPivot())
		end
	end
	-- Centre east, between the container and the mezzanine crates.
	palletStatue(model, 188, -8, "Statue_HorseLow", 7, -math.pi / 2, 6)
	toppledStatue(model, 197, -1, "Statue_FoxLow", 4.5, 0)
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
	{ Vector3.new(-100, 0, -133), -Vector3.zAxis }, { Vector3.new(-150, 0, -147), Vector3.zAxis }, -- loop west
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
	{ -40, 182, "S" }, { 40, 182, "S" }, { -44, 172, "W" }, -- Atrium
}
local CRAWL_SPOTS = {
	{ -22, -16, "E" }, { 22, 16, "W" }, -- Lobby
	{ -40, -138, "E" }, { 40, -138, "W" }, -- Great Hall
	{ 150, -22, "S" }, { 210, 30, "W" }, -- Warehouse
	{ -190, -12, "E" }, { -150, 2, "W" }, -- Offices
	{ 22, 150, "W" }, -- Atrium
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

local function hideAnchor(parent: Instance, id: string, kind: string, pose: CFrame, exit: CFrame, eye: CFrame)
	local anchor = part(parent, "HideAnchor", Vector3.new(2, 2, 1), pose, Color3.new(1, 0, 1))
	anchor.Transparency = 1
	anchor.CanCollide = false
	anchor.CanQuery = false
	anchor.CanTouch = false
	anchor.CastShadow = false
	anchor:SetAttribute("HideId", id)
	anchor:SetAttribute("HideType", kind)
	anchor:SetAttribute("Exit", exit)
	anchor:SetAttribute("Eye", eye)
	CollectionService:AddTag(anchor, HIDING_SPOT_TAG)
end

local function hideModel(parent: Instance, name: string): Model
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- doors + anchor arrive together
	model.Parent = parent
	return model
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

	local id = "Cabinet" .. index
	local model = hideModel(parent, id)
	local wood = Color3.fromRGB(72, 50, 36)
	local dark = Color3.fromRGB(40, 28, 22)
	local function panel(name: string, offset: CFrame, size: Vector3, color: Color3): Part
		return part(model, name, size, frame * offset, color, Enum.Material.Wood)
	end
	panel("Back", CFrame.new(0, 0, c.D / 2 - 0.2), Vector3.new(c.W, c.H, 0.4), dark)
	panel("SideL", CFrame.new(-c.W / 2 + 0.2, 0, 0), Vector3.new(0.4, c.H, c.D), wood)
	panel("SideR", CFrame.new(c.W / 2 - 0.2, 0, 0), Vector3.new(0.4, c.H, c.D), wood)
	panel("Top", CFrame.new(0, c.H / 2 - 0.3, 0), Vector3.new(c.W + 0.4, 0.6, c.D + 0.3), dark)
	panel("Bottom", CFrame.new(0, -c.H / 2 + 0.3, 0), Vector3.new(c.W, 0.6, c.D), dark)
	panel("Crown", CFrame.new(0, c.H / 2 + 0.25, -0.1), Vector3.new(c.W + 0.8, 0.5, c.D + 0.5), wood)
	-- Two door leaves (HidingController swings them on their outer edges). They
	-- don't collide (they move on clients only); an invisible seal keeps people out.
	for _, side in { -1, 1 } do
		local door = panel(if side < 0 then "DoorL" else "DoorR", CFrame.new(side * (c.W / 4 - 0.05), 0.05, -c.D / 2 + 0.15), Vector3.new(c.W / 2 - 0.35, c.H - 1.1, 0.2), wood)
		door.CanCollide = false
		local knob = part(model, "Knob", Vector3.new(0.25, 0.25, 0.25), door.CFrame * CFrame.new(-side * (c.W / 4 - 0.55), 0, -0.2), Color3.fromRGB(180, 150, 80), Enum.Material.Metal)
		knob.CanCollide = false
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = door
		weld.Part1 = knob
		weld.Parent = knob
		knob.Anchored = false
		knob.Massless = true
	end
	local seal = panel("Seal", CFrame.new(0, 0, -c.D / 2 + 0.15), Vector3.new(c.W - 0.8, c.H - 1.2, 0.2), wood)
	seal.Transparency = 1
	seal.CanQuery = false

	local pose = frame * CFrame.new(0, -c.H / 2 + 3.6, 0.2) -- root about 3 above the cabinet floor
	local eye = CFrame.lookAt((frame * CFrame.new(0, -c.H / 2 + 5.2, -c.D / 2 - 0.35)).Position, (frame * CFrame.new(0, -c.H / 2 + 4.6, -c.D / 2 - 10)).Position)
	local exitPos = base + out * (c.D / 2 + 2.5) + Vector3.new(0, 3, 0)
	hideAnchor(model, id, "Cabinet", pose, CFrame.lookAt(exitPos, exitPos + out), eye)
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

	local id = "Crawlspace" .. index
	local model = hideModel(parent, id)
	local wood = Color3.fromRGB(64, 44, 32)
	local cloth = Color3.fromRGB(96, 22, 28)
	local function piece(name: string, offset: CFrame, size: Vector3, color: Color3, material: Enum.Material): Part
		return part(model, name, size, frame * offset, color, material)
	end
	piece("Top", CFrame.new(0, d.Top - 0.2, 0), Vector3.new(d.L, 0.4, d.D), wood, Enum.Material.Wood)
	piece("Cloth", CFrame.new(0, d.Top + 0.03, 0), Vector3.new(d.L + 0.3, 0.08, d.D + 0.3), cloth, Enum.Material.Fabric)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			piece("Leg", CFrame.new(sx * (d.L / 2 - 0.4), (d.Top - 0.4) / 2, sz * (d.D / 2 - 0.4)), Vector3.new(0.5, d.Top - 0.4, 0.5), wood, Enum.Material.Wood)
		end
	end
	-- Cloth hangs on the back and both ends; a short valance at the front.
	local drop = d.Top - 0.7
	piece("SkirtBack", CFrame.new(0, 0.7 + drop / 2, d.D / 2 + 0.12), Vector3.new(d.L + 0.3, drop, 0.08), cloth, Enum.Material.Fabric)
	for _, sx in { -1, 1 } do
		piece("SkirtEnd", CFrame.new(sx * (d.L / 2 + 0.12), 0.7 + drop / 2, 0), Vector3.new(0.08, drop, d.D + 0.3), cloth, Enum.Material.Fabric)
	end
	local valance = piece("Valance", CFrame.new(0, d.Top - 0.45, -d.D / 2 - 0.12), Vector3.new(d.L + 0.3, 0.7, 0.08), cloth, Enum.Material.Fabric)
	valance.CanCollide = false

	-- Lying face down, head toward the open side.
	local posePos = center + Vector3.new(0, 1.05, 0) - out * 0.4
	local right = out:Cross(Vector3.yAxis)
	local pose = CFrame.fromMatrix(posePos, right, out)
	local eyePos = center + out * (d.D / 2 - 0.3) + Vector3.new(0, 1.3, 0)
	local eye = CFrame.lookAt(eyePos, eyePos + out * 10 - Vector3.new(0, 0.6, 0))
	local exitPos = center + out * (d.D / 2 + 2.5) + Vector3.new(0, 3, 0)
	hideAnchor(model, id, "Crawlspace", pose, CFrame.lookAt(exitPos, exitPos + out), eye)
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

-- { name, x, z, inward (direction into the room), dockId, phase (0-1) }
local CAMERA_SPOTS = {
	{ "GreatHallCamNW", -35, -170, Vector3.zAxis, "GreatHall", 0 },
	{ "GreatHallCamSE", 35, -110, -Vector3.zAxis, "GreatHall", 0.5 },
}
-- { dockId, x, y, z, inward }
local DRONE_DOCKS = {
	{ "GreatHall", 0, 18, -170, Vector3.zAxis },
}
-- The room a dock's drones are kept inside (interior bounds): { dockId, x0, x1, y0, y1, z0, z1 }
local DRONE_ARENAS = {
	{ "GreatHall", -60, 60, 0, 22, -170, -110 },
}

local function securityCamera(parent: Instance, spec: { any })
	local name, x, z, inward, dockId, phase = spec[1], spec[2], spec[3], spec[4], spec[5], spec[6]
	local wall = Vector3.new(x, CAMERA_HEIGHT, z)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	local dark = Color3.fromRGB(35, 36, 40)
	local light = Color3.fromRGB(200, 200, 195)
	local face = CFrame.lookAt(wall, wall + inward)
	part(model, "Mount", Vector3.new(1.6, 1.6, 0.4), face * CFrame.new(0, 0, -0.2), dark, Enum.Material.Metal)
	part(model, "Arm", Vector3.new(0.35, 0.35, 1.2), face * CFrame.new(0, 0, -0.9), dark, Enum.Material.Metal)
	local pivot = face * CFrame.new(0, -0.4, -1.8)
	local head = part(model, "Head", Vector3.new(1.2, 1.1, 2.2), pivot, light, Enum.Material.SmoothPlastic)
	local lens = part(model, "Lens", Vector3.new(0.7, 0.7, 0.3), pivot * CFrame.new(0, 0, -1.2), Color3.fromRGB(20, 20, 30), Enum.Material.Glass)
	for _, p in { model:FindFirstChild("Mount"), model:FindFirstChild("Arm"), head, lens } do
		local bp = p :: BasePart
		bp.CanCollide = false
		bp.CanTouch = false
		bp.CastShadow = false
	end
	model.PrimaryPart = model:FindFirstChild("Mount") :: BasePart
	model:SetAttribute("Pivot", pivot)
	model:SetAttribute("DockId", dockId)
	model:SetAttribute("Phase", phase)
	CollectionService:AddTag(model, SECURITY_CAMERA_TAG)
	model.Parent = parent
end

SECTIONS.Cameras = function(folder)
	local old = folder:FindFirstChild("SecurityCameras")
	if old then
		old:Destroy()
	end
	local cameras = Instance.new("Folder")
	cameras.Name = "SecurityCameras"
	for _, spec in CAMERA_SPOTS do
		securityCamera(cameras, spec)
	end
	for _, spec in DRONE_DOCKS do
		local id, x, y, z, inward = spec[1], spec[2], spec[3], spec[4], spec[5]
		local at = Vector3.new(x, y, z)
		local dock = part(cameras, "DroneDock_" .. id, Vector3.new(6, 1.6, 0.5), CFrame.lookAt(at + inward * 0.25, at + inward * 2), Color3.fromRGB(30, 32, 36), Enum.Material.DiamondPlate)
		dock.CanCollide = false
		dock.CanTouch = false
		dock:SetAttribute("DockId", id)
		CollectionService:AddTag(dock, DRONE_DOCK_TAG)
		local slot = part(dock, "Slot", Vector3.new(5, 0.4, 0.1), dock.CFrame * CFrame.new(0, 0, -0.3), Color3.fromRGB(255, 60, 40), Enum.Material.Neon)
		slot.CanCollide = false
		slot.CanQuery = false
		slot.CanTouch = false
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
-- Rooms lit mainly by chandeliers: every ceiling lamp there flickers (never just
-- Buzz) and is dimmed, so the chandelier's swinging shadows read clearly.
local CHANDELIER_ROOMS = { { -60, 60, -170, -110 }, { -50, 50, 110, 190 } } -- Great Hall, Atrium (x0, x1, z0, z1)
local CHANDELIER_ROOM_LAMP_SCALE = 0.45

local function chandelier(parent: Instance, name: string, ceiling: Vector3, chain: number, radius: number, arms: number, coreBrightness: number, coreRange: number)
	local model = Instance.new("Model")
	model.Name = name
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- mount and body stream together
	local function piece(pieceName: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): Part
		local p = part(model, pieceName, size, cframe, color, material)
		p.CanCollide = false
		p.CanQuery = false
		p.CanTouch = false
		if shape then
			p.Shape = shape
		end
		return p
	end
	piece("Mount", Vector3.new(2, 0.4, 2), CFrame.new(ceiling - Vector3.new(0, 0.2, 0)), BRASS, Enum.Material.Metal)
	local top = ceiling.Y - 0.4
	local hubY = top - chain
	piece("Chain", Vector3.new(chain, 0.18, 0.18), CFrame.new(ceiling.X, top - chain / 2, ceiling.Z) * CFrame.Angles(0, 0, math.pi / 2), TRIM_COLOR, Enum.Material.Metal, Enum.PartType.Cylinder)
	piece("Hub", Vector3.new(1.3, 1.3, 1.3), CFrame.new(ceiling.X, hubY, ceiling.Z), BRASS, Enum.Material.Metal, Enum.PartType.Ball)
	piece("Finial", Vector3.new(0.5, 1.4, 0.5), CFrame.new(ceiling.X, hubY - 1.2, ceiling.Z), BRASS, Enum.Material.Metal)
	local drop = piece("Crystal", Vector3.new(0.6, 0.6, 0.6), CFrame.new(ceiling.X, hubY - 2.1, ceiling.Z), Color3.fromRGB(220, 235, 255), Enum.Material.Glass, Enum.PartType.Ball)
	drop.Transparency = 0.3
	-- The core light sits just above these; letting them cast would drop one big
	-- blob under the chandelier. The arms and candles still throw swinging spokes.
	for _, solid in { "Hub", "Finial", "Crystal" } do
		(model:FindFirstChild(solid) :: BasePart).CastShadow = false
	end
	for i = 1, arms do
		local angle = (i - 1) / arms * math.pi * 2
		local out = Vector3.new(math.cos(angle), 0, math.sin(angle))
		local armMid = Vector3.new(ceiling.X, hubY, ceiling.Z) + out * (radius / 2)
		piece("Arm", Vector3.new(0.2, 0.2, radius), CFrame.lookAt(armMid, armMid + out), BRASS, Enum.Material.Metal)
		local tip = Vector3.new(ceiling.X, hubY, ceiling.Z) + out * radius
		piece("Cup", Vector3.new(0.3, 0.7, 0.7), CFrame.new(tip + Vector3.new(0, 0.15, 0)) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal, Enum.PartType.Cylinder)
		piece("Candle", Vector3.new(0.9, 0.3, 0.3), CFrame.new(tip + Vector3.new(0, 0.75, 0)) * CFrame.Angles(0, 0, math.pi / 2), Color3.fromRGB(240, 232, 210), Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
		local flame = piece("Flame", Vector3.new(0.22, 0.34, 0.22), CFrame.new(tip + Vector3.new(0, 1.35, 0)), Color3.fromRGB(255, 180, 90), Enum.Material.Neon, Enum.PartType.Ball)
		flame.CastShadow = false
		-- Candle glow only; the core light below casts the shadows.
		local glow = Instance.new("PointLight")
		glow.Range = 9
		glow.Brightness = 0.7
		glow.Color = Color3.fromRGB(255, 190, 120)
		glow.Shadows = false
		glow.Parent = flame
	end
	-- One strong shadow-casting light at the candle ring's height, in an
	-- invisible part, so the room's shadows swing with the chandelier.
	local core = piece("LightCore", Vector3.new(0.2, 0.2, 0.2), CFrame.new(ceiling.X, hubY + 1.2, ceiling.Z), BRASS, Enum.Material.SmoothPlastic)
	core.Transparency = 1
	core.CastShadow = false
	local light = Instance.new("PointLight")
	light.Range = coreRange
	light.Brightness = coreBrightness
	light.Color = Color3.fromRGB(255, 196, 130)
	light.Shadows = true
	light.Parent = core
	model:SetAttribute("FlickerSeed", math.floor(math.abs(ceiling.X * 13 + ceiling.Z * 7)) % 997 + 11)
	CollectionService:AddTag(model, CHANDELIER_TAG)
	model.Parent = parent
end

SECTIONS.Lighting = function(folder)
	local old = folder:FindFirstChild("Chandeliers")
	if old then
		old:Destroy()
	end
	-- Flicker: a seeded pick of ceiling lamps, so rebuilds choose the same ones.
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
	local tagged = 0
	for i, lamp in lamps do
		CollectionService:RemoveTag(lamp, FLICKER_TAG)
		local light = lamp:FindFirstChildWhichIsA("PointLight") :: PointLight
		-- Remember the built brightness once, so re-running this never compounds the dimming.
		local built = lamp:GetAttribute("BuiltBrightness")
		if typeof(built) ~= "number" then
			built = light.Brightness
			lamp:SetAttribute("BuiltBrightness", built)
		end
		local inChandelierRoom = false
		for _, r in CHANDELIER_ROOMS do
			local p = lamp.Position
			if p.X > r[1] and p.X < r[2] and p.Z > r[3] and p.Z < r[4] then
				inChandelierRoom = true
			end
		end
		light.Brightness = (built :: number) * (if inChandelierRoom then CHANDELIER_ROOM_LAMP_SCALE else 1)
		local roll = rng:NextNumber()
		if inChandelierRoom or roll < FLICKER_SHARE then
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
			tagged += 1
		end
	end

	local chandeliers = Instance.new("Folder")
	chandeliers.Name = "Chandeliers"
	-- Great Hall: ceiling y = 22, between the ceiling lamps, over the walkway.
	-- (name, ceiling point, chain length, arm radius, arms, core brightness, core range)
	chandelier(chandeliers, "HallChandelierWest", Vector3.new(-30, H, -140), 8, 2.6, 6, 3, 40)
	chandelier(chandeliers, "HallChandelierEast", Vector3.new(30, H, -140), 8, 2.6, 6, 3, 40)
	-- Atrium: tall room (46), one big chandelier on a long chain.
	chandelier(chandeliers, "AtriumChandelier", Vector3.new(-6, 46, 146), 18, 4, 8, 4, 55)
	chandeliers.Parent = folder
	print(string.format("Lighting: %d of %d lamps flicker", tagged, #lamps))
end

---------------------------------------------------------------------------
-- Elevator: where every round starts (GameFlowService / ElevatorController).
-- A cab off the south corridor's east wall (doors at z 62), 22 x 20 inside
-- and 12 tall, with a window in its back wall onto a small dark fake shaft
-- whose light bars (Tags.ShaftLight) the client scrolls past during the ride.
-- The cab never moves. Its two door panels are ordinary Tags.Door panels
-- (DoorId "Elevator", Locked: no buttons), opened by GameFlowService.
---------------------------------------------------------------------------
local ELEVATOR_TAG: string = (Tags :: any).Elevator or "Elevator"
local ELEVATOR_DISPLAY_TAG: string = (Tags :: any).ElevatorDisplay or "ElevatorDisplay"
local ELEVATOR_LIGHT_TAG: string = (Tags :: any).ElevatorLight or "ElevatorLight"
local SHAFT_LIGHT_TAG: string = (Tags :: any).ShaftLight or "ShaftLight"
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
local CAB_WALL = Color3.fromRGB(112, 108, 100)
local CAB_FLOOR = Color3.fromRGB(64, 62, 60)
local SHAFT_DARK = Color3.fromRGB(26, 26, 28)

local function invisible(p: BasePart)
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
end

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
	local c = e.Cab
	local model = Instance.new("Model")
	model.Name = "Elevator"
	model.Parent = folder -- in the level now, so the cut below can tell it apart
	cutElevatorOpening(folder, model)

	local top = 24 -- outer box height (the shaft's top)
	local x0, x1, z0, z1 = c.x0, e.ShaftX1, c.z0, c.z1
	-- Outer walls: north and south run the whole length, east closes the shaft.
	box(model, "Wall", 9, 0, z0 - T, x1 + T, top, z0, CAB_WALL)
	box(model, "Wall", 9, 0, z1, x1 + T, top, z1 + T, CAB_WALL)
	box(model, "Wall", x1, 0, z0, x1 + T, top, z1, SHAFT_DARK, Enum.Material.Metal)
	box(model, "Roof", 9, top, z0 - T, x1 + T, top + T, z1 + T, TRIM_COLOR)
	-- The cab's back wall (x 31..33) with the window onto the shaft.
	local w = e.Window
	local bx0, bx1 = c.x1, c.x1 + T
	box(model, "BackWall", bx0, 0, z0, bx1, top, w.z0, CAB_WALL)
	box(model, "BackWall", bx0, 0, w.z1, bx1, top, z1, CAB_WALL)
	box(model, "BackWall", bx0, 0, w.z0, bx1, w.y0, w.z1, CAB_WALL)
	box(model, "BackWall", bx0, w.y1, w.z0, bx1, top, w.z1, CAB_WALL)
	local glass = part(model, "Window", Vector3.new(0.2, w.y1 - w.y0, w.z1 - w.z0), CFrame.new(bx0 + 0.4, (w.y0 + w.y1) / 2, (w.z0 + w.z1) / 2), Color3.fromRGB(150, 180, 190), Enum.Material.Glass)
	glass.Transparency = 0.55
	box(model, "WindowFrame", bx0 - 0.15, w.y0 - 0.3, w.z0 - 0.3, bx0 + 0.05, w.y0, w.z1 + 0.3, TRIM_COLOR, Enum.Material.Metal)
	box(model, "WindowFrame", bx0 - 0.15, w.y1, w.z0 - 0.3, bx0 + 0.05, w.y1 + 0.3, w.z1 + 0.3, TRIM_COLOR, Enum.Material.Metal)
	-- Cab floor, ceiling and the ceiling light.
	box(model, "CabFloor", x0, 0, z0, c.x1, 0.1, z1, CAB_FLOOR, Enum.Material.DiamondPlate)
	box(model, "CabCeiling", 7, c.height, z0, c.x1, c.height + 1, z1, TRIM_COLOR, Enum.Material.Metal)
	local cx, cz = (x0 + c.x1) / 2, (z0 + z1) / 2
	local lamp = part(model, "CabLight", Vector3.new(5, 0.2, 5), CFrame.new(cx, c.height - 0.1, cz), Color3.fromRGB(178, 164, 140), Enum.Material.Neon)
	lamp.CanCollide = false
	lamp.CastShadow = false
	local light = Instance.new("PointLight")
	light.Range = 26
	light.Brightness = 1.3
	light.Color = Color3.fromRGB(255, 226, 190)
	light.Shadows = true
	light.Parent = lamp
	CollectionService:AddTag(lamp, ELEVATOR_LIGHT_TAG)
	-- Handrails (no collision, so they never snag anyone).
	local rail = Color3.fromRGB(176, 140, 72)
	for _, spec in {
		{ Vector3.new(c.x1 - x0 - 4, 0.3, 0.3), Vector3.new(cx, 3.4, z0 + 0.5) },
		{ Vector3.new(c.x1 - x0 - 4, 0.3, 0.3), Vector3.new(cx, 3.4, z1 - 0.5) },
		{ Vector3.new(0.3, 0.3, z1 - z0 - 4), Vector3.new(c.x1 - 0.5, 3.4, cz) },
	} do
		local bar = part(model, "Handrail", spec[1], CFrame.new(spec[2]), rail, Enum.Material.Metal)
		bar.CanCollide = false
	end
	-- Floor display above the doors (the client draws on its Right face, into the cab).
	local display = part(model, "FloorDisplay", Vector3.new(0.3, 1.4, 4), CFrame.new(9.15, e.DoorHeight + 0.9, e.DoorZ), Color3.fromRGB(12, 12, 14), Enum.Material.SmoothPlastic)
	display.CanCollide = false
	display:SetAttribute("Face", "Right")
	CollectionService:AddTag(display, ELEVATOR_DISPLAY_TAG)

	-- Door panels: two halves sliding apart into the wall.
	local half = e.DoorWidth / 2
	for i, sign in { -1, 1 } do
		local center = Vector3.new(8, e.DoorHeight / 2, e.DoorZ + sign * half / 2)
		local panel = part(model, "ElevatorDoor" .. i, Vector3.new(half - 0.05, e.DoorHeight - 0.05, 1), CFrame.fromMatrix(center, Vector3.zAxis, Vector3.yAxis, -Vector3.xAxis), Color3.fromRGB(150, 152, 156), Enum.Material.Metal)
		panel:SetAttribute("DoorId", "Elevator")
		panel:SetAttribute("Style", "Slide")
		panel:SetAttribute("SlideSign", sign)
		panel:SetAttribute("Locked", true)
		panel:SetAttribute("DoorOpenTimeOverride", true)
		panel:SetAttribute("DoorOpenTime", e.DoorOpenTime)
		CollectionService:AddTag(panel, DOOR_TAG)
	end

	-- The fake shaft: dark, with light bars and a floor beam the client scrolls down.
	local span = top
	local shaftX = (bx1 + x1) / 2
	for i, y in { 2, 9.3, 16.6 } do
		local bar = part(model, "ShaftLight" .. i, Vector3.new(0.4, 0.35, z1 - z0 - 2), CFrame.new(x1 - 0.6, y, cz), Color3.fromRGB(235, 240, 255), Enum.Material.Neon)
		invisible(bar)
		bar.Transparency = 0
		bar:SetAttribute("Span", span)
		bar:SetAttribute("Bottom", 0)
		CollectionService:AddTag(bar, SHAFT_LIGHT_TAG)
	end
	local beam = part(model, "ShaftBeam", Vector3.new(x1 - bx1 - 0.4, 1.4, z1 - z0 - 0.4), CFrame.new(shaftX, 13, cz), SHAFT_DARK, Enum.Material.Metal)
	invisible(beam)
	beam.Transparency = 0
	beam:SetAttribute("Span", span)
	beam:SetAttribute("Bottom", 0)
	CollectionService:AddTag(beam, SHAFT_LIGHT_TAG)
	for _, z in { z0 + 2, z1 - 2 } do
		box(model, "ShaftRail", x1 - 1.2, 0, z - 0.4, x1, top, z + 0.4, Color3.fromRGB(60, 60, 64), Enum.Material.Metal)
	end

	-- The cab's zone (GameFlowService) and its own ambience.
	local inside = CFrame.new(cx, c.height / 2, cz)
	local insideSize = Vector3.new(c.x1 - x0 - 1, c.height, z1 - z0 - 1)
	local zone = part(model, "ElevatorZone", insideSize, inside, Color3.fromRGB(255, 200, 60))
	invisible(zone)
	CollectionService:AddTag(zone, ELEVATOR_TAG)
	local ambience = part(model, "AmbienceZone_Elevator", insideSize, inside, Color3.fromRGB(120, 200, 255))
	invisible(ambience)
	ambience:SetAttribute("Room", "Elevator")
	ambience:SetAttribute("Bed", "Ambience.Corridor")
	ambience:SetAttribute("Reverb", "Room")
	CollectionService:AddTag(ambience, (Tags :: any).AmbienceZone or "AmbienceZone")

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
	spawnPart.CFrame = CFrame.new(ELEVATOR.SpawnAt + Vector3.new(0, spawnPart.Size.Y / 2, 0))
	spawnPart.Transparency = 1 -- the round starts in the elevator; no pad on its floor
	spawnPart.CanCollide = false
	spawnPart.Neutral = true
	for _, child in spawnPart:GetChildren() do
		if child:IsA("Decal") then
			child:Destroy()
		end
	end
	spawnPart.Parent = folder
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
			ball.CFrame = CFrame.new(0, 4, -140) -- Great Hall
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
	for _, name in { "Paintings", "Museum", "Chandeliers" } do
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
local MAIN_ROOMS = { "Lobby", "GreatHall", "Warehouse", "Offices", "Atrium" }
-- Raised places a player can stand (mezzanines, bridge) that the ball must reach too.
local RAISED_SPOTS: { { any } } = {
	{ "Warehouse mezzanine", Vector3.new(215, UPPER + 3, 0) },
	{ "Atrium mezzanine", Vector3.new(40, UPPER + 3, 150) },
	{ "Bridge (north-south)", Vector3.new(215, UPPER + 3, 95) },
	{ "Bridge (east-west)", Vector3.new(130, UPPER + 3, 133) },
}
local AUDIT_SKIP = {
	Wall = true, Sill = true, Lintel = true, Ceiling = true, Floor = true, Lamp = true, DoorwayMarker = true,
	Mezzanine = true, MezzanineRail = true, Ramp = true, RampRail = true, Runner = true, Ground = true,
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
			local cf, size = model:GetBoundingBox()
			table.insert(rooms, {
				Name = model.Name,
				Model = model,
				Min = cf.Position - size / 2,
				Max = cf.Position + size / 2,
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
		elseif inst:IsA("Model") then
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
					for _, child in piece:GetChildren() do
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
				local top = position.Y + size.Y / 2 - space.Min.Y
				if top >= 5 then
					full += 1
				elseif top >= 2.5 then
					half += 1
				end
			end
		end
		local landmarks = {}
		for _, chandelierModel in CollectionService:GetTagged(CHANDELIER_TAG) do
			if chandelierModel:IsA("Model") and inside(space, chandelierModel:GetPivot().Position, 0) then
				table.insert(landmarks, "chandelier")
			end
		end
		for _, d in folder:GetDescendants() do
			if d:IsA("Model") and d:GetAttribute("Landmark") == true and inside(space, d:GetPivot().Position, 0) then
				table.insert(landmarks, d.Name)
			end
		end
		local museum = folder:FindFirstChild("Museum")
		if museum then
			for _, d in museum:GetDescendants() do
				if d:IsA("Model") and (string.find(d.Name, "^Statue") or string.find(d.Name, "^Bust")) and inside(space, d:GetPivot().Position, 0) then
					table.insert(landmarks, d.Name)
				end
			end
		end
		local lamps, flicker = 0, 0
		for _, d in space.Model:GetDescendants() do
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
}
local AMBIENCE_CORRIDOR = { "Ambience.Corridor", "Corridor" }

SECTIONS.Audio = function(folder)
	local old = folder:FindFirstChild("Ambience")
	if old then
		old:Destroy()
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
	print(string.format("Audio: %d ambience zones", #zones:GetChildren()))
end

function LevelBuilder.Build(section: string): string
	if section == "Check" then
		return check(level())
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
	local build = SECTIONS[section]
	assert(build, "unknown section " .. section)
	local folder = level()
	local before = #folder:GetDescendants()
	build(folder)
	return string.format("%s: +%d instances", section, #folder:GetDescendants() - before)
end

return LevelBuilder
