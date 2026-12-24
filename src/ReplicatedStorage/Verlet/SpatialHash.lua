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

-- From a cell's key to the keys of 13 of its 26 neighbours; the other 13 have it among theirs.
local AFTER: { number } = {}
for dx = -1, 1 do
	for dy = -1, 1 do
		for dz = -1, 1 do
			local step = (dx * 65536 + dy) * 65536 + dz
			if step > 0 then
				table.insert(AFTER, step)
			end
		end
	end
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

	-- Resolve: each cell with itself and the half of its neighbours after it, so every pair comes up once.
	local minDistance = self.Radius * 2
	local minSquared = minDistance * minDistance
	local resolved = 0
	local function apart(entry: number, other: number)
		local chainA, chainB = entryChains[entry], entryChains[other]
		local indexA, indexB = entryIndices[entry], entryIndices[other]
		if chainA == chainB and math.abs(indexA - indexB) <= 1 then
			return
		end
		local pinnedA, pinnedB = indexA == 1, indexB == 1
		if pinnedA and pinnedB then
			return
		end
		local pa, pb = chainA.Positions[indexA], chainB.Positions[indexB]
		local delta = pb - pa
		local squared = delta:Dot(delta)
		if squared >= minSquared or squared < 1e-8 then
			return
		end
		local distance = math.sqrt(squared)
		local push = delta * ((minDistance - distance) / distance)
		if pinnedA then
			chainB.Positions[indexB] = pb + push
		elseif pinnedB then
			chainA.Positions[indexA] = pa - push
		else
			local half = push * 0.5
			chainA.Positions[indexA] = pa - half
			chainB.Positions[indexB] = pb + half
		end
		resolved += 1
	end
	for key, list in cells do
		for i = 1, #list do
			for j = i + 1, #list do
				apart(list[i], list[j])
			end
		end
		for _, step in AFTER do
			local others = cells[key + step]
			if others then
				for _, entry in list do
					for _, other in others do
						apart(entry, other)
					end
				end
			end
		end
	end
	return resolved
end

return SpatialHash
