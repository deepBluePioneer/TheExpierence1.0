-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u165).
return function()
local cage = workspace.TestArena["9_Cage"]
local old = cage:FindFirstChild("LabRoom")
if old then old:Destroy() end
local room = Instance.new("Folder")
room.Name = "LabRoom"
local shell = Instance.new("Folder")
shell.Name = "Shell"
shell.Parent = room

local X0, X1, Z0, Z1, H, T = -180, -80, -95, -8, 30, 1.5
local CX, CZ, W, D = (X0 + X1) / 2, (Z0 + Z1) / 2, X1 - X0, Z1 - Z0
local WHITE = Color3.fromRGB(232, 236, 238)
local PANEL = Color3.fromRGB(214, 220, 224)
local GREY = Color3.fromRGB(120, 128, 136)
local DARK = Color3.fromRGB(48, 52, 58)
local CYAN = Color3.fromRGB(70, 220, 255)
local YELLOW = Color3.fromRGB(240, 190, 30)

local function part(name, size, cf, color, material, parent, noCollide)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	if noCollide then
		p.CanCollide = false
	end
	p.Parent = parent or shell
	return p
end

-- Floor: pale tiles with a darker border, just above the baseplate.
part("Floor", Vector3.new(W, 0.12, D), CFrame.new(CX, -0.04, CZ), Color3.fromRGB(196, 202, 206), Enum.Material.Marble)
part("FloorBorder", Vector3.new(W, 0.13, 2), CFrame.new(CX, -0.03, Z0 + 1), GREY, Enum.Material.Concrete)
part("FloorBorder", Vector3.new(W, 0.13, 2), CFrame.new(CX, -0.03, Z1 - 1), GREY, Enum.Material.Concrete)
part("FloorBorder", Vector3.new(2, 0.13, D), CFrame.new(X0 + 1, -0.03, CZ), GREY, Enum.Material.Concrete)
part("FloorBorder", Vector3.new(2, 0.13, D), CFrame.new(X1 - 1, -0.03, CZ), GREY, Enum.Material.Concrete)
-- Hazard line round the containment area, 6 studs outside the cell's plinth.
local hx0, hx1, hz0, hz1 = -141, -99, -71, -29
part("HazardLine", Vector3.new(hx1 - hx0, 0.14, 0.6), CFrame.new((hx0 + hx1) / 2, -0.02, hz0), YELLOW, nil, shell, true)
part("HazardLine", Vector3.new(hx1 - hx0, 0.14, 0.6), CFrame.new((hx0 + hx1) / 2, -0.02, hz1), YELLOW, nil, shell, true)
part("HazardLine", Vector3.new(0.6, 0.14, hz1 - hz0), CFrame.new(hx0, -0.02, (hz0 + hz1) / 2), YELLOW, nil, shell, true)
part("HazardLine", Vector3.new(0.6, 0.14, hz1 - hz0), CFrame.new(hx1, -0.02, (hz0 + hz1) / 2), YELLOW, nil, shell, true)

-- Walls. The front wall (z = Z1) has a 14 x 14 doorway at x = -95, facing the start area.
part("WallBack", Vector3.new(W + 2 * T, H, T), CFrame.new(CX, H / 2, Z0 - T / 2), PANEL)
part("WallWest", Vector3.new(T, H, D), CFrame.new(X0 - T / 2, H / 2, CZ), PANEL)
part("WallEast", Vector3.new(T, H, D), CFrame.new(X1 + T / 2, H / 2, CZ), PANEL)
local DX, DW, DH = -95, 14, 14
local left = (DX - DW / 2) - (X0 - T)
local right = (X1 + T) - (DX + DW / 2)
part("WallFrontL", Vector3.new(left, H, T), CFrame.new(X0 - T + left / 2, H / 2, Z1 + T / 2), PANEL)
part("WallFrontR", Vector3.new(right, H, T), CFrame.new(DX + DW / 2 + right / 2, H / 2, Z1 + T / 2), PANEL)
part("WallFrontTop", Vector3.new(DW, H - DH, T), CFrame.new(DX, DH + (H - DH) / 2, Z1 + T / 2), PANEL)
part("DoorFrame", Vector3.new(1, DH + 1, T + 0.6), CFrame.new(DX - DW / 2 - 0.5, (DH + 1) / 2, Z1 + T / 2), GREY, Enum.Material.DiamondPlate)
part("DoorFrame", Vector3.new(1, DH + 1, T + 0.6), CFrame.new(DX + DW / 2 + 0.5, (DH + 1) / 2, Z1 + T / 2), GREY, Enum.Material.DiamondPlate)
part("DoorFrame", Vector3.new(DW + 2, 1, T + 0.6), CFrame.new(DX, DH + 0.5, Z1 + T / 2), GREY, Enum.Material.DiamondPlate)
-- The door itself slid open, parked inside to the west of the doorway.
part("DoorSlab", Vector3.new(DW, DH, 0.5), CFrame.new(DX - DW, DH / 2, Z1 - 0.4), Color3.fromRGB(150, 160, 168), Enum.Material.Metal)
for i = -2, 2 do
	local color = DARK
	if i % 2 == 0 then color = YELLOW end
	part("DoorStripe", Vector3.new(1.2, 0.8, 0.1), CFrame.new(DX - DW + i * 2.6, 3, Z1 - 0.7) * CFrame.Angles(0, 0, math.rad(35)), color, nil, shell, true)
end

-- Baseboards, a cyan accent strip and a white trim, round the room.
local function ring(name, y, h, depth, color, material)
	part(name, Vector3.new(W, h, depth), CFrame.new(CX, y, Z0 + depth / 2), color, material, shell, true)
	part(name, Vector3.new(depth, h, D), CFrame.new(X0 + depth / 2, y, CZ), color, material, shell, true)
	part(name, Vector3.new(depth, h, D), CFrame.new(X1 - depth / 2, y, CZ), color, material, shell, true)
	local l = (DX - DW / 2) - X0
	local r = X1 - (DX + DW / 2)
	part(name, Vector3.new(l, h, depth), CFrame.new(X0 + l / 2, y, Z1 - depth / 2), color, material, shell, true)
	part(name, Vector3.new(r, h, depth), CFrame.new(X1 - r / 2, y, Z1 - depth / 2), color, material, shell, true)
end
ring("Baseboard", 0.6, 1.2, 0.3, DARK, Enum.Material.SmoothPlastic)
ring("AccentStrip", 7, 0.25, 0.15, CYAN, Enum.Material.Neon)
ring("WallTrim", 20, 0.6, 0.25, WHITE, Enum.Material.SmoothPlastic)

-- Ceiling with a grid of light panels.
part("Ceiling", Vector3.new(W + 2 * T, 1, D + 2 * T), CFrame.new(CX, H + 0.5, CZ), Color3.fromRGB(176, 182, 188), Enum.Material.Concrete)
local lights = Instance.new("Folder")
lights.Name = "Lights"
lights.Parent = room
for gx = X0 + 10, X1 - 8, 16 do
	for gz = Z0 + 10, Z1 - 8, 16 do
		local p = part("LightPanel", Vector3.new(8, 0.2, 3), CFrame.new(gx, H - 0.1, gz), Color3.fromRGB(235, 245, 255), Enum.Material.Neon, lights, true)
		p.CastShadow = false
		local l = Instance.new("SurfaceLight")
		l.Face = Enum.NormalId.Bottom
		l.Angle = 110
		l.Range = 40
		l.Brightness = 1.4
		l.Color = Color3.fromRGB(225, 238, 255)
		l.Shadows = true
		l.Parent = p
	end
end
room.Parent = cage
local n = 0
for _, d in room:GetDescendants() do
	if d:IsA("BasePart") then n += 1 end
end
return "shell parts: " .. n
end
