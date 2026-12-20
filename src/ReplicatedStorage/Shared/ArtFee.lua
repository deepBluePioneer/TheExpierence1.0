--!strict
--[[
	ArtFee (pure): what the museum pays for restoring a painting, by its
	CarrySize (RestorationConfig.Tiers), and how dollars are written.
]]

local ArtFee = {}

export type Tier = { Name: string, Below: number, Fee: number }

function ArtFee.For(size: number, tiers: { Tier }): number
	for _, tier in tiers do
		if size < tier.Below then
			return tier.Fee
		end
	end
	return tiers[#tiers].Fee
end

-- "$12,450"
function ArtFee.Format(dollars: number): string
	local text = tostring(math.floor(dollars + 0.5))
	local formatted = text:reverse():gsub("(%d%d%d)", "%1,"):reverse()
	if formatted:sub(1, 1) == "," then
		formatted = formatted:sub(2)
	end
	return "$" .. formatted
end

return ArtFee
