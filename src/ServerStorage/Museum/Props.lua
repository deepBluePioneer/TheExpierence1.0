--!strict
--!native
--[[
	Props: what stands in each room and where.

	  Props.Of(L) -> { props, bare, full }   from a layout with .walls, .floors,
	    .props and .way (PropGrid) and .lights (the standing lamps)
	    props  { room, kind (PropKinds), x, y, z, turned, face, tiles }
	             x, z    its middle, studs; y: the floor it stands on
	             turned  its width runs along Z, not X
	             face    { x, z }, the way its front looks
	             tiles   the tiles it stands on (Lists.Key)
	    bare, full  Sight.Of without and with them

	Two tiles stay free round every one, so you can always get past; those
	against a wall stand flush with it. Placed by what can be seen from the ways:
	  centrepieces where the most doorways see them,
	  cabinets to hide in near a way, with tall cover between them and the doorways,
	  more tall cover on the most exposed floor, across the view; nothing on the least.
]]

local Furnish = require(script.Parent.Furnish)
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local Lists = require(script.Parent.Lists)
local Pace = require(script.Parent.Pace)
local PropKinds = require(script.Parent.PropKinds)
local Rng = require(script.Parent.Rng)
local Sight = require(script.Parent.Sight)
local Sizes = require(script.Parent.Sizes)
local Surfaces = require(script.Parent.Surfaces)

local keyOf, round, crosses = Lists.Key, Lists.Round, Surfaces.Crosses
local NAMED = PropKinds.Named

local GAP = 2 -- tiles free round every prop
local WALL_ROOM = 1.15 -- studs from a wall's middle to the back of a prop, as in PropKinds
local FEW_TILES = 16 -- a room less than this across has no room for more than GAP along its walls
local HIDE_REACH = 10 -- tiles: a place to hide is this near a way
local COVER_REACH = 8 -- tiles: what covers it is nearer than this
local HIDE_TRIED = 24 -- places to hide looked at in a room, about
local BESIDE = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 } }
local FRONTS = { { 0, 1 }, { 0, -1 }, { 1, 0 }, { -1, 0 } } -- the first two not turned, the others turned

type Point = { number }
export type Prop = {
	room: string,
	kind: string,
	x: number,
	y: number,
	z: number,
	turned: boolean,
	face: Point,
	tiles: { number },
}
type Room = {
	s: any,
	spots: { any }, -- where props can stand (PropGrid), in order
	spotAt: { [number]: any }, -- the same by tile
	kinds: { [number]: string }, -- and only their kinds
	taken: { [number]: boolean }, -- tiles something stands on
	way: { any },
	doors: { any }, -- the tiles of way just inside a doorway
	wayOff: { [any]: number }, -- how far each spot is from a way, tiles, once asked for
	margin: number, -- tiles free between a prop on open floor and the walls
	random: () -> number,
	gets: Furnish.Furnishing,
}
type Piece = { i: number, j: number, w: number, d: number, turned: boolean, box: { number } }

local Props = {}

-- The tiles it covers along X and along Z.
local function sizeOf(kind: string, turned: boolean): (number, number)
	local tiles = NAMED[kind].tiles
	if turned then
		return tiles[2], tiles[1]
	end
	return tiles[1], tiles[2]
end

-- Can it stand on the tiles from i, j on: are they all of this kind ("any": all but
-- those to keep clear), and is no prop within GAP? On open floor, no wall within the
-- room's margin either.
local function fits(room: Room, kind: string, i: number, j: number, turned: boolean, where: string): boolean
	local w, d = sizeOf(kind, turned)
	local kinds, taken = room.kinds, room.taken
	for x = i, i + w - 1 do
		local row = keyOf(x, 0)
		for z = j, j + d - 1 do
			local spot = kinds[row + z]
			if not spot or spot == "clear" or where ~= "any" and spot ~= where then
				return false
			end
		end
	end
	for x = i - GAP, i + w + GAP - 1 do
		local row = keyOf(x, 0)
		for z = j - GAP, j + d + GAP - 1 do
			if taken[row + z] then
				return false
			end
		end
	end
	if where == "open" then
		local margin = room.margin
		for x = i - margin, i + w + margin - 1 do
			local row = keyOf(x, 0)
			for z = j - margin, j + d + margin - 1 do
				if not kinds[row + z] then
					return false
				end
			end
		end
	end
	return true
end

-- Is there GAP between two pieces not placed yet?
local function apart(a: Piece, i: number, j: number, w: number, d: number): boolean
	return a.i + a.w + GAP <= i or i + w + GAP <= a.i or a.j + a.d + GAP <= j or j + d + GAP <= a.j
end

local hypot = Lists.Hypot

-- How far tile i, j is from the nearest of these, tiles.
local function offFrom(i: number, j: number, tiles: { any }): number
	local least = math.huge
	for _, t in tiles do
		least = math.min(least, hypot(t.i - i, t.j - j))
	end
	return least
end

local function wayOff(room: Room, spot: any): number
	local off = room.wayOff[spot]
	if not off then
		off = offFrom(spot.i, spot.j, room.way)
		room.wayOff[spot] = off
	end
	return off
end

local function bits(n: number): number
	local count = 0
	while n > 0 do
		count += n % 2
		n = n // 2
	end
	return count
end

function Props.Of(L: any): { props: { Prop }, bare: Sight.View, full: Sight.View }
	local T = L.tile
	local edgeAt = L.walls.edgeAt
	local props: { Prop } = {}

	local rooms: { Room }, named: { [string]: Room } = {}, {}
	for _, s in L.spaces do
		local x0, x1, z0, z1 = s.box[1], s.box[2], s.box[3], s.box[4]
		local seed = (if L.seed == 0 then 1 else L.seed) % 4294967296
		for n = 1, #s.name do
			seed = Rng.Times(bit32.bxor(seed, string.byte(s.name, n)), 16777619)
		end
		local room: Room = {
			s = s,
			spots = {},
			spotAt = {},
			kinds = {},
			taken = {},
			way = {},
			doors = {},
			wayOff = {},
			margin = if math.min(x1 - x0, z1 - z0) < FEW_TILES then GAP else GAP + 1, -- leaves room for things along the walls, too
			random = Rng.Small(seed),
			gets = if s.kind == "Corridor" then Furnish.Corridor else Furnish.Rooms[s.name] or Furnish.Any,
		}
		table.insert(rooms, room)
		named[s.name] = room
	end
	for _, spot in L.props do
		local room, tile = named[spot.room], keyOf(spot.i, spot.j)
		table.insert(room.spots, spot)
		room.spotAt[tile], room.kinds[tile] = spot, spot.kind
	end
	for _, t in L.way do
		local room = named[t.room]
		table.insert(room.way, t)
		if t.door then
			table.insert(room.doors, t)
		end
	end
	for _, light in L.lights or {} do
		if light.tile then -- standing lamps
			named[light.room].taken[light.tile] = true
		end
	end
	-- Every doorway's edges, by space, in the order they come.
	local doorways: { [string]: { { any } } } = {}
	local doorwayAt: { [string]: { [number]: { any } } } = {}
	for _, s in L.spaces do
		doorways[s.name], doorwayAt[s.name] = {}, {}
	end
	for _, e in L.walls.edges do
		if not e.door then
			continue
		end
		for side = 1, 2 do
			local name = if side == 1 then e.p else e.q
			if not name then
				continue
			end
			local list = doorwayAt[name][e.door.index]
			if not list then
				list = {}
				doorwayAt[name][e.door.index] = list
				table.insert(doorways[name], list)
			end
			table.insert(list, e)
		end
	end

	-- Stands it on the tiles from i, j on, if it fits. dx, dz: studs off their middle.
	-- face: the way its front looks; else out of the side nearest a way.
	local function place(
		room: Room,
		kind: string,
		i: number,
		j: number,
		turned: boolean,
		where: string,
		dx: number,
		dz: number,
		face: Point?
	): boolean
		if not fits(room, kind, i, j, turned, where) then
			return false
		end
		local w, d = sizeOf(kind, turned)
		local tiles = {}
		for x = i, i + w - 1 do
			for z = j, j + d - 1 do
				local tile = keyOf(x, z)
				table.insert(tiles, tile)
				room.taken[tile] = true
			end
		end
		local midX, midZ = i + w / 2, j + d / 2
		if not face then
			local x, z = if turned then 1 else 0, if turned then 0 else 1
			local ahead, behind = math.huge, math.huge
			for _, t in room.way do
				local ox, oz = t.i + 0.5 - midX, t.j + 0.5 - midZ
				ahead = math.min(ahead, hypot(ox - x * w / 2, oz - z * d / 2))
				behind = math.min(behind, hypot(ox + x * w / 2, oz + z * d / 2))
			end
			face = if ahead <= behind then { x, z } else { -x, -z }
		end
		table.insert(props, {
			room = room.s.name,
			kind = kind,
			x = midX * T + dx,
			y = room.spotAt[keyOf(i, j)].y,
			z = midZ * T + dz,
			turned = turned,
			face = face :: Point,
			tiles = tiles,
		})
		return true
	end

	-- The wall on this edge; nil where there is none or a door.
	local function walled(axis: string, i: number, j: number): any
		local e = edgeAt[axis][keyOf(i, j)]
		return if e and not e.door then e else nil
	end
	-- Is there wall for it all along, from this edge on? Nothing tall before a window.
	local function backed(kind: string, axis: string, i: number, j: number): boolean
		local tall = NAMED[kind].parts[1][4] > Sizes.Window.sill
		for n = 0, NAMED[kind].tiles[1] - 1 do
			local e = if axis == "x" then walled("x", i + n, j) else walled("z", i, j + n)
			if not e or e.hole and tall then
				return false
			end
		end
		return true
	end
	-- The same as place, against the wall beside tile i, j.
	local function stand(room: Room, kind: string, i: number, j: number): boolean
		local back = T / 2 - WALL_ROOM - NAMED[kind].parts[1][2] / 2
		if backed(kind, "x", i, j) then
			return place(room, kind, i, j, false, "wall", 0, -back, { 0, 1 })
		elseif backed(kind, "x", i, j + 1) then
			return place(room, kind, i, j, false, "wall", 0, back, { 0, -1 })
		elseif backed(kind, "z", i, j) then
			return place(room, kind, i, j, true, "wall", -back, 0, { 1, 0 })
		elseif backed(kind, "z", i + 1, j) then
			return place(room, kind, i, j, true, "wall", back, 0, { -1, 0 })
		end
		return false
	end

	-- How many tiles of bare wall lie between tile i, j and the nearer end of its wall: a corner,
	-- door or window. Tall things go near the ends, which leaves the middle to paintings.
	local function toEnd(i: number, j: number): number
		local least = 9
		for side = 1, 4 do
			local axis = if side <= 2 then "x" else "z"
			local ei, ej = if side == 4 then i + 1 else i, if side == 2 then j + 1 else j
			local function bareAt(n: number): boolean
				local e = if axis == "x" then walled("x", ei + n, ej) else walled("z", ei, ej + n)
				return e ~= nil and not e.hole
			end
			if not bareAt(0) then
				continue
			end
			for way = -1, 1, 2 do
				local n = 1
				while n < least do
					if not bareAt(n * way) then
						least = n - 1
					end
					n += 1
				end
			end
		end
		return least
	end

	local bare = Sight.Of(L, {})
	Pace.Rest()

	-- Cabinets, each where the fewest doorways can see you step in, once up to three
	-- pieces of tall cover stand in the way of the ones that do.
	local function hide(room: Room, cover: string, inside: string)
		local kinds = room.kinds
		local wall, open = {}, {}
		for _, t in room.spots do
			if t.kind == "wall" then
				table.insert(wall, t)
			elseif t.kind == "open" then
				table.insert(open, t)
			end
		end
		local left = math.clamp(round(#wall / 40), 1, 3)
		local ranked = {}
		for _, t in wall do
			if wayOff(room, t) > HIDE_REACH then
				continue
			end
			-- You step in from the tile in front of it, away from the wall.
			for _, to in BESIDE do
				local x, z = t.i + to[1], t.j + to[2]
				local behind = if to[1] ~= 0
					then walled("z", if to[1] > 0 then t.i else t.i + 1, t.j)
					else walled("x", t.i, if to[2] > 0 then t.j else t.j + 1)
				if behind and kinds[keyOf(x, z)] then
					table.insert(ranked, { t = t, x = x, z = z, seen = bare.seen(x, z) })
					break
				end
			end
		end
		Lists.SortBy(ranked, function(a)
			return a.seen
		end)

		-- Where that part of the cover that hides you is, in tiles, and where its doorways and you are.
		local parts, tiles = NAMED[cover].parts[1], NAMED[cover].tiles
		local box: { number } = { 0, 0, 0, 0 }
		local function boxOf(i: number, j: number, turned: boolean)
			local x = i + (if turned then tiles[2] else tiles[1]) / 2
			local z = j + (if turned then tiles[1] else tiles[2]) / 2
			local w = (if turned then parts[2] else parts[1]) / 2 / T
			local d = (if turned then parts[1] else parts[2]) / 2 / T
			box[1], box[2], box[3], box[4] = x - w, x + w, z - d, z + d
		end
		local corners: { Point } = { { 0, 0 }, { 0, 0 }, { 0, 0 }, { 0, 0 } }
		local function blocks(eye: Point, by: { number }): boolean
			return crosses(eye, corners[1], by)
				and crosses(eye, corners[2], by)
				and crosses(eye, corners[3], by)
				and crosses(eye, corners[4], by)
		end
		local eyes: { Point } = Lists.Map(room.doors, function(t: any): Point
			return { t.i + 0.5, t.j + 0.5 }
		end)

		local plans = {}
		for n = 1, #ranked, math.max(1, math.ceil(#ranked / HIDE_TRIED)) do
			Pace.Rest()
			local r = ranked[n]
			local t, fx, fz = r.t, r.x, r.z
			for k, corner in corners do
				corner[1], corner[2] = fx + (k - 1) % 2, fz + (k - 1) // 2
			end
			local seenBy = bare.doors(fx, fz)
			local watching = Lists.Filter(eyes, function(_, door)
				return seenBy // 2 ^ (door - 1) % 2 == 1
			end)
			local cabinet: Piece = { i = t.i, j = t.j, w = 1, d = 1, turned = false, box = {} }
			local covers: { Piece } = {}
			local near = {}
			if #watching > 0 then
				near = Lists.Filter(open, function(o)
					local di, dj = o.i - fx, o.j - fz
					return di * di + dj * dj < COVER_REACH * COVER_REACH
				end)
			end
			while #watching > 0 and #covers < 3 do
				local best: Piece?, most = nil, 0
				for _, o in near do
					for way = 1, 2 do
						local turned = way == 2
						local i, j = o.i, o.j
						boxOf(i, j, turned)
						local count = 0
						for _, eye in watching do
							if blocks(eye, box) then
								count += 1
							end
						end
						if count <= most or not fits(room, cover, i, j, turned, "open") then
							continue
						end
						local w, d = sizeOf(cover, turned)
						local free = apart(cabinet, i, j, w, d)
						for _, other in covers do
							free = free and apart(other, i, j, w, d)
						end
						if free then
							best = { i = i, j = j, w = w, d = d, turned = turned, box = table.clone(box) }
							most = count
						end
					end
					if most == #watching then
						break -- none can do better
					end
				end
				if not best then
					break
				end
				table.insert(covers, best)
				local by = best.box
				watching = Lists.Filter(watching, function(eye)
					return not blocks(eye, by)
				end)
			end
			table.insert(plans, {
				t = t,
				covers = covers,
				watching = #watching,
				toEnd = math.min(3, toEnd(t.i, t.j)),
				seen = r.seen,
			})
		end
		Lists.Sort(plans, function(a, b)
			if a.watching ~= b.watching then
				return a.watching < b.watching
			elseif a.toEnd ~= b.toEnd then
				return a.toEnd < b.toEnd
			elseif #a.covers ~= #b.covers then
				return #a.covers < #b.covers
			end
			return a.seen < b.seen
		end)
		for _, plan in plans do
			if left == 0 then
				break
			end
			local t = plan.t
			local fine = not room.taken[keyOf(t.i, t.j)]
			for _, c in plan.covers do
				fine = fine and fits(room, cover, c.i, c.j, c.turned, "open")
			end
			if not fine or not stand(room, inside, t.i, t.j) then
				continue
			end
			for _, c in plan.covers do
				place(room, cover, c.i, c.j, c.turned, "open", 0, 0)
			end
			left -= 1
		end
	end

	-- The one thing a room is about, in its middle, with something on two sides of it -> the middle of it, if it fits.
	local function placeCentre(room: Room, centre: string): Point?
		local box, around = room.s.box, room.gets.around
		local x0, x1, z0, z1 = box[1], box[2], box[3], box[4]
		local midX, midZ, size = (x0 + x1) / 2, (z0 + z1) / 2, math.max(x1 - x0, z1 - z0)
		local turned = z1 - z0 > x1 - x0
		local across, deep = sizeOf(centre, turned)
		local near = {}
		for _, t in room.spots do
			if t.kind ~= "open" then
				continue
			end
			local dx, dz = t.i + across / 2 - midX, t.j + deep / 2 - midZ
			local far = hypot(dx, dz) / size
			if far < 0.35 then
				local doors = bits(bare.doors(t.i + across // 2, t.j + deep // 2))
				table.insert(near, { t = t, score = doors - far * 3 })
			end
		end
		Lists.SortBy(near, function(a)
			return -a.score
		end)
		for _, option in near do
			local at = option.t
			if not place(room, centre, at.i, at.j, turned, "open", 0, 0) then
				continue
			end
			local focus = { at.i + across / 2, at.j + deep / 2 }
			if around then
				local bw, bd = sizeOf(around, turned)
				for side = -1, 1, 2 do -- along its long sides, as near as things may stand
					if turned then
						local i = if side < 0 then at.i - GAP - bw else at.i + across + GAP
						place(room, around, i, round(focus[2] - bd / 2), true, "open", 0, 0, { -side, 0 })
					else
						local j = if side < 0 then at.j - GAP - bd else at.j + deep + GAP
						place(room, around, round(focus[1] - bw / 2), j, false, "open", 0, 0, { 0, -side })
					end
				end
			end
			return focus
		end
		return nil
	end

	-- The same against the wall it fits best: near its middle, away from the doors
	--   -> its middle and the way the audience looks, if it fits.
	local function placeFront(room: Room, front: string): (Point?, Point?)
		local box = room.s.box
		local midX, midZ = (box[1] + box[2]) / 2, (box[3] + box[4]) / 2
		local options = {}
		for _, t in room.spots do
			local i, j = t.i, t.j
			for n, face in FRONTS do
				local turned = n > 2
				local w, d = sizeOf(front, turned)
				local behind = true
				for k = 0, (if turned then d else w) - 1 do
					local e = if turned
						then walled("z", if face[1] > 0 then i else i + w, j + k)
						else walled("x", i + k, if face[2] > 0 then j else j + d)
					if not e then
						behind = false
						break
					end
				end
				if not behind then
					continue
				end
				local x, z = i + w / 2, j + d / 2
				local off = if turned then math.abs(z - midZ) else math.abs(x - midX)
				local score = math.min(12, offFrom(x, z, room.doors)) - off
				table.insert(options, { i = i, j = j, turned = turned, face = face, mid = { x, z }, score = score })
			end
		end
		Lists.SortBy(options, function(a)
			return -a.score
		end)
		local out = WALL_ROOM - (NAMED[front].tiles[2] * T - NAMED[front].parts[1][2]) / 2 -- off the wall
		for _, o in options do
			local face = o.face
			if place(room, front, o.i, o.j, o.turned, "any", face[1] * out, face[2] * out, face) then
				return o.mid, { -face[1], -face[2] }
			end
		end
		return nil, nil
	end

	-- A pair beside each of two doorways, as near to it as the way in leaves free.
	local function placeFlanks(room: Room, flank: string)
		local name = room.s.name
		local pairsLeft = 2
		for _, wall in doorways[name] do
			if pairsLeft == 0 then
				break
			end
			local first = wall[1]
			local alongX = first.axis == "x"
			local low, high = math.huge, -math.huge
			for _, e in wall do
				local at = if alongX then e.i else e.j
				low, high = math.min(low, at), math.max(high, at + 1)
			end
			local row = (if alongX then first.j else first.i) - (if first.p == name then 1 else 0)
			local function fine(at: number): boolean
				local i, j = if alongX then at else row, if alongX then row else at
				if not fits(room, flank, i, j, not alongX, "wall") then
					return false
				end
				local e = if alongX then walled("x", i, first.j) else walled("z", first.i, j)
				return e ~= nil and not e.hole
			end
			for n = 0, 2 do
				local before, after = low - 1 - n, high + n
				if fine(before) and fine(after) then
					for _, at in { before, after } do
						stand(room, flank, if alongX then at else row, if alongX then row else at)
					end
					pairsLeft -= 1
					break
				end
			end
		end
	end

	-- What it isn't that room without: along a wall if that is where it goes, else on
	-- the floor; the least like the way in first.
	local function placeMust(room: Room, kind: string)
		local against = table.find(room.gets.wall, kind) ~= nil or kind == "row of stalls"
		local order = {}
		for _, t in room.spots do
			if (t.kind == "wall") == against then
				table.insert(order, { t = t, off = math.min(9, wayOff(room, t)) + room.random() * 3 })
			end
		end
		Lists.SortBy(order, function(a)
			return -a.off
		end)
		for _, option in order do
			local i, j = option.t.i, option.t.j
			if against then
				if stand(room, kind, i, j) then
					return
				end
			elseif place(room, kind, i, j, false, "open", 0, 0) or place(room, kind, i, j, true, "open", 0, 0) then
				return
			end
		end
		if not against then -- no floor to spare
			for _, t in room.spots do
				if t.kind == "wall" and stand(room, kind, t.i, t.j) then
					return
				end
			end
		end
	end

	-- The open floor: cover and the rest on sites in lines, lined up on the room's middle; the most exposed first.
	-- focus: the middle of what the rest faces. ahead: the way the audience looks.
	local function placeFloor(room: Room, cover: string, focus: Point?, ahead: Point?)
		local gets, box = room.gets, room.s.box
		local x0, x1, z0, z1 = box[1], box[2], box[3], box[4]
		local midX, midZ = (x0 + x1) / 2, (z0 + z1) / 2
		local floor: { string }, most = gets.floor or {}, gets.most or 0.5
		local inRows, mirror = gets.lay == "rows", gets.lay == "mirror"
		local long, deep = NAMED[cover].tiles[1], NAMED[cover].tiles[2]
		for _, kind in floor do
			long, deep = math.max(long, NAMED[kind].tiles[1]), math.max(deep, NAMED[kind].tiles[2])
		end
		-- Rows run the way that blocks the most view, or across the view of the stage.
		local turnedRows
		if ahead then
			turnedRows = ahead[1] ~= 0
		else
			local sum = 0
			for _, t in room.spots do
				if t.kind == "open" then
					sum += if bare.side(t.i, t.j) > 0 then 1 else -1
				end
			end
			turnedRows = sum > 0
		end
		local w, d = math.max(long, deep), math.max(long, deep)
		if inRows then
			w, d = if turnedRows then deep else long, if turnedRows then long else deep
		end
		local function first(from: number, mid: number, step: number): number
			return round(mid - step / 2) - math.ceil((mid - from) / step) * step
		end
		local lineX, lineZ = midX, midZ
		if ahead and focus then -- an audience lines up on the stage
			lineX, lineZ = focus[1], focus[2]
		end
		local sites = {}
		for j = first(z0, lineZ, d + GAP), z1 - 1, d + GAP do
			for i = first(x0, lineX, w + GAP), x1 - 1, w + GAP do
				if room.kinds[keyOf(i, j)] == "open" then
					table.insert(sites, { i = i, j = j, seen = bare.seen(i, j) })
				end
			end
		end
		Lists.SortBy(sites, function(a)
			return -a.seen
		end)

		local function lookAt(
			x: number,
			z: number,
			turned: boolean
		): Point? -- towards the stage or the centre, for seats
			if ahead then
				return ahead
			elseif not gets.facing or not focus then
				return nil
			elseif turned then
				return { if focus[1] < x then -1 else 1, 0 }
			end
			return { 0, if focus[2] < z then -1 else 1 }
		end
		-- Cover for its share of what stands there, counting what hides the cabinets; exhibits and furniture for the rest.
		local tall = 0
		for _, p in props do
			if p.room == room.s.name and p.kind == cover then
				tall += 1
			end
		end
		local all = tall
		local function put(kind: string, i: number, j: number, turned: boolean): boolean
			local before = #props
			local kw, kd = sizeOf(kind, turned)
			for n = 0, if mirror then 3 else 0 do
				local x = if n % 2 == 1 then 2 * midX - i - kw else i
				local z = if n >= 2 then 2 * midZ - j - kd else j
				place(room, kind, x, z, turned, "open", 0, 0, lookAt(x + kw / 2, z + kd / 2, turned))
			end
			local count = #props - before
			all += count
			if kind == cover then
				tall += count
			end
			return count > 0
		end
		for n = 1, math.ceil(#sites * 0.85) do
			local i, j = sites[n].i, sites[n].j
			local other = if #floor > 0 then floor[math.floor(room.random() * #floor) + 1] else cover
			local coverFirst = tall < most * (all + 1)
			for k = 1, if most > 0 then 2 else 1 do
				local kind = if most > 0 and (k == 1) == coverFirst then cover else other
				local turned
				if inRows then
					turned = turnedRows
				elseif gets.facing and focus then
					turned = math.abs(focus[1] - i) > math.abs(focus[2] - j)
				else
					turned = kind == cover and bare.side(i, j) > 0
				end
				if put(kind, i, j, turned) or not inRows and put(kind, i, j, not turned) then
					break
				end
			end
		end
	end

	for _, room in rooms do
		Pace.Rest()
		local gets = room.gets
		local focus: Point?, ahead: Point? = nil, nil
		if gets.centre then
			focus = placeCentre(room, gets.centre)
		end
		if gets.front then
			local mid, way = placeFront(room, gets.front)
			focus, ahead = mid or focus, way
		end
		if gets.flank then
			placeFlanks(room, gets.flank)
		end
		for _, kind in gets.must or {} do
			placeMust(room, kind)
		end
		if gets.cover then
			if gets.hide then
				hide(room, gets.cover, gets.hide)
			end
			placeFloor(room, gets.cover, focus, ahead)
		end
	end

	-- And here and there along the walls; tall things mostly near the ends of a wall.
	for _, room in rooms do
		Pace.Rest()
		local wall = room.gets.wall
		if #wall == 0 then
			continue
		end
		for _, t in room.spots do
			if t.kind ~= "wall" then
				continue
			end
			local kind = wall[math.floor(room.random() * #wall) + 1]
			local chance = 0.4
			if NAMED[kind].parts[1][4] > GridConfig.PaintingBottom then
				chance = if toEnd(t.i, t.j) < 3 then 0.5 else 0.1
			end
			if room.random() < chance then
				stand(room, kind, t.i, t.j)
			end
		end
	end
	return { props = props, bare = bare, full = Sight.Of(L, props) }
end

return Props
