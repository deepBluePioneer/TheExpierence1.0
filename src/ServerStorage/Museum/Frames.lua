--!strict
--!native
--[[
	Frames: every painting has a frame of its own: a family (its colour), 2 to 5
	mouldings from the outside in, corners, and sometimes a liner, a row of beads,
	a crest or a name plate. Its artwork's id decides, so it keeps its frame
	wherever it hangs.

	  Frames.For(art) -> { [id] = design }
	    a design for each artwork, no two alike in shape or in surface.
	    art: { { id, ... } }. See Design below.
	  Frames.Faces(hung) -> { { points = { { across, up, out } }, color, plain } }
	    the frame round one hung picture (Art.Hang), as flat faces of 3 or more
	    points, counterclockwise from its front: studs from the frame's bottom left
	    as seen from the room, and out from the wall. color: { r, g, b }, 0 to 1.
	    plain: it has none of the frame's texture (the liner and the name plate)
	  Frames.Rings(hung, most) -> { { from, to (studs in from its edge), out, color } }
	    the same frame as that many flat mouldings at most, and its liner: Builder's
	  Frames.Off    studs from the wall to the picture itself
	  Frames.Crest  how far a crest stands above its frame, by the frame's width
]]

local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local Rng = require(script.Parent.Rng)

export type Texture = {
	finish: string, -- over the whole frame
	under: string, -- the colour that shows through where it has worn
	scale: number,
	much: number, -- how strong the finish is, or how worn
	carving: string, -- a pattern along part of its width, or "none"
	every: number, -- studs: how often the pattern comes back
	band: { number }, -- the share of the rail it runs along: from, to
	at: { number }, -- where on the finish's own noise
	signature: string,
}
export type Design = {
	family: string,
	base: { number }, -- its colour: hue, saturation, lightness
	layers: { string }, -- its mouldings, from the outside in
	shares: { number }, -- how wide each is, by the others
	wide: number,
	deep: number, -- studs out from the wall
	wear: number, -- how much the mouldings' tones differ
	corner: string, -- mitred, blocks, rosettes or notched
	liner: string | false, -- the cloth between frame and picture
	lining: number, -- how wide that is, by the frame
	beads: number, -- on which layer, the outermost being 0; 0: none
	crest: string | false, -- keystone or cartouche
	plate: boolean,
	texture: Texture,
	signature: string, -- what tells it apart
}
export type Flat = { points: { { number } }, color: { number }, plain: boolean? }
type Random = () -> number

local OFF, CREST = 0.2, 0.4
local WORD = 4294967296

-- name, hue, saturation, lightness, how common
-- stylua: ignore
local FAMILIES: { { any } } = {
	{ "gilt", 43, 62, 50, 3 }, { "carved walnut", 24, 38, 26, 2 }, { "black lacquer", 220, 6, 12, 2 },
	{ "painted green", 152, 24, 30, 0.7 }, { "painted oxblood", 356, 46, 30, 0.7 }, { "painted cream", 42, 34, 80, 0.6 },
	{ "aged silver", 210, 7, 62, 1 }, { "raw oak", 34, 36, 54, 2 },
}
-- How much lighter than the family each moulding is.
local MOULDINGS: { [string]: number } = { lip = 10, flat = 0, cove = -9, bead = 14, groove = -4, sight = -18 }
local LINERS: { [string]: { number } } = {
	linen = { 42, 33, 78 },
	["red velvet"] = { 356, 55, 23 },
	["green velvet"] = { 150, 33, 18 },
	["navy velvet"] = { 225, 40, 18 },
	["cream mat"] = { 42, 41, 88 },
}
-- A frame's chances of each.
local LINED: { any } = { false, false, false, "linen", "red velvet", "green velvet", "navy velvet", "cream mat" }
-- stylua: ignore
local CARVINGS = {
	"none", "rope", "flutes", "dentils", "checks", "leaves", "eggs", "scroll", "zigzag",
	"rope", "flutes", "dentils", "checks", "leaves", "eggs", "scroll", "zigzag",
}

-- Each family's finishes, and what shows through where it has worn.
type Finished = { finishes: { string }, unders: { string } }
local PAINTED: Finished = {
	finishes = { "chipped", "brushed", "crackle", "speckled" },
	unders = { "#6b4a2e", "#3b2a1e", "#b59b6a" },
}
-- stylua: ignore
local FINISHED: { [string]: Finished } = {
	gilt = { finishes = { "leaf", "rubbed", "crackle", "brushed" }, unders = { "#7d2f20", "#5a3a1c", "#3d2c1a" } },
	["aged silver"] = { finishes = { "leaf", "rubbed", "brushed", "speckled" }, unders = { "#3a3d42", "#5a4a3a", "#24282e" } },
	["carved walnut"] = { finishes = { "grain", "burl", "striped" }, unders = { "#24140b", "#3a2010", "#5b2f17" } },
	["raw oak"] = { finishes = { "grain", "striped", "burl", "brushed" }, unders = { "#6e5230", "#4a3620", "#8a6f4a" } },
	["black lacquer"] = { finishes = { "crackle", "speckled", "rubbed", "brushed" }, unders = { "#7a1f1a", "#8d7136", "#3a3f4a" } },
	["painted green"] = PAINTED, ["painted oxblood"] = PAINTED, ["painted cream"] = PAINTED,
}

local Frames = { Off = OFF, Crest = CREST }

local function pick(random: Random, list: { any }): any
	return list[math.floor(random() * #list) + 1]
end

-- What is on a frame's surface, over its colour: a finish that suits its family, and a carved pattern.
local function textureOf(family: string, random: Random): Texture
	local finished = FINISHED[family]
	local finish, under = pick(random, finished.finishes), pick(random, finished.unders)
	local scale, much = pick(random, { 0.7, 0.85, 1, 1.2, 1.45 }), pick(random, { 0.45, 0.7, 1 })
	local carving, every = pick(random, CARVINGS), pick(random, { 0.22, 0.3, 0.4, 0.52, 0.66 })
	local band = pick(random, { { 0.08, 0.42 }, { 0.3, 0.7 }, { 0.55, 0.92 }, { 0.1, 0.9 } })
	local carved = if carving == "none" then "" else `{every},{band[1]},{band[2]}`
	return {
		finish = finish,
		under = under,
		scale = scale,
		much = much,
		carving = carving,
		every = every,
		band = band,
		signature = `{family}|{finish}|{under}|{scale}|{much}|{carving}|{carved}`,
		at = { random() * 90, random() * 90 },
	}
end

local function designOf(seed: number): any
	local random = Rng.Small(seed)
	local sum = 0
	for _, f in FAMILIES do
		sum += f[5]
	end
	local roll, family = random() * sum, FAMILIES[1]
	for _, f in FAMILIES do
		roll -= f[5]
		if roll < 0 then
			family = f
			break
		end
	end
	local count = 2 + math.floor(random() * 4)
	local layers: { string } = { pick(random, { "lip", "lip", "flat", "cove" }) }
	while #layers < count - 1 do
		table.insert(layers, pick(random, { "cove", "flat", "bead", "groove", "lip" }))
	end
	table.insert(layers, pick(random, { "sight", "sight", "bead" }))
	-- One after another: the order of the chances is part of the design.
	local hue = family[2] + random() * 8 - 4
	local light = family[4] + random() * 6 - 3
	local shares = {}
	for n, kind in layers do
		shares[n] = if kind == "sight" then 0.35 else 0.5 + random()
	end
	local wide = 0.6 + random() * 1.1
	local deep = 0.4 + random() * 0.35
	local wear = 0.4 + random() * 0.6
	local corner = pick(random, { "mitred", "mitred", "blocks", "rosettes", "notched" })
	local liner = pick(random, LINED)
	local lining = 0.3 + random() * 0.3
	local beads = if random() < 0.35 then 1 + math.floor(random() * math.max(1, count - 2)) else 0
	local crest = if random() < 0.25 then pick(random, { "keystone", "cartouche" }) else false
	local plate = random() < 0.5
	-- What tells it apart, in steps coarse enough to see.
	local signs = { family[1], table.concat(layers, "-"), corner }
	if liner then
		table.insert(signs, liner)
	end
	if beads > 0 then
		table.insert(signs, `beads{beads}`)
	end
	if crest then
		table.insert(signs, crest)
	end
	table.insert(signs, string.format("wide%.1f", wide))
	table.insert(signs, string.format("wear%.1f", wear))
	return {
		family = family[1],
		base = { hue, family[3], light },
		layers = layers,
		shares = shares,
		wide = wide,
		deep = deep,
		wear = wear,
		corner = corner,
		liner = liner,
		lining = lining,
		beads = beads,
		crest = crest,
		plate = plate,
		signature = table.concat(signs, "|"),
	}
end

function Frames.For(art: { any }): { [string]: Design }
	local shapes: { [string]: boolean }, surfaces: { [string]: boolean } = {}, {}
	local frames: { [string]: Design } = {}
	local ids = Lists.Map(art, function(a)
		return a.id
	end)
	table.sort(ids)
	for _, id in ids do
		Pace.Rest()
		local seed = 7
		for n = 1, #id do
			seed = (Rng.Times(seed, 31) + string.byte(id, n)) % WORD
		end
		local design
		repeat
			design = designOf(seed)
			seed = (seed + 7919) % WORD
		until not shapes[design.signature]
		shapes[design.signature] = true
		-- The surface has a seed of its own, so the shapes stay as they were.
		local random = Rng.Small(Rng.Times(seed, 0x2545F491))
		repeat
			design.texture = textureOf(design.family, random)
		until not surfaces[design.texture.signature]
		surfaces[design.texture.signature] = true
		frames[id] = design
	end
	return frames
end

-- A tone of a colour given as hue, saturation, lightness: this much lighter -> { r, g, b }
local function toneOf(base: { number }, lighter: number): { number }
	local light = math.max(4, math.min(94, base[3] + lighter)) / 100
	local c = base[2] / 100 * math.min(light, 1 - light)
	local function part(n: number): number
		local k = (n + base[1] / 30 + 12) % 12
		return light - c * math.max(-1, math.min(k - 3, 9 - k, 1))
	end
	return { part(0), part(8), part(4) }
end

local function box(l: number, r: number, b: number, t: number): { { number } }
	return { { l, b }, { r, b }, { r, t }, { l, t } }
end

local function oval(x: number, y: number, rx: number, ry: number, count: number): { { number } }
	local points = {}
	for k = 0, count - 1 do
		local turn = k * 2 * math.pi / count
		table.insert(points, { x + rx * math.cos(turn), y + ry * math.sin(turn) })
	end
	return points
end

function Frames.Faces(hung: any): { Flat }
	local d: Design, rail: number, bar: number = hung.frame, hung.rail, hung.bar
	local W, H = hung.a1 - hung.a0, hung.y1 - hung.y0
	local faces: { Flat } = {}
	local function tone(lighter: number): { number }
		return toneOf(d.base, lighter * d.wear)
	end
	-- The outline this far in: a notch at each corner fades out towards the picture.
	local notched = d.corner == "notched"
	local function outline(inset: number): { { number } }
		local l, r, b, t = inset, W - inset, inset, H - inset
		if not notched then
			return box(l, r, b, t)
		end
		local n = rail * 0.55 * (1 - inset / bar)
		-- stylua: ignore
		return {
			{ l + n, b }, { r - n, b }, { r - n, b + n }, { r, b + n }, { r, t - n }, { r - n, t - n },
			{ r - n, t }, { l + n, t }, { l + n, t - n }, { l, t - n }, { l, b + n }, { l + n, b + n },
		}
	end

	-- The moulding, cut across: points { inset, out, the colour of what leads up to it }.
	local cut: { { any } } = { { 0, 0 } }
	local tops: { { number } } = {} -- each layer's middle, highest point and width
	local function out(share: number): number
		return math.max(OFF + 0.06, d.deep * share)
	end
	local total = 0
	for _, share in d.shares do
		total += share
	end
	local x = 0
	for n, kind in d.layers do
		local w, color = rail * d.shares[n] / total, tone(MOULDINGS[kind])
		local before = if n > 1 then cut[#cut][2] else out(0.95)
		local function on(t: number, y: number)
			table.insert(cut, { x + w * t, y, color } :: { any })
		end
		local top = 0
		if kind == "lip" then
			on(0, out(0.85))
			on(0.25, out(1))
			on(0.75, out(1))
			on(1, out(0.85))
			top = out(1)
		elseif kind == "flat" then
			on(0, out(0.62))
			on(1, out(0.62))
			top = out(0.62)
		elseif kind == "groove" then
			on(0, out(0.65))
			on(0.3, out(0.45))
			on(0.7, out(0.45))
			on(1, out(0.65))
			top = out(0.45)
		elseif kind == "sight" then
			on(0, out(0.52))
			on(1, out(0.45))
			top = out(0.5)
		elseif kind == "bead" then
			local round = math.min(w / 2, d.deep * 0.4)
			for k = 0, 4 do
				on(k / 4, out(0.5) + math.sin(k * math.pi / 4) * round)
			end
			top = out(0.5) + round
		elseif kind == "cove" then
			local low = out(0.45)
			local high = math.max(before, low + d.deep * 0.3)
			for k = 0, 4 do
				on(k / 4, low + (high - low) * (1 - math.sin(k * math.pi / 8)))
			end
			top = out(0.6)
		end
		table.insert(tops, { x + w / 2, top, w })
		x += w
	end
	if d.liner then
		local color = toneOf(LINERS[d.liner :: string], 0)
		table.insert(cut, { rail, out(0.42), color } :: { any })
		table.insert(cut, { bar, out(0.36), color } :: { any })
	end
	table.insert(cut, { bar, OFF, cut[#cut][3] } :: { any })
	for k = 2, #cut do
		local p, q = cut[k - 1], cut[k]
		local from, to = outline(p[1]), outline(q[1])
		for n, a in from do
			local m = n % #from + 1
			table.insert(faces, {
				points = {
					{ a[1], a[2], p[2] },
					{ from[m][1], from[m][2], p[2] },
					{ to[m][1], to[m][2], q[2] },
					{ to[n][1], to[n][2], q[2] },
				},
				color = q[3],
				plain = p[1] >= rail - 0.001, -- the liner has no texture
			})
		end
	end

	-- A raised piece: its outline counterclockwise, up to high; then in to a smaller top, higher still.
	-- stylua: ignore
	local function raised(shape: { { number } }, base: number, high: number, color: { number }, shrinks: number?, peak: number?, plain: boolean?)
		local shrink, top, mx, my = shrinks or 1, peak or high, 0, 0
		for _, p in shape do
			mx += p[1]
			my += p[2]
		end
		mx /= #shape
		my /= #shape
		local small = Lists.Map(shape, function(p)
			return { mx + (p[1] - mx) * shrink, my + (p[2] - my) * shrink, top }
		end)
		for n, a in shape do
			local m = n % #shape + 1
			local b = shape[m]
			table.insert(faces, { points = { { a[1], a[2], base }, { b[1], b[2], base }, { b[1], b[2], high }, { a[1], a[2], high } }, color = color, plain = plain })
			if shrink < 1 then
				table.insert(faces, { points = { { a[1], a[2], high }, { b[1], b[2], high }, small[m], small[n] }, color = color, plain = plain })
			end
		end
		table.insert(faces, { points = small, color = color, plain = plain })
	end

	local face = d.deep * 1.04 -- just over the highest moulding
	local blocks = d.corner == "blocks" or d.corner == "rosettes"
	if blocks then
		-- A little proud of the frame's outer faces, or the two would flicker.
		local PROUD = 0.02
		for n = 0, 3 do
			local right, up = n % 2 == 1, n >= 2
			local l, b = if right then W - rail else 0, if up then H - rail else 0
			local shape = box(
				if right then l else l - PROUD,
				if right then l + rail + PROUD else l + rail,
				if up then b else b - PROUD,
				if up then b + rail + PROUD else b + rail
			)
			raised(shape, 0, face, tone(4), 0.86, face + 0.03)
			if d.corner == "rosettes" then
				local rose = oval(l + rail / 2, b + rail / 2, rail * 0.3, rail * 0.3, 10)
				raised(rose, face + 0.03, face + 0.05, tone(16), 0.5, face + 0.1)
			end
		end
	end
	if d.beads > 0 then
		local layer = tops[math.min(d.beads + 1, #tops)]
		local inset, on, r = layer[1], layer[2], math.min(0.11, layer[3] * 0.4)
		local color = tone(22)
		local clear = if blocks then rail + r elseif notched then inset + rail * 0.55 + r else inset + r
		for side = 1, 4 do -- the bottom, the top, the left, the right
			local run = (if side <= 2 then W else H) - 2 * clear
			local many = math.min(24, math.floor(run / (r * 2.6)))
			if many <= 0 then
				continue
			end
			for k = 0, many do
				local along = clear + run * k / many
				local cx = if side <= 2 then along elseif side == 3 then inset else W - inset
				local cy = if side >= 3 then along elseif side == 1 then inset else H - inset
				local ring = oval(cx, cy, r, r, 4)
				for n, p in ring do
					local q = ring[n % 4 + 1]
					table.insert(
						faces,
						{ points = { { p[1], p[2], on }, { q[1], q[2], on }, { cx, cy, on + r } }, color = color }
					)
				end
			end
		end
	end
	if d.crest == "keystone" then
		local foot, head = H - rail * 0.95, H + rail * CREST
		local shape = {
			{ W / 2 - rail * 0.55, foot },
			{ W / 2 + rail * 0.55, foot },
			{ W / 2 + rail * 0.9, head },
			{ W / 2 - rail * 0.9, head },
		}
		raised(shape, 0, face + 0.04, tone(8), 0.8, face + 0.09)
	elseif d.crest == "cartouche" then
		local shape = oval(W / 2, H - rail * 0.3, rail * 1.3, rail * (0.3 + CREST), 14)
		raised(shape, 0, face + 0.03, tone(8), 0.6, face + 0.13)
	end
	if d.plate then
		-- Its long edges stay clear of the moulding's steps, or the two would flicker.
		local function clear(at: number, by: number): number
			local met
			repeat
				met = false
				for _, p in cut do
					met = met or math.abs(p[1] - at) < 0.015
				end
				at += if met then by else 0
			until not met
			return at
		end
		local half = math.min(0.8, W * 0.15)
		local shape = box(W / 2 - half, W / 2 + half, clear(rail * 0.22, 0.01), clear(rail * 0.78, -0.01))
		raised(shape, 0, face + 0.03, { 0.72, 0.59, 0.31 }, nil, nil, true)
	end
	return faces
end

-- How high each moulding stands, by the frame's depth.
local STANDS: { [string]: number } = { lip = 1, flat = 0.62, groove = 0.45, sight = 0.5, bead = 0.85, cove = 0.6 }

function Frames.Rings(hung: any, most: number): { { from: number, to: number, out: number, color: { number } } }
	local d: Design, rail: number, bar: number = hung.frame, hung.rail, hung.bar
	local total, x = 0, 0
	for _, share in d.shares do
		total += share
	end
	local rings: { any } = {}
	for n, kind in d.layers do
		local wide = rail * d.shares[n] / total
		table.insert(rings, {
			from = x,
			to = x + wide,
			out = math.max(OFF + 0.06, d.deep * STANDS[kind]),
			color = toneOf(d.base, MOULDINGS[kind] * d.wear),
			wide = wide,
		})
		x += wide
	end
	-- The two narrowest neighbours become one, until there are few enough.
	while #rings > most do
		local at, least = 1, math.huge
		for n = 1, #rings - 1 do
			local both = rings[n].wide + rings[n + 1].wide
			if both < least then
				at, least = n, both
			end
		end
		local a, b = rings[at], table.remove(rings, at + 1)
		a.to, a.out, a.wide = b.to, math.max(a.out, b.out), least
		if b.to - b.from > least / 2 then
			a.color = b.color
		end
	end
	if d.liner then
		table.insert(rings, {
			from = rail,
			to = bar,
			out = math.max(OFF + 0.06, d.deep * 0.4),
			color = toneOf(LINERS[d.liner :: string], 0),
		})
	end
	return rings
end

return Frames
