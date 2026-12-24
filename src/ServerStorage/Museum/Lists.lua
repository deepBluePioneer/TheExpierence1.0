--!strict
--!native
--[[
	Lists: the few helpers the museum generator leans on.

	A tile or grid point is one number wherever it is the key of a table:
	Lists.Key(i, j), and Lists.Of(key) -> i, j back. (Text keys are slow.)

	Order: going over a table by its keys has no order in Luau, and table.sort
	may swap equal ones. Both would give another museum each time. So whatever
	the order matters for is a list, and is sorted with Lists.Sort, which keeps
	equal ones as they were.
]]

local Lists = {}

local HALF, WIDE = 2048, 4096 -- tiles: how far out a museum may reach

function Lists.Key(i: number, j: number): number
	return (i + HALF) * WIDE + j + HALF
end

function Lists.Of(key: number): (number, number)
	return key // WIDE - HALF, key % WIDE - HALF
end

-- To the nearest whole number, halves up (JavaScript's Math.round).
function Lists.Round(v: number): number
	return math.floor(v + 0.5)
end

-- To the nearest whole number, halves to the even one (Python's round).
function Lists.RoundEven(v: number): number
	local down = math.floor(v)
	local part = v - down
	if part == 0.5 then
		return if down % 2 == 0 then down else down + 1
	end
	return if part < 0.5 then down else down + 1
end

-- Sorts a list in place by a number each has, lowest first; equal ones keep their order. Gives it back.
function Lists.SortBy<T>(list: { T }, of: (T) -> number): { T }
	local held = table.create(#list)
	for n, v in list do
		held[n] = { of(v), n, v } :: any
	end
	table.sort(held, function(a: any, b: any)
		if a[1] ~= b[1] then
			return a[1] < b[1]
		end
		return a[2] < b[2]
	end)
	for n, v in held do
		list[n] = (v :: any)[3]
	end
	return list
end

-- Sorts a list in place, before(a, b): does a come before b? Equal ones keep their order. Gives it back.
function Lists.Sort<T>(list: { T }, before: (T, T) -> boolean): { T }
	local place = table.create(#list)
	for n, v in list do
		place[n] = { n, v } :: any
	end
	table.sort(place, function(a: any, b: any)
		if before(a[2], b[2]) then
			return true
		end
		return not before(b[2], a[2]) and a[1] < b[1]
	end)
	for n, v in place do
		list[n] = (v :: any)[2]
	end
	return list
end

function Lists.Map<T, U>(list: { T }, made: (T, number) -> U): { U }
	local out = table.create(#list)
	for n, v in list do
		out[n] = made(v, n)
	end
	return out
end

function Lists.Filter<T>(list: { T }, keep: (T, number) -> any): { T }
	local out = {}
	for n, v in list do
		if keep(v, n) then
			table.insert(out, v)
		end
	end
	return out
end

-- How long x, z is. Not math.sqrt(x * x + z * z): equal distances come out equal more often this way.
function Lists.Hypot(x: number, z: number): number
	local most = math.max(math.abs(x), math.abs(z))
	if most == 0 then
		return 0
	end
	local a, b = x / most, z / most
	return math.sqrt(a * a + b * b) * most
end

-- Adds all of one list to the end of another, and gives that back.
function Lists.Add<T>(list: { T }, more: { T }): { T }
	return table.move(more, 1, #more, #list + 1, list)
end

-- The one with the lowest number, and that number; the first of equal ones. nil, math.huge for an empty list.
function Lists.Least<T>(list: { T }, of: (T, number) -> number): (T?, number)
	local best: T?, least = nil, math.huge
	for n, v in list do
		local at = of(v, n)
		if best == nil or at < least then
			best, least = v, at
		end
	end
	return best, least
end

return Lists
