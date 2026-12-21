-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u139).
return function()
local cage = workspace.TestArena["9_Cage"]
assert(cage:FindFirstChild("Lab") == nil, "already dressed")
local lab = Instance.new("Folder")
lab.Name = "Lab"
local C = Vector3.new(-45, 0, -45)
local STEEL = Color3.fromRGB(70, 74, 80)
local DARK = Color3.fromRGB(38, 40, 44)
local WHITE = Color3.fromRGB(228, 231, 234)
local CYAN = Color3.fromRGB(90, 230, 255)
local YELLOW = Color3.fromRGB(245, 195, 30)
local function part(name, size, cf, color, material, shape)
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
	p.Parent = lab
	return p
end
local function at(x, y, z) return CFrame.new(C + Vector3.new(x, y, z)) end

-- Glass: clinical blue tint (same panes, same tags)
for _, g in cage:GetChildren() do
	if g:IsA("BasePart") and g:HasTag("CageWall") then
		g.Color = Color3.fromRGB(170, 215, 235)
		g.Transparency = 0.62
		g.Reflectance = 0.2
	end
end

-- Floor plate inside (thin, under the spawn pad)
part("FloorPlate", Vector3.new(26, 0.05, 26), at(0, 0.025, 0), DARK, Enum.Material.DiamondPlate)

-- Base plinth round the outside, white panels with a steel lip
for _, s in { { "N", 0, -14.6, 30.4, 1.2 }, { "S", 0, 14.6, 30.4, 1.2 }, { "W", -14.6, 0, 1.2, 28 }, { "E", 14.6, 0, 1.2, 28 } } do
	part("Plinth" .. s[1], Vector3.new(s[4], 2, s[5]), at(s[2], 1, s[3]), WHITE)
	part("PlinthLip" .. s[1], Vector3.new(s[4] + (s[4] > 2 and 0 or 0.3), 0.3, s[5] + (s[5] > 2 and 0 or 0.3)), at(s[2], 2.15, s[3]), STEEL, Enum.Material.Metal)
	-- cyan strip just above the lip
	local strip = part("Strip" .. s[1], Vector3.new(math.max(s[4] - 1, 0.2), 0.15, math.max(s[5] - 1, 0.2)), at(s[2] * 0.985, 2.38, s[3] * 0.985), CYAN, Enum.Material.Neon)
	strip.CastShadow = false
end
-- hazard stripes on the front (south) plinth
for i = -7, 7 do
	local stripe = part("Hazard" .. i, Vector3.new(1, 1.2, 0.1), CFrame.new(C + Vector3.new(i * 2, 1, 15.25)) * CFrame.Angles(0, 0, math.rad(35)), if i % 2 == 0 then YELLOW else DARK)
	stripe.CanCollide = false
end

-- Steel corner posts with cyan inner edge lights
for _, x in { -1, 1 } do
	for _, z in { -1, 1 } do
		part("Post", Vector3.new(1.6, 21, 1.6), at(x * 14.8, 10.5, z * 14.8), STEEL, Enum.Material.Metal)
		local light = part("PostLight", Vector3.new(0.2, 15, 0.2), at(x * 13.95, 10.5, z * 13.95), CYAN, Enum.Material.Neon)
		light.CanCollide = false
		light.CastShadow = false
		part("Foot", Vector3.new(2.4, 0.6, 2.4), at(x * 14.8, 0.3, z * 14.8), DARK, Enum.Material.Metal)
	end
end

-- Top rail ring
for _, s in { { "N", 0, -14.8, 31.2, 1.6 }, { "S", 0, 14.8, 31.2, 1.6 }, { "W", -14.8, 0, 1.6, 28 }, { "E", 14.8, 0, 1.6, 28 } } do
	part("TopRail" .. s[1], Vector3.new(s[4], 1.6, s[5]), at(s[2], 19.8, s[3]), STEEL, Enum.Material.Metal)
end
-- white cap panels over the rail
for _, s in { { "N", 0, -14.8, 31.6, 2 }, { "S", 0, 14.8, 31.6, 2 }, { "W", -14.8, 0, 2, 27.6 }, { "E", 14.8, 0, 2, 27.6 } } do
	part("Cap" .. s[1], Vector3.new(s[4], 0.4, s[5]), at(s[2], 20.8, s[3]), WHITE)
end

-- Ceiling emitter unit: struts to the corners, a drum, a glowing ring and a light shining in
for _, x in { -1, 1 } do
	for _, z in { -1, 1 } do
		local from = C + Vector3.new(x * 14.8, 20.6, z * 14.8)
		local to = C + Vector3.new(x * 2.6, 21.6, z * 2.6)
		local mid = (from + to) / 2
		part("Strut", Vector3.new(0.6, 0.6, (to - from).Magnitude), CFrame.lookAt(mid, to), STEEL, Enum.Material.Metal)
	end
end
part("EmitterDrum", Vector3.new(3, 7, 7), at(0, 21.4, 0) * CFrame.Angles(0, 0, math.rad(90)), WHITE, Enum.Material.SmoothPlastic, Enum.PartType.Cylinder)
part("EmitterTop", Vector3.new(1, 5, 5), at(0, 23.3, 0) * CFrame.Angles(0, 0, math.rad(90)), STEEL, Enum.Material.Metal, Enum.PartType.Cylinder)
local ring = part("EmitterRing", Vector3.new(0.3, 7.4, 7.4), at(0, 19.9, 0) * CFrame.Angles(0, 0, math.rad(90)), CYAN, Enum.Material.Neon, Enum.PartType.Cylinder)
ring.CastShadow = false
local lens = part("EmitterLens", Vector3.new(0.2, 4, 4), at(0, 19.7, 0) * CFrame.Angles(0, 0, math.rad(90)), Color3.fromRGB(200, 245, 255), Enum.Material.Neon, Enum.PartType.Cylinder)
lens.CastShadow = false
local spot = Instance.new("SpotLight")
spot.Face = Enum.NormalId.Left -- the cylinder's -X is world down after the turn
spot.Angle = 100
spot.Range = 28
spot.Brightness = 2.5
spot.Color = Color3.fromRGB(190, 240, 255)
spot.Shadows = true
spot.Parent = lens

cage.Parent = cage.Parent -- no-op
lab.Parent = cage
return "Lab dressing: " .. #lab:GetChildren() .. " parts"
end
