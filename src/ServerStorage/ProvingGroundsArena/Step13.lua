-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u166).
return function()
local room = workspace.TestArena["9_Cage"].LabRoom
local old = room:FindFirstChild("Benches")
if old then old:Destroy() end
local folder = Instance.new("Folder")
folder.Name = "Benches"

local WHITE = Color3.fromRGB(236, 240, 242)
local TOP = Color3.fromRGB(30, 33, 38)
local STEEL = Color3.fromRGB(160, 168, 175)
local GLASS = Color3.fromRGB(200, 230, 240)
local VERT = CFrame.Angles(0, 0, math.rad(90)) -- cylinders stand up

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
local function glass(name, size, cf, color)
	local p = part(name, size, cf, color or GLASS, Enum.Material.Glass, true, Enum.PartType.Cylinder)
	p.Transparency = 0.45
	return p
end
local function screen(p, face, title, body, color)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.PixelsPerStud = 40
	gui.LightInfluence = 0
	gui.Parent = p
	local bg = Instance.new("Frame")
	bg.Size = UDim2.fromScale(1, 1)
	bg.BackgroundColor3 = Color3.fromRGB(8, 20, 28)
	bg.Parent = gui
	local t = Instance.new("TextLabel")
	t.BackgroundTransparency = 1
	t.Size = UDim2.fromScale(0.9, 0.35)
	t.Position = UDim2.fromScale(0.05, 0.05)
	t.Font = Enum.Font.Code
	t.TextScaled = true
	t.TextXAlignment = Enum.TextXAlignment.Left
	t.TextColor3 = color
	t.Text = title
	t.Parent = bg
	local b = t:Clone()
	b.Size = UDim2.fromScale(0.9, 0.5)
	b.Position = UDim2.fromScale(0.05, 0.45)
	b.TextColor3 = Color3.fromRGB(150, 200, 210)
	b.Text = body
	b.Parent = bg
end

local CYAN = Color3.fromRGB(70, 220, 255)
local GREEN = Color3.fromRGB(90, 255, 140)
local liquids = { Color3.fromRGB(90, 255, 140), Color3.fromRGB(70, 220, 255), Color3.fromRGB(255, 120, 200), Color3.fromRGB(255, 200, 70) }
local readouts = { { "SPECIMEN 07", "MASS 412 kg  +3%" }, { "TISSUE SCAN", "ANOMALOUS GROWTH" }, { "CONTAINMENT", "GLASS STRESS 61%" }, { "BIO SAMPLE", "CELL DIVISION: ACTIVE" } }

-- Two lab benches running north-south on the west side.
local k = 0
for _, bx in { -166, -150 } do
	local z0, z1 = -84, -40
	local len, cz = z1 - z0, (z0 + z1) / 2
	part("BenchCabinet", Vector3.new(4, 3, len), CFrame.new(bx, 1.5, cz), WHITE)
	part("BenchTop", Vector3.new(4.6, 0.3, len + 0.6), CFrame.new(bx, 3.15, cz), TOP)
	part("BenchKick", Vector3.new(3.6, 0.4, len - 0.4), CFrame.new(bx, 0.2, cz), Color3.fromRGB(60, 64, 70))
	-- cabinet door lines and handles on both long sides
	for z = z0 + 3, z1 - 3, 4 do
		for _, side in { -1, 1 } do
			part("Handle", Vector3.new(0.1, 0.15, 1), CFrame.new(bx + side * 2.05, 2.4, z), STEEL, Enum.Material.Metal, true)
			part("DoorLine", Vector3.new(0.05, 2.6, 0.08), CFrame.new(bx + side * 2.02, 1.5, z + 2), Color3.fromRGB(190, 196, 200), nil, true)
		end
	end
	-- a rack of shelf over the bench with reagent bottles
	part("ShelfPost", Vector3.new(0.3, 4, 0.3), CFrame.new(bx, 5.3, z0 + 2), STEEL, Enum.Material.Metal)
	part("ShelfPost", Vector3.new(0.3, 4, 0.3), CFrame.new(bx, 5.3, z1 - 2), STEEL, Enum.Material.Metal)
	part("Shelf", Vector3.new(1.6, 0.2, len - 3), CFrame.new(bx, 6.8, cz), STEEL, Enum.Material.Metal)
	for z = z0 + 3, z1 - 3, 1.6 do
		k += 1
		local c = liquids[k % #liquids + 1]
		local h = 0.8 + (k % 3) * 0.3
		local b = glass("Bottle", Vector3.new(h, 0.6, 0.6), CFrame.new(bx, 6.9 + h / 2, z) * VERT)
		local fill = part("Liquid", Vector3.new(h * 0.6, 0.5, 0.5), CFrame.new(bx, 6.9 + h * 0.3, z) * VERT, c, Enum.Material.Neon, true, Enum.PartType.Cylinder)
		fill.Transparency = 0.2
	end
	-- on the bench: a sink, microscopes, beakers, a monitor
	part("Sink", Vector3.new(2.4, 0.2, 3), CFrame.new(bx, 3.32, z1 - 5), STEEL, Enum.Material.Metal, true)
	part("Tap", Vector3.new(0.2, 1.4, 0.2), CFrame.new(bx + 1, 4, z1 - 5), STEEL, Enum.Material.Metal, true)
	part("TapSpout", Vector3.new(1, 0.2, 0.2), CFrame.new(bx + 0.55, 4.6, z1 - 5), STEEL, Enum.Material.Metal, true)
	for _, z in { z0 + 6, z0 + 22 } do
		part("ScopeBase", Vector3.new(1.4, 0.3, 1), CFrame.new(bx, 3.45, z), TOP, nil, true)
		part("ScopeArm", Vector3.new(0.3, 1.6, 0.4), CFrame.new(bx + 0.4, 4.3, z), Color3.fromRGB(240, 240, 240), nil, true)
		part("ScopeTube", Vector3.new(1.2, 0.35, 0.35), CFrame.new(bx, 4.9, z) * CFrame.Angles(0, 0, math.rad(60)), TOP, nil, true, Enum.PartType.Cylinder)
	end
	for i = 0, 3 do
		local z = z0 + 12 + i * 1.2
		glass("Beaker", Vector3.new(1, 0.8, 0.8), CFrame.new(bx - 0.8, 3.8, z) * VERT)
		local f = part("Liquid", Vector3.new(0.5, 0.7, 0.7), CFrame.new(bx - 0.8, 3.55, z) * VERT, liquids[i + 1], Enum.Material.Neon, true, Enum.PartType.Cylinder)
		f.Transparency = 0.25
	end
	for i, z in { z0 + 30, z0 + 38 } do
		part("MonitorStand", Vector3.new(0.3, 1, 0.3), CFrame.new(bx, 3.8, z), TOP, nil, true)
		local m = part("Monitor", Vector3.new(0.2, 1.6, 2.6), CFrame.new(bx, 5, z), TOP, nil, true)
		local r = readouts[(k + i) % #readouts + 1]
		screen(m, Enum.NormalId.Right, r[1], r[2], CYAN)
		screen(m, Enum.NormalId.Left, r[1], r[2], GREEN)
	end
	-- stools along both sides
	for z = z0 + 5, z1 - 5, 7 do
		for _, side in { -1, 1 } do
			part("StoolLeg", Vector3.new(0.3, 2.2, 0.3), CFrame.new(bx + side * 3.4, 1.1, z), STEEL, Enum.Material.Metal)
			part("StoolSeat", Vector3.new(0.3, 1.4, 1.4), CFrame.new(bx + side * 3.4, 2.3, z) * VERT, TOP, nil, false, Enum.PartType.Cylinder)
		end
	end
end
folder.Parent = room
local n = 0
for _, d in folder:GetDescendants() do if d:IsA("BasePart") then n += 1 end end
return "bench parts: " .. n
end
