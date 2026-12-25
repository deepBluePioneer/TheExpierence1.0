--!strict
--[[
	ViewCull (client): whether the camera can see a place this frame, so that
	work which only shows (moving parts, bending legs, flickering a glow) can be
	skipped for what is off screen or far away. Roblox already doesn't draw
	those; this saves the scripts' share.

	  ViewCull.Refresh()                         once at the top of a per-frame step: reads the camera
	  ViewCull.Sees(position, radius, far?) -> boolean
	      true when a ball of that radius there is inside the screen (widened by
	      CullConfig.Margin), or within Near of the camera, and no further than far
	  ViewCull.Count(name, stepped, all)         for the debug window: how many of a kind were stepped
	  ViewCull.Tuning                            a live copy of CullConfig (CullController's sliders)
	  ViewCull.Counts                            name -> { Stepped, All }
	  ViewCull.Trace, ViewCull.Traced            when Trace is on, every Sees is kept for the gizmos

	Rules for whoever skips with it: skip only what shows. Keep clocks and
	states that others read going, and step once more as a thing comes back into
	view so that it is where it should be.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local CullConfig = require(ReplicatedStorage.Source.Shared.CullConfig)

local ViewCull = {}

ViewCull.Tuning = table.clone(CullConfig) :: any -- (its Sliders stay the frozen ones: they are only read)
ViewCull.Counts = {} :: { [string]: { Stepped: number, All: number } }
ViewCull.Trace = false
ViewCull.Traced = {} :: { { At: Vector3, Radius: number, Seen: boolean } }

local at = CFrame.identity
local tanX, tanY, growX, growY = 1, 1, 1.5, 1.5
local ready = false

function ViewCull.Refresh()
	local camera = Workspace.CurrentCamera
	if not camera then
		ready = false
		return
	end
	-- (The level viewer's stand-in camera has no screen: it draws everything
	-- itself, from another eye, so there nothing may be skipped.)
	local size = (camera :: any).ViewportSize :: Vector2?
	if size == nil then
		ready = false
		return
	end
	local margin = math.rad(ViewCull.Tuning.Margin)
	local halfY = math.rad(camera.FieldOfView) / 2
	local halfX = math.atan(math.tan(halfY) * (if size.Y > 0 then size.X / size.Y else 1))
	at = camera.CFrame
	tanX, tanY = math.tan(math.min(halfX + margin, 1.5)), math.tan(math.min(halfY + margin, 1.5))
	growX, growY = math.sqrt(1 + tanX * tanX), math.sqrt(1 + tanY * tanY)
	ready = true
end

local function sees(position: Vector3, radius: number, far: number?): boolean
	local tuning = ViewCull.Tuning
	if not (tuning.Enabled and ready) then
		return true
	end
	local rel = at:PointToObjectSpace(position)
	local away = rel.Magnitude
	if far and away > far + radius then
		return false
	end
	if away <= tuning.Near + radius then
		return true
	end
	local depth = -rel.Z
	if depth <= -radius then
		return false
	end
	return math.abs(rel.X) <= depth * tanX + radius * growX and math.abs(rel.Y) <= depth * tanY + radius * growY
end

function ViewCull.Sees(position: Vector3, radius: number, far: number?): boolean
	local seen = sees(position, radius, far)
	if ViewCull.Trace and #ViewCull.Traced < 600 then
		table.insert(ViewCull.Traced, { At = position, Radius = radius, Seen = seen })
	end
	return seen
end

function ViewCull.Count(name: string, stepped: number, all: number)
	local count = ViewCull.Counts[name]
	if count then
		count.Stepped, count.All = stepped, all
	else
		ViewCull.Counts[name] = { Stepped = stepped, All = all }
	end
end

return ViewCull
