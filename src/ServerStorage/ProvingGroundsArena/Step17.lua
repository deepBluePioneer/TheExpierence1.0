-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u172).
return function()
local CS = game:GetService("CollectionService")
local cage = workspace.TestArena["9_Cage"]
local room = cage.LabRoom
-- 1. Tag the lab's light fixtures.
local LIGHT_NAMES = { LightPanel = true, AccentStrip = true, StripN = true, StripS = true, StripE = true, StripW = true, PostLight = true, EmitterRing = true, EmitterLens = true, Core = true, TankRing = true }
local tagged = 0
for _, p in cage:GetDescendants() do
	if p:IsA("BasePart") and LIGHT_NAMES[p.Name] then
		p:AddTag("LabLight")
		tagged += 1
	end
end
-- 2. Sirens: replace the four warning beacons, and hang two from the ceiling.
local spots = {}
for _, b in room.Signs:GetChildren() do
	if b.Name == "WarningBeacon" then
		spots[#spots+1] = b.Position
		b:Destroy()
	end
end
local old = room:FindFirstChild("Sirens")
if old then old:Destroy() end
local sirens = Instance.new("Folder")
sirens.Name = "Sirens"
local function part(model, name, size, cf, color, material, shape)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Size = size
	p.CFrame = cf
	p.Color = color
	p.Material = material or Enum.Material.SmoothPlastic
	if shape then p.Shape = shape end
	p.Parent = model
	return p
end
local VERT = CFrame.Angles(0, 0, math.rad(90))
local function siren(at: Vector3, hanging: boolean)
	local model = Instance.new("Model")
	model.Name = "AlertSiren"
	local base = part(model, "Base", Vector3.new(0.6, 1.8, 1.8), CFrame.new(at) * VERT, Color3.fromRGB(40, 44, 50), Enum.Material.Metal, Enum.PartType.Cylinder)
	model.PrimaryPart = base
	local up = if hanging then -1 else 1
	local domeAt = at + Vector3.new(0, 1.1 * up, 0)
	local dome = part(model, "Dome", Vector3.new(1.6, 1.6, 1.6), CFrame.new(domeAt) * VERT, Color3.fromRGB(255, 60, 50), Enum.Material.Glass, Enum.PartType.Cylinder)
	dome.Transparency = 0.45
	local cap = part(model, "Cap", Vector3.new(0.2, 1.7, 1.7), CFrame.new(domeAt + Vector3.new(0, 0.9 * up, 0)) * VERT, Color3.fromRGB(40, 44, 50), Enum.Material.Metal, Enum.PartType.Cylinder)
	-- the spinning reflector: a lit bulb and a mirror, with two beams back to back
	local rotor = part(model, "Rotor", Vector3.new(0.9, 1.1, 0.15), CFrame.new(domeAt), Color3.fromRGB(255, 80, 60), Enum.Material.Neon)
	rotor.Transparency = 0.1
	for _, face in { Enum.NormalId.Front, Enum.NormalId.Back } do
		local beam = Instance.new("SpotLight")
		beam.Face = face
		beam.Angle = 38
		beam.Range = 60
		beam.Brightness = 6
		beam.Color = Color3.fromRGB(255, 40, 30)
		beam.Shadows = true
		beam.Enabled = false -- on only in alert mode
		beam.Parent = rotor
	end
	local glow = Instance.new("PointLight")
	glow.Color = Color3.fromRGB(255, 40, 30)
	glow.Range = 10
	glow.Brightness = 1
	glow.Enabled = false
	glow.Parent = rotor
	rotor.Color = Color3.fromRGB(90, 30, 30) -- dark until alert
	rotor.Material = Enum.Material.SmoothPlastic
	if hanging then
		part(model, "Drop", Vector3.new(0.3, 2, 0.3), CFrame.new(at + Vector3.new(0, 1.3, 0)), Color3.fromRGB(120, 128, 136), Enum.Material.Metal)
	end
	model:AddTag("AlertSiren")
	model.Parent = sirens
end
for _, at in spots do
	siren(at, false)
end
siren(Vector3.new(-150, 27.3, -50), true)
siren(Vector3.new(-95, 27.3, -60), true)
siren(Vector3.new(-120, 27.3, -20), true)
sirens.Parent = room
return string.format("tagged %d lab lights; %d sirens (%d replaced beacons)", tagged, #sirens:GetChildren(), #spots)
end
