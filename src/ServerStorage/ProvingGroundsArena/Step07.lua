-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u136).
return function()
local folder = workspace.TestArena["9_Cage"]
assert(folder:FindFirstChild("LungeZone") == nil, "already built")
local zone = Instance.new("Part")
zone.Name = "LungeZone"
zone.Anchored = true
zone.CanCollide = false
zone.CanTouch = false
zone.CanQuery = true -- ZoneRoot's overlap queries need it
zone.Transparency = 1
zone.CastShadow = false
-- the glass is 28 wide outside (26 + 2 x 1); 10 studs more each side
zone.Size = Vector3.new(48, 24, 48)
zone.CFrame = CFrame.new(-45, 12, -45)
zone:AddTag("CageLungeZone")
zone.Parent = folder
return "LungeZone " .. tostring(zone.Size) .. " at " .. tostring(zone.Position)
end
