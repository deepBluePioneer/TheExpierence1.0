-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u095).
return function()
local m=game.ServerStorage.Source.Components.SurfaceRouteBuilder:Clone()
m.Parent=game.ServerStorage.Source.Components
local B=require(m) m:Destroy()
local r=B.Build(workspace.TestArena,{})
if not r.Why then return "stale" end
local CS=game:GetService("CollectionService")
local params=RaycastParams.new() params.FilterType=Enum.RaycastFilterType.Exclude params.RespectCanCollide=true
params.FilterDescendantsInstances=CS:GetTagged("ClimbRoute")
local gen=workspace.TestArena.ClimbRoutes.Generated:GetChildren()
local cuts,ceil,floaters,maxPts=0,{},0,0
for _,rt in gen do
 local pts={} for i=1,300 do local a=rt:FindFirstChild(tostring(i)) if not a then break end pts[i]=a end
 maxPts=math.max(maxPts,#pts)
 local hasCeil=false
 for i,a in pts do local n=a.WorldCFrame.UpVector local p=a.WorldPosition
  if n.Y<-0.7 then hasCeil=true end
  if i>1 then local q=pts[i-1].WorldPosition+pts[i-1].WorldCFrame.UpVector*0.3 if workspace:Raycast(q,p+n*0.3-q,params) then cuts+=1 end end
  if i>1 and i<#pts and not workspace:Raycast(p+n*0.4,-n*1.2,params) then floaters+=1 end
 end
 if hasCeil then local st=rt.Name:match("^(%a+)") ceil[st]=(ceil[st] or 0)+1 end
end
local c={} for k,v in ceil do table.insert(c,k..":"..v) end
local sk={} for k,v in r.Skipped do table.insert(sk,k.."="..v) end
return string.format("tried %d, added %d (skipped: %s)\ncross ceilings: %s\ncut-throughs %d, points off a surface %d, max points %d, thin parts %d: %s",r.Tried,r.Added,table.concat(sk,", "),table.concat(c,"  "),cuts,floaters,maxPts,#r.Thin,table.concat(r.Thin,"; "):gsub("Workspace.TestArena.",""))
end
