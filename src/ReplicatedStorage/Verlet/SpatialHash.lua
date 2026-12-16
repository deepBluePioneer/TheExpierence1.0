--!strict
--[[
	SpatialHash: bead-vs-bead collision for many Verlet chains.

	Each bead goes into a grid cell the size of a bead; a bead only checks the
	27 cells around it ("noisy neighbours") instead of every other bead.
	Neighbouring beads on the same chain are skipped (their segment already
	keeps them apart). Pinned roots (index 1) never move.

	Tables are reused between calls to avoid garbage every frame.
]]

local VerletChain = require(script.Parent.VerletChain)

local SpatialHash = {}
SpatialHash.__index = SpatialHash

type HashData = {
	Radius: number,
	CellSize: number,
	_cells: { [number]: { number } },
	_pool: { { number } },
	_chains: { VerletChain.VerletChain },
	_indices: { number },
}

export type SpatialHash = typeof(setmetatable({} :: HashData, SpatialHash))

-- 16 bits per axis (±32768 cells) keeps the key exact in a double (48 bits).
local OFFSET = 32768
local function cellKey(x: number, y: number, z: number): number
	return ((x + OFFSET) * 65536 + (y + OFFSET)) * 65536 + (z + OFFSET)
end

function SpatialHash.new(radius: number): SpatialHash
	local self: HashData = {
		Radius = radius,
		CellSize = radius * 2,
		_cells = {},
		_pool = {},
		_chains = {},
		_indices = {},
	}
	return setmetatable(self, SpatialHash)
end

function SpatialHash._reset(self: SpatialHash)
	for key, list in self._cells do
		table.clear(list)
		table.insert(self._pool, list)
		self._cells[key] = nil
	end
	table.clear(self._chains)
	table.clear(self._indices)
end

-- Push apart every pair of beads closer than 2 * Radius across all `chains`.
-- Returns how many pairs were resolved (for debug).
function SpatialHash.Solve(self: SpatialHash, chains: { VerletChain.VerletChain }): number
	self:_reset()
	local cellSize = self.CellSize
	local cells, pool = self._cells, self._pool
	local entryChains, entryIndices = self._chains, self._indices

	-- Insert
	for _, chain in chains do
		local positions = chain.Positions
		for i = 1, chain.Count do
			local p = positions[i]
			local key = cellKey(math.floor(p.X / cellSize), math.floor(p.Y / cellSize), math.floor(p.Z / cellSize))
			local list = cells[key]
			if list == nil then
				list = table.remove(pool) or {}
				cells[key] = list
			end
			local entry = #entryChains + 1
			entryChains[entry] = chain
			entryIndices[entry] = i
			table.insert(list, entry)
		end
	end

	-- Resolve
	local minDistance = self.Radius * 2
	local minSquared = minDistance * minDistance
	local resolved = 0
	for entry = 1, #entryChains do
		local chainA = entryChains[entry]
		local indexA = entryIndices[entry]
		local pa = chainA.Positions[indexA]
		local gx, gy, gz = math.floor(pa.X / cellSize), math.floor(pa.Y / cellSize), math.floor(pa.Z / cellSize)
		for dx = -1, 1 do
			for dy = -1, 1 do
				for dz = -1, 1 do
					local list = cells[cellKey(gx + dx, gy + dy, gz + dz)]
					if list then
						for _, other in list do
							if other <= entry then
								continue
							end
							local chainB = entryChains[other]
							local indexB = entryIndices[other]
							if chainA == chainB and math.abs(indexA - indexB) <= 1 then
								continue
							end
							local pinnedA, pinnedB = indexA == 1, indexB == 1
							if pinnedA and pinnedB then
								continue
							end
							local pb = chainB.Positions[indexB]
							local delta = pb - pa
							local squared = delta:Dot(delta)
							if squared >= minSquared or squared < 1e-8 then
								continue
							end
							local distance = math.sqrt(squared)
							local push = delta * ((minDistance - distance) / distance)
							if pinnedA then
								chainB.Positions[indexB] = pb + push
							elseif pinnedB then
								pa -= push
								chainA.Positions[indexA] = pa
							else
								local half = push * 0.5
								pa -= half
								chainA.Positions[indexA] = pa
								chainB.Positions[indexB] = pb + half
							end
							resolved += 1
						end
					end
				end
			end
		end
	end
	return resolved
end

return SpatialHash
