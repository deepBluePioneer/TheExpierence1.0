--!strict
--[[
	WebMask (pure): which parts of a painting's web are wiped off, shared by
	server and clients so both agree on every wipe.

	The canvas is a SIZE x SIZE grid of cells, one byte each in a buffer
	(0 = webbed, 1 = clear). Points are (u, v): 0..1 across the canvas from the
	viewer's left and from the top. A wipe is the segment between two points with
	the cloth's radius; a cell clears when its centre is inside it. Distances are
	in "painting sizes" (1 = the square root of the canvas's area).

	The server publishes a mask as the WebMask attribute: text, 6 cells per
	character (43 in all; string attributes hold at most 50 characters).
]]

local WebMask = {}

local SIZE = 16
WebMask.Size = SIZE
WebMask.Cells = SIZE * SIZE

local BITS = 6 -- cells per character
local LENGTH = math.ceil(SIZE * SIZE / BITS)
local DIGITS = "0123456789ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz-_"

function WebMask.New(): buffer
	return buffer.create(SIZE * SIZE)
end

-- Canvas width and height in painting sizes.
function WebMask.Span(width: number, height: number): (number, number)
	local unit = math.sqrt(math.max(width * height, 1e-6))
	return width / unit, height / unit
end

-- Wipe from a to b. spanX, spanY from Span. Returns how many cells it cleared.
function WebMask.Wipe(
	mask: buffer,
	ax: number,
	ay: number,
	bx: number,
	by: number,
	spanX: number,
	spanY: number,
	radius: number
): number
	local cleared = 0
	local x0, y0 = ax * spanX, ay * spanY
	local dx, dy = bx * spanX - x0, by * spanY - y0
	local lengthSq = dx * dx + dy * dy
	for row = 0, SIZE - 1 do
		local cy = (row + 0.5) / SIZE * spanY
		for column = 0, SIZE - 1 do
			local index = row * SIZE + column
			if buffer.readu8(mask, index) == 0 then
				local cx = (column + 0.5) / SIZE * spanX
				local t = if lengthSq > 1e-9 then math.clamp(((cx - x0) * dx + (cy - y0) * dy) / lengthSq, 0, 1) else 0
				local ox, oy = cx - (x0 + dx * t), cy - (y0 + dy * t)
				if ox * ox + oy * oy <= radius * radius then
					buffer.writeu8(mask, index, 1)
					cleared += 1
				end
			end
		end
	end
	return cleared
end

-- Share of the web that is gone, 0..1.
function WebMask.Share(mask: buffer): number
	local count = 0
	for index = 0, SIZE * SIZE - 1 do
		count += buffer.readu8(mask, index)
	end
	return count / (SIZE * SIZE)
end

function WebMask.Encode(mask: buffer): string
	local out = table.create(LENGTH)
	for first = 0, SIZE * SIZE - 1, BITS do
		local value = 0
		for bit = 0, math.min(BITS, SIZE * SIZE - first) - 1 do
			value += buffer.readu8(mask, first + bit) * 2 ^ bit
		end
		table.insert(out, DIGITS:sub(value + 1, value + 1))
	end
	return table.concat(out)
end

function WebMask.Decode(text: unknown): buffer
	local mask = WebMask.New()
	if typeof(text) ~= "string" or #text ~= LENGTH then
		return mask
	end
	for i = 1, LENGTH do
		local value = (DIGITS:find(text:sub(i, i), 1, true) or 1) - 1
		local first = (i - 1) * BITS
		for bit = 0, math.min(BITS, SIZE * SIZE - first) - 1 do
			buffer.writeu8(mask, first + bit, bit32.extract(value, bit))
		end
	end
	return mask
end

return table.freeze(WebMask)
