--!strict
--!native
--[[
	Shapes: a room's outline, as a mask of tiles: mask[z][x], from 1, true where
	there is floor.

	  Shapes.Mask(rng, shape, w, d)  the tiles of a w x d room of this shape;
	                                 nil if it's too small for it
	  Shapes.Cuts(mask)              the boxes of tiles missing: { x0, x1, z0, z1 }, from 0
	  Shapes.Turned(mask)            a quarter turned
]]

export type Mask = { { boolean } }
export type Box = { number } -- x0, x1, z0, z1: tiles, x1 and z1 the first past it

local Shapes = {}

local ARM = 6 -- tiles: the narrowest any part of a shaped room gets
Shapes.Arm = ARM

-- Everything is drawn from the middle: x and z are tile centres, a and b half
-- the width and depth. Every shape keeps at least 4 tiles of straight wall on
-- each side for a corridor to meet.
local function solidFor(rng: any, shape: string, w: number, d: number): ((x: number, z: number) -> boolean)?
	local a, b = w / 2, d / 2

	-- Half the width at depth z: from `top` at the far ends out to the full width `side` from the middle.
	local function sloped(top: number, side: number)
		return function(x: number, z: number): boolean
			return math.abs(x) <= top + (a - top) * math.min(1, (b - 0.5 - math.abs(z)) / (b - 0.5 - side))
		end
	end

	if shape == "box" then
		return function()
			return true
		end
	elseif shape == "L" or shape == "step" or shape == "pinwheel" then
		local spareW = if shape == "L" then w - ARM else (w - ARM) // 2
		local spareD = if shape == "L" then d - ARM else (d - ARM) // 2
		if math.min(spareW, spareD) < 4 then
			return nil
		end
		local cw = rng:Even(4, math.min(spareW, w // 2 + 2))
		local cd = rng:Even(4, math.min(spareD, d // 2 + 2))
		local notches: { { number } }
		if shape == "pinwheel" then -- each corner's notch is turned a quarter from the last
			local long, short = rng:Even(4, math.min(spareW, spareD)), 2
			notches = { { -1, -1, long, short }, { 1, -1, short, long }, { 1, 1, long, short }, { -1, 1, short, long } }
		else
			notches = { { -1, -1, cw, cd } }
			if shape == "step" then
				table.insert(notches, { 1, 1, cw, cd })
			end
		end
		return function(x, z)
			for _, n in notches do
				if x * n[1] > a - n[3] and z * n[2] > b - n[4] then
					return false
				end
			end
			return true
		end
	elseif shape == "T" or shape == "cross" then
		local spareW, spareD = (w - ARM) // 2, if shape == "T" then d - ARM else (d - ARM) // 2
		if math.min(spareW, spareD) < 2 then
			return nil
		end
		local cw = rng:Even(2, spareW)
		local cd = rng:Even(2, math.min(spareD, d // 2))
		return function(x, z)
			return math.abs(x) < a - cw or (if shape == "T" then z else math.abs(z)) < b - cd
		end
	elseif shape == "U" or shape == "H" then
		local deepest = if shape == "U" then d - ARM else (d - ARM) // 2
		if w < 2 * ARM + 4 or deepest < 4 then
			return nil
		end
		local gap = rng:Even(4, w - 2 * ARM) / 2
		local deep = rng:Even(4, deepest)
		return function(x, z)
			return math.abs(x) > gap or (if shape == "U" then z else math.abs(z)) < b - deep
		end
	elseif shape == "pyramid" then -- two or three steps in towards one end
		local steps = rng:Choice({ 2, 3 })
		local tread, rise = (w - ARM) // 2 // steps // 2 * 2, d // (steps + 1)
		if tread < 2 or rise < 3 then
			return nil
		end
		return function(x, z)
			return math.abs(x) < a - tread * math.max(0, steps - (b - z) // rise)
		end
	elseif shape == "octagon" then
		local c = rng:Between(2, math.max(2, math.min(w, d) // 3))
		if math.min(w, d) - 2 * c < 4 then
			return nil
		end
		return function(x, z)
			return (a - math.abs(x)) + (b - math.abs(z)) >= c + 0.5
		end
	elseif shape == "hexagon" then
		if math.min(w, d) < 12 then
			return nil
		end
		return sloped(w // 4 + 0.1, 2.5)
	elseif shape == "diamond" then
		return sloped(2.1, 1.4)
	elseif shape == "round" or shape == "oval" then
		return function(x, z)
			return (x / a) * (x / a) + (z / b) * (z / b) <= 1
		end
	elseif shape == "quatrefoil" then -- four round lobes about the middle
		local q = w // 4 + 1
		if w ~= d or w < 18 then
			return nil
		end
		return function(x, z)
			local near, far = math.min(math.abs(x), math.abs(z)), math.max(math.abs(x), math.abs(z))
			return far < a - q or near * near + (far - (a - q)) * (far - (a - q)) <= q * q
		end
	elseif shape == "apse" then -- a hall with one round end
		local deep = math.min(a, d - 4)
		return function(x, z)
			local v = (z - b + deep) / deep
			return z < b - deep or (x / a) * (x / a) + v * v <= 1
		end
	elseif shape == "keyhole" then -- a round room with a straight hall out of it
		if d < w + 4 or w < 14 then
			return nil
		end
		local nave = rng:Even(6, w // 2) / 2
		return function(x, z)
			local v = z + b - a
			return x * x + v * v <= a * a or (math.abs(x) < nave and z > a - b)
		end
	end
	-- ring: round an open courtyard
	if math.min(w, d) < 2 * ARM + 4 then
		return nil
	end
	local ha = rng:Even(4, math.min(w - 2 * ARM, w // 2)) / 2
	local hb = rng:Even(4, math.min(d - 2 * ARM, d // 2)) / 2
	local curved = rng:Random() < 0.5
	local c = rng:Between(0, 3)
	return function(x, z)
		if (a - math.abs(x)) + (b - math.abs(z)) < c + 0.5 then
			return false
		end
		if curved then
			return (x / ha) * (x / ha) + (z / hb) * (z / hb) > 1
		end
		return math.abs(x) > ha or math.abs(z) > hb
	end
end

function Shapes.Mask(rng: any, shape: string, w: number, d: number): Mask?
	local solid = solidFor(rng, shape, w, d)
	if not solid then
		return nil
	end
	local mask: Mask = table.create(d)
	local flipped = false
	for z = 1, d do
		local row = table.create(w)
		for x = 1, w do
			row[x] = solid(x - 0.5 - w / 2, z - 0.5 - d / 2)
		end
		mask[z] = row
	end
	flipped = rng:Random() < 0.5
	if flipped then
		for z = 1, d // 2 do
			mask[z], mask[d + 1 - z] = mask[d + 1 - z], mask[z]
		end
	end
	return mask
end

function Shapes.Turned(mask: Mask): Mask
	local out: Mask = {}
	for x = 1, #mask[1] do
		local row = {}
		for z = 1, #mask do
			row[z] = mask[z][x]
		end
		out[x] = row
	end
	return out
end

function Shapes.Cuts(mask: Mask): { Box }
	local cuts: { Box } = {}
	local open: { [number]: number } = {} -- a run of missing tiles (its x0 and x1 as one number) -> the row it began in
	local width = #mask[1]
	for z = 1, #mask + 1 do
		local row, runs = mask[z], {}
		local start: number? = nil
		for x = 1, width + 1 do
			local solid = row == nil or x > width or row[x]
			if not solid and not start then
				start = x - 1
			elseif solid and start then
				runs[start * 4096 + x - 1] = true
				start = nil
			end
		end
		for run, from in table.clone(open) do
			if not runs[run] then
				open[run] = nil
				table.insert(cuts, { run // 4096, run % 4096, from, z - 1 })
			end
		end
		for run in runs do
			open[run] = open[run] or z - 1
		end
	end
	table.sort(cuts, function(p, q)
		for n = 1, 4 do
			if p[n] ~= q[n] then
				return p[n] < q[n]
			end
		end
		return false
	end)
	return cuts
end

return Shapes
