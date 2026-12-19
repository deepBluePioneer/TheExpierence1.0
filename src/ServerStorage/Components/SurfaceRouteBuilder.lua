--!strict
--[[
	SurfaceRouteBuilder: adds climb routes (ClimbRoutes format) all over a
	level's geometry, so every wall, pillar and ceiling has several ways up,
	down and across, each joined to the navigation mesh by a PathfindingLink.

	How: for every tall anchored part under `root`, on each of its upright side
	faces, it sets lanes across the face (one per LaneSpacing studs, at least
	one), each tried straight out and at the Angles slants (so ceilings get
	crossed at a slant too). From a floor spot FloorClear studs out in front of each lane a walker
	crawls the real surfaces with raycasts, kept to the vertical slice through
	the lane: along the floor to the face, up it, round outer edges (over a
	wall top, down its far side) and into inner corners (onto a ceiling, across
	it, down the next pillar or wall), until it has run FloorClear studs along a
	floor with room around it. A lane becomes a route when the walker:
	  - climbed at least MinHeight studs of wall / ceiling in one go (stairs and
	    kerbs don't count: the mesh walks those),
	  - ended on open floor (EndPad studs of floor round the end, Headroom above;
	    a ledge, pillar top or roof edge isn't: it carries on over and down),
	  - isn't the same as a route already there (both ends within Dedupe).

	Build(root, options?) -> report    adds routes in root.ClimbRoutes.Generated
	Clear(root)                        removes the generated ones (hand-made stay)

	Works in Edit (run it once, save the place) and at run time (call it after
	a level is built, e.g. after LevelService builds a Chapter). Hand-made
	routes in root.ClimbRoutes are kept and count for de-duplication.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)

local UP = Vector3.yAxis
local HOVER = 0.5 -- the walker's eye above the surface

export type Options = {
	LaneSpacing: number?, -- studs between routes on one face
	MinHeight: number?, -- a part must be this tall, and a route must climb this much in one go
	FloorClear: number?, -- studs the route's ends sit out from the wall, along the floor
	EndPad: number?, -- studs of floor needed round each end (no pillar tops or ledges)
	Headroom: number?, -- clear studs above each end
	Step: number?, -- walker step
	PointSpacing: number?, -- studs between kept route points (corners are always kept)
	MaxLength: number?, -- longest route
	Dedupe: number?, -- a route whose two ends are both this close to another's is a copy
	MinPerPart: number?, -- parts with fewer routes than this are listed in the report
	Angles: { number }?, -- degrees each lane is also tried at, off straight out from the face (ways across ceilings at a slant)
	Exclude: { Instance }?, -- left out (not climbed, not hit)
}

export type Report = {
	Added: number,
	Tried: number,
	Skipped: { [string]: number }, -- why lanes didn't become routes
	ByPart: { [string]: number },
	Why: { [string]: { [string]: number } }, -- per part, why its lanes didn't become routes
	Thin: { string }, -- parts with fewer than MinPerPart routes
}

type Point = { Position: Vector3, Normal: Vector3 }

local DEFAULTS = {
	LaneSpacing = 7,
	MinHeight = 4,
	FloorClear = 3,
	EndPad = 2.5,
	Headroom = 4,
	Step = 0.6,
	PointSpacing = 2,
	MaxLength = 160,
	Dedupe = 3,
	MinPerPart = 2,
	Angles = { 0, 35, -35 },
}

local SurfaceRouteBuilder = {}

local function settings(options: Options?): typeof(DEFAULTS)
	local merged = table.clone(DEFAULTS)
	for key, value in (options or {}) :: any do
		if (merged :: any)[key] ~= nil then
			(merged :: any)[key] = value
		end
	end
	return merged
end

-- `v` flattened into the slice (no component along `planeNormal`), unit.
local function inPlane(v: Vector3, planeNormal: Vector3): Vector3?
	local flat = v - planeNormal * v:Dot(planeNormal)
	return if flat.Magnitude > 1e-3 then flat.Unit else nil
end

local function isFloor(normal: Vector3): boolean
	return normal.Y > 0.7
end

-- Open floor at `position`: floor all round within `pad` at about this height,
-- `headroom` clear above, nothing in the way.
local function openFloor(position: Vector3, pad: number, headroom: number, params: RaycastParams): boolean
	local up = Workspace:Raycast(position + UP * 0.2, UP * headroom, params)
	if up then
		return false
	end
	for _, direction in { Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis } do
		local from = position + UP * 1 + direction * pad
		if Workspace:Raycast(position + UP * 1, direction * pad, params) then
			return false
		end
		local down = Workspace:Raycast(from, -UP * 2, params)
		if not down or not isFloor(down.Normal) or math.abs(down.Position.Y - position.Y) > 0.6 then
			return false
		end
	end
	return true
end

-- Crawls the surfaces from `start` (on a floor) heading `heading`, kept to the
-- vertical slice whose normal is `planeNormal`. Returns the points, or nil and why.
local function walk(
	start: Vector3,
	startNormal: Vector3,
	heading: Vector3,
	planeNormal: Vector3,
	params: RaycastParams,
	o: typeof(DEFAULTS)
): ({ Point }?, string?)
	local p, n, t = start, startNormal, heading
	local points: { Point } = { { Position = p, Normal = n } }
	local function keep(position: Vector3, normal: Vector3, force: boolean)
		if force or (position - points[#points].Position).Magnitude >= o.PointSpacing then
			table.insert(points, { Position = position, Normal = normal })
		end
	end
	local length = 0
	local climbed = false -- has had a wall/ceiling stretch of MinHeight
	local offFloor = 0 -- the current wall/ceiling stretch
	local floorRun = 0 -- studs along a floor since coming down
	local approach = 0 -- studs along the first floor before reaching a face
	local corners = 0

	local steps = 0
	while length < o.MaxLength do
		steps += 1
		if steps > o.MaxLength / o.Step * 3 then
			return nil, "stuck"
		end
		local origin = p + n * HOVER
		-- Inner corner: a surface ahead (floor into wall, wall into ceiling ...).
		local ahead = Workspace:Raycast(origin, t * (o.Step + HOVER), params)
		if ahead and ahead.Normal:Dot(t) < -0.3 then
			local newN = inPlane(ahead.Normal, planeNormal)
			local newT = newN and inPlane(n - newN * n:Dot(newN), planeNormal)
			if not newN or not newT then
				return nil, "corner out of the slice"
			end
			keep(p, n, true)
			length += ahead.Distance
			p, n, t = ahead.Position, newN, newT
			keep(p, n, true)
			corners += 1
		else
			local q = origin + t * o.Step
			local down = Workspace:Raycast(q, -n * (HOVER + o.Step * 1.2), params)
			if down and down.Normal:Dot(n) > 0.4 then
				-- Along the surface (follows slopes).
				local newN = inPlane(down.Normal, planeNormal) or n
				local newT = inPlane(planeNormal:Cross(newN), planeNormal)
				if newT and newT:Dot(t) < 0 then
					newT = -newT
				end
				length += (down.Position - p).Magnitude
				p, n, t = down.Position, newN, newT or t
				keep(p, n, false)
			else
				-- Outer corner: round the edge, onto the face beyond it.
				local below = q - n * (HOVER + 0.35)
				local back = Workspace:Raycast(below, -t * (o.Step + HOVER + 0.6), params)
				if not back then
					return nil, "fell off an edge"
				end
				local newN = inPlane(back.Normal, planeNormal)
				if not newN then
					return nil, "corner out of the slice"
				end
				keep(p, n, true)
				local edge = back.Position + n * 0.35
				for k = 1, 2 do
					local turning = n:Lerp(newN, k / 3)
					table.insert(points, { Position = edge, Normal = if turning.Magnitude > 1e-3 then turning.Unit else newN })
				end
				length += (back.Position - p).Magnitude
				local newT = -n
				p, n, t = back.Position, newN, newT
				keep(p, n, true)
				corners += 1
			end
		end

		if isFloor(n) then
			if offFloor >= o.MinHeight then
				climbed = true
			end
			offFloor = 0
			if climbed then
				floorRun += o.Step
				if floorRun >= o.FloorClear then
					if openFloor(p, o.EndPad, o.Headroom, params) then
						keep(p, n, true)
						return points, nil
					end
					-- A ledge, pillar top or roof edge: carry on (over and down the far side).
				end
			else
				approach += o.Step
				if approach > o.FloorClear * 3 then
					return nil, "no face to climb"
				end
			end
		else
			offFloor += o.Step
			floorRun = 0
		end
		if corners > 24 then
			return nil, "too many corners"
		end
	end
	return nil, "too long"
end

local function routeEnds(part: Instance): (Vector3?, Vector3?)
	local first = part:FindFirstChild("1")
	local count = 0
	for _, child in part:GetChildren() do
		if child:IsA("Attachment") and tonumber(child.Name) then
			count = math.max(count, tonumber(child.Name) :: number)
		end
	end
	local last = part:FindFirstChild(tostring(count))
	if first and first:IsA("Attachment") and last and last:IsA("Attachment") then
		return first.WorldPosition, last.WorldPosition
	end
	return nil, nil
end

local function makeRoute(points: { Point }, planeNormal: Vector3, name: string, parent: Instance)
	local centre = Vector3.zero
	for _, point in points do
		centre += point.Position
	end
	centre /= #points
	local route = Instance.new("Part")
	route.Name = name
	route.Size = Vector3.one
	route.Transparency = 1
	route.Anchored = true
	route.CanCollide = false
	route.CanTouch = false
	route.CanQuery = false
	route.CFrame = CFrame.new(centre)
	route:SetAttribute("Generated", true)
	for i, point in points do
		local attachment = Instance.new("Attachment")
		attachment.Name = tostring(i)
		local x = inPlane(planeNormal, point.Normal) or planeNormal
		attachment.Parent = route
		attachment.WorldCFrame = CFrame.fromMatrix(point.Position, x, point.Normal)
	end
	local ends = {}
	for _, which in { { "Start", points[1] }, { "End", points[#points] } } do
		local endPart = Instance.new("Part")
		endPart.Name = which[1] :: string
		endPart.Size = Vector3.one * 0.2
		endPart.Transparency = 1
		endPart.Anchored = true
		endPart.CanCollide = false
		endPart.CanTouch = false
		endPart.CanQuery = true -- the navigation mesh ignores links on parts without it
		endPart.CFrame = CFrame.new((which[2] :: Point).Position)
		local attachment = Instance.new("Attachment")
		attachment.Name = "LinkEnd"
		attachment.Parent = endPart
		endPart.Parent = route
		table.insert(ends, attachment)
	end
	local link = Instance.new("PathfindingLink")
	link.Name = "Link"
	link.Attachment0 = ends[1]
	link.Attachment1 = ends[2]
	link.Label = Config.LinkLabel
	link.IsBidirectional = true
	link.Parent = route
	route.Parent = parent
	route:AddTag(Tags.ClimbRoute)
end

function SurfaceRouteBuilder.Clear(root: Instance)
	local folder = root:FindFirstChild("ClimbRoutes")
	local generated = folder and folder:FindFirstChild("Generated")
	if generated then
		generated:Destroy()
	end
end

function SurfaceRouteBuilder.Build(root: Instance, options: Options?): Report
	local o = settings(options)
	SurfaceRouteBuilder.Clear(root)
	local folder = root:FindFirstChild("ClimbRoutes")
	if not folder then
		folder = Instance.new("Folder")
		folder.Name = "ClimbRoutes"
		folder.Parent = root
	end
	local generated = Instance.new("Folder")
	generated.Name = "Generated"

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local exclude: { Instance } = table.clone(options and options.Exclude or {})
	for _, route in CollectionService:GetTagged(Tags.ClimbRoute) do
		table.insert(exclude, route)
	end
	table.insert(exclude, generated)
	params.FilterDescendantsInstances = exclude
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.RespectCanCollide = true
	overlap.FilterDescendantsInstances = exclude

	-- Ends of routes already there, for de-duplication.
	local ends: { { Vector3 } } = {}
	for _, route in CollectionService:GetTagged(Tags.ClimbRoute) do
		local a, b = routeEnds(route)
		if a and b then
			table.insert(ends, { a, b })
		end
	end
	local function isCopy(a: Vector3, b: Vector3): boolean
		for _, pair in ends do
			if
				((pair[1] - a).Magnitude < o.Dedupe and (pair[2] - b).Magnitude < o.Dedupe)
				or ((pair[1] - b).Magnitude < o.Dedupe and (pair[2] - a).Magnitude < o.Dedupe)
			then
				return true
			end
		end
		return false
	end

	local report: Report = { Added = 0, Tried = 0, Skipped = {}, ByPart = {}, Why = {}, Thin = {} }
	local current = ""
	local function skip(reason: string)
		report.Skipped[reason] = (report.Skipped[reason] or 0) + 1
		local why = report.Why[current] or {}
		report.Why[current] = why
		why[reason] = (why[reason] or 0) + 1
	end

	local excluded: { [Instance]: boolean } = {}
	for _, instance in exclude do
		excluded[instance] = true
	end
	local function isExcluded(part: BasePart): boolean
		for instance in excluded do
			if part == instance or part:IsDescendantOf(instance) then
				return true
			end
		end
		return false
	end

	for _, part in root:GetDescendants() do
		if not part:IsA("BasePart") or not part.Anchored or not part.CanCollide or part:IsA("Terrain") then
			continue
		end
		if isExcluded(part) or part.CFrame.UpVector.Y < 0.9 then
			continue
		end
		local size = part.Size
		if size.Y < o.MinHeight then
			continue
		end
		local label = part:GetFullName()
		report.ByPart[label] = report.ByPart[label] or 0
		current = label
		local cframe = part.CFrame
		local bottom = cframe.Position.Y - size.Y / 2
		for _, face in {
			{ cframe.RightVector, size.X, cframe.LookVector, size.Z },
			{ -cframe.RightVector, size.X, cframe.LookVector, size.Z },
			{ cframe.LookVector, size.Z, cframe.RightVector, size.X },
			{ -cframe.LookVector, size.Z, cframe.RightVector, size.X },
		} do
			local out, depth, across, width = face[1], face[2], face[3], face[4]
			out = Vector3.new(out.X, 0, out.Z).Unit
			across = Vector3.new(across.X, 0, across.Z).Unit
			local lanes = math.max(1, math.floor(width / o.LaneSpacing))
			for lane = 1, lanes do
				report.Tried += 1
				local offset = ((lane - 0.5) / lanes - 0.5) * width
				local faceSpot = Vector3.new(cframe.Position.X, bottom + 1, cframe.Position.Z) + out * (depth / 2) + across * offset
				for _, angle in o.Angles do
					if angle ~= 0 then
						report.Tried += 1
					end
					local slant = CFrame.Angles(0, math.rad(angle), 0):VectorToWorldSpace(out)
					local above = faceSpot + slant * (o.FloorClear / math.cos(math.rad(angle)))
					if #Workspace:GetPartBoundsInRadius(above + UP * 1, 0.6, overlap) > 0 then
						skip("start blocked")
						continue
					end
					local floor = Workspace:Raycast(above + UP * 1, -UP * 4, params)
					if not floor or not isFloor(floor.Normal) then
						skip("no floor in front")
						continue
					end
					if not openFloor(floor.Position, 1.5, o.Headroom, params) then
						skip("start cramped")
						continue
					end
					local heading = -slant
					local planeNormal = heading:Cross(UP).Unit
					local points, why = walk(floor.Position, floor.Normal, heading, planeNormal, params, o)
					if not points then
						skip(why or "?")
						continue
					end
					local a, b = points[1].Position, points[#points].Position
					if isCopy(a, b) then
						skip("copy")
						continue
					end
					table.insert(ends, { a, b })
					report.Added += 1
					report.ByPart[label] += 1
					makeRoute(points, planeNormal, string.format("%s_%d", part.Name, report.ByPart[label]), generated)
				end
			end
		end
	end
	for label, count in report.ByPart do
		if count < o.MinPerPart then
			table.insert(report.Thin, string.format("%s (%d)", label, count))
		end
	end
	generated.Parent = folder
	return report
end

return SurfaceRouteBuilder
