-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u130).
return function()
local CS = game:GetService("CollectionService")
local arena = workspace.TestArena
assert(arena:FindFirstChild("9_Cage") == nil, "already built")
local folder = Instance.new("Folder")
folder.Name = "9_Cage"
local center = Vector3.new(-45, 0, -45)
local W, H, T = 26, 18, 1 -- inside width/depth, inside height, glass thickness
local function glass(name, cf, size)
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Material = Enum.Material.Glass
	p.Transparency = 0.55
	p.Reflectance = 0.15
	p.Color = Color3.fromRGB(190, 225, 235)
	p.Size = size
	p.CFrame = cf
	p.CastShadow = false
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p:AddTag("CageWall")
	p.Parent = folder
	return p
end
local half = W / 2 + T / 2
local y = H / 2
glass("WallN", CFrame.new(center + Vector3.new(0, y, -half)), Vector3.new(W + 2 * T, H, T))
glass("WallS", CFrame.new(center + Vector3.new(0, y, half)), Vector3.new(W + 2 * T, H, T))
glass("WallW", CFrame.new(center + Vector3.new(-half, y, 0)), Vector3.new(T, H, W))
glass("WallE", CFrame.new(center + Vector3.new(half, y, 0)), Vector3.new(T, H, W))
glass("Ceiling", CFrame.new(center + Vector3.new(0, H + T / 2, 0)), Vector3.new(W + 2 * T, T, W + 2 * T))
-- spawn pad: a copy of the Start pad's look
local startPad
for _, p in CS:GetTagged("MonsterSpawn") do if p:GetAttribute("Station") == "Start" then startPad = p end end
local pad = startPad:Clone()
for _, c in pad:GetChildren() do c:Destroy() end
pad.Name = "SpawnPad"
pad.CFrame = CFrame.new(center + Vector3.new(0, 0.1, 0))
pad:SetAttribute("Station", "Cage")
pad:SetAttribute("Order", 0) -- first station: the ball spawns in the cage
pad.Parent = folder
folder.Parent = arena
local tags = {}
for _, t in pad:GetTags() do table.insert(tags, t) end
return "built 9_Cage: " .. #CS:GetTagged("CageWall") .. " glass parts; pad tags " .. table.concat(tags, ",") .. " transparency " .. pad.Transparency
end
