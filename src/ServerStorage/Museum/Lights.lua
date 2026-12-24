--!strict
--!native
--[[
	Lights: which lamps hang or stand in every room, and where. Just enough of them
	to light the ways between doors; floor off the ways may stay dark.

	  Lights.Standing(L) -> list   the lamps on the floor, where nothing can hang from
	                               the roof. For a layout with .walls, .floors, .roofs,
	                               .props, .way and .signs; before the props, which
	                               then keep clear of them.
	  Lights.Hanging(L) -> list    the lamps that hang, with .examples and .lights (the
	                               standing ones) too. Add them to .lights.
	    room, kind (Fixtures.Kinds), color, brightness, range
	    x, y, z      its bulb
	    hang         how high over the floor it would be, if nothing were in its way
	    roof         a hanging one: the height of the roof over it, where its rod ends
	    turned       it is a quarter turn round: its width goes along z
	    lay          how its room's lamps are arranged, where they are
	    tile         a standing one: the tile it is on (Lists.Key)

	A room's lamps are laid out to suit it: the way that lights the most of its ways
	with the fewest. Then, and in corridors, each more goes where it lights the most of
	a way still in the dark, in line with the middle of the room, until all of it is lit
	or the room has its share for its size. Corridors come last, as they borrow light
	from rooms.
]]

local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Sight = require(script.Parent.Sight)
local Signs = require(script.Parent.Signs)
local Surfaces = require(script.Parent.Surfaces)

local floor, sqrt, readf32 = math.floor, math.sqrt, buffer.readf32

type Place = { number } -- along, across, and how many studs higher than the others
type Spot = { i: number, j: number, y: number, tile: number?, open: boolean? }
type Try = { spot: Spot, lamp: any, tiles: { number }, worth: number }

local LAMP_ROOM = 1.3 -- studs from a lamp's rim to a wall's middle: clear of the paintings on it
local LIT = 0.1 -- the least light a way needs, of a lamp's most: about 83% of its range away
local HANG = 14 -- studs from the floor to the bulb, where its recipe doesn't say
local HIDE_NEAR = 10 -- studs round a hiding place that should stay dark

-- ---------------------------------------------------------------- Arrangements
-- The ways to arrange a room's lamps, for its length and width in tiles: each a list
-- of places, from its middle.
local function spread(long: number, many: number): { number }
	local out = table.create(many)
	for k = 0, many - 1 do
		table.insert(out, ((k + 0.5) / many - 0.5) * long)
	end
	return out
end

local function counts(long: number, steps: { number }): { number }
	local out: { number } = {}
	for _, step in steps do
		local many = math.max(1, Lists.Round(long / step))
		if not table.find(out, many) then
			table.insert(out, many)
		end
	end
	return out
end

local function lines(many: { number }, sides: { number }): { Place }
	local out: { Place } = {}
	for _, a in many do
		for _, b in sides do
			table.insert(out, { a, b })
		end
	end
	return out
end

local function oval(long: number, wide: number, many: number): { Place }
	local out: { Place } = {}
	for k = 0, many - 1 do
		local t = (k + 0.5) / many * 2 * math.pi
		table.insert(out, { math.cos(t) * long * 0.3, math.sin(t) * wide * 0.3 })
	end
	return out
end

-- One in the very middle, and these.
local function middleAnd(places: { Place }): { Place }
	return Lists.Add({ { 0, 0 } }, places)
end

local LAYS: { [string]: (long: number, wide: number) -> { { Place } } } = {
	-- A great one in the middle, small ones at its ends or corners.
	grand = function(long, wide)
		local ends: { Place } = { { -0.34 * long, 0 }, { 0.34 * long, 0 } }
		local corners = lines({ -0.32 * long, 0.32 * long }, { -0.3 * wide, 0.3 * wide })
		local out = { middleAnd(ends), middleAnd(corners) }
		if long < 20 then
			table.insert(out, 1, middleAnd({}))
		end
		if long >= 28 then
			table.insert(out, middleAnd(Lists.Add(table.clone(ends), corners)))
		end
		return out
	end,
	ring = function(long, wide)
		local out = {}
		for _, many in { 4, 6, 8 } do
			table.insert(out, oval(long, wide, many))
			table.insert(out, middleAnd(oval(long, wide, many)))
		end
		return out
	end,
	pairs = function(long, wide)
		local out = {}
		for _, many in counts(long, { 5, 6.5, 8, 10 }) do
			for _, side in { 0.18, 0.25, 0.32 } do
				table.insert(out, lines(spread(long, many), { -side * wide, side * wide }))
			end
		end
		return out
	end,
	rows = function(long, wide)
		local out = {}
		for _, many in counts(long, { 5.5, 7, 9 }) do
			for _, rows in counts(wide, { 5.5, 7, 9 }) do
				table.insert(out, lines(spread(long, many), spread(wide, rows)))
			end
		end
		return out
	end,
	line = function(long)
		local out = {}
		for _, many in counts(long, { 4, 5.5, 7 }) do
			table.insert(out, lines(spread(long, many), { 0 }))
		end
		return out
	end,
	sides = function(long, wide)
		local out = {}
		for _, many in counts(long, { 5, 6.5, 8 }) do
			table.insert(out, lines(spread(long, many), { 2.5 - wide / 2, wide / 2 - 2.5 }))
			table.insert(out, lines(spread(long, many), { 2.5 - wide / 2, 0, wide / 2 - 2.5 })) -- the aisle too
		end
		return out
	end,
	-- Every other one, high and low.
	scatter = function(long, wide)
		local out = {}
		for _, many in counts(long, { 4.5, 6, 7.5 }) do
			for _, rows in counts(wide, { 4, 5.5, 7 }) do
				local places: { Place } = {}
				for k, a in spread(long, many) do
					for n, b in spread(wide, rows) do
						if rows == 1 or many == 1 or (k + n) % 2 == 0 then
							local up = (k - 1 + 2 * (n - 1)) % 3
							table.insert(places, { a, b, if up == 0 then -2 elseif up == 1 then 2 else 0 })
						end
					end
				end
				table.insert(out, places)
			end
		end
		return out
	end,
}

-- ---------------------------------------------------------------- What a lamp lights
local RAYS = 150
local RAY_X, RAY_Z = table.create(RAYS), table.create(RAYS)
for r = 0, RAYS - 1 do
	RAY_X[r + 1], RAY_Z[r + 1] = math.cos(r * 4 / 300 * math.pi), math.sin(r * 4 / 300 * math.pi)
end

-- The eight ways round a lamp, and which side of a box each is on.
local ROUND: { { number } } = {}
for k = 0, 7 do
	local x, z = math.cos(k * math.pi / 4), math.sin(k * math.pi / 4)
	table.insert(ROUND, { x, z, math.sign(Lists.Round(x * 9)), math.sign(Lists.Round(z * 9)) })
end

-- Gives a function: the tiles whose middle a lamp lights, as their numbers in the grid.
-- It lights the floor and the tops of props; walls stop it, tall props and door tops cast shadows.
local function reacher(grid: Sight.Studs, T: number): (lamp: any) -> { number }
	local block, roof, W, wide, x0, z0 = grid.block, grid.roof, grid.W, grid.wide, grid.x0, grid.z0
	local stamp, now = table.create(wide * (grid.high[2] - grid.low[2]), 0), 0
	return function(lamp: any): { number }
		Pace.Rest()
		now += 1
		local tiles: { number } = {}
		local x: number, y: number, z: number, range: number = lamp.x - x0, lamp.y, lamp.z - z0, lamp.range
		local most = range * range
		local function light(px: number, pz: number, far: number)
			if far < most and (1 - far / most) ^ 2 >= LIT then
				local tile = pz // T * wide + px // T + 1
				if stamp[tile] ~= now then
					stamp[tile] = now
					table.insert(tiles, tile)
				end
			end
		end
		-- Only the studs in the middle of a tile count.
		local function middle(px: number, pz: number): boolean
			local a, b = px % 4, pz % 4
			return (a == 1 or a == 2) and (b == 1 or b == 2)
		end
		local hereX, hereZ = floor(x), floor(z)
		local here = readf32(block, (hereZ * W + hereX) * 4)
		if here < math.huge and middle(hereX, hereZ) then
			light(hereX, hereZ, (y - here) ^ 2)
		end
		local last = math.ceil(range) - 1
		for r = 1, RAYS do
			local dx: number, dz: number = RAY_X[r], RAY_Z[r]
			local under, over = -math.huge, math.huge
			for d = 1, last do
				local px, pz = floor(x + dx * d), floor(z + dz * d)
				local at = (pz * W + px) * 4
				local high = readf32(block, at)
				if high == math.huge then
					break
				end
				over = math.min(over, (readf32(roof, at) - y) / d)
				local slope = (high - y) / d
				if slope >= under then
					if slope < over and middle(px, pz) then
						light(px, pz, d * d + (y - high) ^ 2)
					end
					under = slope
				end
				if under >= over then
					break
				end
			end
		end
		return tiles
	end
end

-- ---------------------------------------------------------------- Every room's lamps
local function roomLights(L: any, standing: boolean): { any }
	local T = L.tile
	local sights = Signs.Sights(L)
	local lights: { any } = {}
	local grid = Sight.Studs(L, if standing then {} else L.examples)
	local block, W, wide, lowI, lowJ = grid.block, grid.W, grid.wide, grid.low[1], grid.low[2]
	local count = wide * (grid.high[2] - lowJ)
	local reach = reacher(grid, T)
	local function tileAt(i: number, j: number): number
		return (j - lowJ) * wide + i - lowI + 1
	end

	local ways: { [string]: { any } }, hides: { [string]: { any } }, stages: { [string]: any } = {}, {}, {}
	local roofs: { [string]: any } = {}
	for _, s in L.spaces do
		ways[s.name], hides[s.name] = {}, {}
	end
	for _, t in L.way do
		table.insert(ways[t.room], t)
	end
	for _, r in L.roofs do
		roofs[r.space.name] = r
	end
	if not standing then
		for _, p in L.examples do
			if PropKinds.Named[p.kind].role == "hide" then
				table.insert(hides[p.room], p)
			elseif p.kind == "stage" then
				stages[p.room] = stages[p.room] or p
			end
		end
	end

	-- Marks on the tiles, by their numbers: lit by any lamp so far; in the dark (for the space with this
	-- number); lit by the arrangement being tried (which has this number).
	local lit, dark, covered = table.create(count, false), table.create(count, 0), table.create(count, 0)
	local tried = 0
	if not standing then
		for _, lamp in L.lights or {} do
			for _, t in reach(lamp) do
				lit[t] = true
			end
		end
	end

	local function light(s: any, nth: number)
		local roof, corridor = roofs[s.name], s.kind == "Corridor"
		if not roof or (Fixtures.Stands[roof.kind] or false) ~= standing then
			return
		end
		local recipe: any = if standing
			then Fixtures.Standing
			elseif corridor then Fixtures.Corridor
			else Fixtures.Rooms[s.name] or Fixtures.Gallery
		-- Its floor: the whole tiles, and their heights by Lists.Key.
		local whole: { any }, high: { [number]: number } = {}, {}
		for _, t in L.floors[s.name] do
			if not t.shape and t.y then
				table.insert(whole, t)
				high[Lists.Key(t.i, t.j)] = t.y
			end
		end
		local function highAt(i: number, j: number): number?
			return high[Lists.Key(floor(i), floor(j))]
		end
		local x0, x1, z0, z1 = s.box[1], s.box[2], s.box[3], s.box[4]
		local midX, midZ = (x0 + x1) / 2, (z0 + z1) / 2
		local way, hiding = ways[s.name], hides[s.name]

		-- Would a lamp there be clear of the walls, and what hangs on them?
		local function roomy(kind: string, i: number, j: number, turned: boolean): boolean
			local fixture = Fixtures.Kinds[kind]
			for _, part in fixture.parts do
				local size, ring = part[1], part[5] or fixture.ring
				local w, d, rim = 0, 0, LAMP_ROOM
				if type(size) == "table" then
					w, d = if turned then size[2] else size[1], if turned then size[1] else size[2]
				else
					rim = LAMP_ROOM + (size + (if ring then ring[2] else 0))
				end
				for _, to in ROUND do
					if not highAt(i + (to[3] * w / 2 + rim * to[1]) / T, j + (to[4] * d / 2 + rim * to[2]) / T) then
						return false
					end
				end
			end
			return true
		end

		-- Where one could go, in tiles, and the floor's height there.
		local spots: { Spot } = {}
		if standing then
			-- By the walls, or out on the floor where those don't reach.
			for _, p in L.props do
				if p.room == s.name and (p.kind == "wall" or p.kind == "open" and p.i % 2 == 0 and p.j % 2 == 0) then
					table.insert(spots, {
						i = p.i + 0.5,
						j = p.j + 0.5,
						y = p.y,
						tile = Lists.Key(p.i, p.j),
						open = p.kind == "open",
					})
				end
			end
		elseif corridor then
			-- On the corner of a way tile with the most of the corridor round it: its middle.
			local seen: { [number]: boolean } = {}
			for _, t in way do
				local y = highAt(t.i, t.j)
				if not y then
					continue
				end
				local bestI, bestJ, most = t.i + 0.5, t.j + 0.5, -1 -- the tile's own middle, where no corner is clear of the walls
				for corner = 0, 3 do
					local i, j = t.i + corner % 2, t.j + corner // 2
					if not (highAt(i - 1, j - 1) and highAt(i - 1, j) and highAt(i, j - 1) and highAt(i, j)) then
						continue
					end
					local room = 0
					for u = -2, 1 do
						for v = -2, 1 do
							room += if highAt(i + u, j + v) then 1 else 0
						end
					end
					if room > most then
						most, bestI, bestJ = room, i, j
					end
				end
				local key = bestI * 8192 + bestJ
				if not seen[key] then
					seen[key] = true
					table.insert(spots, { i = bestI, j = bestJ, y = y })
				end
			end
		else
			for i = midX - (midX - x0) // 2 * 2, x1 - 0.25, 2 do
				for j = midZ - (midZ - z0) // 2 * 2, z1 - 0.25, 2 do
					local y = highAt(i - 1, j - 1)
					if y and highAt(i, j - 1) and highAt(i - 1, j) and highAt(i, j) then
						table.insert(spots, { i = i, j = j, y = y })
					end
				end
			end
		end
		if #spots == 0 and not standing then
			for _, t in whole do
				table.insert(spots, { i = t.i + 0.5, j = t.j + 0.5, y = t.y })
			end
		end
		if #spots == 0 then
			return
		end

		-- The tiles to light, and how many of them still are in the dark.
		local goal: { number }, darkLeft = {}, 0
		for _, t in if #way > 0 then way else whole do
			local tile = tileAt(t.i, t.j)
			if dark[tile] ~= nth then
				dark[tile] = nth
				table.insert(goal, tile)
			end
		end
		for _, tile in goal do
			if corridor and lit[tile] then
				dark[tile] = 0
			else
				darkLeft += 1
			end
		end
		local function lighten(tiles: { number })
			for _, tile in tiles do
				if dark[tile] == nth then
					dark[tile] = 0
					darkLeft -= 1
				end
			end
		end
		local lone = if corridor then math.max(if #goal > 1 then 1 else 0, floor(#goal * 0.08)) else #goal * 0.08

		local ceiling = s.top or s.height
		local signs = sights[s.name] or {}
		local function nearHide(lamp: any): boolean
			for _, c in hiding do
				local dx, dz = c.x - lamp.x, c.z - lamp.z
				if sqrt(dx * dx + dz * dz) < HIDE_NEAR then
					return true
				end
			end
			return false
		end
		local function lampOf(from: any, x: number, y: number, z: number): any
			return {
				room = s.name,
				kind = from.kind,
				color = recipe.color,
				brightness = from.brightness,
				range = from.range,
				hang = from.hang,
				x = x,
				y = y,
				z = z,
			}
		end

		-- One lamp at each of the spots: what it would light, and how good a place it is.
		local function tries(): { Try }
			if not standing and not corridor then
				local clear = Lists.Filter(spots, function(p)
					return roomy(recipe.kind, p.i, p.j, false)
				end)
				spots = if #clear > 0 then clear else spots
			end
			return Lists.Map(spots, function(p: Spot): Try
				local lamp = lampOf(recipe, p.i * T, math.min(p.y + (recipe.hang or HANG), ceiling - 1), p.j * T)
				lamp.tile = p.tile
				local shy = if nearHide(lamp) then 0.6 else 1 -- hiding places stay dark
				local up = if standing then 0 else Signs.Over(signs, lamp.kind, lamp.x, lamp.y, lamp.z)
				local raised = math.min(lamp.y + up, ceiling - 1)
				local hidesSign = if up > 0 and raised < lamp.y + up - 0.05 then 0.2 else 1 -- no room to go over: rather elsewhere
				if up > 0 then
					lamp.range += Lists.Round((raised - lamp.y) / 2)
					lamp.y = raised
				end
				local di, dj = p.i - midX, p.j - midZ
				local off = sqrt(di * di + dj * dj) / math.max(x1 - x0, z1 - z0)
				local suits = if standing then (if p.open then 0.5 else 1) else 1 - 0.3 * off
				return { spot = p, lamp = lamp, tiles = reach(lamp), worth = hidesSign * shy * suits }
			end)
		end

		-- Those that hang in a room, laid out to suit it: the way that lights the most of the ways, with the fewest.
		local function arranged(): { Try }
			local stage = stages[s.name]
			local along = if stage then stage.face[1] ~= 0 else x1 - x0 >= z1 - z0
			local long, across = if along then x1 - x0 else z1 - z0, if along then z1 - z0 else x1 - x0
			local function half(v: number): number
				return math.sign(v) * Lists.Round(math.abs(v) * 2) / 2
			end
			local bar = false
			for _, part in Fixtures.Kinds[recipe.kind].parts do
				bar = bar or type(part[1]) == "table"
			end
			local reachI, reachJ = if bar and along then 1 else 0.01, if bar and not along then 1 else 0.01

			-- A lamp at one place of an arrangement, if it can hang there.
			local function hung(place: Place, wider: number, found: { Try }): Try?
				local a, b, up = place[1], place[2], place[3] or 0
				local from = if a == 0 and b == 0 and recipe.main then recipe.main else recipe
				local i, j = midX + half(if along then a else b), midZ + half(if along then b else a)
				local y = highAt(i - reachI, j - reachJ)
				if
					not y
					or not highAt(i - reachI, j + reachJ)
					or not highAt(i + reachI, j - reachJ)
					or not highAt(i + reachI, j + reachJ)
					or not roomy(from.kind, i, j, not along)
				then
					return nil
				end
				for _, m in found do
					local di, dj = m.spot.i - i, m.spot.j - j
					if sqrt(di * di + dj * dj) < 2.5 then
						return nil
					end
				end
				local x, z = i * T, j * T
				if stage then -- the stage has its spotlight
					local dx, dz = x - stage.x, z - stage.z
					if sqrt(dx * dx + dz * dz) < 14 then
						return nil
					end
				end
				local over = 0 -- the tallest thing under it
				for u = -2, 2 do
					for v = -2, 2 do
						local top = readf32(block, (floor(z + v - grid.z0) * W + floor(x + u - grid.x0)) * 4)
						if top < math.huge then
							over = math.max(over, top - y)
						end
					end
				end
				local lamp = lampOf(from, x, math.min(y + math.max((from.hang or HANG) + up, over + 3), ceiling - 1), z)
				if lamp.y - y < over + 1.5 then
					return nil
				end
				lamp.range = Lists.Round(lamp.range * wider)
				lamp.turned = not along
				lamp.lay = recipe.lay
				return { spot = { i = i, j = j, y = y }, lamp = lamp, tiles = {}, worth = 0 }
			end

			local best: { Try }, top = {}, -math.huge
			for _, option in LAYS[recipe.lay](long, across) do
				for _, wider in { 1, 1.2 } do
					local found: { Try } = {}
					for _, place in option do
						local one = hung(place, wider, found)
						if one then
							table.insert(found, one)
						end
					end
					if #found == 0 then
						continue
					end
					-- All go up together, over the signs; one that can't get over is worth less.
					local up, blocking, near = 0, 0, 0
					for _, m in found do
						local l = m.lamp
						up = math.max(up, Signs.Over(signs, l.kind, l.x, l.y, l.z, l.turned))
					end
					if up > 0 then
						for _, m in found do
							local l = m.lamp
							l.y = math.min(l.y + up, ceiling - 1)
							if Signs.Over(signs, l.kind, l.x, l.y, l.z, l.turned) > 0.05 then
								blocking += 1
							end
						end
					end
					for _, m in found do
						near += if nearHide(m.lamp) then 1 else 0
					end
					local function score(share: number, bright: number): number
						return math.min(share, 0.92)
							+ 0.4 * #found / #option
							- 0.015 * #found
							- 0.03 * near
							- 0.35 * blocking
							- 0.6 * math.max(0, bright - 0.65) -- no more than it needs, so the dark gaps stay
					end
					if score(1, 0) <= top then -- not even if it lit it all
						continue
					end
					tried += 1
					for _, m in found do
						m.tiles = reach(m.lamp)
						for _, tile in m.tiles do
							covered[tile] = tried
						end
					end
					local onWay, onFloor = 0, 0
					for _, tile in goal do
						onWay += if covered[tile] == tried then 1 else 0
					end
					for _, t in whole do
						onFloor += if covered[tileAt(t.i, t.j)] == tried then 1 else 0
					end
					local worth = score(onWay / #goal, onFloor / #whole)
					if worth > top then
						top, best = worth, found
					end
				end
			end
			for _, m in best do
				lighten(m.tiles)
			end
			return best
		end

		local mine: { Try } = if corridor or standing then {} else arranged()
		local most = if corridor
			then math.ceil(#way / 6)
			elseif standing then math.ceil(#whole * T * T / 900)
			else #mine + 2
		local enough = if corridor or standing then lone else #goal * 0.2
		local must = not corridor or #goal >= 8
		-- The spots left to try, once any is needed.
		local left: { Try }? = nil
		while #mine < most and (darkLeft > enough or must and #mine == 0) do
			local all: { Try } = left or tries()
			left = all
			local best: Try?, top = nil, 0
			for _, t in all do
				local i, j = t.spot.i, t.spot.j
				local close, paired = false, false
				for _, m in mine do
					local mi, mj = m.spot.i, m.spot.j
					if math.max(math.abs(mi - i), math.abs(mj - j)) < 3 then
						close = true
						break
					end
					-- Opposite another?
					local overI, overJ = 2 * midX - mi == i, 2 * midZ - mj == j
					paired = paired or overI and (mj == j or overJ) or mi == i and overJ
				end
				if close then
					continue
				end
				local gain = 0
				for _, tile in t.tiles do
					if dark[tile] == nth then
						gain += 1
					end
				end
				if #mine > 0 and gain < 2 then
					continue
				end
				local score = (gain + 0.1) * t.worth * (if paired and not corridor then 1.25 else 1)
				if score > top then
					top, best = score, t
				end
			end
			if not best then
				break
			end
			table.insert(mine, best)
			lighten(best.tiles)
		end
		for _, m in mine do
			local lamp = m.lamp
			if not standing then
				lamp.roof = Surfaces.Under(roof, lamp.x, lamp.z) or ceiling
			end
			table.insert(lights, lamp)
			for _, tile in m.tiles do
				lit[tile] = true
			end
		end
	end

	for n, s in L.spaces do
		if s.kind ~= "Corridor" then
			light(s, n)
		end
	end
	for n, s in L.spaces do
		if s.kind == "Corridor" then
			light(s, n)
		end
	end
	return lights
end

local Lights = {}

function Lights.Standing(L: any): { any }
	return roomLights(L, true)
end

function Lights.Hanging(L: any): { any }
	return roomLights(L, false)
end

return Lights
