--!strict
--!native
--[[
	Sha512(text) -> its SHA-512, as 16 numbers of 32 bits (the first half of each 64 first).

	Only for Rng: Python turns a seed that is text into numbers with it, and the
	museum's floor heights start from one ("floors 5"). A 64-bit number is two of
	32 here, high then low. Works out one block, so up to 111 letters.
]]

-- stylua: ignore
local K = {
	0x428a2f98, 0xd728ae22, 0x71374491, 0x23ef65cd, 0xb5c0fbcf, 0xec4d3b2f,
	0xe9b5dba5, 0x8189dbbc, 0x3956c25b, 0xf348b538, 0x59f111f1, 0xb605d019,
	0x923f82a4, 0xaf194f9b, 0xab1c5ed5, 0xda6d8118, 0xd807aa98, 0xa3030242,
	0x12835b01, 0x45706fbe, 0x243185be, 0x4ee4b28c, 0x550c7dc3, 0xd5ffb4e2,
	0x72be5d74, 0xf27b896f, 0x80deb1fe, 0x3b1696b1, 0x9bdc06a7, 0x25c71235,
	0xc19bf174, 0xcf692694, 0xe49b69c1, 0x9ef14ad2, 0xefbe4786, 0x384f25e3,
	0x0fc19dc6, 0x8b8cd5b5, 0x240ca1cc, 0x77ac9c65, 0x2de92c6f, 0x592b0275,
	0x4a7484aa, 0x6ea6e483, 0x5cb0a9dc, 0xbd41fbd4, 0x76f988da, 0x831153b5,
	0x983e5152, 0xee66dfab, 0xa831c66d, 0x2db43210, 0xb00327c8, 0x98fb213f,
	0xbf597fc7, 0xbeef0ee4, 0xc6e00bf3, 0x3da88fc2, 0xd5a79147, 0x930aa725,
	0x06ca6351, 0xe003826f, 0x14292967, 0x0a0e6e70, 0x27b70a85, 0x46d22ffc,
	0x2e1b2138, 0x5c26c926, 0x4d2c6dfc, 0x5ac42aed, 0x53380d13, 0x9d95b3df,
	0x650a7354, 0x8baf63de, 0x766a0abb, 0x3c77b2a8, 0x81c2c92e, 0x47edaee6,
	0x92722c85, 0x1482353b, 0xa2bfe8a1, 0x4cf10364, 0xa81a664b, 0xbc423001,
	0xc24b8b70, 0xd0f89791, 0xc76c51a3, 0x0654be30, 0xd192e819, 0xd6ef5218,
	0xd6990624, 0x5565a910, 0xf40e3585, 0x5771202a, 0x106aa070, 0x32bbd1b8,
	0x19a4c116, 0xb8d2d0c8, 0x1e376c08, 0x5141ab53, 0x2748774c, 0xdf8eeb99,
	0x34b0bcb5, 0xe19b48a8, 0x391c0cb3, 0xc5c95a63, 0x4ed8aa4a, 0xe3418acb,
	0x5b9cca4f, 0x7763e373, 0x682e6ff3, 0xd6b2b8a3, 0x748f82ee, 0x5defb2fc,
	0x78a5636f, 0x43172f60, 0x84c87814, 0xa1f0ab72, 0x8cc70208, 0x1a6439ec,
	0x90befffa, 0x23631e28, 0xa4506ceb, 0xde82bde9, 0xbef9a3f7, 0xb2c67915,
	0xc67178f2, 0xe372532b, 0xca273ece, 0xea26619c, 0xd186b8c7, 0x21c0c207,
	0xeada7dd6, 0xcde0eb1e, 0xf57d4f7f, 0xee6ed178, 0x06f067aa, 0x72176fba,
	0x0a637dc5, 0xa2c898a6, 0x113f9804, 0xbef90dae, 0x1b710b35, 0x131c471b,
	0x28db77f5, 0x23047d84, 0x32caab7b, 0x40c72493, 0x3c9ebe0a, 0x15c9bebc,
	0x431d67c4, 0x9c100d4c, 0x4cc5d4be, 0xcb3e42b6, 0x597f299c, 0xfc657e2a,
	0x5fcb6fab, 0x3ad6faec, 0x6c44198c, 0x4a475817,
}

-- stylua: ignore
local START = {
	0x6a09e667, 0xf3bcc908, 0xbb67ae85, 0x84caa73b, 0x3c6ef372, 0xfe94f82b,
	0xa54ff53a, 0x5f1d36f1, 0x510e527f, 0xade682d1, 0x9b05688c, 0x2b3e6c1f,
	0x1f83d9ab, 0xfb41bd6b, 0x5be0cd19, 0x137e2179,
}

local band, bor, bxor, bnot = bit32.band, bit32.bor, bit32.bxor, bit32.bnot
local lshift, rshift = bit32.lshift, bit32.rshift
local WORD = 4294967296

-- Turned right by n bits (0 < n < 32), and by n + 32 with high and low swapped.
local function turn(high: number, low: number, n: number): (number, number)
	return bor(rshift(high, n), lshift(low, 32 - n)), bor(rshift(low, n), lshift(high, 32 - n))
end

local function add(high: number, low: number, high2: number, low2: number): (number, number)
	local sum = low + low2
	return (high + high2 + sum // WORD) % WORD, sum % WORD
end

return function(text: string): { number }
	local bytes = { string.byte(text, 1, #text) }
	assert(#bytes < 112, "Sha512: too long")
	table.insert(bytes, 0x80)
	while #bytes < 126 do
		table.insert(bytes, 0)
	end
	table.insert(bytes, (#text * 8) // 256)
	table.insert(bytes, (#text * 8) % 256)
	local w: { number } = {}
	for n = 1, 128, 4 do
		table.insert(w, bytes[n] * 16777216 + bytes[n + 1] * 65536 + bytes[n + 2] * 256 + bytes[n + 3])
	end
	for n = 33, 159, 2 do
		local h, l = w[n - 30], w[n - 29]
		local ah, al = turn(h, l, 1)
		local bh, bl = turn(h, l, 8)
		local s0h, s0l = bxor(ah, bh, rshift(h, 7)), bxor(al, bl, bor(rshift(l, 7), lshift(h, 25)))
		h, l = w[n - 4], w[n - 3]
		ah, al = turn(h, l, 19)
		bl, bh = turn(h, l, 29) -- 61
		local s1h, s1l = bxor(ah, bh, rshift(h, 6)), bxor(al, bl, bor(rshift(l, 6), lshift(h, 26)))
		h, l = add(w[n - 32], w[n - 31], s0h, s0l)
		h, l = add(h, l, w[n - 14], w[n - 13])
		w[n], w[n + 1] = add(h, l, s1h, s1l)
	end

	local v = table.clone(START)
	for n = 1, 159, 2 do
		local eh, el = v[9], v[10]
		local ah, al = turn(eh, el, 14)
		local bh, bl = turn(eh, el, 18)
		local cl, ch = turn(eh, el, 9) -- 41
		local h, l = add(v[15], v[16], bxor(ah, bh, ch), bxor(al, bl, cl))
		h, l = add(h, l, bxor(band(eh, v[11]), band(bnot(eh), v[13])), bxor(band(el, v[12]), band(bnot(el), v[14])))
		h, l = add(h, l, K[n], K[n + 1])
		h, l = add(h, l, w[n], w[n + 1])
		local xh, xl = v[1], v[2]
		ah, al = turn(xh, xl, 28)
		bl, bh = turn(xh, xl, 2) -- 34
		cl, ch = turn(xh, xl, 7) -- 39
		local mh, ml = bxor(ah, bh, ch), bxor(al, bl, cl)
		mh, ml = add(
			mh,
			ml,
			bxor(band(xh, v[3]), band(xh, v[5]), band(v[3], v[5])),
			bxor(band(xl, v[4]), band(xl, v[6]), band(v[4], v[6]))
		)
		local dh, dl = add(v[7], v[8], h, l)
		h, l = add(h, l, mh, ml)
		v = { h, l, v[1], v[2], v[3], v[4], v[5], v[6], dh, dl, v[9], v[10], v[11], v[12], v[13], v[14] }
	end
	local out = {}
	for n = 1, 15, 2 do
		out[n], out[n + 1] = add(START[n], START[n + 1], v[n], v[n + 1])
	end
	return out
end
