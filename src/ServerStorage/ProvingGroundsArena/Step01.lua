-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u012).
return function()
local CHS=game:GetService("ChangeHistoryService")
local rec=CHS:TryBeginRecording("Build TestArena")
local old=workspace:FindFirstChild("TestArena") if old then old:Destroy() end
local bp=workspace.Baseplate
local top=bp.Position.Y+bp.Size.Y/2
local arena=Instance.new("Folder") arena.Name="TestArena"
local WALL=Color3.fromRGB(150,150,155) local DARK=Color3.fromRGB(110,110,118)
local function part(parent,name,size,cf,color,mat)
 local p=Instance.new("Part") p.Name=name p.Anchored=true p.Size=size p.CFrame=cf
 p.Color=color or WALL p.Material=mat or Enum.Material.Concrete p.TopSurface=Enum.SurfaceType.Smooth p.BottomSurface=Enum.SurfaceType.Smooth
 p.Parent=parent return p
end
local function at(x,y,z) return CFrame.new(x,top+y,z) end
local function station(name,order,x,z,blurb)
 local f=Instance.new("Folder") f.Name=order.."_"..name f.Parent=arena
 local pad=part(f,"Pad",Vector3.new(8,0.2,8),at(x,0.1,z),Color3.fromRGB(90,200,120),Enum.Material.Neon)
 pad.CanCollide=false pad.CanQuery=false pad.CanTouch=false
 pad:SetAttribute("Station",name) pad:SetAttribute("Order",order) pad:AddTag("MonsterSpawn")
 local sign=part(f,"Sign",Vector3.new(1,1,1),at(x,9,z),WALL) sign.Transparency=1 sign.CanCollide=false sign.CanQuery=false
 local bb=Instance.new("BillboardGui") bb.Size=UDim2.fromOffset(260,70) bb.AlwaysOnTop=false bb.MaxDistance=180 bb.Parent=sign
 local t=Instance.new("TextLabel") t.Size=UDim2.fromScale(1,1) t.BackgroundTransparency=1 t.Font=Enum.Font.GothamBold t.TextScaled=true t.TextColor3=Color3.new(1,1,1) t.TextStrokeTransparency=0.4
 t.Text=order..". "..name.."\n"..blurb t.Parent=bb
 return f
end
-- 1 Start
station("Start",1,0,0,"open floor")
-- 2 Pillars
local f=station("Pillars",2,70,-30,"route around obstacles")
for i=-2,2 do for j=-2,2 do part(f,"Pillar",Vector3.new(3,16,3),at(70+i*12,8,-2+j*12),DARK) end end
-- 3 Dead end (U opening faces +X: ball coming from start must go round)
f=station("DeadEnd",3,140,-30,"U wall, opening on the far side")
part(f,"WallBack",Vector3.new(2,14,34),at(124,7,0),WALL)
part(f,"WallN",Vector3.new(34,14,2),at(140,7,-16),WALL)
part(f,"WallS",Vector3.new(34,14,2),at(140,7,16),WALL)
-- 4 Corridor with a doorway
f=station("Corridor",4,0,62,"8 wide, doorway halfway")
part(f,"WallW",Vector3.new(2,14,60),at(-5,7,100),WALL)
part(f,"WallE",Vector3.new(2,14,60),at(5,7,100),WALL)
part(f,"DoorWallW",Vector3.new(0.5,14,2),at(-4,7,100),DARK) -- narrows to 7
part(f,"DoorWallE",Vector3.new(0.5,14,2),at(4,7,100),DARK)
part(f,"Lintel",Vector3.new(8,4,2),at(0,12,100),DARK)
local marker=part(f,"Doorway",Vector3.new(7,10,2),CFrame.lookAt((at(0,5,100)).Position,(at(0,5,101)).Position))
marker.Transparency=1 marker.CanCollide=false marker.CanQuery=false marker.CanTouch=false marker:AddTag("Doorway")
-- 5 Stairs, ramp and ledge
f=station("StairsLedge",5,70,62,"stairs up, ramp, drop off the edge")
part(f,"Platform",Vector3.new(30,12,30),at(70,6,100),DARK)
for s=1,12 do part(f,"Step",Vector3.new(10,s,2),at(62,s/2,85-s*2+1),WALL) end
local ramp=Instance.new("WedgePart") ramp.Name="Ramp" ramp.Anchored=true ramp.Size=Vector3.new(10,12,36) ramp.Color=WALL ramp.Material=Enum.Material.Concrete
ramp.CFrame=at(78,6,67)*CFrame.Angles(0,math.pi,0) ramp.Parent=f
-- 6 Low tunnel
f=station("Tunnel",6,140,62,"ceiling 7.5 studs, ball is 6")
part(f,"WallW",Vector3.new(2,7.5,40),at(134,3.75,100),WALL)
part(f,"WallE",Vector3.new(2,7.5,40),at(146,3.75,100),WALL)
part(f,"Roof",Vector3.new(14,1,40),at(140,8,100),DARK)
-- 7 Closed room, one opening on the far side
f=station("Room",7,70,-110,"enclosed, door on the far side")
part(f,"WallN",Vector3.new(32,14,2),at(70,7,-90),WALL)
part(f,"WallW",Vector3.new(2,14,32),at(54,7,-75),WALL)
part(f,"WallE",Vector3.new(2,14,32),at(86,7,-75),WALL)
part(f,"WallS_W",Vector3.new(12,14,2),at(60,7,-60),WALL)
part(f,"WallS_E",Vector3.new(12,14,2),at(80,7,-60),WALL)
arena.Parent=workspace
-- player spawn off to the side of Start
workspace.SpawnLocation.CFrame=at(-30,0.5,0)
if rec then CHS:FinishRecording(rec,Enum.FinishRecordingOperation.Commit) end
local n=0 for _ in arena:GetDescendants() do n+=1 end
return "arena built, "..n.." instances, floor top y="..top
end
