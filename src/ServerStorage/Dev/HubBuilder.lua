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

	The best-restoration leaderboard hangs on the east wall north of the coat check:
	a dark panel (Tags.Leaderboard; LeaderboardController draws the names on
	its Front face) in a brass frame under a picture light.
	HubBuilder.Leaderboard() adds or replaces just that board in an existing
	Workspace.Hub, without rebuilding the rest.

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
local GLASS_TINT = Color3.fromRGB(150, 170, 190)
local RAIN_TEXTURE = "rbxassetid://118141077671559" -- Storm Rain Streak (assets/textures/RainStreak.png)

-- Window panes made by shell(), wired to the storm by storm().
local PANES: { BasePart } = {}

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
		-- Floor decorations each get their own height (no two tops within 0.03), or they z-fight:
		-- floor 0 < side inlays 0.07 < end inlays / compass 0.1 < star 0.13 < mats, centre 0.16 < rug 0.2 < rug edge 0.24.
		{ Vector3.new(WEST + 3, 0, NORTH + 3), Vector3.new(EAST - 3, 0.1, NORTH + 4.2) },
		{ Vector3.new(WEST + 3, 0, SOUTH - 4.2), Vector3.new(EAST - 3, 0.1, SOUTH - 3) },
		{ Vector3.new(WEST + 3, 0, NORTH + 3), Vector3.new(WEST + 4.2, 0.07, SOUTH - 3) },
		{ Vector3.new(EAST - 4.2, 0, NORTH + 3), Vector3.new(EAST - 3, 0.07, SOUTH - 3) },
	} do
		deco(box(room, "Inlay", e[1], e[2], INLAY, Enum.Material.Marble))
	end
	local compass = deco(part(room, "Compass", Vector3.new(0.1, 18, 18), CFrame.new(0, 0.05, 4) * CFrame.Angles(0, 0, math.pi / 2), INLAY, Enum.Material.Marble))
	compass.Shape = Enum.PartType.Cylinder
	local star = deco(part(room, "CompassStar", Vector3.new(0.13, 14, 14), CFrame.new(0, 0.065, 4) * CFrame.Angles(0, 0, math.pi / 2), BRASS, Enum.Material.Metal))
	star.Shape = Enum.PartType.Cylinder
	deco(part(room, "CompassCentre", Vector3.new(0.16, 10, 10), CFrame.new(0, 0.08, 4) * CFrame.Angles(0, 0, math.pi / 2), MARBLE, Enum.Material.Marble)).Shape =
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
		local glass = box(room, "Glass", Vector3.new(o[1], o[3], SOUTH + 0.8), Vector3.new(o[2], o[4], SOUTH + 1.2), Color3.fromRGB(200, 225, 235), Enum.Material.SmoothPlastic)
		-- Not Glass material: it hides particles behind it, and the rain is behind it.
		glass.Transparency = 0.82
		glass.Reflectance = 0.08
		glass.CastShadow = false
		-- Mullions and a brass frame.
		for _, x in { o[1], (o[1] + o[2]) / 2, o[2] } do
			box(room, "Mullion", Vector3.new(x - 0.3, o[3], SOUTH + 0.6), Vector3.new(x + 0.3, o[4], SOUTH + 1.4), BRASS, Enum.Material.Metal)
		end
		box(room, "Transom", Vector3.new(o[1], o[4] - 0.3, SOUTH + 0.6), Vector3.new(o[2], o[4] + 0.3, SOUTH + 1.4), BRASS, Enum.Material.Metal)
		-- A stone sill outside; the storm (stormGlass) uses the pane itself.
		if o[3] > 0 then -- not under the entrance doors, where it would sit flush with the plaza
			box(room, "SillOut", Vector3.new(o[1] - 0.6, o[3] - 0.4, SOUTH + T), Vector3.new(o[2] + 0.6, o[3], SOUTH + T + 0.8), Color3.fromRGB(170, 166, 158), Enum.Material.Limestone)
		end
		table.insert(PANES, glass)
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
	local pane = box(room, "Skylight", Vector3.new(sx0, H + 5.6, sz0), Vector3.new(sx1, H + 6, sz1), Color3.fromRGB(215, 235, 245), Enum.Material.SmoothPlastic)
	pane.Transparency = 0.8 -- SmoothPlastic, not Glass: the rain and splashes above must show through
	pane.Reflectance = 0.08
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
	deco(box(room, "Rug", Vector3.new(-6, 0, NORTH + 14), Vector3.new(6, 0.2, SOUTH - 2), VELVET, Enum.Material.Fabric))
	for _, x in { -6, 6 } do
		deco(box(room, "RugEdge", Vector3.new(x - 0.3, 0, NORTH + 14), Vector3.new(x + 0.3, 0.24, SOUTH - 2), BRASS, Enum.Material.Fabric))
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
	local mat = deco(part(model, "Mat", Vector3.new(8, 0.16, 11), CFrame.new(row.x, 0.08, NORTH + 6) * CFrame.Angles(0, -math.pi / 2, 0), INLAY, Enum.Material.Fabric))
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

-- The best-restoration leaderboard on the east wall, north of the coat check, centred
-- between the two brass sconces (z -30 and -14).
local function leaderboard(folder: Instance)
	local old = folder:FindFirstChild("Leaderboard")
	if old then
		old:Destroy()
	end
	local model = Instance.new("Model")
	model.Name = "Leaderboard"
	local size = Vector3.new(12, 14, 0.4)
	local at = Vector3.new(EAST - 0.5, 10.5, -22)
	-- The brass frame behind, then the dark panel the names are drawn on.
	part(model, "Frame", size + Vector3.new(0.8, 0.8, -0.1), facing(at + Vector3.new(0.15, 0, 0), -Vector3.xAxis), BRASS, Enum.Material.Metal)
	local panel = part(model, "Board", size, facing(at, -Vector3.xAxis), Color3.fromRGB(22, 19, 16), Enum.Material.Wood)
	panel:AddTag(Tags.Leaderboard)
	-- A brass picture light over it.
	deco(part(model, "LampArm", Vector3.new(0.3, 0.3, 1.4), CFrame.new(EAST - 0.9, at.Y + size.Y / 2 + 1.2, at.Z) * CFrame.Angles(0, math.pi / 2, 0), BRASS, Enum.Material.Metal))
	local shade = deco(part(model, "LampShade", Vector3.new(7, 0.5, 0.8), CFrame.new(EAST - 1.6, at.Y + size.Y / 2 + 1, at.Z) * CFrame.Angles(0, math.pi / 2, 0), BRASS, Enum.Material.Metal))
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Angle = 80
	light.Brightness = 1.6
	light.Range = 16
	light.Color = Color3.fromRGB(255, 220, 170)
	light.Shadows = false
	light.Parent = shade
	model.Parent = folder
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

---------------------------------------------------------------------------
-- The storm: the Chapter 1 contract (StormService / StormController, shared)
---------------------------------------------------------------------------
local function hidden(p: BasePart): BasePart
	p.Transparency = 1
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	return p
end

-- The flash lives on its own invisible part (a light on the glass would be
-- shadowed by the glass); the tagged part points at it with ObjectValue "Flash".
local function flashSource(owner: BasePart, parent: Instance, cf: CFrame, range: number, angle: number)
	local source = hidden(part(parent, "FlashSource", Vector3.new(0.2, 0.2, 0.2), cf, GLASS_TINT))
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

local function rainAttachment(owner: BasePart, at: Vector3)
	local rain = Instance.new("Attachment")
	rain.Name = "Rain"
	rain.Parent = owner -- parent first: WorldPosition on a loose attachment lands at double the offset
	rain.WorldPosition = at
end

-- An invisible RainEmitter part: StormController fades its ParticleEmitter in
-- near the camera. "Rain" emitters run at StormConfig.ParticleRate; others
-- (drips, splashes) at their own Rate.
local function emitterPart(parent: Instance, name: string, cf: CFrame, size: Vector3): BasePart
	local p = hidden(part(parent, name, size, cf, GLASS_TINT))
	p:SetAttribute("Room", "Hub")
	p:AddTag(Tags.RainEmitter)
	return p
end

local function rainfall(parent: Instance, cf: CFrame, size: Vector3, fall: number?)
	local p = emitterPart(parent, "RainEmitter", cf, size)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Rain"
	e.Enabled = false
	e.EmissionDirection = Enum.NormalId.Bottom
	e.Speed = NumberRange.new(42, 52)
	e.Lifetime = NumberRange.new(0.8, 1.1)
	e.Rate = 320
	e.Texture = RAIN_TEXTURE
	e.Size = NumberSequence.new(0.35)
	e.Squash = NumberSequence.new(-3) -- stretched tall, along the fall
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Color = ColorSequence.new(Color3.fromRGB(215, 228, 248))
	e.Transparency = NumberSequence.new(0.1)
	e.LightEmission = 0.7 -- as in Chapter 1: readable against dark streets
	e.Brightness = 2.5
	e.Acceleration = Vector3.new(0, -20, 0)
	if fall then
		-- Particles pass through everything: over glass they must die just above it.
		e.Speed = NumberRange.new(46)
		e.Acceleration = Vector3.zero
		e.Lifetime = NumberRange.new(fall / 46 * 0.85, fall / 46)
	end
	e.Parent = p
end

-- Drops running down the outside of a pane. A part's emitter spawns particles
-- on its EmissionDirection face, so they start across the street-side face
-- (Back = +Z) and slide down, dying before they leave the glass.
local function drips(parent: Instance, pane: BasePart)
	local face = pane.CFrame * CFrame.new(0, 0, pane.Size.Z / 2 + 0.06) -- the street side (+Z)
	local p = emitterPart(parent, "RainDrips", face, Vector3.new(pane.Size.X - 0.8, pane.Size.Y - 1, 0.05))
	local e = Instance.new("ParticleEmitter")
	e.Name = "Drips"
	e.Enabled = false
	e.EmissionDirection = Enum.NormalId.Back
	e.Speed = NumberRange.new(0.02, 0.1) -- barely off the glass; gravity does the rest
	e.Lifetime = NumberRange.new(0.7, 1.5)
	e.Rate = pane.Size.X * pane.Size.Y * 0.55
	e.Texture = RAIN_TEXTURE
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.16), NumberSequenceKeypoint.new(1, 0.24) })
	e.Squash = NumberSequence.new(-1.6)
	e.Orientation = Enum.ParticleOrientation.VelocityParallel
	e.Color = ColorSequence.new(Color3.fromRGB(225, 235, 248))
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.05), NumberSequenceKeypoint.new(0.8, 0.3), NumberSequenceKeypoint.new(1, 1) })
	e.LightEmission = 0.45
	e.Brightness = 2
	e.Acceleration = Vector3.new(0, -3, 0) -- at most ~3.5 studs of slide in a drop's life
	e.Drag = 0.5
	e.Parent = p
end

local function splashes(parent: Instance, cf: CFrame, size: Vector3)
	local p = emitterPart(parent, "RainSplash", cf, size)
	local e = Instance.new("ParticleEmitter")
	e.Name = "Splash"
	e.Enabled = false
	e.EmissionDirection = Enum.NormalId.Top
	e.Speed = NumberRange.new(3, 7)
	e.SpreadAngle = Vector2.new(55, 55)
	e.Lifetime = NumberRange.new(0.15, 0.3)
	e.Rate = 260
	e.Texture = RAIN_TEXTURE -- squat: a droplet
	e.Size = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.12), NumberSequenceKeypoint.new(1, 0.03) })
	e.Color = ColorSequence.new(Color3.fromRGB(200, 215, 235))
	e.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.35), NumberSequenceKeypoint.new(1, 1) })
	e.LightEmission = 0.3
	e.Brightness = 1
	e.Acceleration = Vector3.new(0, -50, 0)
	e.Parent = p
end

local function storm(folder: Instance)
	local weather = Instance.new("Model")
	weather.Name = "Storm"
	weather.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	weather.Parent = folder
	-- Every south pane is a storm window: a flash aimed in, rain on the glass,
	-- drips down it, and the downpour outside.
	for _, pane in PANES do
		pane:SetAttribute("Room", "Hub")
		pane:SetAttribute("Kind", "Window")
		local outside = pane.Position + Vector3.new(0, 0, 3)
		flashSource(pane, weather, CFrame.lookAt(outside + Vector3.new(0, 4, 0), pane.Position - Vector3.new(0, 4, 0) + Vector3.new(0, 0, -20)), 60, 75)
		rainAttachment(pane, pane.Position)
		pane:AddTag(Tags.StormWindow)
		drips(weather, pane)
		rainfall(weather, CFrame.new(pane.Position.X, H + 6, SOUTH + 9), Vector3.new(pane.Size.X + 8, 0.2, 12))
	end
	-- The skylight: sky points above it (Kind Roof) that flash down through the
	-- glass, rain that stops on the glass, and splashes where it lands.
	local sky = folder:FindFirstChild("Skylight", true) :: BasePart?
	if sky then
		local top = sky.Position.Y + sky.Size.Y / 2
		-- One sky point: the hall is small, so four (as over Chapter 1's big glass
		-- roofs) all play at once and the drumming stacks up.
		for _, u in { 0 } do
			for _, v in { 0 } do
				local at = sky.Position + Vector3.new(sky.Size.X * u, 0, sky.Size.Z * v)
				local point = hidden(part(weather, "StormSky", Vector3.new(1, 0.2, 1), CFrame.lookAt(Vector3.new(at.X, top + 12, at.Z), Vector3.new(at.X, top - 10, at.Z + 0.01)), GLASS_TINT))
				point:SetAttribute("Room", "Hub")
				point:SetAttribute("Kind", "Roof")
				flashSource(point, weather, point.CFrame, 70, 90)
				rainAttachment(point, Vector3.new(at.X, top - 1, at.Z))
				point:AddTag(Tags.StormWindow)
			end
		end
		rainfall(weather, CFrame.new(sky.Position.X, top + 14, sky.Position.Z), Vector3.new(sky.Size.X, 0.2, sky.Size.Z), 13.6)
		splashes(weather, CFrame.new(sky.Position.X, top + 0.15, sky.Position.Z), Vector3.new(sky.Size.X, 0.1, sky.Size.Z))
	end
	-- Rain over the plaza and the street, seen through the windows.
	for _, x in { -60, -20, 20, 60 } do
		for _, z in { SOUTH + 26, SOUTH + 50 } do
			rainfall(weather, CFrame.new(x, 40, z), Vector3.new(40, 0.2, 24))
		end
	end
end

---------------------------------------------------------------------------
-- Outside: a wet plaza, a street with lamps, buildings across it, a skyline
---------------------------------------------------------------------------
local function streetLamp(parent: Instance, at: Vector3, face: Vector3)
	local iron = Color3.fromRGB(30, 32, 34)
	part(parent, "LampBase", Vector3.new(1.4, 1, 1.4), CFrame.new(at + Vector3.new(0, 0.5, 0)), iron, Enum.Material.Metal)
	local pole = part(parent, "LampPole", Vector3.new(16, 0.5, 0.5), CFrame.new(at + Vector3.new(0, 8, 0)) * CFrame.Angles(0, 0, math.pi / 2), iron, Enum.Material.Metal)
	pole.Shape = Enum.PartType.Cylinder
	local arm = at + Vector3.new(0, 15.6, 0) + face * 1.6
	part(parent, "LampArm", Vector3.new(0.3, 0.3, 3.2), CFrame.lookAt(at + Vector3.new(0, 15.6, 0) + face * 1.6, arm + face), iron, Enum.Material.Metal)
	local head = part(parent, "LampHead", Vector3.new(1.6, 0.8, 1.6), CFrame.new(at + Vector3.new(0, 15.2, 0) + face * 3), iron, Enum.Material.Metal)
	local bulb = part(parent, "LampGlow", Vector3.new(1.2, 0.3, 1.2), head.CFrame * CFrame.new(0, -0.5, 0), Color3.fromRGB(255, 200, 130), Enum.Material.Neon)
	bulb.CastShadow = false
	local light = Instance.new("SpotLight")
	light.Face = Enum.NormalId.Bottom
	light.Color = Color3.fromRGB(255, 196, 130)
	light.Brightness = 3
	light.Range = 26
	light.Angle = 110
	light.Parent = bulb
end

local function building(parent: Instance, rng: Random, x0: number, x1: number, z0: number, height: number, lit: number)
	local depth = rng:NextNumber(24, 40)
	local tones = { Color3.fromRGB(72, 66, 64), Color3.fromRGB(86, 78, 70), Color3.fromRGB(58, 60, 66), Color3.fromRGB(96, 74, 62), Color3.fromRGB(64, 58, 54) }
	local body = box(parent, "Building", Vector3.new(x0, 0, z0), Vector3.new(x1, height, z0 + depth), tones[rng:NextInteger(1, #tones)], if rng:NextNumber() < 0.5 then Enum.Material.Brick else Enum.Material.Concrete)
	body.CastShadow = false
	box(parent, "Parapet", Vector3.new(x0 - 0.5, height, z0 - 0.5), Vector3.new(x1 + 0.5, height + 1.2, z0 + depth + 0.5), Color3.fromRGB(50, 48, 48), Enum.Material.Concrete).CastShadow = false
	-- Window rows on the face toward the museum: a dark strip per floor, a few lit.
	local floors = math.floor((height - 6) / 7)
	for f = 0, floors - 1 do
		local y = 6 + f * 7
		deco(box(parent, "WindowRow", Vector3.new(x0 + 1.5, y, z0 - 0.08), Vector3.new(x1 - 1.5, y + 3.2, z0), Color3.fromRGB(22, 26, 32), Enum.Material.SmoothPlastic)).CastShadow = false
		for x = x0 + 3, x1 - 3, 4 do
			if rng:NextNumber() < lit then
				local glow = deco(box(parent, "LitWindow", Vector3.new(x - 1.2, y + 0.2, z0 - 0.12), Vector3.new(x + 1.2, y + 3, z0 - 0.04), if rng:NextNumber() < 0.7 then Color3.fromRGB(255, 206, 140) else Color3.fromRGB(190, 210, 255), Enum.Material.Neon))
				glow.Transparency = rng:NextNumber(0.15, 0.45)
				glow.CastShadow = false
			end
		end
	end
	-- Shop front with an awning on the street.
	if rng:NextNumber() < 0.6 then
		local awning = box(parent, "Awning", Vector3.new(x0 + 2, 8, z0 - 4), Vector3.new(x1 - 2, 8.4, z0), tones[rng:NextInteger(1, #tones)]:Lerp(Color3.fromRGB(120, 30, 30), 0.6), Enum.Material.Fabric)
		awning.CFrame *= CFrame.Angles(math.rad(-12), 0, 0)
		deco(box(parent, "ShopWindow", Vector3.new(x0 + 3, 1, z0 - 0.1), Vector3.new(x1 - 3, 6.5, z0 - 0.02), Color3.fromRGB(255, 214, 160), Enum.Material.Neon)).Transparency = 0.35
	end
end

local function outside(folder: Instance)
	local out = Instance.new("Model")
	out.Name = "Outside"
	out.Parent = folder
	local rng = Random.new(1887)
	local WET = Color3.fromRGB(78, 80, 84)
	-- Ground everywhere (the hall's own floor covers it inside).
	-- Top at -0.7: well under the floors, plaza and road (0.05 below them z-fought).
	local ground = part(out, "Ground", Vector3.new(2400, 1, 2400), CFrame.new(0, -1.2, 0), Color3.fromRGB(46, 54, 44), Enum.Material.Ground)
	ground.CastShadow = false
	-- The museum plaza: wet pavers, planters with trees, puddles.
	local plaza = box(out, "Plaza", Vector3.new(-160, -0.5, SOUTH + T), Vector3.new(160, 0, SOUTH + 36), WET, Enum.Material.Slate)
	plaza.Reflectance = 0.12
	box(out, "Steps", Vector3.new(-14, 0, SOUTH + T), Vector3.new(14, 0.3, SOUTH + 6), Color3.fromRGB(150, 146, 140), Enum.Material.Limestone)
	for _, x in { -54, -22, 22, 54 } do
		box(out, "Planter", Vector3.new(x - 5, 0, SOUTH + 16), Vector3.new(x + 5, 2, SOUTH + 24), Color3.fromRGB(120, 116, 110), Enum.Material.Concrete)
		box(out, "Soil", Vector3.new(x - 4.4, 2, SOUTH + 16.6), Vector3.new(x + 4.4, 2.1, SOUTH + 23.4), Color3.fromRGB(46, 34, 26), Enum.Material.Ground)
		place("Tree_Pachira", facing(Vector3.new(x, 2.1, SOUTH + 20), -Vector3.zAxis), out)
	end
	for i = 1, 14 do
		-- Each its own height: overlapping puddles z-fought.
		local p = Vector3.new(rng:NextNumber(-120, 120), 0.04 + i * 0.03, rng:NextNumber(SOUTH + 6, SOUTH + 34))
		local puddle = deco(part(out, "Puddle", Vector3.new(0.08, rng:NextNumber(3, 8), rng:NextNumber(5, 12)), CFrame.new(p) * CFrame.Angles(0, rng:NextNumber(0, math.pi), math.pi / 2), Color3.fromRGB(40, 46, 56), Enum.Material.SmoothPlastic))
		puddle.Shape = Enum.PartType.Cylinder
		puddle.Reflectance = 0.35
		puddle.Transparency = 0.2
	end
	-- Street lamps along the plaza's edge and across the road.
	for x = -96, 96, 32 do
		streetLamp(out, Vector3.new(x, 0, SOUTH + 34), Vector3.zAxis) -- arms out over the road
		streetLamp(out, Vector3.new(x + 16, 0, SOUTH + 66), -Vector3.zAxis)
	end
	-- The road: kerbs, asphalt, a dashed centre line.
	box(out, "Kerb", Vector3.new(-400, 0, SOUTH + 35.4), Vector3.new(400, 0.4, SOUTH + 36), Color3.fromRGB(130, 128, 124), Enum.Material.Concrete)
	local road = box(out, "Road", Vector3.new(-400, -0.5, SOUTH + 36), Vector3.new(400, -0.05, SOUTH + 62), Color3.fromRGB(34, 36, 40), Enum.Material.Asphalt)
	road.Reflectance = 0.1
	for x = -390, 390, 14 do
		deco(box(out, "RoadLine", Vector3.new(x, -0.05, SOUTH + 48.8), Vector3.new(x + 6, 0.03, SOUTH + 49.2), Color3.fromRGB(210, 196, 140), Enum.Material.SmoothPlastic))
	end
	box(out, "Kerb", Vector3.new(-400, 0, SOUTH + 62), Vector3.new(400, 0.4, SOUTH + 62.6), Color3.fromRGB(130, 128, 124), Enum.Material.Concrete)
	box(out, "Pavement", Vector3.new(-400, -0.5, SOUTH + 62.6), Vector3.new(400, 0.3, SOUTH + 72), WET, Enum.Material.Pavement)
	-- Buildings across the street, then a hazier skyline beyond.
	local x = -260
	while x < 260 do
		local width = rng:NextNumber(26, 44)
		building(out, rng, x, x + width, SOUTH + 72, rng:NextNumber(28, 70), 0.22)
		x += width + rng:NextNumber(0, 3)
	end
	for _ = 1, 26 do
		local cx = rng:NextNumber(-600, 600)
		local cz = rng:NextNumber(SOUTH + 220, SOUTH + 520)
		local w = rng:NextNumber(40, 90)
		building(out, rng, cx - w / 2, cx + w / 2, cz, rng:NextNumber(70, 220), 0.12)
	end
	-- A few buildings off to the sides and behind, so the skylight sees a city too.
	for _ = 1, 16 do
		local angle = rng:NextNumber(0, math.pi * 2)
		local r = rng:NextNumber(260, 520)
		local cx, cz = math.cos(angle) * r, math.sin(angle) * r
		if cz < SOUTH + 200 then
			local w = rng:NextNumber(40, 80)
			building(out, rng, cx - w / 2, cx + w / 2, cz, rng:NextNumber(60, 180), 0.1)
		end
	end
	for _, d in out:GetDescendants() do
		if d:IsA("BasePart") then
			d.Locked = true
		end
	end
end

-- An overcast, rainy late afternoon: grey outside, the hall lit warm by its
-- fixtures, so the lightning reads through the windows and the skylight.
local function weatherLight()
	Lighting.ClockTime = 16.8
	Lighting.GeographicLatitude = 30
	Lighting.Brightness = 1.1
	Lighting.Ambient = Color3.fromRGB(84, 78, 72)
	Lighting.OutdoorAmbient = Color3.fromRGB(66, 72, 84)
	Lighting.EnvironmentDiffuseScale = 0.7
	Lighting.EnvironmentSpecularScale = 0.7
	Lighting.ExposureCompensation = 0.15
	Lighting.GlobalShadows = true
	for _, child in Lighting:GetChildren() do
		if child:IsA("Atmosphere") then
			child.Density = 0.4
			child.Offset = 0.1
			child.Haze = 2.2
			child.Glare = 0
			child.Color = Color3.fromRGB(150, 158, 170)
			child.Decay = Color3.fromRGB(88, 96, 110)
		elseif child:IsA("SunRaysEffect") then
			child.Intensity = 0.02
		end
	end
	local terrain = Workspace.Terrain
	local clouds = terrain:FindFirstChildOfClass("Clouds") or Instance.new("Clouds")
	clouds.Cover = 0.9
	clouds.Density = 0.8
	clouds.Color = Color3.fromRGB(118, 122, 132)
	clouds.Parent = terrain
end

local HubBuilder = {}

function HubBuilder.Build(): string
	local old = Workspace:FindFirstChild("Hub")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Hub"
	table.clear(PANES)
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
	leaderboard(folder)
	furnish(folder)
	outside(folder)
	storm(folder)
	weatherLight()
	-- The hall and the street have their own floors: the template Baseplate goes.
	local baseplate = Workspace:FindFirstChild("Baseplate")
	if baseplate then
		baseplate:Destroy()
	end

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

-- Add (or replace) just the leaderboard in an existing Workspace.Hub.
function HubBuilder.Leaderboard(): string
	local folder = Workspace:FindFirstChild("Hub")
	if folder == nil then
		return "No Workspace.Hub: run Build() first"
	end
	leaderboard(folder)
	return "Hub: leaderboard placed on the east wall"
end

return HubBuilder
