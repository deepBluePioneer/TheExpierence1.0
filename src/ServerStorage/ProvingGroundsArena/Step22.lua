-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u190).
return function()
local cage = workspace.TestArena["9_Cage"]
local n = 0
for _, p in cage:GetDescendants() do
	if p:IsA("BasePart") then
		if p.Name:match("^TopRail") or p.Name == "LockerHandle" or p.Name == "ExtinguisherHead" then
			p.Material = Enum.Material.Metal p.MaterialVariant = "LabBrushedSteel" n += 1
		elseif p.Name:match("^Cap[NSEW]$") then
			p.Material = Enum.Material.Plastic n += 1
		elseif p.Name == "Base" and p.Parent.Name == "AlertSiren" then
			p.Material = Enum.Material.Metal n += 1
		end
	end
end
-- tally what the lab is made of now
local tally = {}
for _, p in cage:GetDescendants() do
	if p:IsA("BasePart") and p.Transparency < 1 then
		local k = p.Material.Name .. (p.MaterialVariant ~= "" and ("/" .. p.MaterialVariant) or "")
		tally[k] = (tally[k] or 0) + 1
	end
end
local out = {}
for k, v in tally do out[#out+1] = { k, v } end
table.sort(out, function(a, b) return a[2] > b[2] end)
local lines = { "touched " .. n .. " more" }
for _, e in out do lines[#lines+1] = e[2] .. " " .. e[1] end
return table.concat(lines, "\n")
end
