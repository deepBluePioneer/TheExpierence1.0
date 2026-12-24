--!strict
--!native
--[[
	Surfaces: small sums about flat shapes and roofs.

	  Surfaces.Within(shape, x, z)   is the point in this shape? Its points { x, z }
	                                 go round it in order
	  Surfaces.Crosses(a, b, box)    does the line between two points cross this
	                                 box, { x0, x1, z0, z1 }?
	  Surfaces.Under(roof, x, z)     the underside of a roof (Roofs) over a point,
	                                 studs; nil where it has none
]]

type Point = { number }

local Surfaces = {}

function Surfaces.Within(shape: { Point }, x: number, z: number): boolean
	local p = shape[#shape]
	for _, q in shape do
		if (q[1] - p[1]) * (z - p[2]) - (q[2] - p[2]) * (x - p[1]) < -1e-6 then
			return false
		end
		p = q
	end
	return true
end

function Surfaces.Crosses(a: Point, b: Point, box: { number }): boolean
	local from, to = 0, 1
	for k = 1, 2 do
		local at, d, low, high = a[k], b[k] - a[k], box[k * 2 - 1], box[k * 2]
		if d == 0 then
			if at < low or at > high then
				return false
			end
			continue
		end
		local s, t = (low - at) / d, (high - at) / d
		from = math.max(from, math.min(s, t))
		to = math.min(to, math.max(s, t))
	end
	return from <= to
end

function Surfaces.Under(roof: any, x: number, z: number): number?
	for _, piece in roof.pieces do
		local points = piece.points
		local inside = true
		local p = points[#points]
		for _, q in points do
			if (q[1] - p[1]) * (z - p[3]) - (q[3] - p[3]) * (x - p[1]) < -1e-6 then
				inside = false
				break
			end
			p = q
		end
		if not inside then
			continue
		end
		-- On the plane through its first three corners.
		local a, b, c = points[1], points[2], points[3]
		local ux, uy, uz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
		local vx, vy, vz = c[1] - a[1], c[2] - a[2], c[3] - a[3]
		local nx, ny, nz = uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx
		if math.abs(ny) > 1e-6 then
			return a[2] - (nx * (x - a[1]) + nz * (z - a[3])) / ny
		end
	end
	return nil
end

return Surfaces
