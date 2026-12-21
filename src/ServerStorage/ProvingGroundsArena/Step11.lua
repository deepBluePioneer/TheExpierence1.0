-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u164).
return function()
-- Anything already in the space the room will take (x -185..-75, z -100..0)?
local hits = {}
local params = OverlapParams.new()
params.FilterType = Enum.RaycastFilterType.Exclude
params.FilterDescendantsInstances = { workspace.Baseplate, workspace.TestArena["9_Cage"] }
for _, p in workspace:GetPartBoundsInBox(CFrame.new(-130, 15, -50), Vector3.new(110, 30, 100), params) do
	hits[#hits+1] = p:GetFullName()
	if #hits > 10 then break end
end
if #hits > 0 then return "occupied: " .. table.concat(hits, ", ") end
-- Move the whole cage: centre (-45, 0, -45) -> (-120, 0, -50).
local delta = Vector3.new(-75, 0, -5)
local cage = workspace.TestArena["9_Cage"]
local n = 0
for _, d in cage:GetDescendants() do
	if d:IsA("BasePart") then d.CFrame = d.CFrame + delta n += 1 end
end
return string.format("moved %d parts; front glass now at z=%.1f, cell centre x=%.1f", n, cage.WallS.Position.Z, cage.SpawnPad.Position.X)
end
