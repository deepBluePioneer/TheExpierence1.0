-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u025).
return function()
local CHS=game:GetService("ChangeHistoryService")
local rec=CHS:TryBeginRecording("Climb routes")
local A=workspace.TestArena
for _,n in {"8_Canopy","ClimbRoutes"} do local o=A:FindFirstChild(n) if o then o:Destroy() end end
local WALL=Color3.fromRGB(150,150,155) local DARK=Color3.fromRGB(110,110,118)
local function part(parent,name,size,cf,color)
 local p=Instance.new("Part") p.Name=name p.Anchored=true p.Size=size p.CFrame=cf p.Color=color or WALL p.Material=Enum.Material.Concrete p.TopSurface=Enum.SurfaceType.Smooth p.BottomSurface=Enum.SurfaceType.Smooth p.Parent=parent return p
end
-- Station 8: canopy (ceiling to crawl under)
local f=Instance.new("Folder") f.Name="8_Canopy" f.Parent=A
part(f,"PillarW",Vector3.new(4,16,4),CFrame.new(-18,8,-80),DARK)
part(f,"PillarE",Vector3.new(4,16,4),CFrame.new(18,8,-80),DARK)
part(f,"Roof",Vector3.new(40,1,16),CFrame.new(0,16.5,-80),DARK)
local pad=part(f,"Pad",Vector3.new(8,0.2,8),CFrame.new(0,0.1,-80),Color3.fromRGB(90,200,120)) pad.Material=Enum.Material.Neon
pad.CanCollide=false pad.CanQuery=false pad.CanTouch=false pad:SetAttribute("Station","Canopy") pad:SetAttribute("Order",8) pad:AddTag("MonsterSpawn")
local sign=part(f,"Sign",Vector3.one,CFrame.new(0,21,-80)) sign.Transparency=1 sign.CanCollide=false sign.CanQuery=false
local bb=Instance.new("BillboardGui") bb.Size=UDim2.fromOffset(260,70) bb.MaxDistance=180 bb.Parent=sign
local t=Instance.new("TextLabel") t.Size=UDim2.fromScale(1,1) t.BackgroundTransparency=1 t.Font=Enum.Font.GothamBold t.TextScaled=true t.TextColor3=Color3.new(1,1,1) t.TextStrokeTransparency=0.4 t.Text="8. Canopy\nup a pillar, across the ceiling" t.Parent=bb

-- Climb routes
local routes=Instance.new("Folder") routes.Name="ClimbRoutes" routes.Parent=A
local X,Y=Vector3.xAxis,Vector3.yAxis
local function corner(list,edge,n1,n2,steps)
 for i=0,steps do local n=n1:Lerp(n2,i/steps).Unit table.insert(list,{edge,n}) end
end
local function route(name,pts)
 local holder=Instance.new("Part") holder.Name=name holder.Anchored=true holder.CanCollide=false holder.CanQuery=false holder.CanTouch=false holder.Transparency=1 holder.Size=Vector3.one
 holder.CFrame=CFrame.new(pts[1][1]) holder.Parent=routes
 for i,p in pts do
  local pos,n=p[1],p[2].Unit
  local ref=if math.abs(n.Y)>0.9 then Vector3.xAxis else Vector3.yAxis
  local right=ref:Cross(n).Unit
  local a=Instance.new("Attachment") a.Name=tostring(i) a.Parent=holder
  a.WorldCFrame=CFrame.fromMatrix(pos,right,n)
 end
 local link=Instance.new("PathfindingLink") link.Name="Link" link.Label="Climb" link.IsBidirectional=true
 link.Attachment0=holder["1"] link.Attachment1=holder[tostring(#pts)] link.Parent=holder
 holder:AddTag("ClimbRoute")
 return #pts
end
local out={}
-- A: over the dead end's back wall (x 123..125, top 14), outside -> inside the U
local p={{Vector3.new(117,0,0),Y},{Vector3.new(123,4,0),-X},{Vector3.new(123,10,0),-X}}
corner(p,Vector3.new(123,14,0),-X,Y,3) corner(p,Vector3.new(125,14,0),Y,X,3)
table.insert(p,{Vector3.new(125,10,0),X}) table.insert(p,{Vector3.new(125,4,0),X}) table.insert(p,{Vector3.new(131,0,0),Y})
table.insert(out,"DeadEndWall "..route("DeadEndWall",p))
-- B: up the platform's west face (x 55, top 12) onto its top
p={{Vector3.new(47,0,100),Y},{Vector3.new(55,4,100),-X},{Vector3.new(55,8,100),-X}}
corner(p,Vector3.new(55,12,100),-X,Y,3)
table.insert(p,{Vector3.new(62,12,100),Y})
table.insert(out,"PlatformWall "..route("PlatformWall",p))
-- C: over the corridor's east wall (x 4..6, top 14), inside -> outside
p={{Vector3.new(0,0,85),Y},{Vector3.new(4,4,85),-X},{Vector3.new(4,10,85),-X}}
corner(p,Vector3.new(4,14,85),-X,Y,3) corner(p,Vector3.new(6,14,85),Y,X,3)
table.insert(p,{Vector3.new(6,10,85),X}) table.insert(p,{Vector3.new(6,4,85),X}) table.insert(p,{Vector3.new(13,0,85),Y})
table.insert(out,"CorridorWall "..route("CorridorWall",p))
-- D: canopy: up the west pillar's inner face, across the roof's underside, down the east pillar
p={{Vector3.new(-9,0,-80),Y},{Vector3.new(-16,4,-80),X},{Vector3.new(-16,10,-80),X},
   {Vector3.new(-10,16,-80),-Y},{Vector3.new(0,16,-80),-Y},{Vector3.new(10,16,-80),-Y},
   {Vector3.new(16,10,-80),-X},{Vector3.new(16,4,-80),-X},{Vector3.new(9,0,-80),Y}}
table.insert(out,"Canopy "..route("Canopy",p))
if rec then CHS:FinishRecording(rec,Enum.FinishRecordingOperation.Commit) end
return table.concat(out,"\n")
end
