--!strict
--[[
	Grid: the 2-stud grid the Chapter 1 level is built on.

	Every room edge, wall face, doorway edge and shell part sits on it, so
	pieces meet face to face and nothing has to overlap or be patched. The
	wall thickness (LevelBuilder T) is one step, so a wall is one cell thick.

	snap(v) = STEP * round(v / STEP), with halves rounded up. It is the same
	shift for every value, so snap(a + STEP * k) = snap(a) + STEP * k: two
	faces that touched before snapping still touch after it.

	A doorway snaps by its edges (snapDoor), so its centre lands on an odd
	number when its width is an odd number of cells (14 = 7 cells). That way
	a 14-wide door still exactly fills a 14-wide corridor.

	Room frames: content is written in a room's own studs, from its min corner
	on the floor, +X and +Z running into the room. Grid.Frame(room) turns those
	into world positions: frame * CFrame.new(x, y, z).
]]

local Grid = {}

Grid.STEP = 2
local STEP = Grid.STEP
local EPSILON = 1e-6

function Grid.snap(v: number): number
	return STEP * math.floor(v / STEP + 0.5)
end

function Grid.onGrid(v: number): boolean
	return math.abs(v - Grid.snap(v)) < EPSILON
end

-- X and Z on the grid; Y too when `y` is true (else left as it is).
function Grid.snapV3(v: Vector3, y: boolean?): Vector3
	return Vector3.new(Grid.snap(v.X), if y then Grid.snap(v.Y) else v.Y, Grid.snap(v.Z))
end

-- A facing turned to the nearest quarter (or eighth when `diagonal`), in degrees.
function Grid.snapYaw(degrees: number, diagonal: boolean?): number
	local step = if diagonal then 45 else 90
	return (step * math.floor(degrees / step + 0.5)) % 360
end

-- A doorway centre whose edges land on the grid: snaps its low edge, keeps its width.
function Grid.snapDoor(at: number, width: number): number
	return Grid.snap(at - width / 2) + width / 2
end

-- The cell index holding a world coordinate (cells run [i * STEP, (i + 1) * STEP)).
function Grid.cell(v: number): number
	return math.floor(v / STEP + EPSILON)
end

export type Box = { x0: number, x1: number, z0: number, z1: number, y: number? }

-- A room's local frame: its min corner on its floor, axes along the world's.
function Grid.Frame(room: Box): CFrame
	return CFrame.new(room.x0, room.y or 0, room.z0)
end

return table.freeze(Grid)
