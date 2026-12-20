--!strict
--[[
	WebImages (client): the spider webs drawn over the paintings, made once at
	start and shared by every untouched painting (an EditableImage can be shown
	on any number of Decals, so ~500 paintings cost VARIANTS images).

	Each image is see-through silk haze with strands over it: a few webs, each
	with spokes and sagging rings. Seeded, so every client draws the same ones.

	Needs "Allow Mesh / Image APIs" (Experience Settings > Security) in a
	published game; without it New() returns nil and says so.
]]

local AssetService = game:GetService("AssetService")

local VARIANTS = 3
local HAZE = 96 -- pixels: the haze is drawn small and stretched
local SILK = Color3.fromRGB(206, 204, 196)
local STRAND = Color3.fromRGB(244, 243, 238)

local WebImages = {}

local function haze(size: number, strength: number, seed: number): EditableImage
	local small = AssetService:CreateEditableImage({ Size = Vector2.new(HAZE, HAZE) })
	local pixels = buffer.create(HAZE * HAZE * 4)
	for y = 0, HAZE - 1 do
		for x = 0, HAZE - 1 do
			local cloud = math.noise(x / 22, y / 22, seed) + 0.5 * math.noise(x / 7, y / 7, seed + 40)
			local alpha = math.clamp(strength * (1 + cloud * 0.3), 0, 0.97)
			local shade = 1 - 0.16 * math.clamp(math.noise(x / 12, y / 12, seed + 90) + 0.5, 0, 1)
			local i = (y * HAZE + x) * 4
			buffer.writeu8(pixels, i, math.floor(SILK.R * 255 * shade))
			buffer.writeu8(pixels, i + 1, math.floor(SILK.G * 255 * shade))
			buffer.writeu8(pixels, i + 2, math.floor(SILK.B * 255 * shade))
			buffer.writeu8(pixels, i + 3, math.floor(alpha * 255))
		end
	end
	small:WritePixelsBuffer(Vector2.zero, small.Size, pixels)
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(size, size) })
	image:DrawImageTransformed(Vector2.zero, Vector2.one * (size / HAZE), 0, small, {
		CombineType = Enum.ImageCombineType.Overwrite,
		PivotPoint = Vector2.zero,
	})
	small:Destroy()
	return image
end

-- DrawLine only takes points inside the image: the part of a-b that is, or nil.
local function clip(a: Vector2, b: Vector2, size: Vector2): (Vector2?, Vector2?)
	local d = b - a
	local t0, t1 = 0, 1
	for _, edge in { { -d.X, a.X }, { d.X, size.X - 1 - a.X }, { -d.Y, a.Y }, { d.Y, size.Y - 1 - a.Y } } do
		local p, q = edge[1], edge[2]
		if math.abs(p) < 1e-6 then
			if q < 0 then
				return nil, nil
			end
		elseif p < 0 then
			t0 = math.max(t0, q / p)
		else
			t1 = math.min(t1, q / p)
		end
	end
	if t0 > t1 then
		return nil, nil
	end
	local last = size - Vector2.one
	return (a + d * t0):Max(Vector2.zero):Min(last), (a + d * t1):Max(Vector2.zero):Min(last)
end

local function line(image: EditableImage, a: Vector2, b: Vector2, transparency: number)
	local from, to = clip(a, b, image.Size)
	if from and to then
		image:DrawLine(from, to, STRAND, transparency, Enum.ImageCombineType.AlphaBlend)
	end
end

local function strand(image: EditableImage, a: Vector2, b: Vector2, transparency: number, thick: boolean)
	line(image, a, b, transparency)
	if thick then
		local across = (b - a).Unit
		if across == across then
			local side = Vector2.new(-across.Y, across.X)
			line(image, a + side, b + side, transparency + 0.15)
		end
	end
end

-- One spider's web: spokes from a hub, rings that sag between them.
local function web(image: EditableImage, hub: Vector2, reach: number, random: Random)
	local spokes = random:NextInteger(13, 18)
	local angles, lengths = {}, {}
	for i = 1, spokes do
		angles[i] = (i + random:NextNumber(-0.25, 0.25)) / spokes * 2 * math.pi
		lengths[i] = reach * random:NextNumber(0.8, 1.15)
		strand(image, hub, hub + Vector2.new(math.cos(angles[i]), math.sin(angles[i])) * lengths[i], 0.1, true)
	end
	local rings = random:NextInteger(11, 15)
	for ring = 1, rings do
		local share = (ring / rings) ^ 1.15
		for i = 1, spokes do
			if random:NextNumber() < 0.07 then
				continue -- a torn thread
			end
			local j = i % spokes + 1
			local a = hub + Vector2.new(math.cos(angles[i]), math.sin(angles[i])) * lengths[i] * share
			local b = hub + Vector2.new(math.cos(angles[j]), math.sin(angles[j])) * lengths[j] * share
			local sag = (a + b) / 2 + (hub - (a + b) / 2) * 0.12
			strand(image, a, sag, 0.25, false)
			strand(image, sag, b, 0.25, false)
		end
	end
end

-- The shared images, or nil when this game can't make any.
function WebImages.New(size: number, strength: number): { EditableImage }?
	local ok, result = pcall(function()
		local images = {}
		for variant = 1, VARIANTS do
			local random = Random.new(700 + variant)
			local image = haze(size, strength, variant * 13.7)
			-- One web near each corner, one near the middle.
			for _, corner in
				{
					Vector2.new(0.08, 0.08),
					Vector2.new(0.92, 0.1),
					Vector2.new(0.1, 0.9),
					Vector2.new(0.9, 0.92),
					Vector2.new(0.5, 0.48),
				}
			do
				local hub = (corner + Vector2.new(random:NextNumber(-0.09, 0.09), random:NextNumber(-0.09, 0.09)))
					* size
				web(image, hub, size * random:NextNumber(0.42, 0.58), random)
			end
			images[variant] = image
		end
		return images
	end)
	if not ok then
		warn(
			"[WebImages] can't draw the webs: turn on Allow Mesh / Image APIs in Experience Settings > Security ("
				.. tostring(result)
				.. ")"
		)
		return nil
	end
	return result
end

return WebImages
