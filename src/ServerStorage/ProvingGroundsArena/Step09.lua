-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u140).
return function()
local cage = workspace.TestArena["9_Cage"]
local lab = cage.Lab
local C = Vector3.new(-45, 0, -45)
local STEEL = Color3.fromRGB(70, 74, 80)
local DARK = Color3.fromRGB(38, 40, 44)
local WHITE = Color3.fromRGB(228, 231, 234)
local CYAN = Color3.fromRGB(90, 230, 255)
local function part(name, size, cf, color, material, shape)
	local p = Instance.new("Part")
	p.Name = name p.Anchored = true p.Size = size p.CFrame = cf p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth p.BottomSurface = Enum.SurfaceType.Smooth
	if shape then p.Shape = shape end
	p.Parent = lab
	return p
end
local function label(p, face, lines, size, color)
	local gui = Instance.new("SurfaceGui")
	gui.Face = face
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 60
	gui.LightInfluence = 0
	gui.Parent = p
	local t = Instance.new("TextLabel")
	t.Size = UDim2.fromScale(1, 1)
	t.BackgroundTransparency = 1
	t.Font = Enum.Font.Code
	t.TextColor3 = color
	t.TextScaled = true
	t.Text = lines
	t.Parent = gui
end

-- Warning sign on the front top rail
local sign = part("Sign", Vector3.new(14, 1.3, 0.1), CFrame.new(C + Vector3.new(0, 19.8, 15.65)), DARK)
sign.CanCollide = false
label(sign, Enum.NormalId.Front, "SPECIMEN 07  ·  CONTAINMENT ACTIVE", 1, Color3.fromRGB(245, 195, 30))
sign.CFrame = CFrame.lookAt(sign.Position, sign.Position + Vector3.new(0, 0, 1)) -- its front faces out (+Z)

-- Control console in front of the cell
local deskPos = C + Vector3.new(7, 0, 19.5)
local face = CFrame.lookAt(deskPos, deskPos + Vector3.new(0, 0, -1)) -- operator stands at +Z looking at the cell
part("ConsoleBody", Vector3.new(6, 3, 2.2), face * CFrame.new(0, 1.5, 0), WHITE)
part("ConsoleKick", Vector3.new(6.2, 0.4, 2.4), face * CFrame.new(0, 0.2, 0), STEEL, Enum.Material.Metal)
local top = part("ConsoleTop", Vector3.new(6.2, 0.3, 2.6), face * CFrame.new(0, 3.2, 0.2) * CFrame.Angles(math.rad(-20), 0, 0), STEEL, Enum.Material.Metal)
local screen = part("ConsoleScreen", Vector3.new(4.6, 0.05, 1.6), top.CFrame * CFrame.new(-0.4, 0.18, 0), Color3.fromRGB(10, 30, 40), Enum.Material.Neon)
screen.CanCollide = false
label(screen, Enum.NormalId.Top, "CELL 07   ██ LIVE\nVITALS  ▲▲▲▲  ERRATIC\nGLASS INTEGRITY  98%", 1, CYAN)
for i = 0, 2 do
	local b = part("Button", Vector3.new(0.35, 0.12, 0.35), top.CFrame * CFrame.new(2.4, 0.2, -0.5 + i * 0.5), if i == 0 then Color3.fromRGB(230, 60, 50) elseif i == 1 then Color3.fromRGB(245, 195, 30) else Color3.fromRGB(80, 220, 120), Enum.Material.Neon)
	b.CanCollide = false
end
-- monitor arm with a second screen
part("MonitorPole", Vector3.new(0.3, 2.4, 0.3), face * CFrame.new(-2.3, 4.4, 0.8), STEEL, Enum.Material.Metal)
local mon = part("Monitor", Vector3.new(3, 1.8, 0.25), face * CFrame.new(-2.3, 5.8, 0.8), DARK)
local monScreen = part("MonitorScreen", Vector3.new(2.7, 1.5, 0.05), mon.CFrame * CFrame.new(0, 0, 0.15), Color3.fromRGB(10, 30, 40), Enum.Material.Neon)
monScreen.CanCollide = false
label(monScreen, Enum.NormalId.Front, "TENTACLE MASS\nGRAPPLE EVENTS: ++\nSTATUS: AGITATED", 1, Color3.fromRGB(255, 120, 110))

-- Cables from the emitter down the back posts to the floor and over to the console
local function cable(a, b, r)
	local mid = (a + b) / 2
	local p = part("Cable", Vector3.new(r, r, (b - a).Magnitude + r), CFrame.lookAt(mid, b), DARK, Enum.Material.Rubber)
	p.CanCollide = false
	p.CastShadow = true
	return p
end
local function run(points, r)
	for i = 1, #points - 1 do cable(points[i], points[i + 1], r) end
end
run({ C + Vector3.new(2.5, 22.6, 2.5), C + Vector3.new(15.8, 21.2, 15.8), C + Vector3.new(15.9, 2, 15.9), C + Vector3.new(15.9, 0.25, 17.5), C + Vector3.new(9.5, 0.25, 19.5) }, 0.35)
run({ C + Vector3.new(-2.5, 22.6, 2.5), C + Vector3.new(-15.8, 21.2, 15.8), C + Vector3.new(-15.9, 0.25, 16.5), C + Vector3.new(4.5, 0.25, 19.8) }, 0.28)
return "Lab dressing now " .. #lab:GetChildren() .. " parts"
end
