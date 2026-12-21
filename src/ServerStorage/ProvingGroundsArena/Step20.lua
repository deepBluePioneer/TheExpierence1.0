-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u188).
return function()
local folder = workspace.TestArena["9_Cage"].LabRoom.Sirens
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
	local a0 = Instance.new("Attachment") a0.Name = "BeamStart" a0.Position = Vector3.new(0, 0, 0.4 * face) a0.Parent = rotor
	local a1 = Instance.new("Attachment") a1.Name = "BeamEnd" a1.Position = Vector3.new(0, 0, 30 * face) a1.Parent = rotor
	local beam = Instance.new("Beam")
	beam.Attachment0 = a0
	beam.Attachment1 = a1
	beam.Width0 = 1.4
	beam.Width1 = 14
	beam.FaceCamera = true
	beam.LightEmission = 1
	beam.LightInfluence = 0
	beam.Color = ColorSequence.new(Color3.fromRGB(255, 70, 50), Color3.fromRGB(255, 20, 10))
	beam.Transparency = NumberSequence.new({ NumberSequenceKeypoint.new(0, 0.5), NumberSequenceKeypoint.new(0.35, 0.8), NumberSequenceKeypoint.new(1, 1) })
	beam.Segments = 12
	beam.Enabled = false
	beam.Parent = rotor
end
-- One big beacon on top of the cell's emitter, spinning all the way round.
local at = Vector3.new(-120, 25.8 + 0.3, -50)
local model = Instance.new("Model")
model.Name = "AlertSiren"
local base = part(model, "Base", Vector3.new(0.6, 3, 3), CFrame.new(at) * VERT, Color3.fromRGB(36, 40, 46), Enum.Material.Metal, Enum.PartType.Cylinder)
model.PrimaryPart = base
part(model, "Collar", Vector3.new(0.4, 2.6, 2.6), CFrame.new(at + Vector3.new(0, 0.5, 0)) * VERT, CHROME, Enum.Material.Metal, Enum.PartType.Cylinder).Reflectance = 0.3
local mid = at + Vector3.new(0, 1.8, 0)
local dome = part(model, "Dome", Vector3.new(2.4, 2.3, 2.3), CFrame.new(mid) * VERT, RED, Enum.Material.Glass, Enum.PartType.Cylinder)
dome.Transparency = 0.35
dome.Reflectance = 0.1
for i = 0, 7 do
	local a = i / 8 * math.pi * 2
	part(model, "Rib", Vector3.new(0.1, 2.4, 0.1), CFrame.new(mid + Vector3.new(math.cos(a) * 1.16, 0, math.sin(a) * 1.16)), Color3.fromRGB(200, 40, 30), Enum.Material.Glass).Transparency = 0.2
end
part(model, "Cap", Vector3.new(0.3, 2.4, 2.4), CFrame.new(mid + Vector3.new(0, 1.3, 0)) * VERT, CHROME, Enum.Material.Metal, Enum.PartType.Cylinder).Reflectance = 0.3
local bulb = part(model, "Bulb", Vector3.new(0.75, 0.75, 0.75), CFrame.new(mid), Color3.fromRGB(90, 30, 30), Enum.Material.Glass, Enum.PartType.Ball)
local glow = Instance.new("PointLight")
glow.Name = "BulbGlow" glow.Color = RED glow.Range = 14 glow.Brightness = 2 glow.Enabled = false glow.Parent = bulb
local rotor = part(model, "Rotor", Vector3.new(1.6, 1.6, 0.12), CFrame.new(mid), CHROME, Enum.Material.Metal)
rotor.Reflectance = 0.8
-- Two beams back to back, angled a little down so they sweep the floor and walls of the whole lab.
rotor.CFrame = CFrame.new(mid)
for _, f in { { Enum.NormalId.Front, 12, 40 }, { Enum.NormalId.Back, 12, 40 } } do
	local beam = Instance.new("SpotLight")
	beam.Face = f[1] beam.Brightness = f[2] beam.Angle = f[3] beam.Range = 70 beam.Color = RED beam.Shadows = true beam.Enabled = false
	beam.Parent = rotor
end
shaft(rotor, -1)
shaft(rotor, 1)
model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
model:AddTag("AlertSiren")
model.Parent = folder
return "one siren on top of the cell at y=" .. at.Y .. "; sirens now: " .. #folder:GetChildren()
end
