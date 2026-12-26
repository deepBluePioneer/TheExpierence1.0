--!strict
--[[
	Scorch: the marks fire leaves on floors, walls and ceilings, as plain data
	and maths over BurnConfig.Scorch. The game's server keeps them
	(ScorchService), its clients draw them (ScorchController), and the level
	viewer (tools/level-viewer/burning.mjs) runs the same file.

	A flame looks where it lands, a few ways at once inside its cone. Where it
	lands near a mark on the same surface that mark gets darker and grows; else it
	starts a new one, as large as the flat of that surface has room for. Marks
	stay for the whole night. There are Room of them: after that the oldest is
	taken for the next.

	  New() -> Marks
	  Way(settings, fire, a, b) -> x, y, z      one way in the flame's cone. fire: { x, y, z, dx, dy, dz, reach }; a, b: random, 0 to 1
	  Heat(settings, fire, far) -> number       how strongly it chars at so many studs, 0 to 1
	  Touch(settings, marks, x, y, z, nx, ny, nz, heat, roomAt, turn) -> Mark?
	      it lands there, on a surface facing n. roomAt(): studs round that point which are flat, asked only for a
	      new mark; nil: there is no room for one, or it is as dark as it gets already
	  Pack(list) -> buffer, Unpack(buffer) -> { Mark }     to send them. A mark's Id is its place: a newer one takes it
]]

export type Mark = {
	Id: number, -- 1 to settings.Room
	X: number,
	Y: number,
	Z: number,
	NX: number, -- out of the surface
	NY: number,
	NZ: number,
	Most: number, -- how large it can get there
	Size: number, -- studs from its middle to its edge
	Burn: number, -- 0 to 1: how dark
	Turn: number, -- 0 to 1 of a whole turn
}
export type Marks = { List: { [number]: Mark }, Cells: { [number]: { Mark } }, Next: number, Count: number }

local CELL = 4 -- studs: marks are looked up by cubes this wide
local ALONG = 0.9 -- how alike two surfaces face to be one
local BYTES = 14
local FINE = 16 -- parts of a stud a place is sent to

local Scorch = {}

local function keyOf(x: number, y: number, z: number): number
	return ((x // CELL + 1024) * 2048 + z // CELL + 1024) * 512 + y // CELL + 256
end

function Scorch.New(): Marks
	return { List = {}, Cells = {}, Next = 1, Count = 0 }
end

function Scorch.Way(settings: any, fire: { number }, a: number, b: number): (number, number, number)
	local dx, dy, dz = fire[4], fire[5], fire[6]
	-- Two ways across it.
	local ux, uy, uz = dz, 0, -dx
	local long = math.sqrt(ux * ux + uz * uz)
	if long < 1e-3 then
		ux, uz, long = 1, 0, 1
	end
	ux, uz = ux / long, uz / long
	local vx, vy, vz = dy * uz - dz * uy, dz * ux - dx * uz, dx * uy - dy * ux
	local out, turn = settings.Scorch.Wide * math.sqrt(a), b * 2 * math.pi
	local p, q = out * math.cos(turn), out * math.sin(turn)
	local x, y, z = dx + ux * p + vx * q, dy + uy * p + vy * q, dz + uz * p + vz * q
	local size = math.sqrt(x * x + y * y + z * z)
	return x / size, y / size, z / size
end

function Scorch.Heat(settings: any, fire: { number }, far: number): number
	return math.clamp(1.25 - far / (fire[7] * settings.Scorch.Reach), 0, 1)
end

local function sizeOf(settings: any, mark: Mark): number
	local s = settings.Scorch
	return math.min(mark.Most, s.Small + (s.Large - s.Small) * mark.Burn ^ 0.7)
end

function Scorch.Touch(settings: any, marks: Marks, x: number, y: number, z: number, nx: number, ny: number, nz: number, heat: number, roomAt: () -> number, turn: number): Mark?
	local s = settings.Scorch
	if heat <= 0 then
		return nil
	end
	local near: Mark?, least = nil, s.Apart
	for i = -1, 1 do
		for j = -1, 1 do
			for k = -1, 1 do
				for _, mark in marks.Cells[keyOf(x + i * CELL, y + j * CELL, z + k * CELL)] or {} do
					if mark.NX * nx + mark.NY * ny + mark.NZ * nz > ALONG then
						local far = math.sqrt((mark.X - x) ^ 2 + (mark.Y - y) ^ 2 + (mark.Z - z) ^ 2)
						if far < math.min(least, math.max(mark.Most, 0.6)) then
							near, least = mark, far
						end
					end
				end
			end
		end
	end
	if near then
		if near.Burn >= 1 then
			return nil
		end
		near.Burn = math.min(1, near.Burn + s.Darken * heat)
		near.Size = sizeOf(settings, near)
		return near
	end
	local room = roomAt()
	if room < s.Least then
		return nil
	end
	local id = marks.Next
	marks.Next = id % s.Room + 1
	local old = marks.List[id]
	if old then
		local cell = marks.Cells[keyOf(old.X, old.Y, old.Z)]
		local at = cell and table.find(cell, old)
		if at then
			table.remove(cell, at)
		end
	else
		marks.Count += 1
	end
	local mark: Mark =
		{ Id = id, X = x, Y = y, Z = z, NX = nx, NY = ny, NZ = nz, Most = math.min(room, s.Large), Size = 0, Burn = s.Darken * heat, Turn = turn }
	mark.Size = sizeOf(settings, mark)
	marks.List[id] = mark
	local key = keyOf(x, y, z)
	local cell = marks.Cells[key]
	if cell then
		table.insert(cell, mark)
	else
		marks.Cells[key] = { mark }
	end
	return mark
end

function Scorch.Pack(list: { Mark }): buffer
	local data = buffer.create(#list * BYTES)
	for n, mark in list do
		local o = (n - 1) * BYTES
		buffer.writeu16(data, o, mark.Id)
		for k, v in { mark.X, mark.Y, mark.Z } do
			buffer.writei16(data, o + 2 * k, math.clamp(math.round(v * FINE), -32768, 32767))
		end
		for k, v in { mark.NX, mark.NY, mark.NZ } do
			buffer.writei8(data, o + 7 + k, math.round(v * 127))
		end
		buffer.writeu8(data, o + 11, math.clamp(math.round(mark.Size * 40), 0, 255))
		buffer.writeu8(data, o + 12, math.clamp(math.round(mark.Burn * 255), 0, 255))
		buffer.writeu8(data, o + 13, math.floor(mark.Turn * 255))
	end
	return data
end

function Scorch.Unpack(data: buffer): { Mark }
	local list = table.create(buffer.len(data) // BYTES)
	for o = 0, buffer.len(data) - BYTES, BYTES do
		local size = buffer.readu8(data, o + 11) / 40
		table.insert(list, {
			Id = buffer.readu16(data, o),
			X = buffer.readi16(data, o + 2) / FINE,
			Y = buffer.readi16(data, o + 4) / FINE,
			Z = buffer.readi16(data, o + 6) / FINE,
			NX = buffer.readi8(data, o + 8) / 127,
			NY = buffer.readi8(data, o + 9) / 127,
			NZ = buffer.readi8(data, o + 10) / 127,
			Most = size,
			Size = size,
			Burn = buffer.readu8(data, o + 12) / 255,
			Turn = buffer.readu8(data, o + 13) / 255,
		})
	end
	return list
end

return Scorch
