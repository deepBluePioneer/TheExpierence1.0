--!strict
--[[
	Check: looks a built museum over with rays, against the data it was built from:
	floors and roofs where they should be, walls without holes, doorways open, and
	stairs that can be walked. For the Studio command bar, in Edit or in a playtest.

	  Check.Shell(L, folder) -> { string }   a line for each kind of fault, at most four of
	                                         each; the last line sums it up. folder: what
	                                         Builder.Build put it in, in Workspace.
]]

local Check = {}

local SHELL =
	{ Floor = true, Step = true, Wall = true, Post = true, Ceiling = true, CeilingSide = true, RoofGlass = true }

function Check.Shell(L: any, folder: Instance): { string }
	local lines: { string } = {}
	local wrong, looked, shown = 0, 0, {} :: { [string]: number }
	local function bad(what: string, ...: any)
		wrong += 1
		shown[what] = (shown[what] or 0) + 1
		if shown[what] <= 4 then
			local words = { "WRONG", what }
			for _, v in { ... } do
				table.insert(words, tostring(v))
			end
			table.insert(lines, table.concat(words, " "))
		end
	end
	local T = L.tile
	local shell = RaycastParams.new()
	shell.FilterType = Enum.RaycastFilterType.Include
	local parts: { Instance } = {}
	for _, d in folder:GetDescendants() do
		if d:IsA("BasePart") and SHELL[d.Name] then
			table.insert(parts, d)
		end
	end
	shell.FilterDescendantsInstances = parts
	local function cast(from: Vector3, to: Vector3): RaycastResult?
		looked += 1
		return workspace:Raycast(from, to - from, shell)
	end
	local tops: { [string]: any } = {}
	for _, s in L.spaces do
		tops[s.name] = s
	end
	-- Floors and roofs, over the middle of every whole tile.
	local heights: { { any } } = {}
	for _, roof in L.roofs do
		for _, p in roof.pieces do
			local x, z, y = 0, 0, 0
			for _, v in p.points do
				x, y, z = x + v[1] / #p.points, y + v[2] / #p.points, z + v[3] / #p.points
			end
			local edge = math.huge
			for n, v in p.points do
				local w = p.points[n % #p.points + 1]
				local dx, dz = w[1] - v[1], w[3] - v[3]
				edge = math.min(
					edge,
					math.abs((x - v[1]) * dz - (z - v[3]) * dx) / math.max(0.01, math.sqrt(dx * dx + dz * dz))
				)
			end
			if edge < 0.7 then
				continue -- a sliver: the roof's sides are nearer than that
			end
			table.insert(heights, { x, y, z, roof })
		end
	end
	for name, tiles in L.floors do
		for _, tile in tiles do
			if tile.shape then
				continue
			end
			local at = Vector3.new((tile.i + 0.53) * T, tile.y or tops[name].floor, (tile.j + 0.46) * T) -- off the seams
			if tile.y then
				local down = cast(at + Vector3.yAxis * 3, at - Vector3.yAxis * 3)
				if not down or down.Instance.Name ~= "Floor" or math.abs(down.Position.Y - tile.y) > 0.02 then
					bad("floor", name, at, down and down.Instance.Name, down and down.Position.Y)
				end
			end
			local up = cast(Vector3.new(at.X, tops[name].top - 1, at.Z), Vector3.new(at.X, tops[name].top + 200, at.Z))
			if not up then
				bad("no roof over", name, at)
			end
		end
	end
	-- Every ceiling within 6 studs of what the roof has within a tile of there: its curves and corners are simpler than in the data.
	local near: { [string]: { { any } } } = {}
	for _, h in heights do
		local key = `{h[4].space.name} {h[1] // T} {h[3] // T}`
		near[key] = near[key] or {}
		table.insert(near[key], h)
	end
	for _, h in heights do
		local space = h[4].space
		local up = cast(
			Vector3.new(h[1] + 0.03, space.top - 0.5, h[3] - 0.04),
			Vector3.new(h[1] + 0.03, h[2] + 60, h[3] - 0.04)
		)
		if not up then
			bad("roof missing", space.name, h[4].kind, h[1], h[3])
			continue
		end
		local least, most = h[2], h[2]
		for i = -1, 1 do
			for j = -1, 1 do
				for _, o in near[`{space.name} {h[1] // T + i} {h[3] // T + j}`] or {} do
					least, most = math.min(least, o[2]), math.max(most, o[2])
				end
			end
		end
		if up.Position.Y < least - 6 or up.Position.Y > most + 6 then
			bad(
				"roof height",
				space.name,
				h[4].kind,
				h[1],
				h[3],
				up.Instance.Name,
				up.Position.Y,
				"not",
				least,
				"to",
				most
			)
		end
	end
	-- Walls: solid, but for doorways.
	for _, e in L.walls.edges do
		local x = e.axis == "x"
		local mx, mz = (e.i + (if x then 0.5 else 0)) * T, (e.j + (if x then 0 else 0.5)) * T
		local across = if x then Vector3.zAxis else Vector3.xAxis
		local low = math.max(e.floors[1] or e.base, e.floors[2] or e.base)
		for _, up in { 1.5, 5, 9 } do
			local at = Vector3.new(mx, low + up, mz)
			local hole = e.hole or e.alcove
			if hole and at.Y > hole.low - 0.1 and at.Y < hole.high + 0.1 then
				continue
			end
			local hit = cast(at - across * 1.4, at + across * 1.4)
			if e.door and at.Y < e.door.height and hit then
				bad("doorway blocked", e.space.name, at, hit.Instance.Name)
			elseif not e.door and at.Y < e.top and not hit then
				bad("hole in a wall", e.space.name, at)
			end
		end
	end
	for _, s in L.walls.slants do
		local a, b = Vector3.new(s.a[1] * T, 0, s.a[2] * T), Vector3.new(s.b[1] * T, 0, s.b[2] * T)
		local n = (b - a).Unit:Cross(Vector3.yAxis)
		local at = (a + b) / 2 + Vector3.yAxis * (math.max(s.floors[1] or s.base, s.floors[2] or s.base) + 2)
		if not cast(at - n * 1.4, at + n * 1.4) then
			bad("hole in an angled wall", s.space.name, at)
		end
	end
	-- Stairs: a step up or down every stud at most.
	for _, s in L.stairs do
		local long, last = (s.a1 - s.a0) * T, nil :: number?
		for k = 0, math.floor(long * 2) do
			local a, b = s.a0 * T + math.clamp(k / 2, 0.05, long - 0.05), (s.b0 + s.b1) / 2 * T
			local at = if s.axis == "x" then Vector3.new(a, 0, b) else Vector3.new(b, 0, a)
			local hit =
				cast(at + Vector3.yAxis * (math.max(s.y0, s.y1) + 4), at + Vector3.yAxis * (math.min(s.y0, s.y1) - 2))
			if not hit or last and math.abs(hit.Position.Y - last) > 1.05 then
				bad("stairs", s.name, at, hit and hit.Position.Y, last)
			end
			last = hit and hit.Position.Y
		end
	end
	table.insert(lines, `seed {L.seed}, {L.rooms} rooms: {looked} rays, {wrong} wrong`)
	return lines
end

return Check
