-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u167).
return function()
local room = workspace.TestArena["9_Cage"].LabRoom
for _, name in { "Tanks", "Racks", "Power" } do
	local old = room:FindFirstChild(name)
	if old then old:Destroy() end
end
local VERT = CFrame.Angles(0, 0, math.rad(90))
local STEEL = Color3.fromRGB(160, 168, 175)
local DARK = Color3.fromRGB(40, 44, 50)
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

-- Specimen tanks along the west wall: steel base and cap, glass tube, glowing liquid, something floating.
local tanks, tpart = make("Tanks")
local liquids = { Color3.fromRGB(90, 255, 140), Color3.fromRGB(70, 220, 255), Color3.fromRGB(90, 255, 140), Color3.fromRGB(255, 120, 200), Color3.fromRGB(70, 220, 255) }
for i, z in { -86, -74, -62, -50, -38 } do
	local x = -175.5
	tpart("TankBase", Vector3.new(1.6, 6, 6), CFrame.new(x, 0.8, z) * VERT, STEEL, Enum.Material.DiamondPlate, false, Enum.PartType.Cylinder)
	tpart("TankCap", Vector3.new(1.4, 6, 6), CFrame.new(x, 12.3, z) * VERT, STEEL, Enum.Material.Metal, false, Enum.PartType.Cylinder)
	tpart("TankRing", Vector3.new(0.3, 6.2, 6.2), CFrame.new(x, 1.75, z) * VERT, Color3.fromRGB(70, 220, 255), Enum.Material.Neon, true, Enum.PartType.Cylinder)
	local tube = tpart("TankGlass", Vector3.new(10, 5, 5), CFrame.new(x, 6.6, z) * VERT, Color3.fromRGB(210, 235, 245), Enum.Material.Glass, false, Enum.PartType.Cylinder)
	tube.Transparency = 0.6
	tube.Reflectance = 0.15
	local liquid = tpart("TankLiquid", Vector3.new(8.6, 4.6, 4.6), CFrame.new(x, 6.1, z) * VERT, liquids[i], Enum.Material.Glass, true, Enum.PartType.Cylinder)
	liquid.Transparency = 0.55
	-- the specimen: a lumpy floating mass of flesh
	for j = 1, 3 do
		local lump = tpart("Specimen", Vector3.new(1.8 - j * 0.3, 1.8 - j * 0.3, 1.8 - j * 0.3), CFrame.new(x + (j - 2) * 0.5, 6.4 + (j - 2) * 0.8, z + (j % 2) * 0.6), Color3.fromRGB(150, 70, 75), Enum.Material.Rubber, true, Enum.PartType.Ball)
		lump.CastShadow = false
	end
	local glow = Instance.new("PointLight")
	glow.Color = liquids[i]
	glow.Range = 12
	glow.Brightness = 1.2
	glow.Parent = liquid
	-- pipes from the cap up into the ceiling
	tpart("TankPipe", Vector3.new(17, 0.6, 0.6), CFrame.new(x, 21.5, z) * VERT, STEEL, Enum.Material.Metal, true, Enum.PartType.Cylinder)
	-- label plate
	local plate = tpart("TankLabel", Vector3.new(0.1, 0.8, 2.4), CFrame.new(x + 3.05, 1.2, z), Color3.fromRGB(230, 232, 234), nil, true)
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Right
	gui.PixelsPerStud = 50
	gui.Parent = plate
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.GothamBold
	t.TextScaled = true
	t.TextColor3 = Color3.fromRGB(30, 34, 40)
	t.Text = string.format("SPECIMEN %02d", i)
	t.Parent = gui
end
tanks.Parent = room

-- Server racks along the back wall, with blinking-looking status lights.
local racks, rpart = make("Racks")
for i = 0, 6 do
	local x = -172 + i * 4.2
	local body = rpart("Rack", Vector3.new(3.8, 9, 3), CFrame.new(x, 4.5, -92.5), DARK, Enum.Material.Metal)
	rpart("RackDoor", Vector3.new(3.4, 8.4, 0.1), CFrame.new(x, 4.6, -90.95), Color3.fromRGB(25, 28, 32), Enum.Material.Glass, true).Transparency = 0.2
	for row = 0, 9 do
		local color = Color3.fromRGB(90, 255, 140)
		if (i * 7 + row * 3) % 5 == 0 then color = Color3.fromRGB(255, 180, 60) end
		if (i + row) % 11 == 0 then color = Color3.fromRGB(255, 70, 70) end
		rpart("StatusLight", Vector3.new(0.25, 0.15, 0.05), CFrame.new(x - 1.3, 1.2 + row * 0.75, -90.88), color, Enum.Material.Neon, true)
		rpart("Slot", Vector3.new(2.4, 0.08, 0.05), CFrame.new(x + 0.2, 1.2 + row * 0.75, -90.88), Color3.fromRGB(70, 76, 84), nil, true)
	end
end
rpart("CableTray", Vector3.new(30, 0.4, 2), CFrame.new(-159.4, 10, -92.5), STEEL, Enum.Material.DiamondPlate, true)
racks.Parent = room

-- Behind the cell: the power unit that feeds the containment emitter.
local power, ppart = make("Power")
ppart("Generator", Vector3.new(12, 7, 6), CFrame.new(-120, 3.5, -90), Color3.fromRGB(70, 78, 88), Enum.Material.Metal)
ppart("GeneratorTop", Vector3.new(12.4, 0.4, 6.4), CFrame.new(-120, 7.2, -90), Color3.fromRGB(240, 190, 30))
for i = -2, 2 do
	ppart("Vent", Vector3.new(1.6, 4, 0.1), CFrame.new(-120 + i * 2.2, 3.8, -86.95), Color3.fromRGB(30, 34, 40), nil, true)
end
local core = ppart("Core", Vector3.new(3, 3, 3), CFrame.new(-120, 9.2, -90) * VERT, Color3.fromRGB(70, 220, 255), Enum.Material.Neon, true, Enum.PartType.Cylinder)
local light = Instance.new("PointLight")
light.Color = Color3.fromRGB(70, 220, 255)
light.Range = 16
light.Brightness = 1.5
light.Parent = core
ppart("CoreCage", Vector3.new(3.4, 3.4, 3.4), CFrame.new(-120, 9.2, -90) * VERT, STEEL, Enum.Material.ForceField, true, Enum.PartType.Cylinder)
-- conduit from the unit up the back wall, across the ceiling to above the cell
ppart("Conduit", Vector3.new(1.2, 18, 1.2), CFrame.new(-116, 19, -93.5), STEEL, Enum.Material.Metal, true)
ppart("Conduit", Vector3.new(1.2, 1.2, 33), CFrame.new(-116, 28, -77.5), STEEL, Enum.Material.Metal, true)
ppart("Conduit", Vector3.new(1.2, 3, 1.2), CFrame.new(-116, 26, -61), STEEL, Enum.Material.Metal, true)
ppart("Conduit", Vector3.new(1.2, 18, 1.2), CFrame.new(-124, 19, -93.5), Color3.fromRGB(240, 190, 30), Enum.Material.Metal, true)
ppart("Conduit", Vector3.new(1.2, 1.2, 33), CFrame.new(-124, 28, -77.5), Color3.fromRGB(240, 190, 30), Enum.Material.Metal, true)
ppart("Conduit", Vector3.new(1.2, 3, 1.2), CFrame.new(-124, 26, -61), Color3.fromRGB(240, 190, 30), Enum.Material.Metal, true)
power.Parent = room

local n = 0
for _, f in { tanks, racks, power } do
	for _, d in f:GetDescendants() do if d:IsA("BasePart") then n += 1 end end
end
return "tanks/racks/power parts: " .. n
end
