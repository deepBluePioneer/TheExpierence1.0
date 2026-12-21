-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u170).
return function()
local lab = workspace.TestArena["9_Cage"].Lab
local moved = 0
for _, p in lab:GetChildren() do
	if p:IsA("BasePart") and (p.Name:match("^Console") or p.Name:match("^Monitor") or p.Name == "Button") then
		p.CFrame = p.CFrame + Vector3.new(2, 0, 0)
		moved += 1
	end
end
local lane = {}
for _, p in lab:GetDescendants() do
	if p:IsA("BasePart") and p.CanCollide then
		local h = p.Size / 2
		local a, b = p.Position - h, p.Position + h
		if a.X < -116 and b.X > -124 and a.Y < 8 and b.Y > 0.3 and a.Z < -16 and b.Z > -36 then lane[#lane+1] = p.Name end
	end
end
return "moved " .. moved .. " console parts; solid in the lane now: " .. table.concat(lane, ", ")
end
