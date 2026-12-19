--!strict
--[[
	ProbeRoute: polyline maths shared by the server (CrawlerProbe, which
	senses with the tip) and the client (TentacleBall, which lays the probing
	limb along the route), so both agree where the tip is.

	A route is a list of points; distances are measured along it.

	  Simplify(points, maxPoints, maxLength)  drop near-straight points, cap count and length
	  Measure(points)                         cumulative distances (route[1] = 0)
	  PointAt(points, cumulative, distance)   point + direction that far along
	  TipDistance(attributes, serverNow)      how far along the tip is right now
]]

local ProbeRoute = {}

-- Fewer, more meaningful points: corners stay, straight runs collapse.
function ProbeRoute.Simplify(points: { Vector3 }, maxPoints: number, maxLength: number): { Vector3 }
	if #points <= 1 then
		return table.clone(points)
	end
	local kept = { points[1] }
	for i = 2, #points - 1 do
		local before = points[i] - kept[#kept]
		local after = points[i + 1] - points[i]
		if before.Magnitude > 1e-3 and after.Magnitude > 1e-3 and before.Unit:Dot(after.Unit) < 0.985 then
			table.insert(kept, points[i])
		end
	end
	table.insert(kept, points[#points])

	-- Cut at maxLength.
	local out = { kept[1] }
	local total = 0
	for i = 2, #kept do
		local segment = kept[i] - kept[i - 1]
		local length = segment.Magnitude
		if total + length >= maxLength then
			if length > 1e-3 then
				table.insert(out, kept[i - 1] + segment.Unit * (maxLength - total))
			end
			break
		end
		total += length
		table.insert(out, kept[i])
	end

	-- Too many corners: keep evenly spaced ones (always the ends).
	if #out > maxPoints then
		local thinned = {}
		for k = 0, maxPoints - 1 do
			local index = 1 + math.round(k * (#out - 1) / (maxPoints - 1))
			table.insert(thinned, out[index])
		end
		out = thinned
	end
	return out
end

function ProbeRoute.Measure(points: { Vector3 }): { number }
	local cumulative = { 0 }
	for i = 2, #points do
		cumulative[i] = cumulative[i - 1] + (points[i] - points[i - 1]).Magnitude
	end
	return cumulative
end

-- The point `distance` along the route (clamped to its ends) and the way it runs there.
function ProbeRoute.PointAt(points: { Vector3 }, cumulative: { number }, distance: number): (Vector3, Vector3)
	local count = #points
	if count == 0 then
		return Vector3.zero, Vector3.zAxis
	elseif count == 1 then
		return points[1], Vector3.zAxis
	end
	if distance <= 0 then
		local d = points[2] - points[1]
		return points[1], if d.Magnitude > 1e-3 then d.Unit else Vector3.zAxis
	end
	for i = 2, count do
		if distance <= cumulative[i] or i == count then
			local a, b = points[i - 1], points[i]
			local span = cumulative[i] - cumulative[i - 1]
			local t = if span > 1e-6 then math.clamp((distance - cumulative[i - 1]) / span, 0, 1) else 1
			local d = b - a
			return a:Lerp(b, t), if d.Magnitude > 1e-3 then d.Unit else Vector3.zAxis
		end
	end
	return points[count], Vector3.zAxis
end

export type Timing = {
	Phase: string, -- "Rise" | "Snake" | "Hold" | "Retract" | ""
	Start: number, -- server time the tip set off
	Speed: number,
	Length: number, -- route length
	RetractStart: number,
	RetractFrom: number, -- how far out it was when it started back
	RetractSpeed: number,
}

-- How far along the route the tip is.
function ProbeRoute.TipDistance(timing: Timing, serverNow: number): number
	local phase = timing.Phase
	if phase == "Snake" or phase == "Hold" then
		return math.clamp((serverNow - timing.Start) * timing.Speed, 0, timing.Length)
	elseif phase == "Retract" then
		return math.max(0, timing.RetractFrom - (serverNow - timing.RetractStart) * timing.RetractSpeed)
	end
	return 0
end

-- How far along the route the point nearest `position` is (for carrying a
-- tip from one route onto a new one without it jumping).
function ProbeRoute.Nearest(points: { Vector3 }, cumulative: { number }, position: Vector3): number
	local best, bestDistance = 0, math.huge
	for i = 2, #points do
		local a, b = points[i - 1], points[i]
		local segment = b - a
		local length2 = segment:Dot(segment)
		local t = if length2 > 1e-6 then math.clamp((position - a):Dot(segment) / length2, 0, 1) else 0
		local distance = (a + segment * t - position).Magnitude
		if distance < bestDistance then
			bestDistance = distance
			best = cumulative[i - 1] + (cumulative[i] - cumulative[i - 1]) * t
		end
	end
	return best
end

return ProbeRoute
