--!strict
--[[
	DistanceField: a lazily built signed distance grid of the static world.

	"Measure the level once": each grid point stores the distance to the nearest
	solid surface (negative inside). A bead reads one interpolated number; if it
	is closer than its radius, it is pushed out along the field's gradient.

	Built in chunks only where needed (around Verlet bodies), a few chunks per
	frame, from the exact shapes of nearby anchored, CanCollide parts. Chunks
	are dropped and rebuilt when anchored parts appear or disappear nearby.

	Accuracy: the grid is only a fast, coarse lookup. Near a surface (within
	`nearBand`), SampleExact re-measures against the actual parts the chunk
	remembered, with an exact closest-surface normal, so edges and corners are
	sharp instead of rounded by grid interpolation.

	Exact shapes: blocks, balls, cylinders, wedges. CornerWedges, meshes and
	unions use their bounding box. Not included: Terrain, moving or unanchored
	parts (handle those separately, e.g. characters as spheres).
]]

local Workspace = game:GetService("Workspace")

local DistanceField = {}
DistanceField.__index = DistanceField

type Params = {
	CellSize: number, -- studs between grid points
	ChunkCells: number, -- cells per chunk side
	MaxDistance: number, -- distances are clamped to this
	ChunksPerFrame: number, -- build budget
	Exclude: { Instance }, -- never treated as solid (visual folders, enemies...)
}

type FieldData = {
	CellSize: number,
	ChunkCells: number,
	ChunkSize: number,
	MaxDistance: number,
	ChunksPerFrame: number,
	_points: number, -- grid points per chunk side (ChunkCells + 1)
	_chunks: { [number]: buffer },
	_solids: { [number]: { BasePart } }, -- parts each chunk was built from (for exact sampling)
	_queued: { [number]: boolean },
	_queue: { number },
	_overlap: OverlapParams,
	Built: { [number]: Vector3 }, -- chunk key -> chunk origin (for debug drawing)
}

export type DistanceField = typeof(setmetatable({} :: FieldData, DistanceField))

local OFFSET = 1024
local function chunkKey(cx: number, cy: number, cz: number): number
	return ((cx + OFFSET) * 2048 + (cy + OFFSET)) * 2048 + (cz + OFFSET)
end

local function keyToChunk(key: number): (number, number, number)
	local cz = key % 2048
	local rest = (key - cz) / 2048
	local cy = rest % 2048
	local cx = (rest - cy) / 2048
	return cx - OFFSET, cy - OFFSET, cz - OFFSET
end

function DistanceField.new(params: Params): DistanceField
	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.FilterDescendantsInstances = params.Exclude
	overlap.RespectCanCollide = true

	local self: FieldData = {
		CellSize = params.CellSize,
		ChunkCells = params.ChunkCells,
		ChunkSize = params.CellSize * params.ChunkCells,
		MaxDistance = params.MaxDistance,
		ChunksPerFrame = params.ChunksPerFrame,
		_points = params.ChunkCells + 1,
		_chunks = {},
		_solids = {},
		_queued = {},
		_queue = {},
		_overlap = overlap,
		Built = {},
	}
	return setmetatable(self, DistanceField)
end

function DistanceField.SetExclude(self: DistanceField, exclude: { Instance })
	self._overlap.FilterDescendantsInstances = exclude
end

---------------------------------------------------------------------------
-- Shape distance functions (object space where needed)
---------------------------------------------------------------------------
-- Box SDF in object space plus its object-space gradient (outward normal).
local function boxDistanceGradient(q: Vector3, half: Vector3): (number, Vector3)
	local dx, dy, dz = math.abs(q.X) - half.X, math.abs(q.Y) - half.Y, math.abs(q.Z) - half.Z
	local sx = if q.X < 0 then -1 else 1
	local sy = if q.Y < 0 then -1 else 1
	local sz = if q.Z < 0 then -1 else 1
	if dx > 0 or dy > 0 or dz > 0 then
		local outside = Vector3.new(math.max(dx, 0) * sx, math.max(dy, 0) * sy, math.max(dz, 0) * sz)
		local distance = outside.Magnitude
		return distance, if distance > 1e-9 then outside / distance else Vector3.yAxis
	end
	-- Inside: nearest face.
	if dx >= dy and dx >= dz then
		return dx, Vector3.new(sx, 0, 0)
	elseif dy >= dz then
		return dy, Vector3.new(0, sy, 0)
	end
	return dz, Vector3.new(0, 0, sz)
end

-- Signed distance from `point` to `part`'s surface and the world-space outward normal.
local function partDistanceGradient(part: BasePart, point: Vector3): (number, Vector3)
	local size = part.Size
	local cframe = part.CFrame

	if part:IsA("Part") then
		local shape = part.Shape
		if shape == Enum.PartType.Ball then
			local offset = point - part.Position
			local distance = offset.Magnitude
			local normal = if distance > 1e-9 then offset / distance else Vector3.yAxis
			return distance - math.min(size.X, size.Y, size.Z) / 2, normal
		elseif shape == Enum.PartType.Cylinder then
			-- Cylinder axis is the part's X axis.
			local q = cframe:PointToObjectSpace(point)
			local radius = math.min(size.Y, size.Z) / 2
			local radial = math.sqrt(q.Y * q.Y + q.Z * q.Z)
			local radialDir = if radial > 1e-9 then Vector3.new(0, q.Y / radial, q.Z / radial) else Vector3.yAxis
			local dr = radial - radius
			local dx = math.abs(q.X) - size.X / 2
			local axisDir = Vector3.new(if q.X < 0 then -1 else 1, 0, 0)
			local localNormal: Vector3
			local distance: number
			if dr > 0 and dx > 0 then
				local v = radialDir * dr + axisDir * dx
				distance = v.Magnitude
				localNormal = v / distance
			elseif dr > dx then
				distance, localNormal = dr, radialDir
			else
				distance, localNormal = dx, axisDir
			end
			return distance, cframe:VectorToWorldSpace(localNormal)
		end
	elseif part:IsA("WedgePart") then
		-- Box intersected with the slope plane (slope faces up and toward -Z).
		local q = cframe:PointToObjectSpace(point)
		local half = size / 2
		local boxD, boxN = boxDistanceGradient(q, half)
		local slope = Vector3.new(0, half.Z, -half.Y)
		local slopeLength = slope.Magnitude
		if slopeLength > 1e-9 then
			local slopeN = slope / slopeLength
			local planeD = q:Dot(slopeN)
			if planeD > boxD then
				return planeD, cframe:VectorToWorldSpace(slopeN)
			end
		end
		return boxD, cframe:VectorToWorldSpace(boxN)
	end

	local distance, localNormal = boxDistanceGradient(cframe:PointToObjectSpace(point), size / 2)
	return distance, cframe:VectorToWorldSpace(localNormal)
end

local function partDistance(part: BasePart, point: Vector3): number
	local distance = partDistanceGradient(part, point)
	return distance
end

local function isStaticSolid(part: BasePart): boolean
	if not part.Anchored or not part.CanCollide then
		return false
	end
	local model = part:FindFirstAncestorOfClass("Model")
	if model and model:FindFirstChildOfClass("Humanoid") then
		return false
	end
	return true
end

---------------------------------------------------------------------------
-- Building
---------------------------------------------------------------------------
function DistanceField._build(self: DistanceField, key: number)
	local cx, cy, cz = keyToChunk(key)
	local chunkSize, cell, points, maxDistance = self.ChunkSize, self.CellSize, self._points, self.MaxDistance
	local origin = Vector3.new(cx, cy, cz) * chunkSize

	local padding = maxDistance + cell
	local center = origin + Vector3.one * (chunkSize / 2)
	local candidates =
		Workspace:GetPartBoundsInBox(CFrame.new(center), Vector3.one * (chunkSize + padding * 2), self._overlap)

	local solids = {}
	for _, part in candidates do
		if isStaticSolid(part) then
			table.insert(solids, part)
		end
	end

	local data = buffer.create(points * points * points * 4)
	for index = 0, points * points * points - 1 do
		buffer.writef32(data, index * 4, maxDistance)
	end
	-- Each part only at the grid points it can be near to: those in the box round it, maxDistance wider.
	for _, part in solids do
		local cframe, half = part.CFrame, part.Size / 2
		local x, y, z = cframe.RightVector * half.X, cframe.UpVector * half.Y, cframe.LookVector * half.Z
		local extent = Vector3.new(
			math.abs(x.X) + math.abs(y.X) + math.abs(z.X) + maxDistance,
			math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y) + maxDistance,
			math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z) + maxDistance
		)
		local low = (cframe.Position - extent - origin) / cell
		local high = (cframe.Position + extent - origin) / cell
		for ix = math.max(math.ceil(low.X), 0), math.min(math.floor(high.X), points - 1) do
			for iy = math.max(math.ceil(low.Y), 0), math.min(math.floor(high.Y), points - 1) do
				for iz = math.max(math.ceil(low.Z), 0), math.min(math.floor(high.Z), points - 1) do
					local at = ((ix * points + iy) * points + iz) * 4
					local d = partDistance(part, origin + Vector3.new(ix, iy, iz) * cell)
					if d < buffer.readf32(data, at) then
						buffer.writef32(data, at, d)
					end
				end
			end
		end
	end

	self._chunks[key] = data
	self._solids[key] = solids
	self.Built[key] = origin
end

-- Queue every chunk overlapping a sphere so it gets built soon.
function DistanceField.EnsureAround(self: DistanceField, position: Vector3, radius: number)
	local size = self.ChunkSize
	local minC = (position - Vector3.one * radius) / size
	local maxC = (position + Vector3.one * radius) / size
	for cx = math.floor(minC.X), math.floor(maxC.X) do
		for cy = math.floor(minC.Y), math.floor(maxC.Y) do
			for cz = math.floor(minC.Z), math.floor(maxC.Z) do
				local key = chunkKey(cx, cy, cz)
				if self._chunks[key] == nil and not self._queued[key] then
					self._queued[key] = true
					table.insert(self._queue, key)
				end
			end
		end
	end
end

-- Build up to ChunksPerFrame queued chunks. Call once per frame.
function DistanceField.Process(self: DistanceField)
	for _ = 1, self.ChunksPerFrame do
		local key = table.remove(self._queue, 1)
		if key == nil then
			return
		end
		self._queued[key] = nil
		self:_build(key)
	end
end

-- Drop chunks that a part's bounds (plus MaxDistance) touch, so they rebuild.
function DistanceField.Invalidate(self: DistanceField, part: BasePart)
	local size = self.ChunkSize
	local extent = part.Size.Magnitude / 2 + self.MaxDistance
	local position = part.Position
	local minC = (position - Vector3.one * extent) / size
	local maxC = (position + Vector3.one * extent) / size
	for cx = math.floor(minC.X), math.floor(maxC.X) do
		for cy = math.floor(minC.Y), math.floor(maxC.Y) do
			for cz = math.floor(minC.Z), math.floor(maxC.Z) do
				local key = chunkKey(cx, cy, cz)
				if self._chunks[key] then
					self._chunks[key] = nil
					self._solids[key] = nil
					self.Built[key] = nil
				end
			end
		end
	end
end

---------------------------------------------------------------------------
-- Sampling
---------------------------------------------------------------------------
-- Returns the interpolated distance and its gradient (points away from surfaces).
-- Returns nil if the chunk is not built yet.
function DistanceField.Sample(self: DistanceField, position: Vector3): (number?, Vector3?)
	local size, cell, points = self.ChunkSize, self.CellSize, self._points
	local cx, cy, cz = math.floor(position.X / size), math.floor(position.Y / size), math.floor(position.Z / size)
	local data = self._chunks[chunkKey(cx, cy, cz)]
	if data == nil then
		return nil, nil
	end

	local lx = (position.X - cx * size) / cell
	local ly = (position.Y - cy * size) / cell
	local lz = (position.Z - cz * size) / cell
	local ix = math.min(math.floor(lx), points - 2)
	local iy = math.min(math.floor(ly), points - 2)
	local iz = math.min(math.floor(lz), points - 2)
	local fx, fy, fz = lx - ix, ly - iy, lz - iz

	local function at(x: number, y: number, z: number): number
		return buffer.readf32(data, ((x * points + y) * points + z) * 4)
	end

	local c000, c100 = at(ix, iy, iz), at(ix + 1, iy, iz)
	local c010, c110 = at(ix, iy + 1, iz), at(ix + 1, iy + 1, iz)
	local c001, c101 = at(ix, iy, iz + 1), at(ix + 1, iy, iz + 1)
	local c011, c111 = at(ix, iy + 1, iz + 1), at(ix + 1, iy + 1, iz + 1)

	-- Trilinear value
	local x00 = c000 + (c100 - c000) * fx
	local x10 = c010 + (c110 - c010) * fx
	local x01 = c001 + (c101 - c001) * fx
	local x11 = c011 + (c111 - c011) * fx
	local y0 = x00 + (x10 - x00) * fy
	local y1 = x01 + (x11 - x01) * fy
	local distance = y0 + (y1 - y0) * fz

	-- Analytic gradient of the trilinear interpolation
	local gx = ((c100 - c000) * (1 - fy) + (c110 - c010) * fy) * (1 - fz) + ((c101 - c001) * (1 - fy) + (c111 - c011) * fy) * fz
	local gy = ((c010 - c000) * (1 - fx) + (c110 - c100) * fx) * (1 - fz) + ((c011 - c001) * (1 - fx) + (c111 - c101) * fx) * fz
	local gz = y1 - y0
	local gradient = Vector3.new(gx, gy, gz)
	if gradient.Magnitude > 1e-6 then
		gradient = gradient.Unit
	else
		gradient = Vector3.yAxis
	end

	return distance, gradient
end

-- Like Sample, but within `nearBand` of a surface it measures the real parts the
-- chunk was built from: exact distance and exact surface normal.
-- Returns nil if the chunk is not built yet.
function DistanceField.SampleExact(self: DistanceField, position: Vector3, nearBand: number): (number?, Vector3?)
	local distance, gradient = self:Sample(position)
	if distance == nil or distance > nearBand + self.CellSize then
		return distance, gradient
	end

	local size = self.ChunkSize
	local key = chunkKey(math.floor(position.X / size), math.floor(position.Y / size), math.floor(position.Z / size))
	local solids = self._solids[key]
	if solids == nil or #solids == 0 then
		return distance, gradient
	end

	local best, bestNormal = self.MaxDistance, gradient
	for _, part in solids do
		if part.Parent == nil then
			continue
		end
		local d, normal = partDistanceGradient(part, position)
		if d < best then
			best, bestNormal = d, normal
		end
	end
	return best, bestNormal
end

return DistanceField
