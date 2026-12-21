-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u177).
return function()
local CS = game:GetService("CollectionService")
local room = workspace.TestArena["9_Cage"].LabRoom
local folder = room.Sirens
-- Where the current sirens are, and which hang from the ceiling.
local spots = {}
for _, m in folder:GetChildren() do
	spots[#spots+1] = { At = m.Base.Position, Hanging = m:FindFirstChild("Drop") ~= nil }
end
folder:ClearAllChildren()

local VERT = CFrame.Angles(0, 0, math.rad(90))
local CHROME = Color3.fromRGB(190, 196, 204)
local RED = Color3.fromRGB(255, 45, 35)
local function part(model, name, size, cf, color, material, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.CastShadow = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then p.Shape = shape end
	p.Parent = model
	return p
end
local function shaft(rotor, face)
	-- a visible cone of light from the reflector, out along the beam
	local a0 = Instance.new("Attachment")
	a0.Name = "BeamStart"
	a0.Position = Vector3.new(0, 0, 0.3 * face)
	a0.Parent = rotor
	local a1 = Instance.new("Attachment")
	a1.Name = "BeamEnd"
	a1.Position = Vector3.new(0, 0, 22 * face)
	a1.Parent = rotor
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = 0.9
	beam.Width1 = 9
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 70, 50), Color3.fromRGB(255, 20, 10))
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.55), NumberSequenceKeypoint.new(0.35, 0.82), NumberSequenceKeypoint.new(1, 1) })
	beam.Segments = 12
	beam.Enabled = false
	beam.Parent = rotor
end
local function siren(at, hanging)
	local model = Instance.new("Model")
	model.Name = "AlertSiren"
	local up = 1
	if hanging then up = -1 end
	-- mount: a wall/ceiling plate and a chrome collar
	local base = part(model, "Base", Vector3.new(0.5, 2.2, 2.2), CFrame.new(at) * VERT, Color3.fromRGB(36, 40, 46), Enum.Material.Metal, Enum.PartType.Cylinder)
	model.PrimaryPart = base
	part(model, "Collar", Vector3.new(0.35, 1.9, 1.9), CFrame.new(at + Vector3.new(0, 0.4 * up, 0)) * VERT, CHROME, Enum.Material.Metal, Enum.PartType.Cylinder).Reflectance = 0.3
	local mid = at + Vector3.new(0, 1.45 * up, 0)
	-- the dome: tinted glass with ribs, and a chrome cap
	local dome = part(model, "Dome", Vector3.new(1.8, 1.7, 1.7), CFrame.new(mid) * VERT, RED, Enum.Material.Glass, Enum.PartType.Cylinder)
	dome.Transparency = 0.35
	dome.Reflectance = 0.1
	for i = 0, 5 do
		local a = i / 6 * math.pi * 2
		part(model, "Rib", Vector3.new(0.08, 1.8, 0.08), CFrame.new(mid + Vector3.new(math.cos(a) * 0.86, 0, math.sin(a) * 0.86)), Color3.fromRGB(200, 40, 30), Enum.Material.Glass).Transparency = 0.2
	end
	part(model, "Cap", Vector3.new(0.25, 1.8, 1.8), CFrame.new(mid + Vector3.new(0, 0.95 * up, 0)) * VERT, CHROME, Enum.Material.Metal, Enum.PartType.Cylinder).Reflectance = 0.3
	-- the bulb (steady glow) and the mirror reflector that spins round it
	local bulb = part(model, "Bulb", Vector3.new(0.55, 0.55, 0.55), CFrame.new(mid), Color3.fromRGB(90, 30, 30), Enum.Material.Glass, Enum.PartType.Ball)
	local glow = Instance.new("PointLight")
	glow.Name = "BulbGlow"
	glow.Color = RED
	glow.Range = 9
	glow.Brightness = 1.6
	glow.Enabled = false
	glow.Parent = bulb
	local rotor = part(model, "Rotor", Vector3.new(1.2, 1.2, 0.1), CFrame.new(mid - Vector3.new(0, 0, 0)), CHROME, Enum.Material.Metal)
	rotor.Reflectance = 0.8
	rotor.Transparency = 0
	-- the rotor sits behind the bulb and throws two beams: forward hard, back softer
	for _, f in { { Enum.NormalId.Front, 9, 36 }, { Enum.NormalId.Back, 5, 44 } } do
		local beam = Instance.new("SpotLight")
		beam.Face = f[1]
		beam.Brightness = f[2]
		beam.Angle = f[3]
		beam.Range = 55
		beam.Color = RED
		beam.Shadows = true
		beam.Enabled = false
		beam.Parent = rotor
	end
	shaft(rotor, -1) -- Front face is -Z
	shaft(rotor, 1)
	if hanging then
		part(model, "Drop", Vector3.new(0.3, 2.2, 0.3), CFrame.new(at + Vector3.new(0, 1.35, 0)), Color3.fromRGB(120, 128, 136), Enum.Material.Metal)
	end
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:AddTag("AlertSiren")
	model.Parent = folder
end
for _, s in spots do
	siren(s.At, s.Hanging)
end
return #folder:GetChildren() .. " sirens rebuilt"
end
