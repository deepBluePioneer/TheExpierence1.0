--!strict
--!native
--[[
	MapPicture (client): a museum's floor plan (Shared/MapPlan) as pixels, for
	the minimap (MapController).

	  MapPicture.Size(plan, most) -> pixels a tile, wide, high
	      as many pixels a tile as `most` and Roblox's largest picture (1024) allow
	  MapPicture.Draw(plan, pixels, colors) -> buffer
	      four bytes a pixel (red, green, blue, alpha), rows from the top: what
	      EditableImage:WritePixelsBuffer takes. Outside the museum it is clear.
	      colors: Room, Corridor, Stairs, Wall, each { r, g, b } from 0 to 255.

	Rooms and corridors are filled in their colours, stairs striped across the
	way they climb, a tile cut by an angled wall only where it is floor, and
	walls drawn last, a pixel wide, with the doorways open.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local MapPlan = require(ReplicatedStorage.Source.Shared.MapPlan)

local LARGEST = 1024 -- pixels a side an EditableImage may have

local MapPicture = {}

export type Colors = { Room: { number }, Corridor: { number }, Stairs: { number }, Wall: { number } }

function MapPicture.Size(plan: MapPlan.Plan, most: number): (number, number, number)
	local fits = math.floor(LARGEST / math.max(plan.Wide, plan.High))
	local pixels = math.clamp(math.floor(most), 1, math.max(fits, 1))
	return pixels, math.min(plan.Wide * pixels, LARGEST), math.min(plan.High * pixels, LARGEST)
end

local function rgba(c: { number }): number
	return bit32.bor(
		math.clamp(math.round(c[1]), 0, 255),
		bit32.lshift(math.clamp(math.round(c[2]), 0, 255), 8),
		bit32.lshift(math.clamp(math.round(c[3]), 0, 255), 16),
		0xFF000000
	)
end

-- Whether x, z is inside the points cuts[from], cuts[from + 1], ... (count of them).
local function inside(cuts: { number }, from: number, count: number, x: number, z: number): boolean
	local hit = false
	local px, pz = cuts[from + 2 * count - 2], cuts[from + 2 * count - 1]
	for k = from, from + 2 * count - 2, 2 do
		local qx, qz = cuts[k], cuts[k + 1]
		if (qz > z) ~= (pz > z) and x < (px - qx) * (z - qz) / (pz - qz) + qx then
			hit = not hit
		end
		px, pz = qx, qz
	end
	return hit
end

function MapPicture.Draw(plan: MapPlan.Plan, pixels: number, colors: Colors): buffer
	local P = pixels
	local wide, high = math.min(plan.Wide * P, LARGEST), math.min(plan.High * P, LARGEST)
	local picture = buffer.create(wide * high * 4)
	local room, corridor, stairs, wall = rgba(colors.Room), rgba(colors.Corridor), rgba(colors.Stairs), rgba(colors.Wall)
	local function set(x: number, y: number, color: number)
		if x >= 0 and x < wide and y >= 0 and y < high then
			buffer.writeu32(picture, (y * wide + x) * 4, color)
		end
	end
	-- One pixel of a floor tile of this kind.
	local function floor(x: number, y: number, kind: number)
		if kind == MapPlan.Corridor then
			set(x, y, corridor)
		elseif kind == MapPlan.StairsX then
			set(x, y, if x % 2 == 0 then stairs else corridor)
		elseif kind == MapPlan.StairsZ then
			set(x, y, if y % 2 == 0 then stairs else corridor)
		else
			set(x, y, room)
		end
	end

	local runs, cuts, walls = plan.Runs, plan.Cuts, plan.Walls
	for k = 1, #runs, 4 do
		local top, kind = (runs[k] - plan.J) * P, runs[k + 3]
		for y = top, top + P - 1 do
			for x = (runs[k + 1] - plan.I) * P, (runs[k + 2] - plan.I + 1) * P - 1 do
				floor(x, y, kind)
			end
		end
	end
	local k = 1
	while k <= #cuts do
		local i, j, kind, count = cuts[k], cuts[k + 1], cuts[k + 2], cuts[k + 3]
		for y = (j - plan.J) * P, (j - plan.J + 1) * P - 1 do
			for x = (i - plan.I) * P, (i - plan.I + 1) * P - 1 do
				if inside(cuts, k + 4, count, (x + 0.5) / P + plan.I, (y + 0.5) / P + plan.J) then
					floor(x, y, kind)
				end
			end
		end
		k += 4 + 2 * count
	end
	for w = 1, #walls, 4 do
		local x0, y0 = (walls[w] - plan.I) * P, (walls[w + 1] - plan.J) * P
		local x1, y1 = (walls[w + 2] - plan.I) * P, (walls[w + 3] - plan.J) * P
		local steps = math.max(math.ceil(math.max(math.abs(x1 - x0), math.abs(y1 - y0))), 1)
		for s = 0, steps do
			set(math.round(x0 + (x1 - x0) * s / steps), math.round(y0 + (y1 - y0) * s / steps), wall)
		end
	end
	return picture
end

return MapPicture
