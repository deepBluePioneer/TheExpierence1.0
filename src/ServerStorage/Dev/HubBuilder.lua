--!strict
--[[
	HubBuilder (dev tool, never required by the game)

	Builds the Hub Place lobby into Workspace.Hub, from the command bar or MCP:

		require(game.ServerStorage.Source.Dev.HubBuilder).Build()

	A dim museum foyer (after hours): players spawn at the south end. Along the
	north wall are teleport queue pads for 1, 2, 3 and 4 players, each in front
	of a lit doorway. A pad is an invisible zone part tagged TeleportQueue
	(Place, MaxPlayers, Exit) inside a Model with a "Sign" (live status, kept
	up to date by HubQueueController) and invisible walls in the QueueWall
	collision group, which only blocks queued players (HubQueueService: a
	ZoneRoot Zone + a TeleportQueue package queue per pad).
	Add a chapter or a pad: add rows to QUEUES (and the place to Shared/Places).
	Rebuilding replaces Workspace.Hub.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)
local Places = require(ReplicatedStorage.Source.Shared.Places)
local HubConfig = require(ReplicatedStorage.Source.Shared.HubConfig)

local QUEUE_TAG: string = (Tags :: any).TeleportQueue or "TeleportQueue"

local W, D, H, T = 96, 72, 26, 2 -- room width (x), depth (z), height, wall thickness
local FLOOR = Color3.fromRGB(52, 46, 42)
local WALL = Color3.fromRGB(78, 70, 64)
local TRIM = Color3.fromRGB(34, 30, 30)
local GOLD = Color3.fromRGB(196, 160, 82)

-- Queue pads along the north wall: x of the pad centre, place key, group size, glow colour.
local PAD = 14 -- pad width and depth (studs); walls are PAD_H tall
local PAD_H = 14
local QUEUES = {
	{ x = -33, place = "Chapter1", max = 1, color = Color3.fromRGB(255, 170, 90) },
	{ x = -11, place = "Chapter1", max = 2, color = Color3.fromRGB(255, 150, 70) },
	{ x = 11, place = "Chapter1", max = 3, color = Color3.fromRGB(255, 130, 60) },
	{ x = 33, place = "Chapter1", max = 4, color = Color3.fromRGB(255, 110, 50) },
}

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

local function lamp(parent: Instance, position: Vector3, color: Color3, range: number, brightness: number)
	local bulb = part(parent, "Lamp", Vector3.new(1.4, 1.4, 1.4), CFrame.new(position), color, Enum.Material.Neon)
	bulb.Shape = Enum.PartType.Ball
	bulb.CanCollide = false
	bulb.CastShadow = false
	local light = Instance.new("PointLight")
	light.Color = color
	light.Range = range
	light.Brightness = brightness
	light.Shadows = true
	light.Parent = bulb
end

local function sign(parent: Instance, text: string, cframe: CFrame): Part
	local board = part(parent, "Sign", Vector3.new(16, 3, 0.4), cframe, TRIM, Enum.Material.Wood)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Front
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.Text = text
	label.TextColor3 = GOLD
	label.Font = Enum.Font.Antique
	label.TextScaled = true
	label.Parent = gui
	gui.Parent = board
	return board
end

local function walls(folder: Folder)
	local north = -D / 2
	-- North wall is built in pieces around each portal doorway (10 wide x 14 tall).
	local cuts = {}
	for _, q in QUEUES do
		table.insert(cuts, q.x)
	end
	table.sort(cuts)
	local x0 = -W / 2
	for _, cx in cuts do
		local a, b = cx - 5, cx + 5
		if a > x0 then
			part(folder, "WallN", Vector3.new(a - x0, H, T), CFrame.new((x0 + a) / 2, H / 2, north - T / 2), WALL)
		end
		part(folder, "WallNHeader", Vector3.new(10, H - 14, T), CFrame.new(cx, 14 + (H - 14) / 2, north - T / 2), WALL)
		x0 = b
	end
	part(folder, "WallN", Vector3.new(W / 2 - x0, H, T), CFrame.new((x0 + W / 2) / 2, H / 2, north - T / 2), WALL)
	part(folder, "WallS", Vector3.new(W, H, T), CFrame.new(0, H / 2, D / 2 + T / 2), WALL)
	part(folder, "WallW", Vector3.new(T, H, D + 2 * T), CFrame.new(-W / 2 - T / 2, H / 2, 0), WALL)
	part(folder, "WallE", Vector3.new(T, H, D + 2 * T), CFrame.new(W / 2 + T / 2, H / 2, 0), WALL)
	part(folder, "Ceiling", Vector3.new(W + 2 * T, T, D + 2 * T), CFrame.new(0, H + T / 2, 0), TRIM)
	part(folder, "Floor", Vector3.new(W + 2 * T, 1, D + 2 * T), CFrame.new(0, -0.5, 0), FLOOR, Enum.Material.WoodPlanks)
	-- Skirting and a central rug.
	for _, s in { { 0, -D / 2 + 0.6, W, 1 }, { 0, D / 2 - 0.6, W, 1 } } do
		part(folder, "Skirting", Vector3.new(s[3], 1.2, s[4]), CFrame.new(s[1], 0.6, s[2]), TRIM).CanCollide = false
	end
	local rug = part(folder, "Rug", Vector3.new(20, 0.1, D - 16), CFrame.new(0, 0.05, 4), Color3.fromRGB(110, 26, 30), Enum.Material.Fabric)
	rug.CanCollide = false
end

local function queuePad(folder: Folder, row: { x: number, place: string, max: number, color: Color3 })
	local place = Places.Get(row.place)
	local north = -D / 2
	local z0, z1 = north, north + PAD -- the pad spans z0..z1 in front of the doorway
	local cz = (z0 + z1) / 2
	local model = Instance.new("Model")
	model.Name = string.format("Queue_%s_%d", row.place, row.max)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model.Parent = folder

	-- Doorway frame and a lit corridor stub behind it (closed at the back).
	for _, side in { -1, 1 } do
		part(model, "Jamb", Vector3.new(1.2, 14, 1.2), CFrame.new(row.x + side * 5.6, 7, north + 0.4), GOLD, Enum.Material.Metal)
	end
	part(model, "Lintel", Vector3.new(12.4, 1.2, 1.2), CFrame.new(row.x, 14.6, north + 0.4), GOLD, Enum.Material.Metal)
	local back = north - T - 6
	part(model, "StubFloor", Vector3.new(10, 1, 12), CFrame.new(row.x, -0.5, back), FLOOR, Enum.Material.WoodPlanks)
	part(model, "StubL", Vector3.new(T, 14, 12), CFrame.new(row.x - 6, 7, back), WALL)
	part(model, "StubR", Vector3.new(T, 14, 12), CFrame.new(row.x + 6, 7, back), WALL)
	part(model, "StubTop", Vector3.new(14, T, 12), CFrame.new(row.x, 15, back), TRIM)
	local glow = part(model, "Glow", Vector3.new(10, 14, 0.4), CFrame.new(row.x, 7, back - 5.8), row.color, Enum.Material.Neon)
	glow.Transparency = 0.15
	local light = Instance.new("SurfaceLight")
	light.Face = Enum.NormalId.Back
	light.Color = row.color
	light.Range = 26
	light.Brightness = 3
	light.Angle = 120
	light.Parent = glow

	-- The pad: a dark floor inlay with a glowing outline and the group size painted on it.
	local inlay = part(model, "Pad", Vector3.new(PAD, 0.1, PAD), CFrame.new(row.x, 0.05, cz), Color3.fromRGB(30, 26, 26), Enum.Material.Slate)
	inlay.CanCollide = false
	local painted = Instance.new("SurfaceGui")
	painted.Face = Enum.NormalId.Top
	painted.PixelsPerStud = 20
	painted.LightInfluence = 0.4
	local number = Instance.new("TextLabel")
	number.Size = UDim2.fromScale(1, 1)
	number.BackgroundTransparency = 1
	number.Text = string.rep("●", row.max) .. "\n" .. row.max .. (if row.max == 1 then " PLAYER" else " PLAYERS")
	number.TextColor3 = row.color
	number.TextTransparency = 0.25
	number.Font = Enum.Font.Antique
	number.TextScaled = true
	number.Rotation = 270
	number.Parent = painted
	painted.Parent = inlay
	for _, e in {
		{ Vector3.new(PAD, 0.12, 0.4), Vector3.new(row.x, 0.06, z1) },
		{ Vector3.new(0.4, 0.12, PAD), Vector3.new(row.x - PAD / 2, 0.06, cz) },
		{ Vector3.new(0.4, 0.12, PAD), Vector3.new(row.x + PAD / 2, 0.06, cz) },
	} do
		local strip = part(model, "Outline", e[1], CFrame.new(e[2]), row.color, Enum.Material.Neon)
		strip.CanCollide = false
		strip.CastShadow = false
	end

	-- Invisible walls on the open sides: they only collide with queued players.
	for _, w in {
		{ Vector3.new(PAD + 0.5, PAD_H, 0.5), Vector3.new(row.x, PAD_H / 2, z1 + 0.25) },
		{ Vector3.new(0.5, PAD_H, PAD), Vector3.new(row.x - PAD / 2 - 0.25, PAD_H / 2, cz) },
		{ Vector3.new(0.5, PAD_H, PAD), Vector3.new(row.x + PAD / 2 + 0.25, PAD_H / 2, cz) },
	} do
		local wall = part(model, "QueueWall", w[1], CFrame.new(w[2]), row.color)
		wall.Transparency = 1
		wall.CanQuery = false
		wall.CanTouch = false
		wall.CastShadow = false
		wall.CollisionGroup = HubConfig.WallGroup
	end

	-- The zone the server watches, and where "Leave queue" puts you.
	local zone = part(model, "Zone", Vector3.new(PAD, PAD_H, PAD), CFrame.new(row.x, PAD_H / 2, cz), row.color)
	zone.Name = model.Name
	zone.Transparency = 1
	zone.CanCollide = false
	zone.CanQuery = true -- ZoneRoot's overlap queries need it
	zone.CanTouch = false
	local exit = Vector3.new(row.x, 3, z1 + 5)
	zone:SetAttribute("Place", row.place)
	zone:SetAttribute("MaxPlayers", row.max)
	zone:SetAttribute("Exit", CFrame.lookAt(exit, exit + Vector3.new(0, 0, 1)))
	zone:AddTag(QUEUE_TAG)
	model.PrimaryPart = zone

	-- Sign above the doorway: title, plus a Status line kept live by HubQueueController.
	local board = sign(model, (if place then place.Name else row.place), CFrame.new(row.x, 18, north + 0.25) * CFrame.Angles(0, math.pi, 0))
	board.Size = Vector3.new(16, 4.5, 0.4)
	local gui = board:FindFirstChildOfClass("SurfaceGui") :: SurfaceGui
	local title = gui:FindFirstChildOfClass("TextLabel") :: TextLabel
	title.Size = UDim2.fromScale(1, 0.55)
	local status = Instance.new("TextLabel")
	status.Name = "Status"
	status.Position = UDim2.fromScale(0, 0.55)
	status.Size = UDim2.fromScale(1, 0.45)
	status.BackgroundTransparency = 1
	status.Text = string.format("0/%d  ·  walk in to queue", row.max)
	status.TextColor3 = Color3.fromRGB(235, 225, 200)
	status.Font = Enum.Font.GothamMedium
	status.TextScaled = true
	status.Parent = gui
	lamp(model, Vector3.new(row.x, 12, z1 + 2), row.color, 16, 0.9)
end

local function furnish(folder: Folder)
	-- Benches along the side walls and a few dim wall lamps.
	for _, side in { -1, 1 } do
		for _, z in { -14, 6, 24 } do
			local seat = part(folder, "Bench", Vector3.new(4, 1, 10), CFrame.new(side * (W / 2 - 4), 2, z), TRIM, Enum.Material.Wood)
			part(folder, "BenchLeg", Vector3.new(3, 1.5, 1), seat.CFrame * CFrame.new(0, -1.25, -4), TRIM, Enum.Material.Metal)
			part(folder, "BenchLeg", Vector3.new(3, 1.5, 1), seat.CFrame * CFrame.new(0, -1.25, 4), TRIM, Enum.Material.Metal)
		end
		for _, z in { -20, 0, 20 } do
			lamp(folder, Vector3.new(side * (W / 2 - 1.5), 12, z), Color3.fromRGB(255, 200, 140), 22, 0.8)
		end
	end
	lamp(folder, Vector3.new(0, H - 3, 4), Color3.fromRGB(255, 214, 160), 40, 0.9)
	sign(folder, "STRING BEAN", CFrame.new(0, 18, D / 2 - 0.25))
end

local HubBuilder = {}

function HubBuilder.Build(): string
	local old = Workspace:FindFirstChild("Hub")
	if old then
		old:Destroy()
	end
	local folder = Instance.new("Folder")
	folder.Name = "Hub"
	walls(folder)
	-- Walls collide only with queued players; register the groups in this place too.
	local PhysicsService = game:GetService("PhysicsService")
	for _, name in { HubConfig.WallGroup, HubConfig.QueuedGroup } do
		if not PhysicsService:IsCollisionGroupRegistered(name) then
			PhysicsService:RegisterCollisionGroup(name)
		end
	end
	for _, group in PhysicsService:GetRegisteredCollisionGroups() do
		PhysicsService:CollisionGroupSetCollidable(HubConfig.WallGroup, group.name, group.name == HubConfig.QueuedGroup)
	end
	for _, row in QUEUES do
		queuePad(folder, row)
	end
	furnish(folder)
	local spawn = Instance.new("SpawnLocation")
	spawn.Name = "HubSpawn"
	spawn.Anchored = true
	spawn.Size = Vector3.new(8, 1, 8)
	spawn.CFrame = CFrame.new(0, 0.5, D / 2 - 14)
	spawn.Transparency = 1
	spawn.CanCollide = false
	spawn.Duration = 0
	spawn.Parent = folder
	folder.Parent = Workspace
	return string.format("Hub: %d parts, %d queues", #folder:GetDescendants(), #QUEUES)
end

return HubBuilder
