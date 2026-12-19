--!strict
--[[
	ClimbRoutes (server): the climb routes in the world, read from parts tagged
	Tags.ClimbRoute.

	A climb route part is invisible, anchored and has no collision. It holds:
	  Attachments "1", "2", ... "N"  points on the surfaces, in order. Each
	      attachment's UpVector is the surface normal there (out of the wall,
	      down from a ceiling, up from a floor). "1" and "N" sit on the floor.
	  Parts "Start" and "End" (invisible, no collision, CanQuery on, tiny) at
	      points "1" and "N",
	      each with an Attachment "LinkEnd", and a PathfindingLink between those
	      two attachments (Label = NavCrawlerConfig.LinkLabel, bidirectional), so
	      paths on the navigation mesh can use the route.

	Link rules found by testing (2026-12-19); break one and the navigation mesh
	silently ignores the link:
	  - The link's attachments must be in two different parts.
	  - Those parts need CanQuery = true.
	  - The label must not be "Climb": that is Roblox's truss-climbing label,
	    and with AgentCanClimb off links named so are ignored.

	A crawler rides a route with its centre at point + normal * (radius + gap),
	so the same route fits any ball size.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)

export type Point = { Position: Vector3, Normal: Vector3 }
export type Route = { Part: BasePart, Points: { Point } }

local ClimbRoutes = {}

-- The route stored in one route part, or nil if it has fewer than 2 points.
function ClimbRoutes.Read(part: BasePart): Route?
	local points: { Point } = {}
	local i = 1
	while true do
		local attachment = part:FindFirstChild(tostring(i))
		if not (attachment and attachment:IsA("Attachment")) then
			break
		end
		local cframe = attachment.WorldCFrame
		table.insert(points, { Position = cframe.Position, Normal = cframe.UpVector })
		i += 1
	end
	if #points < 2 then
		return nil
	end
	return { Part = part, Points = points }
end

-- Every route in the Workspace (cached; re-read when routes are tagged or
-- untagged, e.g. by SurfaceRouteBuilder).
local cache: { Route }? = nil
CollectionService:GetInstanceAddedSignal(Tags.ClimbRoute):Connect(function()
	cache = nil
end)
CollectionService:GetInstanceRemovedSignal(Tags.ClimbRoute):Connect(function()
	cache = nil
end)

function ClimbRoutes.All(): { Route }
	if cache then
		return cache
	end
	local routes = {}
	for _, part in CollectionService:GetTagged(Tags.ClimbRoute) do
		if part:IsA("BasePart") and part:IsDescendantOf(Workspace) then
			local route = ClimbRoutes.Read(part)
			if route then
				table.insert(routes, route)
			end
		end
	end
	cache = routes
	return routes
end

-- The route whose ends are nearest `from` and `to` (a link's two waypoints),
-- with its points in the direction of travel. nil if none is within `tolerance`.
function ClimbRoutes.Match(from: Vector3, to: Vector3, tolerance: number): { Point }?
	local best: { Point }? = nil
	local bestError = tolerance * 2
	for _, route in ClimbRoutes.All() do
		local points = route.Points
		local first, last = points[1].Position, points[#points].Position
		local forward = (first - from).Magnitude + (last - to).Magnitude
		local backward = (last - from).Magnitude + (first - to).Magnitude
		if forward < bestError then
			bestError = forward
			best = points
		end
		if backward < bestError then
			bestError = backward
			local reversed = table.clone(points)
			for i = 1, #reversed // 2 do
				local j = #reversed - i + 1
				reversed[i], reversed[j] = reversed[j], reversed[i]
			end
			best = reversed
		end
	end
	return best
end

return ClimbRoutes
