--!strict
--[[
	Solids: the few shapes the museum is built of, as anchored parts. Points are
	Vector3s in studs. A look is what it is made of (Materials).

	  Solids.Box(parent, name, cframe, size, look) -> Part
	  Solids.Bar(parent, name, a, b, wide, high, look) -> Part   from a to b, square ends
	  Solids.Wall(parent, name, a, b, y0, y1, half, look) -> Part
	    upright, from a to b on plan ({ x, z } each), `half` thick to each side
	  Solids.Post(parent, name, x, z, y0, y1, radius, look) -> Part    a round one
	  Solids.Triangle(parent, name, a, b, c, thick, out, look)
	    one or two wedges, with that face and `thick` behind it: out is a way it doesn't face
	  Solids.Slab(parent, name, a, b, d, thick, out, look) -> Part
	    the same for the rectangle with corner a and edges to b and d
	  Solids.Shape(parent, name, base, by, look) -> Part?
	    the box round a flat shape drawn out (Trim's pieces)
	  Solids.Ghost(part) -> part    nothing touches, sees or shades by it: small things
]]

local Materials = require(script.Parent.Materials)

local LEAST = 0.05 -- studs: no part is thinner

local Solids = {}

local function make(
	class: string,
	parent: Instance,
	name: string,
	cframe: CFrame,
	size: Vector3,
	look: Materials.Look
): any
	local p: any = Instance.new(class :: any)
	p.Name = name
	p.Anchored = true
	p.Size = size:Max(Vector3.one * LEAST)
	p.CFrame = cframe
	p.Color = look.color
	p.Material = look.material
	if look.clear then
		p.Transparency = look.clear
	end
	p.Parent = parent
	return p
end

function Solids.Box(parent: Instance, name: string, cframe: CFrame, size: Vector3, look: Materials.Look): Part
	return make("Part", parent, name, cframe, size, look)
end

function Solids.Bar(
	parent: Instance,
	name: string,
	a: Vector3,
	b: Vector3,
	wide: number,
	high: number,
	look: Materials.Look
): Part
	local along = (b - a).Unit
	local up = if math.abs(along.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis
	return make(
		"Part",
		parent,
		name,
		CFrame.lookAlong((a + b) / 2, along, up),
		Vector3.new(wide, high, (b - a).Magnitude),
		look
	)
end

function Solids.Wall(
	parent: Instance,
	name: string,
	a: { number },
	b: { number },
	y0: number,
	y1: number,
	half: number,
	look: Materials.Look
): Part
	local along = Vector3.new(b[1] - a[1], 0, b[2] - a[2])
	local middle = Vector3.new((a[1] + b[1]) / 2, (y0 + y1) / 2, (a[2] + b[2]) / 2)
	-- Its width runs along it, so that a level one has no turn at all.
	return make(
		"Part",
		parent,
		name,
		CFrame.fromMatrix(middle, along.Unit, Vector3.yAxis),
		Vector3.new(along.Magnitude, y1 - y0, half * 2),
		look
	)
end

local UPRIGHT = CFrame.Angles(0, 0, math.pi / 2)
function Solids.Post(
	parent: Instance,
	name: string,
	x: number,
	z: number,
	y0: number,
	y1: number,
	radius: number,
	look: Materials.Look
): Part
	local p = make(
		"Part",
		parent,
		name,
		CFrame.new(x, (y0 + y1) / 2, z) * UPRIGHT,
		Vector3.new(y1 - y0, radius * 2, radius * 2),
		look
	)
	p.Shape = Enum.PartType.Cylinder
	return p
end

function Solids.Triangle(
	parent: Instance,
	name: string,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	thick: number,
	out: Vector3,
	look: Materials.Look
)
	-- The longest side becomes b to c; the wedges meet under a.
	local ab, ac, bc = (b - a).Magnitude, (c - a).Magnitude, (c - b).Magnitude
	if ab >= ac and ab >= bc then
		a, c = c, a
	elseif ac >= ab and ac >= bc then
		a, b = b, a
	end
	local normal = (c - a):Cross(b - a).Unit
	local up, back = (c - b):Cross(normal).Unit, (c - b).Unit
	local high = math.abs((b - a):Dot(up))
	local shift = normal * (if normal:Dot(out) > 0 then thick / 2 else -thick / 2)
	local one, two = math.abs((b - a):Dot(back)), math.abs((c - a):Dot(back))
	if one > LEAST / 2 then
		make(
			"WedgePart",
			parent,
			name,
			CFrame.fromMatrix((a + b) / 2 + shift, normal, up, back),
			Vector3.new(thick, high, one),
			look
		)
	end
	if two > LEAST / 2 then
		make(
			"WedgePart",
			parent,
			name,
			CFrame.fromMatrix((a + c) / 2 + shift, -normal, up, -back),
			Vector3.new(thick, high, two),
			look
		)
	end
end

function Solids.Slab(
	parent: Instance,
	name: string,
	a: Vector3,
	b: Vector3,
	d: Vector3,
	thick: number,
	out: Vector3,
	look: Materials.Look
): Part
	local u, v = b - a, d - a
	local normal = u:Cross(v).Unit
	if normal:Dot(out) < 0 then
		normal = -normal
	end
	local middle = a + (u + v) / 2 + normal * (thick / 2)
	return make(
		"Part",
		parent,
		name,
		CFrame.fromMatrix(middle, u.Unit, normal),
		Vector3.new(u.Magnitude, thick, v.Magnitude),
		look
	)
end

function Solids.Shape(
	parent: Instance,
	name: string,
	base: { { number } },
	by: { number }?,
	look: Materials.Look
): Part?
	local points: { Vector3 } = {}
	local long, across = Vector3.zero, Vector3.zero
	for _, p in base do
		table.insert(points, Vector3.new(p[1], p[2], p[3]))
	end
	local drawn = if by then Vector3.new(by[1], by[2], by[3]) else Vector3.new(0, -LEAST, 0)
	local edges = { drawn }
	for n, p in points do
		table.insert(edges, points[n % #points + 1] - p)
	end
	for _, e in edges do
		if e.Magnitude > long.Magnitude then
			long = e
		end
	end
	if long.Magnitude < 1e-3 then
		return nil
	end
	local x = long.Unit
	-- Square to it: the way it is drawn, or its own widest side.
	for n, e in edges do
		local off = e - x * e:Dot(x)
		if off.Magnitude > across.Magnitude * 1.001 or n == 1 and off.Magnitude > 1e-3 then
			across = off
			if n == 1 then
				break
			end
		end
	end
	local y = across.Unit
	local z = x:Cross(y)
	local low, high = Vector3.one * math.huge, Vector3.one * -math.huge
	for _, p in points do
		for _, q in { p, p + drawn } do
			local at = Vector3.new(q:Dot(x), q:Dot(y), q:Dot(z))
			low, high = low:Min(at), high:Max(at)
		end
	end
	local middle = (low + high) / 2
	return make(
		"Part",
		parent,
		name,
		CFrame.fromMatrix(x * middle.X + y * middle.Y + z * middle.Z, x, y, z),
		high - low,
		look
	)
end

function Solids.Ghost(p: any): any
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p.CastShadow = false
	return p
end

return Solids
