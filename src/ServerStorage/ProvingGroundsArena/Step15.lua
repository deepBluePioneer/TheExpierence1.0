-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u168).
return function()
local room = workspace.TestArena["9_Cage"].LabRoom
for _, name in { "Storage", "Office", "Signs" } do
	local old = room:FindFirstChild(name)
	if old then old:Destroy() end
end
local VERT = CFrame.Angles(0, 0, math.rad(90))
local STEEL = Color3.fromRGB(160, 168, 175)
local DARK = Color3.fromRGB(40, 44, 50)
local WHITE = Color3.fromRGB(236, 240, 242)
local YELLOW = Color3.fromRGB(240, 190, 30)
local RED = Color3.fromRGB(210, 50, 45)
local function make(folderName)
	local folder = Instance.new("Folder")
	folder.Name = folderName
	local function part(name, size, cf, color, material, noCollide, shape)
		local p = Instance.new("Part")
		p.Name = name
		p.Anchored = true
		p.Size = size
		p.CFrame = cf
		p.Color = color
		p.Material = material or Enum.Material.SmoothPlastic
		p.TopSurface = Enum.SurfaceType.Smooth
		p.BottomSurface = Enum.SurfaceType.Smooth
		if shape then p.Shape = shape end
		if noCollide then p.CanCollide = false end
		p.Parent = folder
		return p
	end
	return folder, part
end
local function label(p, face, text, color, bg, font)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.PixelsPerStud = 40
	gui.Parent = p
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(0.92, 0.8)
	t.Position = UDim2.fromScale(0.04, 0.1)
	t.BackgroundTransparency = 1
	t.Font = font or Enum.Font.GothamBlack
	t.TextScaled = true
	t.TextColor3 = color
	t.Text = text
	t.Parent = gui
	if bg then p.Color = bg end
end

-- East side: steel shelving with crates and canisters, hazmat lockers, an eyewash station.
local storage, spart = make("Storage")
for _, z in { -88, -76, -64 } do
	for _, y in { 0.2, 3.4, 6.6, 9.8 } do
		spart("ShelfBoard", Vector3.new(3, 0.25, 10), CFrame.new(-82, y, z), STEEL, Enum.Material.DiamondPlate)
	end
	for _, dz in { -4.8, 4.8 } do
		for _, dx in { -1.4, 1.4 } do
			spart("ShelfPost", Vector3.new(0.25, 11, 0.25), CFrame.new(-82 + dx, 5.5, z + dz), STEEL, Enum.Material.Metal)
		end
	end
	for i, y in { 0.35, 3.55, 6.75 } do
		for j = -1, 1 do
			local s = 1.6 + ((i + j) % 2) * 0.6
			local crate = spart("Crate", Vector3.new(2.4, s, 2.6), CFrame.new(-82, y + s / 2, z + j * 3), Color3.fromRGB(190, 196, 200), Enum.Material.Plastic)
			if (i + j) % 3 == 0 then crate.Color = Color3.fromRGB(240, 190, 30) end
		end
	end
	for j = -2, 2 do
		spart("Canister", Vector3.new(1.4, 0.9, 0.9), CFrame.new(-82, 10.65, z + j * 1.8) * VERT, if j % 2 == 0 then Color3.fromRGB(90, 160, 220) else WHITE, Enum.Material.Metal, false, Enum.PartType.Cylinder)
	end
end
for i, z in { -52, -49, -46 } do
	local locker = spart("HazmatLocker", Vector3.new(2.4, 8, 2.8), CFrame.new(-81.5, 4, z), Color3.fromRGB(235, 200, 40), Enum.Material.Metal)
	spart("LockerVent", Vector3.new(0.05, 0.8, 1.6), CFrame.new(-82.72, 7, z), DARK, nil, true)
	spart("LockerHandle", Vector3.new(0.1, 1, 0.15), CFrame.new(-82.75, 4, z + 1), STEEL, Enum.Material.Metal, true)
end
local hz = spart("HazmatSign", Vector3.new(0.1, 1.6, 8), CFrame.new(-80.9 - 1.3, 9.6, -49), YELLOW)
label(hz, Enum.NormalId.Left, "HAZMAT SUITS", DARK)
spart("EyewashPost", Vector3.new(0.4, 5, 0.4), CFrame.new(-81.5, 2.5, -40), Color3.fromRGB(60, 190, 80), Enum.Material.Metal)
spart("EyewashBowl", Vector3.new(0.4, 1.6, 1.6), CFrame.new(-82, 5.1, -40) * VERT, Color3.fromRGB(60, 190, 80), Enum.Material.Metal, false, Enum.PartType.Cylinder)
local ew = spart("EyewashSign", Vector3.new(0.1, 1.6, 2.6), CFrame.new(-80.9 - 0.7, 8, -40), Color3.fromRGB(60, 190, 80))
label(ew, Enum.NormalId.Left, "EYEWASH", WHITE)
spart("Extinguisher", Vector3.new(1.8, 0.8, 0.8), CFrame.new(-81, 3, -34) * VERT, RED, Enum.Material.Metal, false, Enum.PartType.Cylinder)
spart("ExtinguisherHead", Vector3.new(0.3, 0.6, 0.3), CFrame.new(-81, 4.2, -34), DARK, nil, true)
storage.Parent = room

-- Front west: an office corner with desks, chairs, monitors and a whiteboard.
local office, opart = make("Office")
for i, x in { -170, -160, -150 } do
	local z = -16
	opart("Desk", Vector3.new(7, 0.3, 3.5), CFrame.new(x, 3, z), WHITE)
	opart("DeskLeg", Vector3.new(0.3, 3, 3), CFrame.new(x - 3.2, 1.5, z), STEEL, Enum.Material.Metal)
	opart("DeskLeg", Vector3.new(0.3, 3, 3), CFrame.new(x + 3.2, 1.5, z), STEEL, Enum.Material.Metal)
	local m = opart("DeskMonitor", Vector3.new(2.6, 1.6, 0.15), CFrame.new(x, 4.25, z + 1), DARK, nil, true)
	label(m, Enum.NormalId.Back, "LOG " .. i .. ": SUBJECT RESTLESS", Color3.fromRGB(90, 255, 140), Color3.fromRGB(10, 20, 26), Enum.Font.Code)
	opart("Keyboard", Vector3.new(1.8, 0.1, 0.6), CFrame.new(x, 3.2, z - 0.5), DARK, nil, true)
	opart("Papers", Vector3.new(1, 0.05, 1.3), CFrame.new(x + 2.2, 3.18, z - 0.3) * CFrame.Angles(0, math.rad(15 * i), 0), WHITE, nil, true)
	opart("Mug", Vector3.new(0.5, 0.4, 0.4), CFrame.new(x - 2.4, 3.4, z - 0.6) * VERT, if i % 2 == 0 then RED else WHITE, nil, true, Enum.PartType.Cylinder)
	-- an office chair, turned toward the cell
	local seat = CFrame.new(x, 0, z - 2.6) * CFrame.Angles(0, math.rad(20 + i * 10), 0)
	opart("ChairBase", Vector3.new(0.3, 2, 2), seat * CFrame.new(0, 0.15, 0) * VERT, DARK, nil, false, Enum.PartType.Cylinder)
	opart("ChairPost", Vector3.new(0.3, 1.6, 0.3), seat * CFrame.new(0, 1, 0), STEEL, Enum.Material.Metal)
	opart("ChairSeat", Vector3.new(1.8, 0.4, 1.8), seat * CFrame.new(0, 1.9, 0), DARK, Enum.Material.Fabric)
	opart("ChairBack", Vector3.new(1.8, 2, 0.3), seat * CFrame.new(0, 3, -0.85), DARK, Enum.Material.Fabric)
end
local board = opart("Whiteboard", Vector3.new(16, 6, 0.2), CFrame.new(-160, 9, -8.6), Color3.fromRGB(248, 250, 250))
label(board, Enum.NormalId.Back, "S-07: GROWTH +3%/day\nDO NOT FEED\nGLASS CHECK: DAILY", Color3.fromRGB(40, 70, 160), nil, Enum.Font.PermanentMarker)
opart("WhiteboardFrame", Vector3.new(16.6, 6.6, 0.15), CFrame.new(-160, 9, -8.5), STEEL, Enum.Material.Metal)
local clock = opart("Clock", Vector3.new(0.2, 2.4, 2.4), CFrame.new(-160, 15, -8.6) * CFrame.Angles(0, math.rad(90), 0) * VERT, WHITE, nil, true, Enum.PartType.Cylinder)
office.Parent = room

-- Signs and warning beacons.
local signs, gpart = make("Signs")
local outside = gpart("DoorSignOut", Vector3.new(14, 2.6, 0.2), CFrame.new(-95, 16.5, -6.9), DARK)
label(outside, Enum.NormalId.Back, "CONTAINMENT LAB 07", Color3.fromRGB(70, 220, 255))
label(outside, Enum.NormalId.Front, "CONTAINMENT LAB 07", Color3.fromRGB(70, 220, 255))
local auth = gpart("AuthorisedOnly", Vector3.new(8, 2, 0.15), CFrame.new(-95, 16.5, -8.9), YELLOW)
label(auth, Enum.NormalId.Back, "AUTHORISED PERSONNEL ONLY", DARK)
local bio = gpart("BiohazardSign", Vector3.new(0.15, 4, 4), CFrame.new(-179.1, 16, -62), YELLOW)
label(bio, Enum.NormalId.Right, "☣\nBIOHAZARD", DARK)
local bio2 = gpart("BiohazardSign", Vector3.new(4, 4, 0.15), CFrame.new(-140, 16, -94.1), YELLOW)
label(bio2, Enum.NormalId.Front, "☣\nBIOHAZARD", DARK)
for _, at in { Vector3.new(-81.2, 22, -30), Vector3.new(-178.8, 22, -30), Vector3.new(-140, 22, -94.2), Vector3.new(-100, 22, -94.2) } do
	local beacon = gpart("WarningBeacon", Vector3.new(1, 1.2, 1.2), CFrame.new(at) * VERT, Color3.fromRGB(255, 60, 50), Enum.Material.Neon, true, Enum.PartType.Cylinder)
	local l = Instance.new("PointLight")
	l.Color = Color3.fromRGB(255, 60, 50)
	l.Range = 14
	l.Brightness = 1
	l.Parent = beacon
end
-- ceiling pipes running the length of the room
for i, z in { -90, -24 } do
	gpart("CeilingPipe", Vector3.new(98, 1, 1), CFrame.new(-130, 27.5, z), STEEL, Enum.Material.Metal, true, Enum.PartType.Cylinder)
	gpart("CeilingPipe", Vector3.new(98, 0.6, 0.6), CFrame.new(-130, 26.8, z + 1.2), YELLOW, Enum.Material.Metal, true, Enum.PartType.Cylinder)
	for x = -175, -85, 15 do
		gpart("PipeBracket", Vector3.new(0.3, 2.6, 2.6), CFrame.new(x, 28.4, z + 0.6), DARK, nil, true)
	end
end
signs.Parent = room

local n = 0
for _, f in { storage, office, signs } do
	for _, d in f:GetDescendants() do if d:IsA("BasePart") then n += 1 end end
end
return "storage/office/signs parts: " .. n
end
