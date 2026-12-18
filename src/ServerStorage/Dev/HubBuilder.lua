--!strict
--[[
	HubBuilder (dev tool, never required by the game)

	Builds the Hub Place into Workspace.Hub, from the command bar or MCP (Edit):

		require(game.ServerStorage.Source.Dev.HubBuilder:Clone()).Build()

	The museum's reception hall in the daytime: players spawn by the glass
	entrance (south) and walk up a long rug, past the front desk (west), the
	coat check (east) and a floor directory, to the elevator bank on the north
	wall under a lit "Chapter 1" banner.

	Each elevator is the Chapter 1 Elevator package (the same cab the round
	starts in), set into the north wall with its doors in the wall. One queue
	per elevator, for 1, 2, 3 and 4 players:
	  - the zone (a part tagged TeleportQueue: Place, MaxPlayers, Exit) is the
	    cab's inside only, so walking into the cab queues you;
	  - an invisible QueueWall in the doorway collides only with queued players
	    (collision groups, HubQueueService): once in, you stay in until the
	    group leaves or you press "Leave queue", which puts you at Exit, in the
	    hall in front of the doors;
	  - the door panels (Tags.HubElevatorDoor, ClosedCFrame / OpenCFrame) are
	    slid by HubElevatorController: open while waiting, shut just before
	    the group leaves;
	  - the "Sign" above the doors has a Status label kept live by
	    HubQueueController, and a roped lane on the floor in front.

	Furniture comes from the group packages (ids in Level/LevelAssets), loaded
	with InsertService and placed by pivot: front desk (LobbyIsland), benches,
	plants, the hall chandelier, ceiling lamps and sconces. Template tags are not
	restored here: the Hub runs none of the Chapter systems they drive.
	Rebuilding replaces Workspace.Hub and sets Lighting for a bright day.
]]

local InsertService = game:GetService("InsertService")
local Lighting = game:GetService("Lighting")
local PhysicsService = game:GetService("PhysicsService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local HubConfig = require(ReplicatedStorage.Source.Shared.HubConfig)
local LevelAssets = require(ServerStorage.Source.Level.LevelAssets)

local QUEUE_TAG: string = Tags.TeleportQueue
local DOOR_TAG: string = Tags.HubElevatorDoor

-- The hall: x -W/2..W/2, z -D/2 (north, elevators) .. D/2 (south, entrance).
local W, D, H, T = 132, 92, 28, 2
local NORTH, SOUTH, WEST, EAST = -D / 2, D / 2, -W / 2, W / 2

local MARBLE = Color3.fromRGB(232, 226, 214)
local INLAY = Color3.fromRGB(46, 58, 52)
local PLASTER = Color3.fromRGB(228, 219, 202)
local WOOD = Color3.fromRGB(96, 60, 38)
local BRASS = Color3.fromRGB(201, 164, 92)
local CEILING = Color3.fromRGB(240, 234, 222)
local VELVET = Color3.fromRGB(150, 28, 34)
local INK = Color3.fromRGB(40, 32, 26)
local DAYLIGHT = Color3.fromRGB(255, 244, 222)

-- Elevators in the north wall: centre x and group size. All go to Chapter 1.
local ELEVATORS = {
	{ x = -45, max = 1 },
	{ x = -15, max = 2 },
	{ x = 15, max = 3 },
	{ x = 45, max = 4 },
}
local ELEVATOR_PLACE = "Chapter1"
local DOOR_W, DOOR_H = 10, 10 -- the template's door opening
local FRONT = 18.6 -- template: front face 18 ahead of its pivot, doors at 17; +0.6 sinks the cab's ceiling edge into the wall (it would z-fight on its face)
local CAB = { centre = Vector3.new(0, 6, -5), size = Vector3.new(21, 12, 19) } -- inside, template space (front = -Z)

local function part(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, material: Enum.Material?): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cframe
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

-- A box between two corners.
local function box(parent: Instance, name: string, a: Vector3, b: Vector3, color: Color3, material: Enum.Material?): Part
	local lo, hi = a:Min(b), a:Max(b)
	return part(parent, name, hi - lo, CFrame.new((lo + hi) / 2), color, material)
end

local function deco(p: BasePart): BasePart
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	return p
end

-- A text board: one label per line { text, height share, font, colour }.
local function board(parent: Instance, name: string, size: Vector3, cframe: CFrame, color: Color3, lines: { { any } }): Part
	local p = part(parent, name, size, cframe, color, Enum.Material.Wood)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0.3
	gui.Parent = p
	local y = 0
	for _, line in lines do
		local label = Instance.new("TextLabel")
		label.Name = line[5] or "Line"
		label.Position = UDim2.fromScale(0.04, y)
		label.Size = UDim2.fromScale(0.92, line[2])
		label.BackgroundTransparency = 1
		label.Text = line[1]
		label.Font = line[3]
		label.TextColor3 = line[4]
		label.TextScaled = true
		label.Parent = gui
		y += line[2]
	end
	return p
end

---------------------------------------------------------------------------
-- Package templates (newest versions), cached for one build.
---------------------------------------------------------------------------
local cache: { [string]: Model } = {}

local function idOf(name: string): number?
	for _, set in LevelAssets :: any do
		if typeof(set) == "table" and typeof(set[name]) == "number" then
			return set[name]
		end
	end
	return nil
end

local function template(name: string): Model?
	if cache[name] then
		return cache[name]
	end
	local id = idOf(name)
	if not id then
		warn("HubBuilder: no package id for", name)
		return nil
	end
	local ok, result = pcall(InsertService.LoadAsset, InsertService, id)
	if not ok then
		warn("HubBuilder: couldn't load", name, result)
		return nil
	end
	local model = (result :: Instance):FindFirstChildWhichIsA("Model")
	if model then
		model.Parent = nil
		local link = model:FindFirstChildOfClass("PackageLink")
		if link then
			link:Destroy()
		end
		cache[name] = model
	end
	result:Destroy()
	return model
end

-- A copy of a package, its pivot (mount point, front = -Z) at cframe.
local function place(name: string, cframe: CFrame, parent: Instance): Model?
	local source = template(name)
	if not source then
		return nil
	end
	local model = source:Clone()
	model:PivotTo(cframe)
	model.Parent = parent
	return model
end

-- Facing: a CFrame at p whose front (-Z of the template) looks along dir.
local function facing(p: Vector3, dir: Vector3): CFrame
	return CFrame.lookAt(p, p + dir)
end

---------------------------------------------------------------------------
-- The room
---------------------------------------------------------------------------
local function shell(folder: Instance)
	local room = Instance.new("Model")
	room.Name = "Hall"
	room.Parent = folder

	-- Floor: cream marble with a dark border and a compass inlay under the skylight.
	box(room, "Floor", Vector3.new(WEST - T, -1, NORTH - T), Vector3.new(EAST + T, 0, SOUTH + T), MARBLE, Enum.Material.Marble)
	for _, e in {
		{ Vector3.new(WEST + 3, 0, NORTH + 3), Vector3.new(EAST - 3, 0.04, NORTH + 4.2) },
		{ Vector3.new(WEST + 3, 0, SOUTH - 4.2), Vector3.new(EAST - 3, 0.04, SOUTH - 3) },
		{ Vector3.new(WEST + 3, 0, NORTH + 3), Vector3.new(WEST + 4.2, 0.04, SOUTH - 3) },
		{ Vector3.new(EAST - 4.2, 0, NORTH + 3), Vector3.new(EAST - 3, 0.04, SOUTH - 3) },
	} do
		deco(box(room, "Inlay", e[1], e[2], INLAY, Enum.Material.Marble))
	end
	local compass = deco(part(room, "Compass", Vector3.new(0.05, 18, 18), CFrame.new(0, 0.02, 4) * CFrame.Angles(0, 0, math.pi / 2), INLAY, Enum.Material.Marble))
	compass.Shape = Enum.PartType.Cylinder
	local star = deco(part(room, "CompassStar", Vector3.new(0.06, 14, 14), CFrame.new(0, 0.03, 4) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal))
	star.Shape = Enum.PartType.Cylinder
	deco(part(room, "CompassCentre", Vector3.new(0.07, 10, 10), CFrame.new(0, 0.04, 4) * CFrame.Angles(0, 0, math.pi / 2), MARBLE, Enum.Material.Marble)).Shape =
		Enum.PartType.Cylinder

	-- North wall, cut around each elevator door (the cab sits behind it).
	local cuts = {}
	for _, e in ELEVATORS do
		table.insert(cuts, e.x)
	end
	table.sort(cuts)
	local x0 = WEST - T
	for _, cx in cuts do
		box(room, "WallN", Vector3.new(x0, 0, NORTH - T), Vector3.new(cx - DOOR_W / 2, H, NORTH), PLASTER, Enum.Material.Plaster)
		box(room, "WallN", Vector3.new(cx - DOOR_W / 2, DOOR_H, NORTH - T), Vector3.new(cx + DOOR_W / 2, H, NORTH), PLASTER, Enum.Material.Plaster)
		x0 = cx + DOOR_W / 2
	end
	box(room, "WallN", Vector3.new(x0, 0, NORTH - T), Vector3.new(EAST + T, H, NORTH), PLASTER, Enum.Material.Plaster)

	-- South wall: the glass entrance (x -8..8) and two tall windows each side.
	local openings = { { -8, 8, 0, 14 }, { -44, -32, 5, 20 }, { 32, 44, 5, 20 } }
	local xs = { WEST - T }
	for _, o in openings do
		table.insert(xs, o[1])
		table.insert(xs, o[2])
	end
	table.insert(xs, EAST + T)
	table.sort(xs)
	for i = 1, #xs - 1, 2 do
		box(room, "WallS", Vector3.new(xs[i], 0, SOUTH), Vector3.new(xs[i + 1], H, SOUTH + T), PLASTER, Enum.Material.Plaster)
	end
	for _, o in openings do
		if o[3] > 0 then
			box(room, "WallS", Vector3.new(o[1], 0, SOUTH), Vector3.new(o[2], o[3], SOUTH + T), PLASTER, Enum.Material.Plaster)
		end
		box(room, "WallS", Vector3.new(o[1], o[4], SOUTH), Vector3.new(o[2], H, SOUTH + T), PLASTER, Enum.Material.Plaster)
		local glass = box(room, "Glass", Vector3.new(o[1], o[3], SOUTH + 0.8), Vector3.new(o[2], o[4], SOUTH + 1.2), Color3.fromRGB(200, 225, 235), Enum.Material.Glass)
		glass.Transparency = 0.55
		glass.CastShadow = false
		-- Mullions and a brass frame.
		for _, x in { o[1], (o[1] + o[2]) / 2, o[2] } do
			box(room, "Mullion", Vector3.new(x - 0.3, o[3], SOUTH + 0.6), Vector3.new(x + 0.3, o[4], SOUTH + 1.4), BRASS, Enum.Material.Metal)
		end
		box(room, "Transom", Vector3.new(o[1], o[4] - 0.3, SOUTH + 0.6), Vector3.new(o[2], o[4] + 0.3, SOUTH + 1.4), BRASS, Enum.Material.Metal)
		-- Daylight outside: a bright backdrop that throws light in.
		local sky = deco(box(room, "Daylight", Vector3.new(o[1] - 2, o[3], SOUTH + 6), Vector3.new(o[2] + 2, o[4] + 2, SOUTH + 6.4), DAYLIGHT, Enum.Material.Neon))
		sky.Transparency = 0.1
		sky.CastShadow = false
		local light = Instance.new("SurfaceLight")
		light.Face = Enum.NormalId.Front
		light.Color = DAYLIGHT
		light.Brightness = 2.5
		light.Range = 40
		light.Angle = 80
		light.Shadows = true
		light.Parent = sky
		-- Sides and floor of the porch, so the gap doesn't show the void.
		box(room, "Porch", Vector3.new(o[1] - 2, -1, SOUTH + T), Vector3.new(o[2] + 2, 0, SOUTH + 6), Color3.fromRGB(190, 186, 176), Enum.Material.Concrete)
		box(room, "Porch", Vector3.new(o[1] - 2, 0, SOUTH + T), Vector3.new(o[1] - 1, o[4] + 2, SOUTH + 6), PLASTER, Enum.Material.Plaster)
		box(room, "Porch", Vector3.new(o[2] + 1, 0, SOUTH + T), Vector3.new(o[2] + 2, o[4] + 2, SOUTH + 6), PLASTER, Enum.Material.Plaster)
		box(room, "Porch", Vector3.new(o[1] - 2, o[4] + 1, SOUTH + T), Vector3.new(o[2] + 2, o[4] + 2, SOUTH + 6), PLASTER, Enum.Material.Plaster)
	end
	-- The entrance doors are shut (the museum's visitors arrive by spawn).
	box(room, "EntranceHandle", Vector3.new(-1.2, 3.5, SOUTH + 0.5), Vector3.new(-0.6, 5.5, SOUTH + 0.8), BRASS, Enum.Material.Metal)
	box(room, "EntranceHandle", Vector3.new(0.6, 3.5, SOUTH + 0.5), Vector3.new(1.2, 5.5, SOUTH + 0.8), BRASS, Enum.Material.Metal)

	box(room, "WallW", Vector3.new(WEST - T, 0, NORTH - T), Vector3.new(WEST, H, SOUTH + T), PLASTER, Enum.Material.Plaster)
	box(room, "WallE", Vector3.new(EAST, 0, NORTH - T), Vector3.new(EAST + T, H, SOUTH + T), PLASTER, Enum.Material.Plaster)

	-- Wainscot and brass crown, on every wall but the openings (thin skins inside the room).
	for _, w in {
		{ Vector3.new(WEST, 0, SOUTH - 0.3), Vector3.new(-8, 4, SOUTH) },
		{ Vector3.new(8, 0, SOUTH - 0.3), Vector3.new(EAST, 4, SOUTH) },
		{ Vector3.new(WEST, 0, NORTH), Vector3.new(WEST + 0.3, 4, SOUTH) },
		{ Vector3.new(EAST - 0.3, 0, NORTH), Vector3.new(EAST, 4, SOUTH) },
	} do
		deco(box(room, "Wainscot", w[1], w[2], WOOD, Enum.Material.Wood))
	end
	for _, w in {
		{ Vector3.new(WEST, H - 1, NORTH), Vector3.new(EAST, H - 0.4, NORTH + 0.4) },
		{ Vector3.new(WEST, H - 1, SOUTH - 0.4), Vector3.new(EAST, H - 0.4, SOUTH) },
		{ Vector3.new(WEST, H - 1, NORTH), Vector3.new(WEST + 0.4, H - 0.4, SOUTH) },
		{ Vector3.new(EAST - 0.4, H - 1, NORTH), Vector3.new(EAST, H - 0.4, SOUTH) },
	} do
		deco(box(room, "Crown", w[1], w[2], BRASS, Enum.Material.Metal))
	end

	-- Ceiling with a skylight over the compass (x -18..18, z -14..22).
	local sx0, sx1, sz0, sz1 = -18, 18, -14, 22
	box(room, "Ceiling", Vector3.new(WEST - T, H, NORTH - T), Vector3.new(EAST + T, H + T, sz0), CEILING)
	box(room, "Ceiling", Vector3.new(WEST - T, H, sz1), Vector3.new(EAST + T, H + T, SOUTH + T), CEILING)
	box(room, "Ceiling", Vector3.new(WEST - T, H, sz0), Vector3.new(sx0, H + T, sz1), CEILING)
	box(room, "Ceiling", Vector3.new(sx1, H, sz0), Vector3.new(EAST + T, H + T, sz1), CEILING)
	for _, w in {
		{ Vector3.new(sx0 - 1, H + T, sz0 - 1), Vector3.new(sx1 + 1, H + 6, sz0) },
		{ Vector3.new(sx0 - 1, H + T, sz1), Vector3.new(sx1 + 1, H + 6, sz1 + 1) },
		{ Vector3.new(sx0 - 1, H + T, sz0), Vector3.new(sx0, H + 6, sz1) },
		{ Vector3.new(sx1, H + T, sz0), Vector3.new(sx1 + 1, H + 6, sz1) },
	} do
		box(room, "SkylightWell", w[1], w[2], CEILING)
	end
	local pane = box(room, "Skylight", Vector3.new(sx0, H + 5.6, sz0), Vector3.new(sx1, H + 6, sz1), Color3.fromRGB(215, 235, 245), Enum.Material.Glass)
	pane.Transparency = 0.6
	pane.CastShadow = false
	for x = sx0 + 6, sx1 - 6, 6 do
		box(room, "SkylightBar", Vector3.new(x - 0.25, H + 5.2, sz0), Vector3.new(x + 0.25, H + 5.6, sz1), BRASS, Enum.Material.Metal)
	end
	for z = sz0 + 6, sz1 - 6, 6 do
		box(room, "SkylightBar", Vector3.new(sx0, H + 5.2, z - 0.25), Vector3.new(sx1, H + 5.6, z + 0.25), BRASS, Enum.Material.Metal)
	end

	-- Columns flanking the nave.
	for _, x in { -24, 24 } do
		for _, z in { -30, -4, 22 } do
			part(room, "ColumnBase", Vector3.new(4.4, 1.2, 4.4), CFrame.new(x, 0.6, z), PLASTER, Enum.Material.Marble)
			local shaft = part(room, "Column", Vector3.new(H - 2.4, 3.2, 3.2), CFrame.new(x, H / 2, z) * CFrame.Angles(0, 0, math.pi / 2), MARBLE, Enum.Material.Marble)
			shaft.Shape = Enum.PartType.Cylinder
			part(room, "ColumnCap", Vector3.new(4.4, 1.2, 4.4), CFrame.new(x, H - 0.6, z), BRASS, Enum.Material.Metal)
		end
	end

	-- The rug from the entrance to the elevator bank.
	deco(box(room, "Rug", Vector3.new(-6, 0, NORTH + 14), Vector3.new(6, 0.08, SOUTH - 2), VELVET, Enum.Material.Fabric))
	for _, x in { -6, 6 } do
		deco(box(room, "RugEdge", Vector3.new(x - 0.3, 0, NORTH + 14), Vector3.new(x + 0.3, 0.1, SOUTH - 2), BRASS, Enum.Material.Fabric))
	end
	return room
end

---------------------------------------------------------------------------
-- Elevators
---------------------------------------------------------------------------
local function stanchion(parent: Instance, at: Vector3): Vector3
	part(parent, "PostBase", Vector3.new(1.4, 0.2, 1.4), CFrame.new(at + Vector3.new(0, 0.1, 0)), BRASS, Enum.Material.Metal).Shape = Enum.PartType.Cylinder
	local post = part(parent, "Post", Vector3.new(3.2, 0.35, 0.35), CFrame.new(at + Vector3.new(0, 1.7, 0)) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal)
	post.Shape = Enum.PartType.Cylinder
	part(parent, "PostTop", Vector3.new(0.6, 0.6, 0.6), CFrame.new(at + Vector3.new(0, 3.4, 0)), BRASS, Enum.Material.Metal).Shape = Enum.PartType.Ball
	return at + Vector3.new(0, 3.1, 0)
end

local function rope(parent: Instance, a: Vector3, b: Vector3)
	local mid = (a + b) / 2 - Vector3.new(0, 0.5, 0) -- a little sag
	for _, seg in { { a, mid }, { mid, b } } do
		local length = (seg[2] - seg[1]).Magnitude
		local r = part(parent, "Rope", Vector3.new(0.25, 0.25, length), CFrame.lookAt((seg[1] + seg[2]) / 2, seg[2]), VELVET, Enum.Material.Fabric)
		r.CanCollide = false
		r.CastShadow = false
	end
end

local function elevator(folder: Instance, row: { x: number, max: number }): Model
	local model = Instance.new("Model")
	model.Name = string.format("Queue_%s_%d", ELEVATOR_PLACE, row.max)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.Parent = folder

	-- The cab behind the wall, its front flush with the hall side of the wall.
	local pivot = facing(Vector3.new(row.x, 0, NORTH - FRONT), Vector3.zAxis)
	local cab = place("Elevator", pivot, model)
	if cab then
		cab.Name = "Elevator"
		for _, d in cab:GetDescendants() do
			if d:IsA("BasePart") and d.Name:match("^ElevatorDoor") then
				local sign = d:GetAttribute("SlideSign")
				local travel = d.Size.X
				d:SetAttribute("ClosedCFrame", d.CFrame)
				d:SetAttribute("OpenCFrame", d.CFrame + d.CFrame.RightVector * ((if typeof(sign) == "number" then sign else 1) * travel))
				d:SetAttribute("Queue", model.Name)
				d:AddTag(DOOR_TAG)
				d.CFrame = d:GetAttribute("OpenCFrame") :: CFrame -- open until the client says otherwise
			elseif d:IsA("BasePart") and (d.Name == "ElevatorZone" or d.Name:match("^AmbienceZone")) then
				d:Destroy() -- Chapter-only zones
			end
		end
	end

	-- Brass door surround and the floor dial over it.
	local face = NORTH + 0.2
	for _, side in { -1, 1 } do
		part(model, "Surround", Vector3.new(1, DOOR_H + 1, 0.6), CFrame.new(row.x + side * (DOOR_W / 2 + 0.5), (DOOR_H + 1) / 2, face), BRASS, Enum.Material.Metal)
	end
	part(model, "Surround", Vector3.new(DOOR_W + 2, 1, 0.6), CFrame.new(row.x, DOOR_H + 0.5, face), BRASS, Enum.Material.Metal)
	local dial = part(model, "Dial", Vector3.new(0.3, 3, 3), CFrame.new(row.x, DOOR_H + 3, face) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, 0, 0), BRASS, Enum.Material.Metal)
	dial.Shape = Enum.PartType.Cylinder
	dial.CFrame = CFrame.new(row.x, DOOR_H + 2.8, face) * CFrame.Angles(0, math.pi / 2, 0)
	part(model, "DialNeedle", Vector3.new(0.15, 1.2, 0.1), CFrame.new(row.x, DOOR_H + 3.2, face + 0.25) * CFrame.Angles(0, 0, math.rad(-35)), INK, Enum.Material.Metal)
	-- Call button panel beside the doors.
	local plate = part(model, "CallPanel", Vector3.new(1, 2, 0.2), CFrame.new(row.x + DOOR_W / 2 + 2, 4.5, face), BRASS, Enum.Material.Metal)
	local button = part(model, "CallButton", Vector3.new(0.4, 0.4, 0.15), plate.CFrame * CFrame.new(0, 0.2, 0.15), Color3.fromRGB(255, 190, 110), Enum.Material.Neon)
	button.Shape = Enum.PartType.Ball

	-- Sign over the doors: group size, with the live Status line (HubQueueController).
	local title = if row.max == 1 then "1 PLAYER" else row.max .. " PLAYERS"
	board(model, "Sign", Vector3.new(12, 3.6, 0.4), facing(Vector3.new(row.x, DOOR_H + 6.4, face + 0.1), Vector3.zAxis), INK, {
		{ title, 0.5, Enum.Font.Antique, BRASS, "Title" },
		{ string.format("0/%d", row.max), 0.42, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214), "Status" },
	})

	-- Roped lane in front of the doors with the group size on the floor.
	local laneZ0, laneZ1 = NORTH + 1.5, NORTH + 11
	for _, side in { -1, 1 } do
		local x = row.x + side * 6.5
		local a = stanchion(model, Vector3.new(x, 0, laneZ1))
		local b = stanchion(model, Vector3.new(x, 0, (laneZ0 + laneZ1) / 2 + 1))
		rope(model, a, b)
	end
	local mat = deco(part(model, "Mat", Vector3.new(8, 0.06, 11), CFrame.new(row.x, 0.03, NORTH + 6) * CFrame.Angles(0, -math.pi / 2, 0), INLAY, Enum.Material.Fabric))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Top
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 24
	gui.LightInfluence = 0.6
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = string.rep("●", row.max) .. "\n" .. title
	label.TextColor3 = BRASS
	label.Font = Enum.Font.Antique
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = mat

	-- The queue zone: the cab's inside only.
	local zoneCf = pivot * CFrame.new(CAB.centre)
	local zone = part(model, model.Name, CAB.size, zoneCf, Color3.fromRGB(120, 220, 140))
	zone.Transparency = 1
	zone.CanCollide = false
	zone.CanQuery = true -- ZoneRoot's overlap queries need it
	zone.CanTouch = false
	zone.CastShadow = false
	local exit = Vector3.new(row.x, 3, NORTH + 7)
	zone:SetAttribute("Place", ELEVATOR_PLACE)
	zone:SetAttribute("MaxPlayers", row.max)
	zone:SetAttribute("Exit", CFrame.lookAt(exit, exit + Vector3.zAxis))
	zone:AddTag(QUEUE_TAG)
	model.PrimaryPart = zone

	-- The only way out of the cab is the doorway: a wall there that only queued players hit.
	local wall = part(model, "QueueWall", Vector3.new(DOOR_W + 1, DOOR_H + 2, 0.6), CFrame.new(row.x, (DOOR_H + 2) / 2, NORTH - T - 0.4), Color3.fromRGB(120, 220, 140))
	wall.Transparency = 1
	wall.CanQuery = false
	wall.CanTouch = false
	wall.CastShadow = false
	wall.CollisionGroup = HubConfig.WallGroup

	-- Flush trim on the wall: the sconces beside it would graze it into long shadows.
	for _, child in model:GetChildren() do
		if child:IsA("BasePart") and (child.Name:match("^Surround") or child.Name:match("^Dial") or child.Name:match("^Call") or child.Name == "Sign") then
			child.CastShadow = false
		end
	end
	return model
end

---------------------------------------------------------------------------
-- Furnishing
---------------------------------------------------------------------------
local function reception(folder: Instance)
	local desk = Instance.new("Model")
	desk.Name = "Reception"
	desk.Parent = folder
	-- Front desk (the museum lobby's island desk) facing the nave, its sign on the wall behind.
	place("LobbyIsland", facing(Vector3.new(-46, 0, 2), Vector3.xAxis), desk)
	board(desk, "ReceptionSign", Vector3.new(18, 3, 0.4), facing(Vector3.new(WEST + 0.4, 17, 2), Vector3.xAxis), INK, {
		{ "RECEPTION", 0.62, Enum.Font.Antique, BRASS },
		{ "Welcome to the String Bean Museum", 0.3, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
	})
	-- Brochure rack beside the desk.
	local rack = box(desk, "BrochureRack", Vector3.new(-40.5, 0, 15), Vector3.new(-37.5, 5, 16.2), WOOD, Enum.Material.Wood)
	for i = 0, 2 do
		for j = 0, 1 do
			local colors = { Color3.fromRGB(200, 70, 60), Color3.fromRGB(60, 110, 170), Color3.fromRGB(230, 190, 80) }
			part(desk, "Brochure", Vector3.new(0.8, 1.1, 0.12), rack.CFrame * CFrame.new(-0.7 + j * 1.4, -1 + i * 1.4, 0.7) * CFrame.Angles(math.rad(-12), 0, 0), colors[i + 1], Enum.Material.SmoothPlastic)
		end
	end

	-- Ticket window: a booth in the south-west corner.
	local booth = Instance.new("Model")
	booth.Name = "Tickets"
	booth.Parent = folder
	box(booth, "BoothWall", Vector3.new(WEST, 0, 24), Vector3.new(WEST + 12, 12, 25), WOOD, Enum.Material.Wood)
	box(booth, "Counter", Vector3.new(WEST + 11, 0, 25), Vector3.new(WEST + 12, 3.6, 38), WOOD, Enum.Material.Wood)
	box(booth, "CounterTop", Vector3.new(WEST + 10.6, 3.6, 24.6), Vector3.new(WEST + 12.6, 3.9, 38.4), Color3.fromRGB(60, 54, 50), Enum.Material.Marble)
	local screen = box(booth, "Screen", Vector3.new(WEST + 11.4, 3.9, 25), Vector3.new(WEST + 11.6, 10, 38), Color3.fromRGB(210, 230, 235), Enum.Material.Glass)
	screen.Transparency = 0.6
	box(booth, "BoothHeader", Vector3.new(WEST + 11, 10, 25), Vector3.new(WEST + 12, 12, 38), WOOD, Enum.Material.Wood)
	box(booth, "BoothWall", Vector3.new(WEST, 0, 38), Vector3.new(WEST + 12, 12, 39), WOOD, Enum.Material.Wood)
	box(booth, "BoothRoof", Vector3.new(WEST, 12, 24), Vector3.new(WEST + 12.6, 12.6, 39), WOOD, Enum.Material.Wood)
	board(booth, "TicketSign", Vector3.new(10, 2.4, 0.4), facing(Vector3.new(WEST + 12.8, 14, 31.5), Vector3.xAxis), INK, {
		{ "TICKETS", 0.65, Enum.Font.Antique, BRASS },
		{ "Admission free tonight", 0.3, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
	})
	place("CeilingLamp", CFrame.new(WEST + 6, 12, 31.5) * CFrame.Angles(0, 0, 0), booth)

	-- Coat check: an alcove on the east wall with a counter and a rail of coats.
	local coats = Instance.new("Model")
	coats.Name = "CoatCheck"
	coats.Parent = folder
	local cx0, cz0, cz1 = EAST - 14, 0, 22
	box(coats, "AlcoveWall", Vector3.new(cx0, 0, cz0 - 1), Vector3.new(EAST, 12, cz0), WOOD, Enum.Material.Wood)
	box(coats, "AlcoveWall", Vector3.new(cx0, 0, cz1), Vector3.new(EAST, 12, cz1 + 1), WOOD, Enum.Material.Wood)
	box(coats, "AlcoveHeader", Vector3.new(cx0, 10, cz0), Vector3.new(cx0 + 1, 12, cz1), WOOD, Enum.Material.Wood)
	box(coats, "AlcoveRoof", Vector3.new(cx0, 12, cz0 - 1), Vector3.new(EAST, 12.6, cz1 + 1), WOOD, Enum.Material.Wood)
	box(coats, "Counter", Vector3.new(cx0, 0, cz0 + 2), Vector3.new(cx0 + 1.2, 3.6, cz1 - 2), WOOD, Enum.Material.Wood)
	box(coats, "Counter", Vector3.new(cx0, 0, cz0), Vector3.new(cx0 + 1.2, 3.6, cz0 + 2), WOOD, Enum.Material.Wood)
	box(coats, "CounterTop", Vector3.new(cx0 - 0.4, 3.6, cz0), Vector3.new(cx0 + 1.6, 3.9, cz1), Color3.fromRGB(60, 54, 50), Enum.Material.Marble)
	local bell = part(coats, "Bell", Vector3.new(0.7, 0.5, 0.7), CFrame.new(cx0 + 0.6, 4.15, (cz0 + cz1) / 2), BRASS, Enum.Material.Metal)
	bell.Shape = Enum.PartType.Ball
	local railX = EAST - 4
	local rail = part(coats, "Rail", Vector3.new(cz1 - cz0 - 2, 0.25, 0.25), CFrame.new(railX, 8.5, (cz0 + cz1) / 2) * CFrame.Angles(0, math.pi / 2, 0) * CFrame.Angles(0, 0, 0), BRASS, Enum.Material.Metal)
	rail.Shape = Enum.PartType.Cylinder
	local rng = Random.new(41)
	local palette = { Color3.fromRGB(60, 52, 46), Color3.fromRGB(110, 30, 34), Color3.fromRGB(36, 48, 70), Color3.fromRGB(150, 120, 80), Color3.fromRGB(70, 80, 60) }
	for z = cz0 + 2, cz1 - 2, 1.3 do
		local length = rng:NextNumber(3.6, 5)
		local coat = part(coats, "Coat", Vector3.new(2.2, length, 0.6), CFrame.new(railX + rng:NextNumber(-0.2, 0.2), 8.3 - length / 2, z) * CFrame.Angles(0, math.pi / 2 + rng:NextNumber(-0.15, 0.15), 0), palette[rng:NextInteger(1, #palette)], Enum.Material.Fabric)
		coat.CanCollide = false
		part(coats, "Hanger", Vector3.new(1.8, 0.15, 0.15), CFrame.new(coat.Position.X, 8.35, z) * CFrame.Angles(0, math.pi / 2, 0), WOOD, Enum.Material.Wood).CanCollide = false
	end
	board(coats, "CoatSign", Vector3.new(12, 2.4, 0.4), facing(Vector3.new(cx0 - 0.2, 14, (cz0 + cz1) / 2), -Vector3.xAxis), INK, {
		{ "COAT CHECK", 0.65, Enum.Font.Antique, BRASS },
		{ "Leave your things. Keep your ticket.", 0.3, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
	})
	place("CeilingLamp", CFrame.new(EAST - 7, 12, (cz0 + cz1) / 2), coats)
end

local function signage(folder: Instance)
	local signs = Instance.new("Model")
	signs.Name = "Signage"
	signs.Parent = folder
	-- The banner over the elevator bank, lit from below.
	local chapter = Places.Get(ELEVATOR_PLACE)
	local banner = board(signs, "Banner", Vector3.new(70, 5, 0.5), facing(Vector3.new(0, H - 5, NORTH + 0.35), Vector3.zAxis), INK, {
		{ if chapter then string.upper((chapter.Name:gsub(":", ""))) else "CHAPTER 1", 0.62, Enum.Font.Antique, BRASS },
		{ "THE GALLERIES  ·  take the lift for your group size", 0.3, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
	})
	local glow = deco(part(signs, "BannerGlow", Vector3.new(70, 0.3, 0.6), banner.CFrame * CFrame.new(0, -2.7, -0.5), Color3.fromRGB(255, 214, 150), Enum.Material.Neon))
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Top
	light.Color = Color3.fromRGB(255, 214, 150)
	light.Brightness = 1.2
	light.Range = 8
	light.Parent = glow
	deco(part(signs, "BannerFrame", Vector3.new(71, 5.8, 0.3), banner.CFrame * CFrame.new(0, 0, 0.15), BRASS, Enum.Material.Metal))

	-- Floor directory near the entrance, facing the spawn.
	local at = Vector3.new(11, 0, 30)
	part(signs, "DirectoryPost", Vector3.new(0.6, 4, 0.6), CFrame.new(at + Vector3.new(0, 2, 0)), BRASS, Enum.Material.Metal)
	part(signs, "DirectoryFoot", Vector3.new(3, 0.3, 1.6), CFrame.new(at + Vector3.new(0, 0.15, 0)), BRASS, Enum.Material.Metal)
	board(signs, "Directory", Vector3.new(6, 7, 0.4), CFrame.lookAt(at + Vector3.new(0, 7, 0), at + Vector3.new(0, 7, 10)), INK, {
		{ "DIRECTORY", 0.14, Enum.Font.Antique, BRASS },
		{ "↑  Elevators: Chapter 1", 0.12, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
		{ "     The Galleries, all floors", 0.1, Enum.Font.Gotham, Color3.fromRGB(200, 190, 170) },
		{ "←  Reception  ·  Tickets", 0.12, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
		{ "→  Coat check", 0.12, Enum.Font.GothamMedium, Color3.fromRGB(240, 232, 214) },
		{ "Groups of 1 to 4: wait inside", 0.1, Enum.Font.Gotham, Color3.fromRGB(200, 190, 170) },
		{ "the lift for your group size.", 0.1, Enum.Font.Gotham, Color3.fromRGB(200, 190, 170) },
	})

	-- The museum's name over the entrance, inside.
	board(signs, "MuseumName", Vector3.new(26, 3, 0.4), facing(Vector3.new(0, 18, SOUTH - 0.25), -Vector3.zAxis), INK, {
		{ "STRING BEAN MUSEUM", 0.7, Enum.Font.Antique, BRASS },
		{ "est. 1887", 0.28, Enum.Font.Gotham, Color3.fromRGB(240, 232, 214) },
	})
end

local function furnish(folder: Instance)
	local props = Instance.new("Model")
	props.Name = "Props"
	props.Parent = folder
	-- Benches along the nave, facing in, between the columns.
	for _, x in { -24, 24 } do
		for _, z in { -17, 9 } do
			place("LobbyBench", facing(Vector3.new(x, 0, z), Vector3.new(-math.sign(x), 0, 0)), props)
		end
	end
	-- Plants: palms by the entrance, big pots in the corners and between elevators.
	for _, x in { -18, 18 } do
		place("Palm_A", facing(Vector3.new(x, 0, SOUTH - 7), -Vector3.zAxis), props)
	end
	for _, p in {
		Vector3.new(WEST + 4, 0, NORTH + 4),
		Vector3.new(EAST - 4, 0, NORTH + 4),
		Vector3.new(-30, 0, NORTH + 3),
		Vector3.new(0, 0, NORTH + 3),
		Vector3.new(30, 0, NORTH + 3),
		Vector3.new(WEST + 4, 0, SOUTH - 4),
		Vector3.new(EAST - 4, 0, SOUTH - 4),
		Vector3.new(EAST - 4, 0, -10),
	} do
		place("Pot_PlantLarge", facing(p, Vector3.zAxis), props)
	end
	-- Seating by the coat check.
	place("GalleryBench", facing(Vector3.new(EAST - 20, 0, 34), -Vector3.xAxis), props)
	place("GalleryBench", facing(Vector3.new(WEST + 20, 0, -22), Vector3.xAxis), props)

	-- Light: chandeliers over the nave, ceiling lamps over the aisles, sconces on the walls.
	local lights = Instance.new("Model")
	lights.Name = "Lights"
	lights.Parent = folder
	for _, z in { -26, 34 } do
		place("Chandelier_Hall", CFrame.new(0, H, z), lights)
	end
	for _, x in { -46, -34, 34, 46 } do
		for _, z in { -30, -10, 10, 30 } do
			place("CeilingLamp", CFrame.new(x, H, z), lights)
		end
	end
	for _, x in { -30, 0, 30 } do
		place("Sconce_Brass", facing(Vector3.new(x, 9, NORTH), Vector3.zAxis), lights)
	end
	for _, z in { -30, -14, 18 } do
		place("Sconce_Brass", facing(Vector3.new(WEST, 9, z), Vector3.xAxis), lights)
		place("Sconce_Brass", facing(Vector3.new(EAST, 9, z), -Vector3.xAxis), lights)
	end
	for _, d in lights:GetDescendants() do
		if d:IsA("Light") then
			-- The chandeliers' candles would throw the columns onto the elevator wall.
			d.Shadows = d:FindFirstAncestor("Chandelier_Hall") == nil
			d.Brightness *= 1.4
		end
	end
end

-- A bright afternoon; the skylight and windows do the rest.
local function daylight()
	Lighting.ClockTime = 12.5
	Lighting.GeographicLatitude = 15
	Lighting.Brightness = 2.4
	Lighting.Ambient = Color3.fromRGB(92, 86, 78)
	Lighting.OutdoorAmbient = Color3.fromRGB(150, 146, 138)
	Lighting.EnvironmentDiffuseScale = 1
	Lighting.EnvironmentSpecularScale = 0.6
	Lighting.ExposureCompensation = 0.2
	Lighting.GlobalShadows = true
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") then
			child.Density = 0.25
			child.Haze = 0.5
			child.Color = Color3.fromRGB(220, 226, 230)
			child.Decay = Color3.fromRGB(150, 160, 170)
		end
	end
end

local HubBuilder = {}

function HubBuilder.Build(): string
	local old = Workspace:FindFirstChild("Hub")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Hub"
	shell(folder)
	-- Queue walls collide only with queued players; register the groups in this place too.
	for _, name in { HubConfig.WallGroup, HubConfig.QueuedGroup } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(HubConfig.WallGroup, group.name, group.name == HubConfig.QueuedGroup)
	end
	for _, row in ELEVATORS do
		elevator(folder, row)
	end
	reception(folder)
	signage(folder)
	furnish(folder)
	daylight()

	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = facing(Vector3.new(0, 0.5, SOUTH - 10), -Vector3.zAxis)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Duration = 0
	spawn.Parent = folder
	folder.Parent = Workspace
	table.clear(cache)
	return string.format("Hub: %d instances, %d elevators", #folder:GetDescendants(), #ELEVATORS)
end

return HubBuilder
