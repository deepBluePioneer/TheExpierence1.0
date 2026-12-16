--!strict
--[[
	LevelBuilder (dev tool, never required by the game)

	Builds the chase level into Workspace.Level from Studio's command bar or
	the MCP, one section per call:

		local B = require(game.ServerStorage.Source.Dev.LevelBuilder)
		B.Build("Prepare") -- moves an old Workspace.Level to ServerStorage as a backup
		B.Build("Core") ; B.Build("Hall") ; B.Build("Warehouse") ; B.Build("Offices")
		B.Build("Loops") ; B.Build("Atrium") ; B.Build("Bridge") ; B.Build("Doors") ; B.Build("Finish")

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
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

-- Studio's command context caches modules, so an older Tags may lack Doorway.
local DOORWAY_TAG: string = (Tags :: any).Doorway or "Doorway"
local DOOR_TAG: string = (Tags :: any).Door or "Door"
local DOOR_BUTTON_TAG: string = (Tags :: any).DoorButton or "DoorButton"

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
	room(core, { name = "SouthCorridor", x0 = -7, x1 = 7, z0 = 42, z1 = 108, color = hallway, open = { "N", "S" } })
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
	spawnPart.CFrame = CFrame.new(0, spawnPart.Size.Y / 2, 24)
	spawnPart.Parent = folder
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and ball:IsDescendantOf(Workspace) then
			ball.CFrame = CFrame.new(0, 4, -140) -- Great Hall
			ball.AssemblyLinearVelocity = Vector3.zero
		end
	end
end

function LevelBuilder.Build(section: string): string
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
