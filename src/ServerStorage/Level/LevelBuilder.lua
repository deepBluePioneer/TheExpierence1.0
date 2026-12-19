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
		B.Build("Shell") ; B.Build("Elevator") ; B.Build("Rooms") ; B.Build("Doors") ; B.Build("Paintings") ; B.Build("HidingSpots") ; B.Build("Cameras") ; B.Build("Windows") ; B.Build("Grounds") ; B.Build("Portals") ; B.Build("Plaques") ; B.Build("Art") ; B.Build("Materials") ; B.Build("Lighting") ; B.Build("Audio") ; B.Build("Dock") ; B.Build("Organize") ; B.Build("Finish")
		B.Build("Check") -- read-only: the grid audit, paintings off their wall or in a doorway, lights on door frames
		B.Build("PropCheck") -- read-only: plaques facing walls or in doorways, props clipping/floating/facing walls, exhibits without plaques
		B.Build("AuditPrep") then, in a separate call, B.Build("Audit") -- read-only level design metrics (/level-iterate)

	Standards (so the crawler's senses read every space the same way):
	  walls 2 thick, storeys 22 clear, upper floor top at y = 24
	  corridors 14 wide (brain: CorridorWidth 16)
	  room doors 10 wide x 14 tall (brain: DoorwayWidth 12), corridor
	  openings 14 wide; every opening has a Doorway-tagged marker
	  floors change by ramps (24 up over 60), never steps
	  nothing in corridors; props stand against walls

	Layout: MuseumPlan.lua (docs/MuseumPlan.svg), on a 2-stud grid: every room
	box, wall and doorway edge on a multiple of 2 (Grid.lua). Cells.lua turns the
	plan into a cell map (validated: no overlap, every doorway opens onto a
	room), Shell.lua into walls, lintels and ceilings. Each room's contents are
	its module, Level/Rooms/<Room>.lua, in the room's own studs.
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

-- The grid modules (Grid, Cells, Kit, Shell), fresh copies: Studio caches
-- required modules, so an edit would not show until it restarted.
local function gridModules(): { Cells: any, Shell: any, Kit: any, Grid: any }
	local source = (ServerStorage:FindFirstChild("Source") :: any).Level
	local copy = Instance.new("Folder")
	for _, name in { "Grid", "Cells", "Kit", "Shell" } do
		source[name]:Clone().Parent = copy
	end
	return { Grid = require(copy.Grid), Cells = require(copy.Cells), Kit = require(copy.Kit), Shell = require(copy.Shell) } :: any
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

-- LevelFeatures switches, read fresh each build. LevelBuilder.Features (a
-- table) overrides them for a check in Studio, e.g. { HidingSpots = true }.
local featureOverrides: { [string]: boolean }? = nil
local function feature(name: string): boolean
	if featureOverrides and featureOverrides[name] ~= nil then
		return featureOverrides[name] == true
	end
	return (require((ServerStorage:FindFirstChild("Source") :: any).Level.LevelFeatures:Clone()) :: any)[name] == true
end

-- The room modules (Level/Rooms) and their rooms in the grid shell; set with the
-- Rooms pass below. Every pass that places a room's things reads them here.
type RoomEntry = { name: string, def: any, model: Model, spec: any, lo: Vector3, hi: Vector3 }
local roomDefs: (folder: Instance) -> { RoomEntry }
local wallFaceAt: (r: RoomEntry, side: string, along: number, y: number) -> (Vector3, Vector3)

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

-- Doors come from the room modules: one in a plan doorway ({ side, at? } finds
-- it) or in a wall of the room's own ({ x, z, along, width }). Buttons go on both
-- faces of the wall beside the door, on the side away from where the panel
-- slides (or `buttonSide`); where there is no wall beside it (a corridor as wide
-- as the door), on the corridor's side wall just past the opening.
SECTIONS.Doors = function(folder)
	local old = folder:FindFirstChild("Doors")
	if old then
		old:Destroy()
	end
	local doors = Instance.new("Folder")
	doors.Name = "Doors"
	doors.Parent = folder
	local BUTTON_Y = 4.5
	local rays = RaycastParams.new()
	rays.FilterType = Enum.RaycastFilterType.Include
	rays.FilterDescendantsInstances = { folder:FindFirstChild("Plan") or folder }
	local function wallBehind(face: Vector3, out: Vector3): boolean
		return Workspace:Raycast(face + out * 0.5, -out * 1, rays) ~= nil
	end
	local made, report = 0, {}
	for _, r in roomDefs(folder) do
		for _, d in r.def.doors or {} do
			local center: Vector3, along: Vector3, width: number
			if d.side then
				local best, bestGap = nil, math.huge
				for _, door in (r.spec and r.spec.doors) or {} do
					if door.side == d.side then
						local gap = if d.at then math.abs(door.at - ((if d.side == "N" or d.side == "S" then r.lo.X else r.lo.Z) + d.at)) else 0
						if gap < bestGap then
							best, bestGap = door, gap
						end
					end
				end
				if not best then
					table.insert(report, string.format("%s: no %s doorway in %s", d.id, d.side, r.name))
					continue
				end
				width = best.width or WIDE
				if d.side == "N" then
					center, along = Vector3.new(best.at, r.lo.Y, r.lo.Z - T / 2), Vector3.xAxis
				elseif d.side == "S" then
					center, along = Vector3.new(best.at, r.lo.Y, r.hi.Z + T / 2), Vector3.xAxis
				elseif d.side == "W" then
					center, along = Vector3.new(r.lo.X - T / 2, r.lo.Y, best.at), Vector3.zAxis
				else
					center, along = Vector3.new(r.hi.X + T / 2, r.lo.Y, best.at), Vector3.zAxis
				end
			else
				center = r.lo + Vector3.new(d.x, 0, d.z)
				along = if d.along == "X" then Vector3.xAxis else Vector3.zAxis
				width = d.width or DOOR
			end
			local normal = along:Cross(Vector3.yAxis)
			local s = d.buttonSide or -(d.slideSign or 1)
			local buttons = {}
			for _, n in { normal, -normal } do
				local face = center + n * (T / 2 + 0.05) + along * s * (width / 2 + 2) + Vector3.new(0, BUTTON_Y, 0)
				if wallBehind(face, n) then
					table.insert(buttons, { position = face, facing = n })
				else
					local side = center + n * (T / 2 + 2) + along * s * (width / 2 - 0.05) + Vector3.new(0, BUTTON_Y, 0)
					if wallBehind(side, -along * s) then
						table.insert(buttons, { position = side, facing = -along * s })
					else
						table.insert(report, string.format("%s: no wall for a button on one side", d.id))
					end
				end
			end
			installDoor(doors, {
				id = d.id,
				label = d.label,
				center = center,
				along = along,
				style = d.style,
				slideSign = d.slideSign,
				buttons = buttons,
			})
			made += 1
		end
	end
	print(string.format("Doors: %d from the room modules%s", made, if #report > 0 then "\n  " .. table.concat(report, "\n  ") else ""))
end

-- Painting spots: a point on a wall's room-facing surface and the direction out of the wall.
local PAINTING_Y = 8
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

	-- Every room module's paintings ({ side, at }), in room order.
	local spots: { { Vector3 } } = {}
	for _, r in roomDefs(folder) do
		for _, p in r.def.paintings or {} do
			local face, normal = wallFaceAt(r, p[1], p[2], PAINTING_Y)
			table.insert(spots, { face, normal })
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

	local oldPaintings = folder:FindFirstChild("Paintings")
	if oldPaintings then
		oldPaintings:Destroy()
	end
	local paintings = Instance.new("Folder")
	paintings.Name = "Paintings"
	paintings.Parent = folder
	local sizes = Random.new(11) -- its own stream, so the layout above stays the same
	local gold = feature("GoldNooks")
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
-- `side`: where its pallet lies (default -Z); it falls across that line.
local function toppledStatue(parent: Instance, x: number, z: number, prop: string, propHeight: number, facing: Vector3, side: Vector3?)
	local group = Instance.new("Model")
	group.Name = "Toppled_" .. prop
	group.Parent = parent
	local d = side or -Vector3.zAxis
	local px, pz = x + d.X * 6, z + d.Z * 6
	box(group, "Pallet", px - 3, 0, pz - 3, px + 3, 0.6, pz + 3, CRATE_COLOR, Enum.Material.WoodPlanks)
	placeProp(group, prop, Vector3.new(x, 0, z), propHeight, facing)
	local statue = group:FindFirstChild(prop)
	if statue and statue:IsA("Model") then
		local lo, hi = worldBounds(statue)
		local centre = (lo + hi) / 2
		statue:PivotTo(CFrame.new(centre) * CFrame.fromAxisAngle(d, math.rad(-84)) * CFrame.new(-centre) * statue:GetPivot())
		lo, hi = worldBounds(statue)
		statue:PivotTo(statue:GetPivot() + Vector3.new(x - (lo.X + hi.X) / 2, -lo.Y, z - (lo.Z + hi.Z) / 2))
		lo, hi = worldBounds(statue)
		collider(group, x, z, (hi.X - lo.X) * 0.8, (hi.Z - lo.Z) * 0.6, 0, (hi.Y - lo.Y) * 0.8)
	end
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
local FOSSIL_FLOOR = Color3.fromRGB(92, 84, 72)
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

-- An exhibit row (room modules, Level/Rooms): kind "dais" (big skeletons),
-- "case" (small finds), "plinth" (mid pieces).
type Exhibit = { kind: string, prop: string, x: number, z: number, h: number, facing: Vector3, base: number?, max: number? }

-- Gallery colours (the room modules in Level/Rooms use them through the Rooms pass).
local ARMOUR_DAIS = Color3.fromRGB(52, 54, 60)

local EAST_DAIS = Color3.fromRGB(40, 30, 28)
local EAST_RUNNER = Color3.fromRGB(110, 26, 22)

local EGYPT_DAIS = Color3.fromRGB(122, 98, 64)
local EGYPT_RUNNER = Color3.fromRGB(196, 170, 120)

local SPACE_DAIS = Color3.fromRGB(120, 118, 112) -- grey regolith
local SPACE_FLOOR = Color3.fromRGB(22, 24, 36)

-- Places a room's exhibit rows (world x, z), each with its plaque in front.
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
		-- A plaque only for an exhibit that is there (its model loaded).
		local group = parent:FindFirstChild((if e.kind == "dais" then "Dais_" elseif e.kind == "case" then "Case_" else "Plinth_") .. e.prop)
		if group and group:FindFirstChild(e.prop, true) then
			plaque(parent, e.prop, Vector3.new(e.x, 0, e.z) + e.facing * (reach + 2.2), e.facing, kicker)
		end
	end
end

-- y: the craft's lowest point. h / max as for Exhibit (height cap, footprint cap).
-- plaque: { x, z, facing x, facing z } where its label stands (by a wall), facing the room.
type Hanging = { prop: string, x: number, z: number, y: number, h: number, max: number, facing: Vector3, plaque: { number }, kicker: string }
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
	local craft = group:FindFirstChildWhichIsA("Model")
	if craft then -- a plaque only for a craft that is there
		local spot = h.plaque
		plaque(parent, h.prop, Vector3.new(spot[1], 0, spot[2]), Vector3.new(spot[3], 0, spot[4]), h.kicker)
	end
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
GH.BRICK = Color3.fromRGB(122, 64, 50)
GH.GLASS = Color3.fromRGB(176, 205, 210)
GH.IRON = Color3.fromRGB(34, 40, 38)
GH.SOIL = Color3.fromRGB(58, 42, 30)
GH.PATH = Color3.fromRGB(128, 122, 110)
GH.BRICK_HEIGHT = 6
GH.BED_EDGE = 1.2

type Bed = { x0: number, x1: number, z0: number, z1: number, feature: { { any } }, fill: { string }, count: number }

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

-- The glasshouse shell style: brick below GH.BRICK_HEIGHT, glass above with iron
-- mullions; the roof turns to glass with iron ribs. Keeps the names (Wall,
-- Ceiling) the other passes read. A room in MuseumPlan with style "Glasshouse"
-- gets it on its grid shell.
function GH.glassShell(model: Model, spec: { [string]: number })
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
end

-- Moonlight through the glass: a cool spot under the roof at `at`, shining down.
function GH.moonlight(model: Instance, at: Vector3)
	do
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

-- Spots come from the room modules (cabinets / crawls: { x, z, dir, y? }):
-- cabinets name the wall they back onto, tables the way their open side faces.
-- The checks below skip any that collide.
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
	if not feature("HidingSpots") then
		print("HidingSpots: off (LevelFeatures.HidingSpots)")
		return
	end
	-- Every room module's cabinets and crawlspace tables ({ x, z, dir } in room studs).
	local report = {}
	local made, total, cabinets, tables = 0, 0, 0, 0
	for _, r in roomDefs(folder) do
		for _, spec in r.def.cabinets or {} do
			cabinets += 1
			total += 1
			local why = cabinet(spots, cabinets, { r.lo.X + spec[1], r.lo.Z + spec[2], spec[3], spec[4] }, folder)
			if why then
				table.insert(report, string.format("%s cabinet (%d, %d) skipped: %s", r.name, spec[1], spec[2], why))
			else
				made += 1
			end
		end
		for _, spec in r.def.crawls or {} do
			tables += 1
			total += 1
			local why = crawlTable(spots, tables, { r.lo.X + spec[1], r.lo.Z + spec[2], spec[3], spec[4] }, folder)
			if why then
				table.insert(report, string.format("%s table (%d, %d) skipped: %s", r.name, spec[1], spec[2], why))
			else
				made += 1
			end
		end
	end
	print(string.format("HidingSpots: %d of %d built\n%s", made, total, table.concat(report, "\n")))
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

-- Cameras come from the room modules: cameras { name, x, z, side (the wall it is
-- on), dockId, phase (0-1) }, docks { dockId, x, y, z, side }, arena = dockId
-- (the room's box is the arena its drones stay inside).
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
	local cameraSpots, docks, arenas = {}, {}, {}
	for _, r in roomDefs(folder) do
		for _, c in r.def.cameras or {} do
			local at, inward = wallFaceAt(r, c[4], if c[4] == "N" or c[4] == "S" then c[2] else c[3], 0)
			table.insert(cameraSpots, { c[1], at.X, at.Z, inward, c[5], c[6] })
		end
		for _, d in r.def.docks or {} do
			local at, inward = wallFaceAt(r, d[5], if d[5] == "N" or d[5] == "S" then d[2] else d[4], d[3])
			table.insert(docks, { d[1], at.X, at.Y, at.Z, inward })
		end
		if r.def.arena then
			table.insert(arenas, { r.def.arena, r.lo.X, r.hi.X, r.lo.Y, r.hi.Y, r.lo.Z, r.hi.Z })
		end
	end
	for _, spec in cameraSpots do
		securityCamera(cameras, spec)
	end
	for _, spec in docks do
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
	for _, spec in arenas do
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
	print(string.format("Cameras: %d cameras, %d drone docks, %d arenas", #cameraSpots, #docks, #arenas))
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
-- Door frames: every doorway surround piece (section Portals) and every lintel.
-- Light fixtures and art keep off them (the grid puts doorways and wall items on
-- the same lines, so without this they can meet).
local function doorFrameParams(levelFolder: Instance): OverlapParams
	local list: { Instance } = {}
	local portals = levelFolder:FindFirstChild("Portals")
	if portals then
		table.insert(list, portals)
	end
	for _, d in levelFolder:GetDescendants() do
		if d:IsA("BasePart") and d.Name == "Lintel" then
			table.insert(list, d)
		end
	end
	local params = OverlapParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = list
	return params
end
local function touchesDoorFrame(cframe: CFrame, size: Vector3, params: OverlapParams): boolean
	return #Workspace:GetPartBoundsInBox(cframe, size + Vector3.new(0.1, 0.1, 0.1), params) > 0
end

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
	local portals = levelFolder:FindFirstChild("Portals")
	for _, hit in Workspace:GetPartBoundsInBox(planeCF, Vector3.new(width + 1, height + 1, T), params) do
		if hit.Name == "WindowGlass" or (portals and hit:IsDescendantOf(portals)) then
			return false -- a window, or a doorway's surround (its reveals line the opening, flush with the wall)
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
	local goldOn = feature("GoldNooks")
	local goldIndex = 100 -- NookIds Nook101.. stay clear of the original 34
	local frames = doorFrameParams(folder) -- the wash strips keep off door frames
	local washTrimmed, washSkipped = 0, 0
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
				-- Trim each end back off any door frame it would cross (a surround on a
				-- wall meeting this one, a lintel); a strip that still meets one is left out.
				local stripCF = CFrame.lookAt(at, aim)
				local a, b = -length / 2, length / 2
				local function segmentTouches(x0: number, x1: number): boolean
					return touchesDoorFrame(stripCF * CFrame.new((x0 + x1) / 2, 0, 0), Vector3.new(x1 - x0, 0.6, 0.8), frames)
				end
				while b - a > 8 and segmentTouches(b - 2, b) do
					b -= 1
				end
				while b - a > 8 and segmentTouches(a, a + 2) do
					a += 1
				end
				if segmentTouches(a, b) then
					washSkipped += 1
					continue
				end
				washTrimmed += if b - a < length - 0.5 then 1 else 0
				length = b - a
				at = (stripCF * CFrame.new((a + b) / 2, 0, 0)).Position
				local strip = part(roomModel, "PaintingWash", Vector3.new(length, 0.6, 0.8), CFrame.lookAt(at, aim + (at - stripCF.Position)), Color3.fromRGB(58, 50, 42), Enum.Material.Metal)
				strip.CanCollide = false
				strip.CanTouch = false
				strip.CastShadow = false
				local roomTop = roomModel:GetAttribute("RoomMax")
				if typeof(roomTop) == "Vector3" and roomTop.Y > at.Y + 0.6 then
					for _, side in { -1, 1 } do
						local foot = at + strip.CFrame.RightVector * side * math.max(length / 2 - 1.5, 0)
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
	print(string.format("Art: %d S, %d M, %d L, %d XL, %d murals; %d hide gold; washes trimmed off door frames %d, left out %d; %s",
		counts.S, counts.M, counts.L, counts.XL, counts.Mural, if goldOn then ART_GOLD_FRAMES - goldLeft else 0, washTrimmed, washSkipped, table.concat(roomsLine, ", ")))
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
-- A cab behind the Lobby's south lift door (MuseumPlan: Lobby, door S, 10 wide
-- and 10 tall), 22 x 20 inside and 12 tall, with a window in its back wall onto
-- a small dark fake shaft whose light bars (Tags.ShaftLight) the client
-- scrolls past during the ride. The cab never moves. Its two door panels are
-- ordinary Tags.Door panels (DoorId "Elevator", Locked: no buttons), opened by
-- GameFlowService. Runs after Shell: the doorway is the plan's.
---------------------------------------------------------------------------
local ELEVATOR = {
	Room = "Lobby", -- the room it opens into, and the side of that room
	Side = "S",
	Back = 17, -- the LevelObjects Elevator template's pivot, behind the doorway's middle
	Spawn = 12, -- where players start, behind the doorway's middle
}

-- The lift doorway's middle (floor level) and the way out of the room into the cab.
local function elevatorDoor(folder: Instance): (Vector3?, Vector3?)
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local r = Plan.Room(ELEVATOR.Room)
	for _, d in (r and r.doors) or {} do
		if d.side == ELEVATOR.Side then
			if d.side == "N" then
				return Vector3.new(d.at, 0, r.z0 - T / 2), -Vector3.zAxis
			elseif d.side == "S" then
				return Vector3.new(d.at, 0, r.z1 + T / 2), Vector3.zAxis
			elseif d.side == "W" then
				return Vector3.new(r.x0 - T / 2, 0, d.at), -Vector3.xAxis
			end
			return Vector3.new(r.x1 + T / 2, 0, d.at), Vector3.xAxis
		end
	end
	warn("[LevelBuilder] Elevator: no " .. ELEVATOR.Side .. " doorway in " .. ELEVATOR.Room)
	return nil, nil
end

SECTIONS.Elevator = function(folder)
	local old = folder:FindFirstChild("Elevator")
	if old then
		old:Destroy()
	end
	local door, out = elevatorDoor(folder)
	if not (door and out) then
		return
	end
	-- The template's open side (the doors) faces back into the room.
	local model = template("LevelObjects", "Elevator", CFrame.lookAt(door + out * ELEVATOR.Back, door), folder)
	if not model then
		return
	end
	model.Name = "Elevator"
	print(string.format("Elevator: behind the %s's %s doorway at (%.0f, %.0f)", ELEVATOR.Room, ELEVATOR.Side, door.X, door.Z))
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
	-- In the elevator cab, where the round starts.
	local door, out = elevatorDoor(folder)
	local spawnAt = if door and out then door + out * ELEVATOR.Spawn else Vector3.zero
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

-- Light fixtures (anything holding a Light, outside the doorway surrounds
-- themselves) whose parts run into a door frame: a surround piece or a lintel.
local function fixturesOnDoorFrames(folder: Instance): { string }
	local frames = doorFrameParams(folder)
	local portals = folder:FindFirstChild("Portals")
	local seen: { [Instance]: boolean } = {}
	local problems = {}
	for _, light in folder:GetDescendants() do
		if not light:IsA("Light") or (portals and light:IsDescendantOf(portals)) then
			continue
		end
		-- The fixture: the largest model round the light that is still lamp-sized
		-- (under 16 studs; never a room, or the lift cab it lights), else its part.
		local fixture: Instance = light.Parent :: Instance
		local function lampSized(m: Instance): boolean
			if not m:IsA("Model") or typeof(m:GetAttribute("RoomMin")) == "Vector3" then
				return false
			end
			local size = m:GetExtentsSize()
			return math.max(size.X, size.Y, size.Z) < 16
		end
		while fixture.Parent and lampSized(fixture.Parent) do
			fixture = fixture.Parent
		end
		if seen[fixture] then
			continue
		end
		seen[fixture] = true
		local parts = fixture:GetDescendants()
		table.insert(parts, fixture)
		for _, p in parts do
			if p:IsA("BasePart") and p.Transparency < 1 then
				local inset = Vector3.new(math.max(p.Size.X - 0.05, 0.01), math.max(p.Size.Y - 0.05, 0.01), math.max(p.Size.Z - 0.05, 0.01))
				local hits = Workspace:GetPartBoundsInBox(p.CFrame, inset, frames)
				if #hits > 0 then
					table.insert(problems, string.format("%s at (%.0f, %.0f, %.0f) runs into %s", fixture.Name, p.Position.X, p.Position.Y, p.Position.Z, hits[1]:GetFullName()))
					break
				end
			end
		end
	end
	return problems
end

-- The grid audit: the shell (Plan's room walls, lintels, sills, ceilings,
-- floors) square and on the 2-stud grid, no two shell parts inside each other,
-- floor on both sides of every doorway, and every exhibit and door standing on
-- floor. The drum and its ring are round (exact sectors), so not on the grid.
local GRID_SHELL = { Wall = true, Lintel = true, Sill = true, Ceiling = true, Floor = true, Ground = true }
local GRID_ROUND = { HallOfLegends = true, UpperRing = true }
local function gridAudit(folder: Instance): { string }
	local problems = {}
	local plan = folder:FindFirstChild("Plan")
	if not plan then
		return { "no Plan folder (Shell not built)" }
	end
	local function onGrid(n: number): boolean
		return math.abs(n / 2 - math.round(n / 2)) < 0.005
	end
	local shell: { BasePart } = {}
	local offGrid = 0
	for _, d in plan:GetDescendants() do
		if d.ClassName == "Part" and GRID_SHELL[d.Name] then
			local m = d:FindFirstAncestorOfClass("Model")
			if m and GRID_ROUND[m.Name] then
				continue
			end
			table.insert(shell, d)
			local r = d.CFrame - d.Position
			local square = math.abs(math.abs(r.RightVector.X) + math.abs(r.RightVector.Z) - 1) < 1e-3 and math.abs(r.UpVector.Y - 1) < 1e-3
			-- the world box: an axis-aligned part's size, its X and Z swapped by a quarter turn
			local sx = math.abs(r.RightVector.X) * d.Size.X + math.abs(r.LookVector.X) * d.Size.Z
			local sz = math.abs(r.RightVector.Z) * d.Size.X + math.abs(r.LookVector.Z) * d.Size.Z
			local p = d.Position
			local ok = square
				and onGrid(p.X - sx / 2) and onGrid(p.X + sx / 2)
				and onGrid(p.Z - sz / 2) and onGrid(p.Z + sz / 2)
				and onGrid(p.Y - d.Size.Y / 2) and onGrid(p.Y + d.Size.Y / 2)
			if not ok then
				offGrid += 1
				if offGrid <= 8 then
					table.insert(problems, string.format("%s %s at (%.2f, %.2f, %.2f) size %s is off the grid", (m and m.Name or "?"), d.Name, p.X, p.Y, p.Z, tostring(d.Size)))
				end
			end
		end
	end
	-- Shell parts inside each other (touching faces are fine).
	local within = OverlapParams.new()
	within.FilterType = Enum.RaycastFilterType.Include
	within.FilterDescendantsInstances = shell
	local overlapping = 0
	for _, a in shell do
		local inset = Vector3.new(math.max(a.Size.X - 0.1, 0.01), math.max(a.Size.Y - 0.1, 0.01), math.max(a.Size.Z - 0.1, 0.01))
		for _, b in Workspace:GetPartBoundsInBox(a.CFrame, inset, within) do
			if b ~= a and b.Name ~= "Ground" and a.Name ~= "Ground" then
				overlapping += 1
				if overlapping <= 8 then
					table.insert(problems, string.format("%s at (%.0f, %.0f, %.0f) is inside %s", a:GetFullName(), a.Position.X, a.Position.Y, a.Position.Z, b:GetFullName()))
				end
			end
		end
	end
	-- Floor under the doorways and under what stands in the rooms.
	local down = RaycastParams.new()
	down.FilterType = Enum.RaycastFilterType.Include
	local floors: { Instance } = { folder }
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		table.insert(floors, baseplate)
	end
	down.FilterDescendantsInstances = floors
	local function floorBelow(at: Vector3, ignore: Instance?): number?
		local params = down
		if ignore then
			params = RaycastParams.new()
			params.FilterType = Enum.RaycastFilterType.Exclude
			params.FilterDescendantsInstances = { ignore }
		end
		local hit = Workspace:Raycast(at + Vector3.new(0, 1, 0), Vector3.new(0, -4, 0), params)
		return if hit then at.Y - hit.Position.Y else nil
	end
	local noFloor = 0
	for _, m in CollectionService:GetTagged(DOORWAY_TAG) do
		if m:IsA("BasePart") and m:IsDescendantOf(folder) then
			local bottom = m.Position - Vector3.new(0, m.Size.Y / 2, 0)
			for _, side in { 1, -1 } do
				local gap = floorBelow(bottom + m.CFrame.LookVector * side * (m.Size.Z / 2 + 1))
				if gap == nil or math.abs(gap) > 0.6 then
					noFloor += 1
					table.insert(problems, string.format("doorway %s at (%.0f, %.0f): no floor on one side", m.Parent and m.Parent.Name or "?", m.Position.X, m.Position.Z))
				end
			end
		end
	end
	local floating = 0
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") and (exhibitProp(d) or (d.Name:match("^Door_") and d:FindFirstChildWhichIsA("Model"))) then
			local cf, size = d:GetBoundingBox()
			local bottom = cf.Position - Vector3.new(0, size.Y / 2, 0)
			local gap = floorBelow(bottom + Vector3.new(0, 0.05, 0), d)
			if gap == nil or math.abs(gap) > 0.6 then
				floating += 1
				if floating <= 8 then
					table.insert(problems, string.format("%s at (%.0f, %.0f) is not on the floor (%s)", d.Name, bottom.X, bottom.Z, if gap then string.format("%.1f off", gap) else "nothing below"))
				end
			end
		end
	end
	table.insert(problems, 1, string.format("%d shell parts: %d off the grid, %d inside another; %d doorway sides without floor; %d exhibits or doors off the floor", #shell, offGrid, overlapping, noFloor, floating))
	return problems
end

-- Plaques: every plaque names an exhibit standing (or hanging) by it, in front
-- of it and facing out from it, on the floor; every exhibit has one.
local function plaqueAudit(folder: Instance): { string }
	local problems = {}
	local groups: { { group: Model, prop: string, hanging: boolean } } = {}
	local plaques: { Model } = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("Model") then
			local prop = exhibitProp(d)
			local hanging = d.Name:match("^Hanging_") ~= nil
			if hanging then
				prop = d.Name:sub(#"Hanging_" + 1)
			end
			if d.Name:match("^Plaque_") then
				table.insert(plaques, d)
			elseif prop and d:FindFirstChild(prop, true) then
				table.insert(groups, { group = d, prop = prop, hanging = hanging })
			elseif prop and not (d.Parent and d.Parent:IsA("Model") and exhibitProp(d.Parent)) then
				table.insert(problems, d.Name .. " has no " .. prop .. " in it")
			end
		end
	end
	local labelled: { [Model]: boolean } = {}
	for _, p in plaques do
		local prop = p.Name:sub(#"Plaque_" + 1)
		local pivot = p:GetPivot()
		local best, bestGroup, bestHanging = math.huge, nil, false
		for _, g in groups do
			if g.prop == prop then
				local cf, size = g.group:GetBoundingBox()
				-- distance from the plaque to the exhibit's footprint
				local rel = cf:PointToObjectSpace(pivot.Position)
				local dx = math.max(math.abs(rel.X) - size.X / 2, 0)
				local dz = math.max(math.abs(rel.Z) - size.Z / 2, 0)
				local d = math.sqrt(dx * dx + dz * dz)
				if d < best then
					best, bestGroup, bestHanging = d, g.group, g.hanging
				end
			end
		end
		local where = string.format("%s at (%.0f, %.0f)", p.Name, pivot.X, pivot.Z)
		if not bestGroup then
			table.insert(problems, where .. ": no " .. prop .. " here")
			continue
		end
		labelled[bestGroup] = true
		if bestHanging then
			if best > 40 then
				table.insert(problems, string.format("%s: its craft is %.0f studs away", where, best))
			end
		else
			if best > 6 then
				table.insert(problems, string.format("%s: %.0f studs from its exhibit", where, best))
			end
			local c = bestGroup:GetBoundingBox().Position
			local toExhibit = (c - pivot.Position) * Vector3.new(1, 0, 1)
			local text = Vector3.new(pivot.LookVector.X, 0, pivot.LookVector.Z)
			if toExhibit.Magnitude > 0.5 and text.Magnitude > 0 and toExhibit.Unit:Dot(text.Unit) > -0.2 then
				table.insert(problems, where .. ": not in front of its exhibit, facing out")
			end
		end
		local hit = Workspace:Raycast(pivot.Position + Vector3.new(0, 0.3, 0), Vector3.new(0, -1, 0))
		if not hit then
			table.insert(problems, where .. ": not standing on the floor")
		end
	end
	for _, g in groups do
		if not labelled[g.group] then
			table.insert(problems, g.group.Name .. ": no plaque")
		end
	end
	table.insert(problems, 1, string.format("%d plaques for %d exhibits", #plaques, #groups))
	return problems
end

-- Doorway lanes: in front of every doorway, on both sides, the doorway's width
-- plus DOOR_LANE_MARGIN each side, DOOR_LANE_DEPTH deep, stays free of artifacts
-- (exhibits on their plinths, cases and daises, and loose statues), and no two
-- artifacts stand inside each other.
local DOOR_LANE_DEPTH = 10
local DOOR_LANE_MARGIN = 2
local function artifactOf(part: Instance, folder: Instance): Model?
	local found: Model? = nil
	local m = part:FindFirstAncestorWhichIsA("Model")
	while m and m ~= folder do
		if exhibitProp(m) or m.Name:match("^Statue_") then
			found = m -- keep climbing: the outermost one (the group, not its prop)
		end
		m = m:FindFirstAncestorWhichIsA("Model")
	end
	return found
end
local function doorLaneAudit(folder: Instance): { string }
	local problems = {}
	local within = OverlapParams.new()
	within.FilterType = Enum.RaycastFilterType.Include
	within.FilterDescendantsInstances = { folder }
	local seen: { [Model]: boolean } = {}
	local lanes = 0
	for _, marker in CollectionService:GetTagged(DOORWAY_TAG) do
		if marker:IsA("BasePart") and marker:IsDescendantOf(folder) then
			for _, side in { 1, -1 } do
				lanes += 1
				local lane = marker.CFrame * CFrame.new(0, 0, side * (marker.Size.Z / 2 + DOOR_LANE_DEPTH / 2))
				local size = Vector3.new(marker.Size.X + 2 * DOOR_LANE_MARGIN, marker.Size.Y, DOOR_LANE_DEPTH)
				for _, hit in Workspace:GetPartBoundsInBox(lane, size, within) do
					local artifact = artifactOf(hit, folder)
					if artifact and not seen[artifact] and not artifact.Name:match("^Hanging_") then
						seen[artifact] = true
						local at = artifact:GetPivot().Position
						table.insert(problems, string.format("%s at (%.0f, %.0f) stands in front of a doorway", artifact.Name, at.X, at.Z))
					end
				end
			end
		end
	end
	-- Artifacts inside each other (their parts, inset a little).
	local overlapping = 0
	local pairs: { [string]: boolean } = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and d.CanCollide and d.Transparency < 1 then
			local a = artifactOf(d, folder)
			if a then
				local inset = Vector3.new(math.max(d.Size.X - 0.2, 0.01), math.max(d.Size.Y - 0.2, 0.01), math.max(d.Size.Z - 0.2, 0.01))
				for _, hit in Workspace:GetPartBoundsInBox(d.CFrame, inset, within) do
					local b = if hit.CanCollide and hit.Transparency < 1 then artifactOf(hit, folder) else nil
					if b and b ~= a and not a:IsAncestorOf(b) and not b:IsAncestorOf(a) then
						local key = if a.Name < b.Name then a:GetFullName() .. "|" .. b:GetFullName() else b:GetFullName() .. "|" .. a:GetFullName()
						if not pairs[key] then
							pairs[key] = true
							overlapping += 1
							local at = a:GetPivot().Position
							table.insert(problems, string.format("%s at (%.0f, %.0f) runs into %s", a.Name, at.X, at.Z, b.Name))
						end
					end
				end
			end
		end
	end
	table.insert(problems, 1, string.format("%d doorway lanes: %d artifacts in them, %d artifacts running into each other", lanes, #problems - overlapping, overlapping))
	return problems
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
	local grid = gridAudit(folder)
	local gridLine = "Check: grid: " .. table.concat(grid, "\n  ")
	local plaqueList = plaqueAudit(folder)
	local plaqueLine = if #plaqueList == 1 then "Check: " .. plaqueList[1] .. ", every one on its exhibit" else "Check: " .. table.concat(plaqueList, "\n  ")
	local laneList = doorLaneAudit(folder)
	plaqueLine ..= "\nCheck: " .. table.concat(laneList, "\n  ")
	local fixtures = fixturesOnDoorFrames(folder)
	local fixtureLine = if #fixtures == 0
		then "Check: no light fixture runs into a door frame"
		else string.format("Check: %d light fixture(s) run into a door frame\n%s", #fixtures, table.concat(fixtures, "\n"))
	if #problems == 0 then
		return string.format("Check: all %d paintings are on a wall and clear of doors\n%s\n%s\n%s", count, fixtureLine, gridLine, plaqueLine)
	end
	return string.format("Check: %d problem(s) in %d paintings\n%s\n%s\n%s\n%s", #problems, count, table.concat(problems, "\n"), fixtureLine, gridLine, plaqueLine)
end

---------------------------------------------------------------------------
-- Level design audit (read-only; the /level-iterate skill scores the level
-- from this). Run AuditPrep first, in its own call: it turns door panels
-- non-solid so the navigation mesh can rebuild with every door open; Audit
-- then measures and puts the doors back.
---------------------------------------------------------------------------
local MAIN_ROOMS = { "Lobby", "GreatHall", "Warehouse", "Offices", "Atrium", "HallOfFossils", "ArmsArmour", "EastAsianGallery", "EgyptianHall", "FlightHall", "Greenhouse", "HallOfLegends", "AssyrianRooms", "GreekRooms" }
-- Raised places a player can stand that the ball must reach too. None now: the
-- Warehouse mezzanine is gone and the drum's upper ring has no way up.
local RAISED_SPOTS: { { any } } = {}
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
			-- by a turn reports its bounding box in its own, turned, axes.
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
-- Round walls and floors built from exact pieces: a slab whose cross-section is a
-- trapezoid, in a frame at `origin` with axes u and v (horizontal), from u = ua to
-- ub, with one side on v = v0 and the other running from v = va (at ua) to vb (at
-- ub). A box plus, where vb > va, a wedge: neighbours meet face to face, with no
-- overlap and no slit (a round wall of plain boxes needs both).
local function taper(parent: Instance, name: string, origin: Vector3, u: Vector3, v: Vector3, ua: number, ub: number, v0: number, va: number, vb: number, y0: number, y1: number, color: Color3, material: Enum.Material?)
	local y = (y0 + y1) / 2
	if va - v0 > 0.001 then
		local mid = origin + u * ((ua + ub) / 2) + v * ((v0 + va) / 2) + Vector3.new(0, y, 0)
		part(parent, name, Vector3.new(va - v0, y1 - y0, ub - ua), CFrame.fromMatrix(mid, v, Vector3.yAxis), color, material)
	end
	if vb - va > 0.001 then
		-- Right angle at (ub, va): the wedge's +Y leg runs back to ua, its -Z leg out to vb.
		local yAxis, zAxis = -u, -v
		local mid = origin + u * ((ua + ub) / 2) + v * ((va + vb) / 2) + Vector3.new(0, y, 0)
		local wedge = Instance.new("WedgePart")
		wedge.Name = name
		wedge.Anchored = true
		wedge.Size = Vector3.new(y1 - y0, ub - ua, vb - va)
		wedge.CFrame = CFrame.fromMatrix(mid, yAxis:Cross(zAxis), yAxis, zAxis)
		wedge.Color = color
		wedge.Material = material or Enum.Material.SmoothPlastic
		wedge.TopSurface = Enum.SurfaceType.Smooth
		wedge.BottomSurface = Enum.SurfaceType.Smooth
		wedge.Parent = parent
	end
end

-- One sector of a ring (a regular polygon of `count` sides round `center`): sector
-- i of count, from apothem r0 to r1, y0 to y1. Sectors meet exactly on radial lines.
local function ringSector(parent: Instance, name: string, center: Vector3, i: number, count: number, r0: number, r1: number, y0: number, y1: number, color: Color3, material: Enum.Material?)
	local a = (i + 0.5) / count * 2 * math.pi
	local half = math.tan(math.pi / count)
	local u = Vector3.new(math.cos(a), 0, math.sin(a))
	local v = Vector3.new(-u.Z, 0, u.X)
	taper(parent, name, center, u, v, r0, r1, -r0 * half, r0 * half, r1 * half, y0, y1, color, material) -- the box, and one side's wedge
	taper(parent, name, center, u, -v, r0, r1, r0 * half, r0 * half, r1 * half, y0, y1, color, material) -- the other side's wedge
end

---------------------------------------------------------------------------
-- Shell: the British Museum plan (MuseumPlan.lua, docs/MuseumPlan.svg) on the
-- 2-stud grid. Cells paints every room's floor cells and the wall ring round
-- them (doorways are spans of wall cells), Shell turns that map into walls,
-- lintels, ceilings and doorway markers (one Model per room, under Plan), so
-- no wall is ever missing or doubled. Then what is part of a room's shell: the
-- glasshouse style, the Great Court's glass roof, the Reading Room drum (the
-- Hall of Legends) with its upper ring, and the signs over the main
-- doors. Everything inside the rooms comes after, from the room modules.
---------------------------------------------------------------------------
SECTIONS.Shell = function(folder)
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local report = {}

	-- 1. The grid shell (Shell, from the Cells map of MuseumPlan.ROOMS): every
	-- room's walls, ceilings, floors and doorways. Its contents come after, from
	-- the room modules (section Rooms).
	local GridKit = gridModules()
	local map = GridKit.Cells.Validate(Plan.ROOMS)
	local specs: { [string]: any } = {}
	for _, spec in Plan.ROOMS do
		specs[spec.name] = spec
	end
	local plan = Instance.new("Folder")
	plan.Name = "Plan"
	plan.Parent = folder
	-- The ground under the plan (top at y = 0), part of the shell: the place's
	-- Baseplate if it has one, stretched to fit, else a slab of our own.
	local g = Plan.GROUND
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate and baseplate:IsA("BasePart") then
		baseplate.Size = Vector3.new(g.x1 - g.x0, baseplate.Size.Y, g.z1 - g.z0)
		baseplate.CFrame = CFrame.new((g.x0 + g.x1) / 2, -baseplate.Size.Y / 2, (g.z0 + g.z1) / 2)
	else
		local ground = GridKit.Kit.Box(plan, "Ground", Vector3.new(g.x0, -20, g.z0), Vector3.new(g.x1, 0, g.z1), FLOOR_COLOR)
		if ground then
			ground.Locked = true
		end
	end
	local built = GridKit.Shell.Build(plan, map, {
		lights = function(model, x0, x1, z0, z1, y)
			addLights(model, x0, x1, z0, z1, y)
		end,
	})
	-- Shell styles: a room's look that is part of its shell (MuseumPlan style).
	for name, spec in specs do
		if spec.style == "Glasshouse" and built[name] then
			GH.glassShell(built[name], spec)
		end
	end
	table.insert(report, string.format("%d rooms, %d grid openings", #Plan.ROOMS, #map.openings))

	-- 2. The Great Court's glass roof (its ceiling becomes glass on a steel grid).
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

	-- 3. The Reading Room drum: the Hall of Legends.
	local D = Plan.DRUM
	local drum = Instance.new("Model")
	drum.Name = "HallOfLegends"
	drum:SetAttribute("RoomMin", Vector3.new(D.center.X - D.radius, 0, D.center.Z - D.radius))
	drum:SetAttribute("RoomMax", Vector3.new(D.center.X + D.radius, D.height, D.center.Z + D.radius))
	drum:SetAttribute("Round", true)
	local DRUM_WALL = Color3.fromRGB(46, 44, 50)
	-- A 48-sided wall (inner apothem = radius) of exact sectors. The doors (S, +Z,
	-- and N) sit on sector boundaries; the sectors either side of each lose their
	-- lower part, and flat piers close the opening down to WIDE (a flat face for
	-- the portal), meeting the first full sector's edge exactly.
	local SEGMENTS = 48
	local step = 2 * math.pi / SEGMENTS
	local doorAngles = { math.pi / 2, -math.pi / 2 } -- S (+Z) and N (-Z), both on sector boundaries
	local r0, r1 = D.radius, D.radius + T
	local doorSpan = math.ceil(math.atan2(WIDE / 2, r0) / step) * step -- whole sectors out either side
	for i = 0, SEGMENTS - 1 do
		local a = (i + 0.5) / SEGMENTS * 2 * math.pi
		local inDoor = false
		for _, da in doorAngles do
			if math.abs(math.atan2(math.sin(a - da), math.cos(a - da))) < doorSpan then
				inDoor = true
			end
		end
		local y0 = if inDoor then DOOR_H else 0
		ringSector(drum, if inDoor then "Lintel" else "Wall", D.center, i, SEGMENTS, r0, r1, y0, D.height, DRUM_WALL)
	end
	local half = math.tan(step / 2)
	for _, da in doorAngles do
		local axis = Vector3.new(math.cos(da), 0, math.sin(da))
		local tangent = Vector3.new(-axis.Z, 0, axis.X)
		-- The first full sector's edge: the radial line at doorSpan off the axis, from
		-- its inner corner (r0 / cos(half step)) to its outer one.
		local c0, c1 = r0 * math.sqrt(1 + half * half), r1 * math.sqrt(1 + half * half)
		local ua, ub = c0 * math.cos(doorSpan), c1 * math.cos(doorSpan)
		local va, vb = c0 * math.sin(doorSpan), c1 * math.sin(doorSpan)
		for _, sign in { -1, 1 } do
			taper(drum, "Wall", D.center, axis, tangent * sign, ua, ub, WIDE / 2, va, vb, 0, DOOR_H, DRUM_WALL)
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

	-- The upper ring round the drum (y 24) and its rail: a balcony round the
	-- drum's top, with no way up to it from the court.
	local ring = Instance.new("Model")
	ring.Name = "UpperRing"
	ring.Parent = plan
	local ringInner, ringOuter, ringY = D.radius + T, D.ring, D.ringY
	local RING_SEGMENTS = 64
	-- Exact sectors (they meet edge to edge, so their tops never overlap).
	for i = 0, RING_SEGMENTS - 1 do
		ringSector(ring, "Floor", D.center, i, RING_SEGMENTS, ringInner, ringOuter, ringY - T, ringY, FLOOR_COLOR)
		ringSector(ring, "RampRail", D.center, i, RING_SEGMENTS, ringOuter - 1, ringOuter, ringY, ringY + 3, TRIM_COLOR, Enum.Material.Metal)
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
	box(drum, "Runner", D.center.X - 4, 0, D.center.Z + D.radius - 30, D.center.X + 4, 0.13, D.center.Z + D.radius, Color3.fromRGB(70, 18, 22), Enum.Material.Fabric)

	-- 4. Signs over the main doors.
	local signs = Instance.new("Folder")
	signs.Name = "WingSigns"
	signs.Parent = plan
	for _, s in Plan.SIGNS do
		local at, facing = Plan.SignSpot(s)
		wingSign(signs, at, facing, s.title, s.subtitle)
	end

	print("Shell: " .. table.concat(report, "\n"))
end

---------------------------------------------------------------------------
-- Rooms: every room's contents, from its room module (Level/Rooms/<Room>.lua),
-- in the room's own studs (x from its west wall face, z from its north wall
-- face, y up from its floor), placed in its grid shell (Shell's Plan folder).
-- A module returns function(L) -> { kicker?, daisColor?, exhibits?, hangings?,
-- paintings?, cabinets?, crawls?, doors?, cameras?, docks?, arena?, build?(room) }.
-- L: the facings N S E W, toward(x, z, tx, tz), sizes (T, H, UPPER, WIDE, DOOR),
-- colours, GH (the glasshouse helpers). Facings are world directions (a room's
-- axes are the world's). `room` in build(), every point in the room's studs:
--   room.model, room.width, room.depth, room.height, room.at(x, z, y?)
--   room.group(name) -> a room on a new Model of its own (same helpers)
--   room.box(name, x0, y0, z0, x1, y1, z1, color, material?) -> Part
--   room.part(name, size, cframe, color, material?)
--   room.template(set, name, x, z, facing?, y?)
--   room.crate(x, z, size, y?), room.plinth(x, z, height, prop, propHeight, facing)
--   room.case(x, z, prop, propHeight, facing), room.bench(x, z, facing)
--   room.ropeLine(x0, z0, x1, z1, spacing), room.exhibitBase(x, z, ...)
--   room.palletStatue(...), room.toppledStatue(..., side?), room.leaningFrames(...)
--   room.clipLamp(x, y, z, tx, ty, tz), room.lights(x0, x1, z0, z1, y)
--   room.ramp(name, lowX, highX, z, width, y0, rise), room.rampRail(lowX, highX, z, y0, rise)
--   room.wallLine(alongX, f0, f1, a0, a1, y0, y1, doors, color)
--   room.worldBed(bed), room.moonlight(at)   the glasshouse's
---------------------------------------------------------------------------
local ROOM_LIB = {
	N = -Vector3.zAxis,
	S = Vector3.zAxis,
	E = Vector3.xAxis,
	W = -Vector3.xAxis,
	toward = toward,
	GH = GH,
	T = T,
	H = H,
	UPPER = UPPER,
	WIDE = WIDE,
	DOOR = DOOR,
	colors = {
		FOSSIL_FLOOR = FOSSIL_FLOOR, VELVET = VELVET, BRASS = BRASS,
		ARMOUR_DAIS = ARMOUR_DAIS, EAST_DAIS = EAST_DAIS, EAST_RUNNER = EAST_RUNNER,
		EGYPT_DAIS = EGYPT_DAIS, EGYPT_RUNNER = EGYPT_RUNNER, SPACE_DAIS = SPACE_DAIS, SPACE_FLOOR = SPACE_FLOOR,
		FLOOR = FLOOR_COLOR, TRIM = TRIM_COLOR, CRATE = CRATE_COLOR, DARK_WOOD = DARK_WOOD, BRONZE_BASE = BRONZE_BASE,
		OFFICES = Color3.fromRGB(100, 95, 85),
	},
}
-- The order rooms are read in (the paintings' random layout follows it); the rest by name.
local ROOM_ORDER = { "Lobby", "GreatHall", "Warehouse", "Offices" }

roomDefs = function(folder: Instance): { RoomEntry }
	local plan = folder:FindFirstChild("Plan")
	local modules = (ServerStorage:FindFirstChild("Source") :: any).Level:FindFirstChild("Rooms")
	if not (plan and modules) then
		warn("[LevelBuilder] no Plan folder (run Shell first) or no Level/Rooms modules")
		return {}
	end
	local Plan = require((ServerStorage:FindFirstChild("Source") :: any).Level.MuseumPlan:Clone()) :: any
	local list: { RoomEntry } = {}
	for _, module in modules:GetChildren() do
		if not module:IsA("ModuleScript") then
			continue
		end
		local model = plan:FindFirstChild(module.Name)
		local lo, hi = model and model:GetAttribute("RoomMin"), model and model:GetAttribute("RoomMax")
		if not (model and model:IsA("Model") and typeof(lo) == "Vector3" and typeof(hi) == "Vector3") then
			warn("[LevelBuilder] Rooms: no room " .. module.Name .. " in the plan")
			continue
		end
		local ok, def = pcall(function()
			return (require(module:Clone()) :: any)(ROOM_LIB) -- a fresh copy: Studio caches modules
		end)
		if not ok then
			warn("[LevelBuilder] Rooms: " .. module.Name .. " failed to load: " .. tostring(def))
			continue
		end
		table.insert(list, { name = module.Name, def = def, model = model, spec = Plan.Room(module.Name), lo = lo, hi = hi })
	end
	local function rank(name: string): number
		return table.find(ROOM_ORDER, name) or #ROOM_ORDER + 1
	end
	table.sort(list, function(a, b)
		if rank(a.name) ~= rank(b.name) then
			return rank(a.name) < rank(b.name)
		end
		return a.name < b.name
	end)
	return list
end

-- A point on one of a room's wall faces (`along` the wall, in room studs) and the
-- direction into the room.
wallFaceAt = function(r: RoomEntry, side: string, along: number, y: number): (Vector3, Vector3)
	local lo, hi = r.lo, r.hi
	if side == "N" then
		return Vector3.new(lo.X + along, lo.Y + y, lo.Z), Vector3.zAxis
	elseif side == "S" then
		return Vector3.new(lo.X + along, lo.Y + y, hi.Z), -Vector3.zAxis
	elseif side == "W" then
		return Vector3.new(lo.X, lo.Y + y, lo.Z + along), Vector3.xAxis
	end
	return Vector3.new(hi.X, lo.Y + y, lo.Z + along), -Vector3.xAxis
end

local function makeRoom(model: Instance, lo: Vector3, hi: Vector3): any
	local origin = Vector3.new(lo.X, lo.Y, lo.Z)
	local function at(x: number, z: number, y: number?): Vector3
		return origin + Vector3.new(x, y or 0, z)
	end
	local room: any = {
		model = model,
		width = hi.X - lo.X,
		depth = hi.Z - lo.Z,
		height = hi.Y - lo.Y,
		at = at,
	}
	function room.group(name: string): any
		local group = Instance.new("Model")
		group.Name = name
		group.Parent = model
		return makeRoom(group, lo, hi)
	end
	function room.box(name: string, x0: number, y0: number, z0: number, x1: number, y1: number, z1: number, color: Color3, material: Enum.Material?): BasePart
		box(model, name, lo.X + x0, lo.Y + y0, lo.Z + z0, lo.X + x1, lo.Y + y1, lo.Z + z1, color, material)
		local made = model:GetChildren()
		return made[#made] :: BasePart
	end
	function room.part(name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
		return part(model, name, size, CFrame.new(origin) * cframe, color, material)
	end
	function room.template(set: string, name: string, x: number, z: number, facing: Vector3?, y: number?): Model?
		local p = at(x, z, y)
		return template(set, name, if facing then CFrame.lookAt(p, p + facing) else CFrame.new(p), model)
	end
	function room.crate(x: number, z: number, size: number, y: number?)
		crate(model, lo.X + x, lo.Z + z, size, if y then lo.Y + y else nil)
	end
	function room.plinth(x: number, z: number, height: number, prop: string, propHeight: number, facing: Vector3): number
		return plinth(model, lo.X + x, lo.Z + z, height, prop, propHeight, facing)
	end
	function room.case(x: number, z: number, prop: string, propHeight: number, facing: Vector3)
		displayCase(model, lo.X + x, lo.Z + z, prop, propHeight, facing)
	end
	function room.bench(x: number, z: number, facing: Vector3)
		bench(model, lo.X + x, lo.Z + z, facing)
	end
	function room.ropeLine(x0: number, z0: number, x1: number, z1: number, spacing: number)
		ropeLine(model, at(x0, z0), at(x1, z1), spacing)
	end
	function room.exhibitBase(x: number, z: number, ...): Model
		return exhibitBase(model, lo.X + x, lo.Z + z, ...)
	end
	function room.palletStatue(x: number, z: number, prop: string, propHeight: number, facing: Vector3, maxFootprint: number)
		palletStatue(model, lo.X + x, lo.Z + z, prop, propHeight, facing, maxFootprint)
	end
	function room.toppledStatue(x: number, z: number, prop: string, propHeight: number, facing: Vector3, side: Vector3?)
		toppledStatue(model, lo.X + x, lo.Z + z, prop, propHeight, facing, side)
	end
	-- Framed paintings leaning on a crate's face at x (room studs), fronts toward `facing` (E or W).
	function room.leaningFrames(frames: { { any } }, x: number, facing: Vector3)
		local group = Instance.new("Model")
		group.Name = "LeaningFrames"
		group.Parent = model
		for i, spec in frames do
			local foot0 = at(x + facing.X * 0.25 * i, spec[2])
			placeProp(group, spec[1], foot0, spec[3], facing, 3)
			local f = group:FindFirstChild(spec[1])
			if f and f:IsA("Model") then
				local flo, fhi = worldBounds(f)
				local foot = Vector3.new((flo.X + fhi.X) / 2, flo.Y, (flo.Z + fhi.Z) / 2)
				-- leans back onto the crate: its top tips away from `facing`
				f:PivotTo(CFrame.new(foot) * CFrame.fromAxisAngle(facing:Cross(Vector3.yAxis), math.rad(-12)) * CFrame.new(-foot) * f:GetPivot())
			end
		end
	end
	function room.clipLamp(x: number, y: number, z: number, tx: number, ty: number, tz: number)
		clipLamp(model, at(x, z, y), at(tx, tz, ty))
	end
	function room.lights(x0: number, x1: number, z0: number, z1: number, y: number)
		addLights(model, lo.X + x0, lo.X + x1, lo.Z + z0, lo.Z + z1, lo.Y + y)
	end
	function room.ramp(name: string, lowX: number, highX: number, z: number, width: number, y0: number, rise: number)
		return ramp(model, name, lo.X + lowX, lo.X + highX, lo.Z + z, width, lo.Y + y0, rise)
	end
	function room.rampRail(lowX: number, highX: number, z: number, y0: number, rise: number)
		rampRail(model, lo.X + lowX, lo.X + highX, lo.Z + z, lo.Y + y0, rise)
	end
	function room.wallLine(alongX: boolean, f0: number, f1: number, a0: number, a1: number, y0: number, y1: number, doors: { any }, color: Color3)
		local fo, ao = if alongX then lo.Z else lo.X, if alongX then lo.X else lo.Z
		local world = {}
		for _, d in doors do
			local w = table.clone(d)
			w.at = ao + d.at
			table.insert(world, w)
		end
		wallLine(model, alongX, fo + f0, fo + f1, ao + a0, ao + a1, lo.Y + y0, lo.Y + y1, world, color)
	end
	function room.worldBed(bed: any): any
		local w = table.clone(bed)
		w.x0, w.x1, w.z0, w.z1 = lo.X + bed.x0, lo.X + bed.x1, lo.Z + bed.z0, lo.Z + bed.z1
		w.feature = {}
		for _, f in bed.feature do
			table.insert(w.feature, { f[1], lo.X + f[2], lo.Z + f[3] })
		end
		return w
	end
	function room.moonlight(spot: Vector3)
		GH.moonlight(model, spot)
	end
	return room
end

SECTIONS.Rooms = function(folder)
	local placed, cables = {}, {}
	for _, r in roomDefs(folder) do
		local def, model, lo, hi = r.def, r.model, r.lo, r.hi
		local count = 0
		if def.exhibits then
			local list = {}
			for _, e in def.exhibits do
				local w = table.clone(e)
				w.x, w.z = lo.X + e.x, lo.Z + e.z
				table.insert(list, w)
			end
			placeExhibits(model, list, def.kicker or "", def.daisColor)
			count += #list
		end
		for _, h in def.hangings or {} do
			local w = table.clone(h)
			w.x, w.z = lo.X + h.x, lo.Z + h.z
			w.plaque = { lo.X + h.plaque[1], lo.Z + h.plaque[2], h.plaque[3], h.plaque[4] }
			table.insert(cables, hangFromCeiling(model, w, hi.Y))
			count += 1
		end
		if def.build then
			local ok, err = pcall(def.build, makeRoom(model, lo, hi))
			if not ok then
				warn("[LevelBuilder] Rooms: " .. r.name .. ".build failed: " .. tostring(err))
			end
		end
		table.insert(placed, r.name .. " " .. count)
	end
	for _, addCables in cables do
		addCables()
	end
	print("Rooms: " .. #placed .. " room modules (exhibits): " .. table.concat(placed, ", "))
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
-- get sky points above the glass instead. Runs right after Rooms, so the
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
	-- it has one, else the level's own slab (Shell builds it).
	local planFolder = folder:FindFirstChild("Plan")
	local base: Instance? = Workspace:FindFirstChild("Baseplate") or (planFolder and planFolder:FindFirstChild("Ground"))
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
	local portalNames: { [string]: number } = {}
	-- The lift's opening has its own doors and frame.
	local lift = folder:FindFirstChild("Elevator")
	local liftCF, liftSize
	if lift and lift:IsA("Model") then
		liftCF, liftSize = lift:GetBoundingBox()
	end
	-- In a fixed order (west to east, north to south), so numbered names come out the same every build.
	local doorways = CollectionService:GetTagged(DOORWAY_TAG)
	table.sort(doorways, function(a: Instance, b: Instance)
		local pa = if a:IsA("BasePart") then a.Position else Vector3.zero
		local pb = if b:IsA("BasePart") then b.Position else Vector3.zero
		return if math.abs(pa.X - pb.X) > 0.5 then pa.X < pb.X else pa.Z < pb.Z
	end)
	for _, doorway in doorways do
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
		local between: { string } = {} -- the rooms either side: the portal's stable name
		for _, s in { 1, -1 } do
			local out = n * s
			local faceDist = doorway.Size.Z / 2
			local here = roomAtPoint(c + out * (faceDist + 1) + Vector3.new(0, 1, 0))
			if not here then
				faceDist += T -- back-to-back walls: the face is one wall further out
				here = roomAtPoint(c + out * (faceDist + 1) + Vector3.new(0, 1, 0))
			end
			table.insert(between, if here then here.Name else "Outside")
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
		-- Named after the rooms it joins, so hand edits (LevelEdits) find it again
		-- after the layout shifts; a second opening between the same rooms gets a number.
		table.sort(between)
		local base = "Portal_" .. table.concat(between, "_")
		portalNames[base] = (portalNames[base] or 0) + 1
		model.Name = if portalNames[base] > 1 then base .. "_" .. portalNames[base] else base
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
-- Warehouse along its west side, nose to a roller shutter opened in the
-- north (outer) wall, rear doors swung open towards the room. Its cargo box is
-- sized from CarryConfig.MaxCarrySize, so every piece a player can carry fits
-- through the doors. Art dropped or thrown into the bed (the DropZone box) is
-- delivered. Props in the truck's way are moved aside (logged). "LOADING DOCK"
-- signs over the Warehouse's doors outside lead the way. Built from the
-- Warehouse's box (from the plan), so it follows the room.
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

	-- 1. The shutter opening in the north wall, at the west end.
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
	-- Shell builds the grid shell from MuseumPlan; Rooms fills every room from
	-- its module; the rest work on that.
	"Shell", "Elevator", "Rooms", "Doors", "Paintings", "HidingSpots", "Cameras",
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

-- Override LevelFeatures for the next builds (nil: back to LevelFeatures).
function LevelBuilder.Features(overrides: { [string]: boolean }?)
	featureOverrides = overrides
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
