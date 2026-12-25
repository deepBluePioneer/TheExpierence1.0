--!strict
--[[
	Eggs: the eggs that fill the Hatchery's floor (Shared/EggModel shapes them,
	Shared/EggFeel opens them).

	The rule: an egg stands only on open floor: never on the tiles kept clear
	between the doors (PropGrid's ways), nor on the tiles along the walls, so every
	door and painting can be walked to. None within a tile of a prop, nor on a tile
	a standing lamp or a floor spotlight is on. Each has a tile to itself and stays
	inside it, by EggConfig.Keep, even fully open, leaning and shivering: so no egg
	can touch another, a wall or a prop. And none is laid where it would cut a
	doorway or a tile along the walls off from the others, walking over the room's
	floor tiles to their four sides. Fill of the tiles left get one, Most at most.

	Some hold a Hatchling (Shared/HatchlingMind.Pick): HatchlingConfig.Share of a
	room's eggs, Least at least, by each egg's own number, and only eggs over
	which one may stand, clear of the walls. Picking them draws no numbers, so
	the eggs are the same with or without them.

	  Eggs.Rooms                the rooms that get them
	  Eggs.Of(L) -> { Egg }     for a layout with .props (the prop grid), .examples, .lights and .spots
	      each { room, tile, x, y, z (the floor under its middle), size, turn, lean, leanTo
	      (radians), own (0 to 1: its own, for when it opens), reach, high (studs it takes up),
	      solid (studs from its middle to the side of the block that stops a walker),
	      holds (whether a Hatchling waits in it) }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggConfig = require(ReplicatedStorage.Source.Shared.EggConfig)
local EggModel = require(ReplicatedStorage.Source.Shared.EggModel)
local HatchlingConfig = require(ReplicatedStorage.Source.Shared.HatchlingConfig)
local HatchlingMind = require(ReplicatedStorage.Source.Shared.HatchlingMind)
local Lists = require(script.Parent.Lists)
local Rng = require(script.Parent.Rng)

local keyOf = Lists.Key
local TAU = 2 * math.pi
local SIDES = { keyOf(1, 0) - keyOf(0, 0), keyOf(0, 0) - keyOf(1, 0), 1, -1 } -- from a tile to the four beside it

local Eggs = {}

Eggs.Rooms = table.freeze({ Hatchery = true })

function Eggs.Of(L: any): { any }
	local T = L.tile
	local eggs = {}
	for _, s in L.spaces do
		if not Eggs.Rooms[s.name] then
			continue
		end
		local kept: { [number]: boolean } = {}
		-- Every tile a box round x, z touches.
		local function keepOff(x: number, z: number, half: number)
			for i = math.floor((x - half) / T), math.floor((x + half) / T) do
				for j = math.floor((z - half) / T), math.floor((z + half) / T) do
					kept[keyOf(i, j)] = true
				end
			end
		end
		for _, prop in L.examples do
			if prop.room == s.name then
				for _, tile in prop.tiles do
					local i, j = Lists.Of(tile)
					for di = -1, 1 do
						for dj = -1, 1 do
							kept[keyOf(i + di, j + dj)] = true
						end
					end
				end
			end
		end
		for _, light in L.lights do
			if light.room == s.name and not light.roof then
				keepOff(light.x, light.z, 1)
			end
		end
		for _, spot in L.spots do
			if spot.room == s.name and (spot.up or spot.flood) then
				keepOff(spot.x, spot.z, 0.75)
			end
		end
		local free = {}
		for _, spot in L.props do
			if spot.room == s.name and spot.kind == "open" and not kept[keyOf(spot.i, spot.j)] then
				table.insert(free, spot)
			end
		end

		-- Where one can walk: the room's floor tiles, cut ones too, but for those a prop stands on.
		local floor: { [number]: boolean } = {}
		for _, t in L.floors[s.name] or {} do
			if t.y then
				floor[keyOf(t.i, t.j)] = true
			end
		end
		for _, prop in L.examples do
			if prop.room == s.name then
				for _, tile in prop.tiles do
					floor[tile] = nil
				end
			end
		end
		-- Where one has to get to: the doorways, and every tile along the walls.
		local goals: { number } = {}
		for _, t in L.way do
			if t.room == s.name and t.door and floor[keyOf(t.i, t.j)] then
				table.insert(goals, keyOf(t.i, t.j))
			end
		end
		for _, spot in L.props do
			if spot.room == s.name and spot.kind == "wall" and floor[keyOf(spot.i, spot.j)] then
				table.insert(goals, keyOf(spot.i, spot.j))
			end
		end
		local laid: { [number]: boolean } = {}
		-- How many of them can be walked to from the first, round the eggs laid so far.
		local function reached(): number
			if #goals == 0 then
				return 0
			end
			local seen, queue, n = { [goals[1]] = true }, { goals[1] }, 1
			while n <= #queue do
				for _, side in SIDES do
					local to = queue[n] + side
					if floor[to] and not laid[to] and not seen[to] then
						seen[to] = true
						table.insert(queue, to)
					end
				end
				n += 1
			end
			local count = 0
			for _, goal in goals do
				count += if seen[goal] then 1 else 0
			end
			return count
		end
		local before = reached()

		local seed = (if L.seed == 0 then 1 else L.seed) % 4294967296
		local salt = s.name .. " eggs"
		for n = 1, #salt do
			seed = Rng.Times(bit32.bxor(seed, string.byte(salt, n)), 16777619)
		end
		local random = Rng.Small(seed)
		for n = #free, 2, -1 do
			local k = math.floor(random() * n) + 1
			free[n], free[k] = free[k], free[n]
		end
		local count, most = 0, math.min(EggConfig.Most, Lists.Round(EggConfig.Fill * #free))
		local mine = {}
		for _, spot in free do
			if count >= most then
				break
			end
			laid[keyOf(spot.i, spot.j)] = true
			if reached() < before then -- it would cut something off
				laid[keyOf(spot.i, spot.j)] = nil
				continue
			end
			count += 1
			local egg = {
				room = s.name,
				tile = keyOf(spot.i, spot.j),
				x = (spot.i + 0.5) * T,
				y = spot.y,
				z = (spot.j + 0.5) * T,
				size = EggConfig.SizeLeast + (EggConfig.SizeMost - EggConfig.SizeLeast) * math.sqrt(random()), -- more big ones than small
				turn = random() * TAU,
				lean = math.rad(EggConfig.Tilt) * random(),
				leanTo = random() * TAU,
				own = random(),
				reach = 0,
				high = 0,
				solid = 0,
				holds = false,
			}
			local spare = T / 2 - EggConfig.Keep
			egg.reach = EggModel.Reach(EggConfig, egg)
			while egg.reach > spare do -- too big for a tile, as the numbers are now: a smaller one
				egg.size *= 0.95
				egg.reach = EggModel.Reach(EggConfig, egg)
			end
			egg.high = EggModel.High(EggConfig, egg)
			egg.solid = egg.size * EggConfig.Solid
			-- Anywhere in its tile that keeps it inside.
			egg.x += (random() * 2 - 1) * (spare - egg.reach)
			egg.z += (random() * 2 - 1) * (spare - egg.reach)
			table.insert(eggs, egg)
			table.insert(mine, egg)
		end
		for _, egg in HatchlingMind.Pick(HatchlingConfig, HatchlingMind.Den(T, L.floors[s.name] or {}, mine)) do
			egg.holds = true
		end
	end
	return eggs
end

return Eggs
