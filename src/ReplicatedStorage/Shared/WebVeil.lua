--!strict
--[[
	WebVeil: the web as it is spun over your eyes, thread by thread: where each
	is on the screen and when it comes. The game's screen (Components/FaceWeb) and
	the level viewer (tools/level-viewer/hatchlings.mjs) draw the same one.

	Lengths are in screen heights from the middle of the screen, x to the right
	and y down. A few webs, each with its spokes first and then its rings, wound
	from the middle out; then bands of many threads, wound right round the head.

	  Make(seed) -> { Strand }      in the order they come
	  Part(strand, web) -> 0..1     how much of it is there, from its start, with so much web (0..1)
	  Film(web, wrapped) -> 0..1    how thick the silk is between the threads; wrapped: 0..1, once you are
	  Tips(strands, web) -> { x, y, ... }     where it is being spun now: a point for each web under way
	  Colors                        Silk, Thread: { red, green, blue }, 0..255
]]

local SPOKES, RINGS = 9, 6
local SAG = 0.86 -- how far in the middle of a ring's thread hangs
local BANDS, LAID = 18, 7 -- and the threads side by side in one
local THREAD, SPOKE = 0.0026, 0.0036 -- how thick

-- Each web: its middle, how far it reaches, and from how much web to how much it is spun.
local WEBS = table.freeze({
	{ -0.52, -0.26, 0.62, 0, 0.34 },
	{ 0.56, 0.24, 0.62, 0.1, 0.46 },
	{ 0.46, -0.34, 0.55, 0.24, 0.58 },
	{ -0.46, 0.34, 0.58, 0.36, 0.7 },
	{ 0.03, -0.02, 0.7, 0.48, 0.86 },
})
local WOUND = 0.55 -- the web from which the bands come

export type Strand = { X0: number, Y0: number, X1: number, Y1: number, Thick: number, Alpha: number, From: number, To: number, Web: number, Band: boolean }

local Veil = {}

Veil.Colors = table.freeze({ Silk = { 190, 187, 178 }, Thread = { 226, 224, 216 } })

function Veil.Make(seed: number): { Strand }
	local random = Random.new(seed)
	local list: { Strand } = {}
	local function add(x0: number, y0: number, x1: number, y1: number, thick: number, alpha: number, from: number, to: number, web: number, band: boolean)
		table.insert(list, { X0 = x0, Y0 = y0, X1 = x1, Y1 = y1, Thick = thick, Alpha = alpha, From = from, To = to, Web = web, Band = band })
	end
	for n, e in WEBS do
		local x, y, reach, from, to = e[1], e[2], e[3], e[4], e[5]
		local ways, longs = {}, {}
		local turn = random:NextNumber() * math.pi
		for k = 1, SPOKES do
			ways[k] = turn + (k + (random:NextNumber() - 0.5) * 0.5) * 2 * math.pi / SPOKES
			longs[k] = reach * (0.8 + 0.5 * random:NextNumber())
		end
		local many = SPOKES + RINGS * SPOKES * 2
		local each = (to - from) / many
		local at = from
		for k = 1, SPOKES do
			add(x, y, x + math.cos(ways[k]) * longs[k], y + math.sin(ways[k]) * longs[k], SPOKE, 0.85, at, at + each, n, false)
			at += each
		end
		for ring = 1, RINGS do
			local out = (ring - 0.35 + 0.25 * random:NextNumber()) / RINGS
			for k = 1, SPOKES do
				local to2 = k % SPOKES + 1
				local a, b = ways[k], ways[to2]
				if b < a then
					b += 2 * math.pi
				end
				local ra, rb = longs[k] * out, longs[to2] * out
				local x0, y0 = x + math.cos(a) * ra, y + math.sin(a) * ra
				local x1, y1 = x + math.cos(b) * rb, y + math.sin(b) * rb
				local mx, my = x + ((x0 + x1) / 2 - x) * SAG, y + ((y0 + y1) / 2 - y) * SAG
				add(x0, y0, mx, my, THREAD, 0.75, at, at + each, n, false)
				add(mx, my, x1, y1, THREAD, 0.75, at + each, at + 2 * each, n, false)
				at += 2 * each
			end
		end
	end
	for k = 1, BANDS do
		local a = (k * 0.618 % 1) * math.pi
		local off = ((k * 0.381 % 1) - 0.5) * 0.95
		local mx, my = -math.sin(a) * off, math.cos(a) * off
		local from = WOUND + (0.97 - WOUND) * (k - 1) / BANDS
		local wide = 0.07 + 0.07 * random:NextNumber()
		for n = 1, LAID do
			local aside = ((n - 0.5) / LAID - 0.5) * wide + (random:NextNumber() - 0.5) * 0.02
			local lean = a + (random:NextNumber() - 0.5) * 0.06 -- they cross a little
			local x, y = mx - math.sin(a) * aside, my + math.cos(a) * aside
			local dx, dy = math.cos(lean) * 1.35, math.sin(lean) * 1.35
			add(x - dx, y - dy, x + dx, y + dy, 0.0024 + 0.0024 * random:NextNumber(), 0.6, from + 0.003 * n, from + 0.003 * n + 0.05, 0, true)
		end
	end
	table.sort(list, function(a, b)
		return if a.From ~= b.From then a.From < b.From else a.Web < b.Web
	end)
	return list
end

function Veil.Part(strand: Strand, web: number): number
	return math.clamp((web - strand.From) / (strand.To - strand.From), 0, 1)
end

function Veil.Film(web: number, wrapped: number): number
	local film = 0.55 * web ^ 2.2
	return film + (0.97 - film) * wrapped
end

function Veil.Tips(strands: { Strand }, web: number): { number }
	local tips = {}
	for _, s in strands do
		if s.From > web then
			break
		end
		if s.To > web and not s.Band then
			local part = Veil.Part(s, web)
			table.insert(tips, s.X0 + (s.X1 - s.X0) * part)
			table.insert(tips, s.Y0 + (s.Y1 - s.Y0) * part)
		end
	end
	return tips
end

return Veil
