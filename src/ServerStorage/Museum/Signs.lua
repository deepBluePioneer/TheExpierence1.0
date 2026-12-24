--!strict
--[[
	Signs: a board hung in the head of every doorway, saying on each side which room
	is beyond; past a corridor, the rooms it leads to. And what may hang near them.

	  Signs.Of(L) -> list, for a layout with .walls
	    x, z            its middle
	    y0, y1          its foot and top
	    high            the doorway's top
	    wide            its length
	    line            a line's height
	    u               { x, z }, along it
	    sides           two of { n = { x, z } (the way it faces), room (that it is read
	                    from), names (the lines on it) }
	  Signs.Name(name)  a space's name as people read it: "HallOfFossils" -> "Hall of Fossils"
	  Signs.Sights(L) -> { [room] = { sight } }, for a layout with .signs
	    each room's signs, as seen from in it, and from beyond their doorways
	  Signs.Over(sights, kind, x, y, z, turned) -> studs
	    how far something must go up from y to hang over the sight of all these signs,
	    a room's own from Signs.Sights; 0 where it is clear of them.
	    kind: of Fixtures.Kinds or Fixtures.Hung; turned: its width goes along z
]]

local Fixtures = require(script.Parent.Fixtures)
local Lists = require(script.Parent.Lists)
local SIGN = require(script.Parent.Sizes).Sign

export type Side = { n: { number }, room: string, names: { string } }
export type Sign = {
	x: number,
	z: number,
	y0: number,
	y1: number,
	high: number,
	wide: number,
	line: number,
	u: { number },
	sides: { Side },
}
export type Sight = { sign: Sign, n: { number }, eye: number, beyond: boolean }

local OVER = 0.6 -- studs between a sign's top and what hangs near it
local EYE = 5.5

local Signs = {}

function Signs.Name(name: string): string
	name = (string.gsub(name, "([a-z])([A-Z])", "%1 %2"))
	name = (string.gsub(name, " Of ", " of "))
	return (string.gsub(name, "Arms Armour", "Arms & Armour"))
end

function Signs.Of(L: any): { Sign }
	local T = L.tile
	local corridor: { [string]: boolean }, doors: { [string]: { string } } = {}, {}
	for _, s in L.spaces do
		corridor[s.name] = s.kind == "Corridor"
		doors[s.name] = {}
	end
	for _, o in L.openings do
		table.insert(doors[o.a], o.b)
		table.insert(doors[o.b], o.a)
	end
	-- The nearest rooms through a door, without coming back.
	local function beyond(from: string, to: string): { string }
		local seen, found, here = { [from] = true, [to] = true }, {}, { to }
		while #here > 0 and #found < SIGN.most do
			local after = {}
			for _, name in here do
				if not corridor[name] then
					if #found < SIGN.most then
						table.insert(found, Signs.Name(name))
					end
					continue
				end
				for _, past in doors[name] do
					if not seen[past] then
						seen[past] = true
						table.insert(after, past)
					end
				end
			end
			here = after
		end
		return found
	end

	local out: { Sign } = {}
	for _, o in L.openings do
		local x, line, s0, s1 = o.axis == "x", o.line, o.s0, o.s1
		local e = L.walls.edgeAt[o.axis][if x then Lists.Key(s0, line) else Lists.Key(line, s0)]
		if not (e and e.door and e.p and e.q) then
			continue
		end
		local sides: { Side } = {
			{ n = if x then { 0, -1 } else { -1, 0 }, room = e.p, names = beyond(e.p, e.q) },
			{ n = if x then { 0, 1 } else { 1, 0 }, room = e.q, names = beyond(e.q, e.p) },
		}
		local rows, longest = 0, 0
		for _, side in sides do
			rows = math.max(rows, #side.names)
			for _, name in side.names do
				longest = math.max(longest, #name)
			end
		end
		if rows == 0 then
			continue
		end
		local want = math.min(8 * SIGN.line, longest * 0.62 + 1.6)
		local size = math.min(1, ((s1 - s0) * T - 2.5) / want)
		local mid, across = (s0 + s1) / 2 * T, line * T
		local y1, row = e.door.height - SIGN.drop, SIGN.line * size
		table.insert(out, {
			x = if x then mid else across,
			z = if x then across else mid,
			y0 = y1 - rows * row,
			y1 = y1,
			high = e.door.height,
			wide = want * size,
			line = row,
			u = if x then { 1, 0 } else { 0, 1 },
			sides = sides,
		})
	end
	return out
end

function Signs.Sights(L: any): { [string]: { Sight } }
	local floors, sights: { [string]: { Sight } } = {}, {}
	for _, s in L.spaces do
		floors[s.name] = s.floor
		sights[s.name] = {}
	end
	for _, sign: Sign in L.signs do
		for _, side in sign.sides do
			local i, j = (sign.x + side.n[1] * 2) // L.tile, (sign.z + side.n[2] * 2) // L.tile
			local eye = (L.walls.floorAt(side.room, i, j) or floors[side.room] or 0) + EYE
			for _, to in sign.sides do
				table.insert(sights[to.room], { sign = sign, n = side.n, eye = eye, beyond = to.room ~= side.room })
			end
		end
	end
	return sights
end

function Signs.Over(sights: { Sight }, kind: string, x: number, y: number, z: number, turned: boolean?): number
	local lamp = Fixtures.Kinds[kind]
	local measures = lamp or Fixtures.Hung[kind]
	local low, high, up = y + measures.low, y + measures.high, 0
	for _, sight in sights do
		if sight.beyond and not lamp then
			continue
		end
		local s, n, eye = sight.sign, sight.n, sight.eye
		local dx, dz = x - s.x, z - s.z
		local out, over = dx * n[1] + dz * n[2], math.abs(dx * s.u[1] + dz * s.u[2])
		local reach = measures.reach[if turned == (s.u[2] ~= 0) then 2 else 1]
		if sight.beyond then
			-- Just inside a doorway: up behind the wall over it, for whoever is a dozen studs from it in the next room.
			if out < 0 and out > -10 and over < s.wide / 2 + reach then
				up = math.max(up, s.y1 + (s.y1 - eye) * -out / 12 - low)
			end
			continue
		end
		if out < -reach or out > SIGN.seen or over > s.wide / 2 + reach + 0.3 then
			continue
		end
		-- The lowest it is seen past, from the farthest a sign is read; beyond the board's own depth, a person's eye is under it.
		out = math.max(0, out)
		local clear = s.y1 + (eye - s.y1) * (out / SIGN.seen) + OVER
		if high > s.y0 + (eye - s.y0) * math.min(1, out / 8) and low < clear then
			up = math.max(up, clear - low)
		end
	end
	return up
end

return Signs
