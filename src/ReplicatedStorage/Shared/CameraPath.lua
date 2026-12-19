--!strict
--[[
	CameraPath: a smooth camera move through a list of CFrames (a trailer
	shot). Pure maths, no instances.

	Positions follow a centripetal Catmull-Rom curve through every point (no
	overshoot or loops on uneven spacing), at an even speed along the curve.
	The view turns from one point's rotation to the next with smoothstep, so
	it eases at each point instead of snapping.

	  local path = CameraPath.new({ cf1, cf2, cf3 })
	  path:At(alpha)              CFrame at 0..1 of the way along
	  path:Sample(count)          { Vector3 } along the curve (for gizmos)
	  CameraPath.Ease(alpha, name)  "Linear", "InOutSine", "OutQuad", ...:
	                              CutsceneService Helper's easing names
]]

local TweenService = game:GetService("TweenService")

local SAMPLES_PER_SEGMENT = 24

local CameraPath = {}
CameraPath.__index = CameraPath

export type CameraPath = typeof(setmetatable(
	{} :: {
		Points: { CFrame },
		_lengths: { number }, -- cumulative curve length at each sample
		_samples: { { segment: number, t: number } },
		_total: number,
	},
	CameraPath
))

-- One centripetal Catmull-Rom segment from p1 to p2 (Barry-Goldman form).
local function catmull(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: number): Vector3
	local function knot(ti: number, a: Vector3, b: Vector3): number
		return ti + math.max((b - a).Magnitude ^ 0.5, 1e-4)
	end
	local t0 = 0
	local t1 = knot(t0, p0, p1)
	local t2 = knot(t1, p1, p2)
	local t3 = knot(t2, p2, p3)
	local u = t1 + (t2 - t1) * t
	local a1 = p0 * ((t1 - u) / (t1 - t0)) + p1 * ((u - t0) / (t1 - t0))
	local a2 = p1 * ((t2 - u) / (t2 - t1)) + p2 * ((u - t1) / (t2 - t1))
	local a3 = p2 * ((t3 - u) / (t3 - t2)) + p3 * ((u - t2) / (t3 - t2))
	local b1 = a1 * ((t2 - u) / (t2 - t0)) + a2 * ((u - t0) / (t2 - t0))
	local b2 = a2 * ((t3 - u) / (t3 - t1)) + a3 * ((u - t1) / (t3 - t1))
	return b1 * ((t2 - u) / (t2 - t1)) + b2 * ((u - t1) / (t2 - t1))
end

function CameraPath.new(points: { CFrame }): CameraPath
	assert(#points >= 1, "CameraPath needs at least one point")
	local self = setmetatable({
		Points = points,
		_lengths = {},
		_samples = {},
		_total = 0,
	}, CameraPath)
	-- Sample the curve to measure its length, for an even speed along it.
	local last: Vector3? = nil
	local total = 0
	for segment = 1, math.max(#points - 1, 1) do
		for i = 0, SAMPLES_PER_SEGMENT - 1 do
			local t = i / SAMPLES_PER_SEGMENT
			local p = self:_position(segment, t)
			if last then
				total += (p - last).Magnitude
			end
			last = p
			table.insert(self._samples, { segment = segment, t = t })
			table.insert(self._lengths, total)
		end
	end
	local finalSegment = math.max(#points - 1, 1)
	local p = self:_position(finalSegment, 1)
	if last then
		total += (p - last).Magnitude
	end
	table.insert(self._samples, { segment = finalSegment, t = 1 })
	table.insert(self._lengths, total)
	self._total = total
	return self
end

function CameraPath._position(self: CameraPath, segment: number, t: number): Vector3
	local pts = self.Points
	local n = #pts
	if n == 1 then
		return pts[1].Position
	end
	local p1 = pts[segment].Position
	local p2 = pts[segment + 1].Position
	-- Phantom points past the ends continue the line, so it doesn't curl.
	local p0 = if segment > 1 then pts[segment - 1].Position else p1 + (p1 - p2)
	local p3 = if segment + 2 <= n then pts[segment + 2].Position else p2 + (p2 - p1)
	return catmull(p0, p1, p2, p3, t)
end

-- Which segment and how far along it, at `alpha` of the curve's length.
function CameraPath._locate(self: CameraPath, alpha: number): (number, number)
	local samples, lengths = self._samples, self._lengths
	if self._total <= 1e-4 then
		-- The points sit on top of each other: move through them by time.
		local segments = math.max(#self.Points - 1, 1)
		local s = math.clamp(alpha, 0, 1) * segments
		local segment = math.clamp(math.floor(s) + 1, 1, segments)
		return segment, math.clamp(s - (segment - 1), 0, 1)
	end
	local want = math.clamp(alpha, 0, 1) * self._total
	local lo, hi = 1, #lengths
	while hi - lo > 1 do
		local mid = (lo + hi) // 2
		if lengths[mid] < want then
			lo = mid
		else
			hi = mid
		end
	end
	local span = lengths[hi] - lengths[lo]
	local f = if span > 1e-6 then (want - lengths[lo]) / span else 0
	local a, b = samples[lo], samples[hi]
	if a.segment == b.segment then
		return a.segment, a.t + (b.t - a.t) * f
	end
	-- Crossing into the next segment at this sample.
	return a.segment, a.t + (1 - a.t) * f
end

function CameraPath.At(self: CameraPath, alpha: number): CFrame
	local pts = self.Points
	if #pts == 1 then
		return pts[1]
	end
	local segment, t = self:_locate(alpha)
	local position = self:_position(segment, t)
	local smooth = t * t * (3 - 2 * t)
	local rotation = pts[segment].Rotation:Lerp(pts[segment + 1].Rotation, smooth)
	return CFrame.new(position) * rotation
end

function CameraPath.Sample(self: CameraPath, count: number): { Vector3 }
	local list = {}
	for i = 0, count do
		table.insert(list, self:At(i / count).Position)
	end
	return list
end

-- CutsceneService Helper's easing names: "Linear", or a direction and a
-- style run together ("InOutSine", "OutQuad", "InBack"...).
function CameraPath.Ease(alpha: number, name: string?): number
	alpha = math.clamp(alpha, 0, 1)
	if name == nil or name == "" or name == "Linear" then
		return alpha
	end
	local direction, style = string.match(name, "^(InOut)(%a+)$")
	if not direction then
		direction, style = string.match(name, "^(In)(%a+)$")
	end
	if not direction then
		direction, style = string.match(name, "^(Out)(%a+)$")
	end
	local ok, value = pcall(function()
		return TweenService:GetValue(alpha, (Enum.EasingStyle :: any)[style], (Enum.EasingDirection :: any)[direction])
	end)
	return if ok then value else alpha
end

return CameraPath
