--!strict
--[[
	GridArt: hangs the ArtCatalog artworks on the grid level's walls. Each set
	hangs whole in the one room GridConfig.ArtSets gives it, so every artwork
	(each is in one set) hangs exactly once.

	Every painting picks its own block of wall cells (GridSurfaces.Faces: the
	4 x 4 cells of each wall face in the painting band, 4 to 16 studs up) and
	is scaled to fill it: a random number of cells, up to its share of the
	room's wall (and ArtMaxCells x ArtMaxCells), then the biggest
	picture its proportions allow there (frame included, at most ArtMaxSize,
	at least ArtMinSize on its long side wherever there's room, clear of the
	inside corners), that fills the most of its block, as far as it can be
	from the art already hung (aiming for an even spread along the walls). The
	hardest shapes go first. Chance (ArtJitter) moves each choice, from a new
	seed every build (ArtSeed 0), so sizes and spots change each time.

	Each model is tagged GridArt with its block of cells (BlockCenter,
	BlockSize, BlockColor): the debug panel's painting-slot gizmos draw those.

	Each one is a plain frame and canvas (the image a Decal), no collision.

	GridArt.Build(parent, map, settings) -> (placements, report lines)
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")

local GridMap = require(ReplicatedStorage.Source.Shared.GridLevel.GridMap)
local GridSurfaces = require(ReplicatedStorage.Source.Shared.GridLevel.GridSurfaces)
local ArtCatalog = require((ServerStorage :: any).Source.Level.ArtCatalog)
local Tags = require(ReplicatedStorage.Source.Tags)

local ART_TAG: string = (Tags :: any).GridArt or "GridArt"
local BLOCK_OUT = 0.07 -- the block gizmo sits this far off the wall (as the grid lines)

type Art = { Id: number, Title: string, Artist: string, Date: string, Aspect: number, Mural: boolean, Set: string }
type Space = {
	name: string,
	sets: { string },
	faces: { GridSurfaces.FaceGrid },
	arts: { Art },
}
export type Placement = {
	art: Art,
	room: string,
	face: Vector3, -- the middle of the picture on the wall face
	normal: Vector3,
	width: number,
	height: number,
	bar: number,
	block: Vector3, -- the block's size (thin across the wall)
	blockCenter: Vector3,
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
			faces = GridSurfaces.Faces(ix, name, paint),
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

-- Each of a space's artworks to its own block of free wall cells.
local function arrange(space: Space, settings: any, rng: Random, out: { Placement }): { Art }
	local k = #space.arts
	if k == 0 then
		return {}
	end
	local T, gap, maxCells = settings.Tile, settings.PaintingGap, settings.ArtMaxCells
	local used: { [number]: { [number]: { [number]: boolean } } } = {} -- [face][row][column]
	local cells = 0
	for f, face in space.faces do
		used[f] = {}
		for r = face.R0, face.R1 do
			used[f][r] = {}
			for c = face.K0, face.K1 do
				if face.Cell(r, c) then
					cells += 1
				end
			end
		end
	end
	-- Aim: k pictures spread evenly over the walls' length.
	local rows = math.max(1, math.floor((settings.PaintingTopEdge - settings.PaintingBottom) / T))
	local spacing = math.max(cells * T / rows / k, 1)
	-- Each painting's block is at most its share of the room's cells, so the walls never run out.
	local share = math.clamp(math.floor(cells / k), 2, maxCells * maxCells)
	local function free(f: number, r: number, c: number, w: number, h: number): boolean
		if not space.faces[f].Fits(r, c, w, h) then
			return false
		end
		for rr = r, r + h - 1 do
			for cc = c, c + w - 1 do
				if used[f][rr][cc] then
					return false
				end
			end
		end
		return true
	end
	-- The hardest to fit (most extreme proportions) first.
	local order = table.clone(space.arts)
	table.sort(order, function(a, b)
		local ea, eb = math.abs(math.log(a.Aspect)), math.abs(math.log(b.Aspect))
		if ea ~= eb then
			return ea > eb
		end
		return a.Id < b.Id
	end)
	local hung: { Vector3 } = {}
	local missed = {}
	for _, art in order do
		-- A random size for this one: blocks of up to `cap` cells (at least 2).
		local cap = rng:NextInteger(math.min(2, share), share)
		-- The best free block for it among those that hang it at least `minSize` on its long side.
		local function pick(minSize: number, capCells: number): any
			local best, bestScore = nil, 0
			for f, face in space.faces do
				for r = face.R0, face.R1 do
					for c = face.K0, face.K1 do
						if not face.Cell(r, c) or used[f][r][c] then
							continue
						end
						for h = 1, math.min(maxCells, face.R1 - r + 1) do
							for w = 1, maxCells do
								if w * h > capCells or not free(f, r, c, w, h) then
									continue
								end
								local a0, a1, y0, y1 = face.Rect(r, c, w, h, gap)
								local W, H = a1 - a0, y1 - y0
								local pw, ph, bar = fit(art.Aspect, W - 2 * SIDE_CLEAR, H, settings.ArtMaxSize)
								if pw <= 0 or math.max(pw, ph) < minSize then
									continue
								end
								local at = GridSurfaces.Point(face, (a0 + a1) / 2, (y0 + y1) / 2)
								local near = math.huge
								for _, other in hung do
									near = math.min(near, (other - at).Magnitude)
								end
								local fill = (pw + 2 * bar) * (ph + 2 * bar) / (W * H)
								local spread = math.min(1, near / spacing)
								local luck = 1 + settings.ArtJitter * (rng:NextNumber() * 2 - 1)
								local score = pw * ph * fill * spread * spread * luck
								if score > bestScore then
									bestScore = score
									best = {
										f = f,
										r = r,
										c = c,
										w = w,
										h = h,
										at = at,
										pw = pw,
										ph = ph,
										bar = bar,
										W = W,
										H = H,
										mid = (a0 + a1) / 2,
										y = (y0 + y1) / 2,
									}
								end
							end
						end
					end
				end
			end
			return best
		end
		-- At least ArtMinSize if any block allows it; else the best that's left (never under ArtSmallest).
		local best = pick(settings.ArtMinSize, cap)
			or pick(settings.ArtMinSize, maxCells * maxCells)
			or pick(settings.ArtSmallest, maxCells * maxCells)
		if best == nil then
			table.insert(missed, art)
			continue
		end
		for rr = best.r, best.r + best.h - 1 do
			for cc = best.c, best.c + best.w - 1 do
				used[best.f][rr][cc] = true
			end
		end
		table.insert(hung, best.at)
		local face = space.faces[best.f]
		table.insert(out, {
			block = if face.AlongX then Vector3.new(best.W, best.H, 0.04) else Vector3.new(0.04, best.H, best.W),
			blockCenter = GridSurfaces.Point(face, best.mid, best.y, BLOCK_OUT),
			art = art,
			room = space.name,
			face = best.at,
			normal = face.Normal,
			width = best.pw,
			height = best.ph,
			bar = best.bar,
		})
	end
	return missed
end

local function hang(parent: Instance, p: Placement, rng: Random)
	local model = Instance.new("Model")
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic
	model:SetAttribute("BlockCenter", p.blockCenter)
	model:SetAttribute("BlockSize", p.block)
	model:SetAttribute("BlockColor", Color3.fromHSV(rng:NextNumber(), 0.55, 0.9))
	model.Name = "Art_" .. tostring(p.art.Id)
	model:SetAttribute("Title", string.sub(p.art.Title, 1, 48)) -- attribute strings stop at 50
	model:SetAttribute("Artist", string.sub(p.art.Artist, 1, 48))
	model:SetAttribute("Set", p.art.Set)
	model:SetAttribute("Room", p.room)
	local look = CFrame.lookAt(p.face, p.face + p.normal)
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
	CollectionService:AddTag(model, ART_TAG)
	model.Parent = parent
end

function GridArt.Build(parent: Instance, map: GridMap.Map, settings: any): ({ Placement }, { string })
	local seed = settings.ArtSeed
	if seed == 0 then
		seed = Random.new():NextInteger(1, 2 ^ 31 - 2) -- a new layout every build
	end
	local rng = Random.new(seed)
	local spaces = spacesOf(map, settings)
	local unplaced: { Art } = {}
	local placements: { Placement } = {}
	for _, space in spaces do
		artsFor(space)
		for _, art in arrange(space, settings, rng, placements) do
			table.insert(unplaced, art)
		end
	end
	local folder = Instance.new("Folder")
	folder.Name = "Art"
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
		string.format(
			"Art: %d hung, each once (one room per set), %d not placed, seed %d (ArtSeed repeats it)",
			#placements,
			#unplaced,
			seed
		)
	)
	table.insert(lines, "  " .. table.concat(per, ", "))
	for _, art in unplaced do
		table.insert(lines, string.format("  NOT PLACED %s (%s)", art.Title, art.Set))
		warn("[GridArt] no slot for " .. art.Title)
	end
	return placements, lines
end

return GridArt
