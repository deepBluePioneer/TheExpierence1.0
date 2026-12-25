--!strict
--[[
	RouteHolder: a route of points on an instance, for the client to read.

	An instance holds only about 1024 bytes of attributes in a Server Authority
	place: 14 points with their normals and times. A longer route used to end in
	"Attribute total payload exceeds 1024 bytes" and an arm that never came. So
	the points are spread over children of the holder, EACH to a child:

	  holder             Count, RouteId
	    Part1            Point1..8, Normal1..8, Time1..8, RouteId
	    Part2            the next 8, and so on

	  RouteHolder.Write(holder, points, normals?, times?, routeId)
	  RouteHolder.Read(holder) -> points?, normals?, times?
	      nil while a part of this route has not arrived yet (ask again next step)

	Read also takes the old way, every point on the holder itself (the first
	crawler's probe, short routes only).
]]

local RouteHolder = {}

local EACH = 8 -- points to a child: about 590 bytes of the 1024

function RouteHolder.Write(holder: Instance, points: { Vector3 }, normals: { Vector3 }?, times: { number }?, routeId: number)
	for k = 1, math.ceil(#points / EACH) do
		local part = holder:FindFirstChild("Part" .. k)
		if part == nil then
			local made = Instance.new("Configuration")
			made.Name = "Part" .. k
			made.Parent = holder
			part = made
		end
		local child = part :: Instance
		for j = 1, EACH do
			local i = (k - 1) * EACH + j
			child:SetAttribute("Point" .. j, points[i])
			child:SetAttribute("Normal" .. j, if normals then normals[i] else nil)
			child:SetAttribute("Time" .. j, if times then times[i] else nil)
		end
		child:SetAttribute("RouteId", routeId)
	end
	-- Last, so that whoever sees the new RouteId finds its points there.
	holder:SetAttribute("Count", #points)
	holder:SetAttribute("RouteId", routeId)
end

function RouteHolder.Read(holder: Instance): ({ Vector3 }?, { Vector3 }?, { number }?)
	local count = tonumber(holder:GetAttribute("Count")) or 0
	local points: { Vector3 } = {}
	local normals: { Vector3 } = {}
	local times: { number } = {}
	local function take(from: Instance, name: number)
		local point = from:GetAttribute("Point" .. name)
		if typeof(point) ~= "Vector3" then
			return
		end
		table.insert(points, point)
		local normal = from:GetAttribute("Normal" .. name)
		if typeof(normal) == "Vector3" then
			table.insert(normals, normal)
		end
		local t = from:GetAttribute("Time" .. name)
		if typeof(t) == "number" then
			table.insert(times, t)
		end
	end
	if holder:GetAttribute("Point1") ~= nil then
		for i = 1, count do
			take(holder, i)
		end
	else
		local routeId = holder:GetAttribute("RouteId")
		for k = 1, math.ceil(count / EACH) do
			local part = holder:FindFirstChild("Part" .. k)
			if part == nil or part:GetAttribute("RouteId") ~= routeId then
				return nil, nil, nil -- that part isn't here yet
			end
			for j = 1, math.min(EACH, count - (k - 1) * EACH) do
				take(part, j)
			end
		end
	end
	if #points < 2 then
		return nil, nil, nil
	end
	return points, if #normals == #points then normals else nil, if #times == #points then times else nil
end

return RouteHolder
