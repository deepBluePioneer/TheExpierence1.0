--!strict
--[[
	CrawlerDoorway (server)

	Finds the doorway ahead of a crawler precisely, so it can line up and pass
	through cleanly instead of snagging on the frame.

	Two sources:
	  1. Doorway markers: parts tagged Tags.Doorway placed in an opening
	     (Size.X = width, Size.Z = wall thickness, LookVector through the door).
	     Most reliable; optional.
	  2. Scan: step along the route ahead, measure the free width at each step
	     with left/right rays, and take the narrowest pinch. The two jamb hits
	     give the true centre, the line across the opening, and the wall
	     thickness (how long the pinch lasts).

	A Door is in world space:
	  Center   middle of the opening, at the crawler's height
	  Normal   direction of travel through it
	  Across   along the opening, jamb to jamb
	  Width    jamb to jamb
	  Depth    wall thickness
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

local UP = Vector3.yAxis

export type Door = {
	Center: Vector3,
	Normal: Vector3,
	Across: Vector3,
	Width: number,
	Depth: number,
	Source: string,
}

local CrawlerDoorway = {}

local function flat(v: Vector3): Vector3
	return Vector3.new(v.X, 0, v.Z)
end

function CrawlerDoorway.FromTags(position: Vector3, heading: Vector3, range: number): Door?
	local best: Door? = nil
	local bestDistance = range
	for _, instance in CollectionService:GetTagged(Tags.Doorway) do
		if not instance:IsA("BasePart") or instance:GetAttribute("DoorClosed") == true then
			continue -- a closed door: not a way through
		end
		local offset = flat(instance.Position - position)
		local distance = offset.Magnitude
		if distance > bestDistance or offset:Dot(heading) <= 0 then
			continue -- too far, or behind us
		end
		if math.abs(instance.Position.Y - position.Y) > instance.Size.Y / 2 + 2 then
			continue -- another floor
		end
		local look = flat(instance.CFrame.LookVector)
		if look.Magnitude < 1e-3 then
			continue
		end
		local normal = look.Unit
		if normal:Dot(heading) < 0 then
			normal = -normal
		end
		bestDistance = distance
		best = {
			Center = Vector3.new(instance.Position.X, position.Y, instance.Position.Z),
			Normal = normal,
			Across = UP:Cross(normal).Unit,
			Width = instance.Size.X,
			Depth = instance.Size.Z,
			Source = "Tag",
		}
	end
	return best
end

-- Free width across `heading` at `point`, plus the two jamb hit points.
local function widthAt(point: Vector3, right: Vector3, range: number, params: RaycastParams): (number, Vector3?, Vector3?)
	local leftHit = Workspace:Raycast(point, -right * range, params)
	local rightHit = Workspace:Raycast(point, right * range, params)
	local left = if leftHit then leftHit.Distance else range
	local rightDistance = if rightHit then rightHit.Distance else range
	return left + rightDistance,
		if leftHit then leftHit.Position else nil,
		if rightHit then rightHit.Position else nil
end

function CrawlerDoorway.Scan(position: Vector3, heading: Vector3, tuning: { [string]: any }, params: RaycastParams): Door?
	local right = heading:Cross(UP)
	if right.Magnitude < 1e-3 then
		return nil
	end
	right = right.Unit
	local sideRange: number = tuning.SenseSideRange
	local step: number = tuning.DoorScanStep
	local hereWidth = widthAt(position, right, sideRange, params)

	-- Don't scan through a wall: stop where the line ahead is blocked.
	local ahead = Workspace:Raycast(position, heading * tuning.DoorLookAhead, params)
	local maxDistance = if ahead then ahead.Distance - 0.5 else tuning.DoorLookAhead

	local bestWidth, bestDistance, bestLeft, bestRight = math.huge, 0, nil, nil
	local pinchStart, pinchEnd = nil, nil
	local distance = step
	while distance <= maxDistance do
		local point = position + heading * distance
		local width, leftPoint, rightPoint = widthAt(point, right, sideRange, params)
		local pinched = leftPoint ~= nil and rightPoint ~= nil and width < tuning.DoorwayWidth and width < hereWidth * 0.7
		if pinched then
			pinchStart = pinchStart or distance
			pinchEnd = distance
			if width < bestWidth then
				bestWidth, bestDistance, bestLeft, bestRight = width, distance, leftPoint, rightPoint
			end
		elseif pinchStart then
			break -- came out the other side of the opening
		end
		distance += step
	end
	if bestLeft == nil or bestRight == nil or pinchStart == nil or pinchEnd == nil then
		return nil
	end

	local leftPoint: Vector3, rightPoint: Vector3 = bestLeft, bestRight
	local across = flat(rightPoint - leftPoint)
	if across.Magnitude < 1e-3 then
		return nil
	end
	across = across.Unit
	local normal = across:Cross(UP).Unit
	if normal:Dot(heading) < 0 then
		normal = -normal
	end
	local middle = (leftPoint + rightPoint) / 2
	-- Centre of the wall's thickness, at our height.
	local centerAlong = (pinchStart + pinchEnd) / 2 - bestDistance
	local center = Vector3.new(middle.X, position.Y, middle.Z) + normal * centerAlong
	return {
		Center = center,
		Normal = normal,
		Across = across,
		Width = (rightPoint - leftPoint).Magnitude,
		Depth = math.max(pinchEnd - pinchStart, step),
		Source = "Scan",
	}
end

function CrawlerDoorway.Find(position: Vector3, heading: Vector3, tuning: { [string]: any }, params: RaycastParams): Door?
	return CrawlerDoorway.FromTags(position, heading, tuning.DoorLookAhead + 4)
		or CrawlerDoorway.Scan(position, heading, tuning, params)
end

return CrawlerDoorway
