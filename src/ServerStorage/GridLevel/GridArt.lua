--!strict
--[[
	GridArt: hangs the ArtCatalog artworks in the grid level's painting slots
	(GridSurfaces). Each set hangs whole in the one room GridConfig.ArtSets
	gives it, so every artwork (each is in one set) hangs exactly once.

	In each room every artwork takes the free slot that suits it best: the
	biggest picture its proportions allow there (frame included, at most
	ArtMaxSize, clear of the inside corners), that fills the most of the
	slot, as far as it can be from the art already hung (aiming for an even
	spread along the walls). The hardest shapes go first.

	Each one is a plain frame and canvas (the image a Decal), no collision.

	GridArt.Build(parent, map, settings) -> (placements, report lines)
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local GridMap = require(ReplicatedStorage.Source.Shared.GridLevel.GridMap)
local GridSurfaces = require(ReplicatedStorage.Source.Shared.GridLevel.GridSurfaces)
local ArtCatalog = require((ServerStorage :: any).Source.Level.ArtCatalog)

type Art = { Id: number, Title: string, Artist: string, Date: string, Aspect: number, Mural: boolean, Set: string }
type Space = {
	name: string,
	sets: { string },
	slots: { GridSurfaces.Painting },
	arts: { Art },
}
export type Placement = {
	art: Art,
	room: string,
	slot: GridSurfaces.Painting,
	width: number,
	height: number,
	bar: number,
}

local FRAMES = {
	{ Color3.fromRGB(181, 145, 72), Enum.Material.Metal }, -- gilt
	{ Color3.fromRGB(64, 42, 28), Enum.Material.Wood }, -- dark wood
	{ Color3.fromRGB(22, 22, 24), Enum.Material.SmoothPlastic }, -- black
}
local DEPTH = 0.3 -- frame depth off the wall
local SIDE_CLEAR = 0.4 -- each side, so frames on two walls meeting at a corner miss each other

local GridArt = {}

local function frameBar(width: number): number
	return math.clamp(width * 0.05, 0.15, 0.55)
end

-- The biggest picture of `aspect` (width / height) that fits a W x H slot with its
-- frame, no side over maxSize. Returns width, height, frame bar.
local function fit(aspect: number, W: number, H: number, maxSize: number): (number, number, number)
	local bar, w = 0.15, 0
	for _ = 1, 3 do
		w = math.min(W - 2 * bar, (H - 2 * bar) * aspect, (maxSize - 2 * bar) * math.min(1, aspect))
		bar = frameBar(w)
	end
	w = math.min(W - 2 * bar, (H - 2 * bar) * aspect, (maxSize - 2 * bar) * math.min(1, aspect))
	return w, w / aspect, bar
end

local function slotSize(slot: GridSurfaces.Painting): (number, number)
	local alongX = math.abs(slot.Normal.Z) > 0.5
	return if alongX then slot.Size.X else slot.Size.Z, slot.Size.Y
end

local function spacesOf(map: GridMap.Map, settings: any): { Space }
	local ix = GridSurfaces.Index(map, settings)
	local paint: GridSurfaces.Paint = {
		Bottom = settings.PaintingBottom,
		TopEdge = settings.PaintingTopEdge,
		MaxWide = settings.PaintingMaxWide,
		MaxHigh = settings.PaintingMaxHigh,
		Gap = settings.PaintingGap,
		Seed = settings.PaintingSeed,
		MinCorridor = settings.PaintingMinCorridor,
		None = settings.PaintingNone,
	}
	local setsOf: { [string]: { string } } = {}
	for setName, room in settings.ArtSets do
		setsOf[room] = setsOf[room] or {}
		table.insert(setsOf[room], setName)
	end
	local spaces = {}
	for _, name in map.order do
		local sets = setsOf[name]
		if sets == nil or table.find(settings.ArtSkip, name) then
			continue
		end
		table.sort(sets)
		table.insert(spaces, {
			name = name,
			sets = sets,
			slots = GridSurfaces.Build(ix, name, paint).Paintings,
			arts = {},
		})
	end
	return spaces
end

-- Every artwork of the space's sets, each once.
local function artsFor(space: Space)
	for _, setName in space.sets do
		for _, art in ArtCatalog[setName] or {} do
			local entry = table.clone(art) :: any
			entry.Set = setName
			table.insert(space.arts, entry)
		end
	end
end

-- Each of a space's artworks to a slot.
local function arrange(space: Space, settings: any, out: { Placement }): { Art }
	local k = #space.arts
	if k == 0 then
		return {}
	end
	-- Aim: k pictures spread evenly over the walls' length.
	local length = 0
	for _, slot in space.slots do
		local W, H = slotSize(slot)
		length += W * H
	end
	length /= math.max(settings.PaintingTopEdge - settings.PaintingBottom, 1)
	local spacing = math.max(length / k, 1)
	-- The hardest to fit (most extreme proportions) first.
	local order = table.clone(space.arts)
	table.sort(order, function(a, b)
		local ea, eb = math.abs(math.log(a.Aspect)), math.abs(math.log(b.Aspect))
		if ea ~= eb then
			return ea > eb
		end
		return a.Id < b.Id
	end)
	local used: { [number]: boolean } = {}
	local hung: { Vector3 } = {}
	local missed = {}
	for _, art in order do
		local best, bestScore, bw, bh, bb = nil, 0, 0, 0, 0
		for n, slot in space.slots do
			if used[n] then
				continue
			end
			local W, H = slotSize(slot)
			local w, h, bar = fit(art.Aspect, W - 2 * SIDE_CLEAR, H, settings.ArtMaxSize)
			if math.max(w, h) < settings.ArtMinSize then
				continue
			end
			local fill = (w + 2 * bar) * (h + 2 * bar) / (W * H)
			local near = math.huge
			for _, at in hung do
				near = math.min(near, (at - slot.Face).Magnitude)
			end
			local spread = math.min(1, near / spacing)
			local score = w * h * fill * spread * spread
			if score > bestScore then
				best, bestScore, bw, bh, bb = n, score, w, h, bar
			end
		end
		if best then
			used[best] = true
			local slot = space.slots[best]
			table.insert(hung, slot.Face)
			table.insert(out, { art = art, room = space.name, slot = slot, width = bw, height = bh, bar = bb })
		else
			table.insert(missed, art)
		end
	end
	return missed
end

local function hang(parent: Instance, p: Placement, rng: Random)
	local model = Instance.new("Model")
	model.Name = "Art_" .. tostring(p.art.Id)
	model:SetAttribute("Title", string.sub(p.art.Title, 1, 48)) -- attribute strings stop at 50
	model:SetAttribute("Artist", string.sub(p.art.Artist, 1, 48))
	model:SetAttribute("Set", p.art.Set)
	model:SetAttribute("Room", p.room)
	local look = CFrame.lookAt(p.slot.Face, p.slot.Face + p.slot.Normal)
	local style = FRAMES[rng:NextInteger(1, #FRAMES)]
	local function piece(name: string, size: Vector3, offset: Vector3, color: Color3, material: Enum.Material): Part
		local part = Instance.new("Part")
		part.Name = name
		part.Anchored = true
		part.CanCollide = false
		part.CanTouch = false
		part.CastShadow = false
		part.Size = size
		part.CFrame = look * CFrame.new(offset)
		part.Color = color
		part.Material = material
		part.TopSurface = Enum.SurfaceType.Smooth
		part.BottomSurface = Enum.SurfaceType.Smooth
		part.Parent = model
		return part
	end
	local w, h, bar = p.width, p.height, p.bar
	-- Canvas just off the wall; its Front face (-Z of the CFrame) looks into the room.
	local canvas = piece(
		"Canvas",
		Vector3.new(w, h, 0.08),
		Vector3.new(0, 0, -0.12),
		Color3.new(1, 1, 1),
		Enum.Material.SmoothPlastic
	)
	local decal = Instance.new("Decal")
	decal.Face = Enum.NormalId.Front
	decal.Texture = "rbxassetid://" .. tostring(p.art.Id)
	decal.Parent = canvas
	local z = -DEPTH / 2
	piece("FrameTop", Vector3.new(w + bar * 2, bar, DEPTH), Vector3.new(0, h / 2 + bar / 2, z), style[1], style[2])
	piece("FrameBottom", Vector3.new(w + bar * 2, bar, DEPTH), Vector3.new(0, -h / 2 - bar / 2, z), style[1], style[2])
	piece("FrameLeft", Vector3.new(bar, h, DEPTH), Vector3.new(-w / 2 - bar / 2, 0, z), style[1], style[2])
	piece("FrameRight", Vector3.new(bar, h, DEPTH), Vector3.new(w / 2 + bar / 2, 0, z), style[1], style[2])
	model.PrimaryPart = canvas
	model.Parent = parent
end

function GridArt.Build(parent: Instance, map: GridMap.Map, settings: any): ({ Placement }, { string })
	local spaces = spacesOf(map, settings)
	local unplaced: { Art } = {}
	local placements: { Placement } = {}
	for _, space in spaces do
		artsFor(space)
		for _, art in arrange(space, settings, placements) do
			table.insert(unplaced, art)
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Art"
	local rng = Random.new(settings.ArtSeed)
	for _, p in placements do
		hang(folder, p, rng)
	end
	folder.Parent = parent

	local lines = {}
	local per = {}
	for _, space in spaces do
		if #space.arts > 0 then
			table.insert(per, string.format("%s %d", space.name, #space.arts))
		end
	end
	table.insert(
		lines,
		string.format("Art: %d hung, each once (one room per set), %d not placed", #placements, #unplaced)
	)
	table.insert(lines, "  " .. table.concat(per, ", "))
	for _, art in unplaced do
		table.insert(lines, string.format("  NOT PLACED %s (%s)", art.Title, art.Set))
		warn("[GridArt] no slot for " .. art.Title)
	end
	return placements, lines
end

return GridArt
