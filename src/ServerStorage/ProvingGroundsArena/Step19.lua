-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u178).
return function()
local room = workspace.TestArena["9_Cage"].LabRoom
local old = room:FindFirstChild("LabZone")
if old then old:Destroy() end
local zone = Instance.new("Part")
zone.Name = "LabZone"
zone.Anchored = true
zone.CanCollide = false
zone.CanTouch = false
zone.CanQuery = true -- ZoneRoot's overlap queries need it
zone.Transparency = 1
zone.CastShadow = false
-- the room's inside: x -180..-80, z -95..-8, y 0..30
zone.Size = Vector3.new(100, 30, 87)
zone.CFrame = CFrame.new(-130, 15, -51.5)
zone:AddTag("LabZone")
zone.Parent = room
return "LabZone placed"
end
