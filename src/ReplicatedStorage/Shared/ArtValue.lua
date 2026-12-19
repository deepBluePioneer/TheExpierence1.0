--!strict
--[[
	ArtValue (pure): what a carryable art piece is worth in the heist.

	A piece's tier comes from its CarrySize (HeistConfig.Tiers); where it falls
	inside the tier's range comes from a hash of its CarryId, so the same piece
	is always worth the same. Masterpieces are a few Large/Grand pieces picked
	per night with a seed.
]]

local ArtValue = {}

export type Tier = { Name: string, Below: number, Min: number, Max: number }

-- FNV-1a, 32 bit.
local function hash(text: string): number
	local h = 2166136261
	for i = 1, #text do
		h = bit32.bxor(h, string.byte(text, i))
		h = (h * 16777619) % 4294967296
	end
	return h
end

function ArtValue.Tier(size: number, tiers: { Tier }): Tier
	for _, tier in tiers do
		if size < tier.Below then
			return tier
		end
	end
	return tiers[#tiers]
end

-- Value in whole dollars, rounded to $10.
function ArtValue.Value(carryId: string, size: number, tiers: { Tier }): number
	local tier = ArtValue.Tier(size, tiers)
	local share = (hash(carryId) % 1000) / 999
	local value = tier.Min + (tier.Max - tier.Min) * share
	return math.floor(value / 10 + 0.5) * 10
end

-- `count` ids from `candidates` (Large/Grand pieces), picked with `seed`.
function ArtValue.PickMasterpieces(candidates: { string }, count: number, seed: number): { [string]: boolean }
	local list = table.clone(candidates)
	table.sort(list)
	local random = Random.new(seed)
	local picked: { [string]: boolean } = {}
	for _ = 1, math.min(count, #list) do
		local i = random:NextInteger(1, #list)
		picked[list[i]] = true
		table.remove(list, i)
	end
	return picked
end

-- "$12,450"
function ArtValue.Format(dollars: number): string
	local text = tostring(math.floor(dollars + 0.5))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return "$" .. formatted
end

return ArtValue
