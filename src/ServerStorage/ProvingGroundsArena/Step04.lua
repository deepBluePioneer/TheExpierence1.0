-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u039).
return function()
local CHS=game:GetService("ChangeHistoryService")
local rec=CHS:TryBeginRecording("Route link ends")
local out={}
for _,r in workspace.TestArena.ClimbRoutes:GetChildren() do
 local old=r:FindFirstChildOfClass("PathfindingLink") if old then old:Destroy() end
 for _,n in {"Start","End"} do local o=r:FindFirstChild(n) if o then o:Destroy() end end
 local count=0 while r:FindFirstChild(tostring(count+1)) do count+=1 end
 local function endPart(name,att)
  local p=Instance.new("Part") p.Name=name p.Anchored=true p.CanCollide=false p.CanQuery=false p.CanTouch=false p.Transparency=1 p.Size=Vector3.one
  p.CFrame=CFrame.new(att.WorldPosition) p.Parent=r
  local a=Instance.new("Attachment") a.Name="LinkEnd" a.Parent=p
  return a
 end
 local l=Instance.new("PathfindingLink") l.Name="Link" l.Label="SurfaceRoute" l.IsBidirectional=true
 l.Attachment0=endPart("Start",r["1"]) l.Attachment1=endPart("End",r[tostring(count)]) l.Parent=r
 table.insert(out,r.Name.." points="..count)
end
if rec then CHS:FinishRecording(rec,Enum.FinishRecordingOperation.Commit) end
return table.concat(out,"\n")
end
