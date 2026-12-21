-- Rebuilds part of Workspace.TestArena (replayed from the build of 2026-12-19, step u189).
return function()
local MS = game:GetService("MaterialService")
local steel = MS:FindFirstChild("LabBrushedSteel", true)
local cage = workspace.TestArena["9_Cage"]
-- Which material each kind of lab part gets (built-in PBR materials, and the generated brushed steel).
local STEEL = { Material = Enum.Material.Metal, Variant = steel and steel.Name or "" }
local BY_NAME = {
	Floor = { Material = Enum.Material.CeramicTiles },
	FloorBorder = { Material = Enum.Material.Concrete },
	WallBack = { Material = Enum.Material.Plaster }, WallWest = { Material = Enum.Material.Plaster }, WallEast = { Material = Enum.Material.Plaster },
	WallFrontL = { Material = Enum.Material.Plaster }, WallFrontR = { Material = Enum.Material.Plaster }, WallFrontTop = { Material = Enum.Material.Plaster },
	WallTrim = { Material = Enum.Material.Plastic }, Baseboard = { Material = Enum.Material.Rubber },
	Ceiling = { Material = Enum.Material.Concrete },
	BenchTop = { Material = Enum.Material.Slate }, BenchCabinet = { Material = Enum.Material.Plastic }, BenchKick = { Material = Enum.Material.Rubber },
	Desk = { Material = Enum.Material.Plastic }, Whiteboard = { Material = Enum.Material.Plastic },
	ChairSeat = { Material = Enum.Material.Fabric }, ChairBack = { Material = Enum.Material.Fabric }, ChairBase = { Material = Enum.Material.Rubber },
	StoolSeat = { Material = Enum.Material.Leather },
	Crate = { Material = Enum.Material.Plastic }, HazmatLocker = { Material = Enum.Material.Metal },
	Rack = { Material = Enum.Material.Metal }, Generator = { Material = Enum.Material.Metal }, GeneratorTop = { Material = Enum.Material.Metal },
	DoorSlab = STEEL, DoorFrame = { Material = Enum.Material.DiamondPlate },
	ShelfPost = STEEL, Shelf = STEEL, ShelfBoard = { Material = Enum.Material.DiamondPlate }, Handle = STEEL, StoolLeg = STEEL, DeskLeg = STEEL, ChairPost = STEEL,
	Sink = STEEL, Tap = STEEL, TapSpout = STEEL, Conduit = STEEL, CeilingPipe = STEEL, PipeBracket = STEEL, CableTray = { Material = Enum.Material.DiamondPlate },
	TankBase = { Material = Enum.Material.DiamondPlate }, TankCap = STEEL, TankPipe = STEEL, Canister = STEEL, WhiteboardFrame = STEEL, MonitorStand = STEEL,
	Collar = STEEL, Cap = STEEL, Rotor = STEEL, Drop = STEEL, EyewashPost = { Material = Enum.Material.Metal },
	-- the cell's own lab dressing
	Plinth = { Material = Enum.Material.Plastic }, PlinthS = { Material = Enum.Material.Plastic }, PlinthN = { Material = Enum.Material.Plastic }, PlinthE = { Material = Enum.Material.Plastic }, PlinthW = { Material = Enum.Material.Plastic },
	PlinthLipS = STEEL, PlinthLipN = STEEL, PlinthLipE = STEEL, PlinthLipW = STEEL,
	Post = STEEL, Foot = STEEL, Rail = STEEL, Strut = STEEL, EmitterTop = STEEL, EmitterDrum = STEEL,
	ConsoleBody = { Material = Enum.Material.Metal }, ConsoleTop = STEEL, ConsoleKick = { Material = Enum.Material.Rubber }, MonitorPole = STEEL, Monitor = { Material = Enum.Material.Plastic },
	Cable = { Material = Enum.Material.Rubber },
}
local changed, kinds, untouched = 0, {}, {}
for _, p in cage:GetDescendants() do
	if p:IsA("BasePart") and p.Material ~= Enum.Material.Neon and p.Material ~= Enum.Material.Glass and p.Material ~= Enum.Material.ForceField then
		local m = BY_NAME[p.Name]
		if m then
			p.Material = m.Material
			p.MaterialVariant = m.Variant or ""
			changed += 1
			kinds[p.Name] = true
		elseif p.Transparency < 1 then
			untouched[p.Name] = (untouched[p.Name] or 0) + 1
		end
	end
end
local left = {}
for name, n in untouched do left[#left+1] = name .. " x" .. n end
table.sort(left)
return string.format("steel variant: %s\nchanged %d parts\nnot mapped (kept): %s", steel and steel:GetFullName() or "missing", changed, table.concat(left, ", "))
end
