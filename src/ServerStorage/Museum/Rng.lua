--!strict
--!native
--[[
	Rng: the level viewer's two kinds of chance, so that a seed gives the same
	museum here as there (tools/level-viewer).

	  Rng.Python(seed)   Python's random.Random (a Mersenne Twister), for the plan
	                     and the floor heights. seed: a whole number, or text.
	      :Random()              0 to 1
	      :Below(n)              0 to n - 1
	      :Between(low, high)    a whole number, both ends included
	      :Even(low, high)       low, low + 2, low + 4 ...
	      :Uniform(low, high)
	      :Choice(list)
	      :Sample(list, count)   that many of them, in a random order
	      :Shuffle(list)         in place
	  Rng.Small(seed)    mulberry32, for everything after:
	                     a function that gives 0 to 1
	  Rng.Times(a, b)    JavaScript's Math.imul, as a whole number from 0 up
]]

local Sha512 = require(script.Parent.Sha512)

local band, bor, bxor = bit32.band, bit32.bor, bit32.bxor
local lshift, rshift = bit32.lshift, bit32.rshift
local WORD = 4294967296

local Rng = {}

local function times(a: number, b: number): number
	return ((a // 65536 * b) % 65536 * 65536 + a % 65536 * b) % WORD
end
Rng.Times = times

local Python = {}
Python.__index = Python

function Python.Random(self: any): number
	return (rshift(self:_word(), 5) * 67108864 + rshift(self:_word(), 6)) / 9007199254740992
end

function Python._word(self: any): number
	local state, at = self._state, self._at
	if at > 624 then
		for n = 1, 624 do
			local y = bor(band(state[n], 0x80000000), band(state[n % 624 + 1], 0x7fffffff))
			local x = bxor(state[(n + 396) % 624 + 1], rshift(y, 1))
			state[n] = if y % 2 == 1 then bxor(x, 0x9908b0df) else x
		end
		at = 1
	end
	self._at = at + 1
	local y = state[at]
	y = bxor(y, rshift(y, 11))
	y = bxor(y, band(lshift(y, 7), 0x9d2c5680))
	y = bxor(y, band(lshift(y, 15), 0xefc60000))
	return bxor(y, rshift(y, 18))
end

function Python.Below(self: any, n: number): number
	if n <= 0 then
		return 0
	end
	local bits, left = 0, n
	while left > 0 do
		bits += 1
		left = left // 2
	end
	local r = rshift(self:_word(), 32 - bits)
	while r >= n do
		r = rshift(self:_word(), 32 - bits)
	end
	return r
end

function Python.Between(self: any, low: number, high: number): number
	return low + self:Below(high + 1 - low)
end

function Python.Even(self: any, low: number, high: number): number
	return low + 2 * self:Below((high + 1 - low + 1) // 2)
end

function Python.Uniform(self: any, low: number, high: number): number
	return low + (high - low) * self:Random()
end

function Python.Choice(self: any, list: { any }): any
	return list[self:Below(#list) + 1]
end

-- As Python does it for short lists (up to 21).
function Python.Sample(self: any, list: { any }, count: number): { any }
	local pool, out, n = table.clone(list), {}, #list
	for i = 0, count - 1 do
		local j = self:Below(n - i) + 1
		table.insert(out, pool[j])
		pool[j] = pool[n - i]
	end
	return out
end

function Python.Shuffle(self: any, list: { any })
	for i = #list, 2, -1 do
		local j = self:Below(i) + 1
		list[i], list[j] = list[j], list[i]
	end
end

function Rng.Python(seed: number | string): any
	-- The seed as 32-bit numbers, the lowest first.
	local key: { number } = {}
	if type(seed) == "string" then
		-- The text's bytes and then its SHA-512, read as one big number.
		local hash = Sha512(seed)
		for n = 16, 1, -1 do
			table.insert(key, hash[n])
		end
		for last = #seed, 1, -4 do
			local word = 0
			for n = math.max(1, last - 3), last do
				word = word * 256 + string.byte(seed, n)
			end
			table.insert(key, word)
		end
	else
		local left = math.abs(seed)
		repeat
			table.insert(key, left % WORD)
			left = left // WORD
		until left == 0
	end

	local state = table.create(624, 0)
	state[1] = 19650218
	for n = 2, 624 do
		state[n] = (times(1812433253, bxor(state[n - 1], rshift(state[n - 1], 30))) + n - 1) % WORD
	end
	local i, j = 2, 1
	for _ = 1, math.max(624, #key) do
		state[i] = (bxor(state[i], times(bxor(state[i - 1], rshift(state[i - 1], 30)), 1664525)) + key[j] + j - 1)
			% WORD
		i += 1
		j += 1
		if i > 624 then
			state[1] = state[624]
			i = 2
		end
		if j > #key then
			j = 1
		end
	end
	for _ = 1, 623 do
		state[i] = (bxor(state[i], times(bxor(state[i - 1], rshift(state[i - 1], 30)), 1566083941)) - (i - 1)) % WORD
		i += 1
		if i > 624 then
			state[1] = state[624]
			i = 2
		end
	end
	state[1] = 0x80000000
	return setmetatable({ _state = state, _at = 625 }, Python)
end

function Rng.Small(seed: number): () -> number
	local state = seed % WORD
	return function(): number
		state = (state + 0x6D2B79F5) % WORD
		local t = times(bxor(state, rshift(state, 15)), bor(state, 1))
		t = bxor((t + times(bxor(t, rshift(t, 7)), bor(t, 61))) % WORD, t)
		return bxor(t, rshift(t, 14)) / WORD
	end
end

return Rng
