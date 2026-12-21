-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u013).
return function()
local A=workspace.TestArena
local function move(folder,x,z) local f=A[folder] f.Pad.CFrame=CFrame.new(x,0.1,z) f.Sign.CFrame=CFrame.new(x,9,z) end
move("3_DeadEnd",136,0)
move("7_Room",70,-75)
move("5_StairsLedge",70,40)
local f=A["5_StairsLedge"]
local s=0
for _,p in f:GetChildren() do if p.Name=="Step" then p:Destroy() end end
for i=1,12 do local p=Instance.new("Part") p.Name="Step" p.Anchored=true p.Size=Vector3.new(10,i,2) p.CFrame=CFrame.new(62,i/2,62+(i-1)*2+1) p.Color=Color3.fromRGB(150,150,155) p.Material=Enum.Material.Concrete p.Parent=f end
f.Ramp.CFrame=CFrame.new(78,6,67)
-- which end of the wedge is high?
local r=f.Ramp
local hiZ=(r.CFrame*CFrame.new(0,r.Size.Y/2,r.Size.Z/2)).Position.Z
return "ramp back-top z="..hiZ.." lookZ="..tostring(r.CFrame.LookVector)
end
