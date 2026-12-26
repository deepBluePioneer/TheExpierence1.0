--!strict
--[[
	Helmet (client): the space suit's helmet as real parts in the world round the
	camera: you look out of a glass sphere in a worn metal frame. The museum's own
	lamps, your flashlight and fire light it, and its thick glass bends the room
	near its edge. Its shape is Shared/HelmetShape, its
	pictures Shared/HelmetPaint, both worked out here and never uploaded.

	What is on the outside of the glass (the Hatchlings' web, the cracks) is drawn
	on a picture of its own, line by line.

	  Helmet.new(settings, parent)          settings: HelmetConfig's keys, live
	  helmet:Work(seconds)                  goes on with the pictures for so long; every frame until it is Ready
	  helmet:Fit(tall, aspect)              the screen's shape; its meshes are made again if that changed
	  helmet:Rebuild()                      its meshes again, for new settings
	  helmet:Place(at)                      where it is now; nil: put away
	  helmet:Web(strands, share, film)      the web on it (WebVeil), and how white the glass is behind that, 0..1
	  helmet:Crack(seed, count)             so many cracks in it
	  helmet:Wear(breath)                   the glass as worn and as thick as the settings say; breath: 0..1 on it now
	  helmet.Ready, .Failed                 Failed: this device or place can't make meshes or pictures: there is none

	Patterns: component; Trove; pictures spread over frames.
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)
local HelmetPaint = require(ReplicatedStorage.Source.Shared.HelmetPaint)
local HelmetShape = require(ReplicatedStorage.Source.Shared.HelmetShape)
local WebVeil = require(ReplicatedStorage.Source.Shared.WebVeil)

local PART = { CollisionFidelity = Enum.CollisionFidelity.Box, RenderFidelity = Enum.RenderFidelity.Precise }
local SIZES = { Metal = 256, Rubber = 128, Cloth = 256, Glass = 1024, Fog = 256 }
local LOOKS = { "Metal", "Rubber", "Cloth", "Glass", "Fog" }
local SEED = 7
local PANE = 1024 -- pixels: the picture of the web and the cracks
local SEEN_THROUGH = { Glass = true, Web = true }
local CLEAREST = 0.02 -- a part must be this clear at least for what is clear in its picture to be so
local AWAY = CFrame.new(0, -5000, 0)
local THREAD = Color3.fromRGB(table.unpack(WebVeil.Colors.Thread))
local SILK = Color3.fromRGB(table.unpack(WebVeil.Colors.Silk))
local LENS = Color3.fromRGB(74, 88, 94)
local CRACK = Color3.fromRGB(226, 236, 240)

local Helmet = {}
Helmet.__index = Helmet

export type Helmet = typeof(setmetatable(
	{} :: {
		Ready: boolean,
		Failed: boolean,
		Why: string?,
		_settings: any,
		_trove: any,
		_model: Model,
		_paints: { any },
		_looks: { [string]: Content },
		_pane: any, -- the EditableImage of the web and the cracks
		_parts: { [string]: MeshPart },
		_tall: number,
		_aspect: number,
		_making: boolean,
		_again: boolean,
		_at: CFrame?,
		_drawn: { number }, -- how much of each strand is on the glass
		_share: number,
		_cracks: number,
		_seed: number,
	},
	Helmet
))

function Helmet.new(settings: any, parent: Instance): Helmet
	local self = setmetatable({}, Helmet) :: Helmet
	self.Ready, self.Failed = false, false
	self._settings, self._trove = settings, Trove.new()
	self._model = self._trove:Add(Instance.new("Model"))
	self._model.Name = "Helmet"
	self._model.Parent = parent
	self._paints, self._looks, self._parts = {}, {}, {}
	self._tall, self._aspect, self._making, self._again = 0, 0, false, false
	self._drawn, self._share, self._cracks, self._seed = {}, 0, 0, 1
	for _, look in LOOKS do
		table.insert(self._paints, HelmetPaint.New(look, SIZES[look], SEED))
	end
	return self
end

function Helmet._fail(self: Helmet, why: any)
	if self.Failed then
		return
	end
	self.Failed, self.Ready, self.Why = true, false, tostring(why)
	warn(`Helmet: none here: {why}`)
	self._model:ClearAllChildren()
end

function Helmet._image(self: Helmet, size: number, pixels: buffer?): any
	local image = AssetService:CreateEditableImage({ Size = Vector2.new(size, size) })
	if not image then
		error("no room for an editable image", 0)
	end
	self._trove:Add(image, "Destroy")
	if pixels then
		image:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), pixels)
	end
	return image
end

function Helmet.Work(self: Helmet, seconds: number)
	if self.Failed or self.Ready then
		return
	end
	local till = os.clock() + seconds
	while os.clock() < till do
		local paint = self._paints[1]
		if not paint then
			break
		end
		if HelmetPaint.Rows(paint, 1) then
			table.remove(self._paints, 1)
			local ok, why = pcall(function()
				self._looks[paint.Look] = Content.fromObject(self:_image(paint.Size, paint.Color))
			end)
			if not ok then
				self:_fail(why)
				return
			end
		end
	end
	if #self._paints == 0 and self._tall > 0 and not self._making and next(self._parts) == nil then
		self:Rebuild()
	end
end

function Helmet.Fit(self: Helmet, tall: number, aspect: number)
	if math.abs(tall - self._tall) < 0.01 and math.abs(aspect - self._aspect) < 0.02 then
		return
	end
	self._tall, self._aspect = tall, aspect
	if self.Ready then
		self:Rebuild()
	end
end

local function threes(flat: { number }): { Vector3 }
	local out = table.create(#flat // 3)
	for k = 1, #flat // 3 do
		out[k] = Vector3.new(flat[k * 3 - 2], flat[k * 3 - 1], flat[k * 3])
	end
	return out
end

local function twos(flat: { number }): { Vector2 }
	local out = table.create(#flat // 2)
	for k = 1, #flat // 2 do
		out[k] = Vector2.new(flat[k * 2 - 1], flat[k * 2])
	end
	return out
end

local function partOf(piece: HelmetShape.Piece): MeshPart
	local mesh = AssetService:CreateEditableMesh()
	if not mesh then
		error("no room for an editable mesh", 0)
	end
	local ok, part = pcall(function(): MeshPart
		local kinds = {
			mesh:BatchAdd(Enum.MeshAttribute.Vertex, threes(piece.P)),
			mesh:BatchAdd(Enum.MeshAttribute.Normal, threes(piece.N)),
			mesh:BatchAdd(Enum.MeshAttribute.UV, twos(piece.UV)),
		}
		local strength = piece.A
		if strength then
			table.insert(kinds, mesh:BatchAdd(Enum.MeshAttribute.Color, table.create(#strength, Color3.new(1, 1, 1)), strength))
		end
		local faces
		for n, ids in kinds do
			local corners = table.create(#piece.F // 3)
			for f = 1, #piece.F // 3 do
				corners[f] = { ids[piece.F[f * 3 - 2]], ids[piece.F[f * 3 - 1]], ids[piece.F[f * 3]] }
			end
			if n == 1 then
				faces = mesh:BatchAdd(Enum.MeshAttribute.Face, corners)
			else
				mesh:BatchSetFaceAttributes(faces, corners)
			end
		end
		local result, content = AssetService:CreateDataModelContentAsync(Content.fromObject(mesh))
		if result ~= Enum.CreateContentResult.Success then
			error(`a mesh could not be baked: {result}`, 0)
		end
		return AssetService:CreateMeshPartAsync(content, PART)
	end)
	mesh:Destroy()
	if not ok then
		error(part, 0)
	end
	part.Name = piece.Name
	part.Anchored, part.CastShadow, part.DoubleSided = true, false, true
	part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
	part.Material = Enum.Material.SmoothPlastic
	return part
end

function Helmet.Rebuild(self: Helmet)
	if self.Failed or #self._paints > 0 then
		return
	end
	if self._making then
		self._again = true
		return
	end
	self._making, self._again = true, false
	self._trove:AddPromise(Promise.try(function()
		if not self._pane then
			self._pane = self:_image(PANE)
			self._looks.Web = Content.fromObject(self._pane)
		end
		local parts: { [string]: MeshPart } = {}
		for _, piece in HelmetShape.Make(self._settings, self._tall, self._aspect) do
			local part = partOf(piece)
			if piece.Name == "Lens" then
				part.Material, part.Color = Enum.Material.Glass, LENS
			else
				part.TextureContent = self._looks[piece.Look]
				part.Reflectance = 0 -- (as a metal it would mirror the sky, which is not in here)
				part.Transparency = if SEEN_THROUGH[piece.Look] then CLEAREST else 0
			end
			parts[piece.Name] = part
			if piece.Name == "Web" then -- what whitens the glass behind the web
				local film = part:Clone()
				film.TextureContent = Content.none
				film.Name, film.Color, film.Transparency = "Film", SILK, 1
				parts.Film = film
			elseif piece.Name == "Glass" then
				local fog = part:Clone()
				fog.Name, fog.Transparency = "Fog", 1
				fog.TextureContent = self._looks.Fog
				parts.Fog = fog
			end
		end
		return parts
	end)
		:andThen(function(parts)
			for _, part in self._parts do
				part:Destroy()
			end
			self._parts = parts
			for _, part in parts do
				part.CFrame = AWAY
				part.Parent = self._model
			end
			self.Ready = true
			self:Wear(0)
			self:_redraw()
		end)
		:catch(function(why)
			self:_fail(why)
		end)
		:finally(function()
			self._making = false
			if self._again then
				self:Rebuild()
			end
		end))
end

function Helmet.Place(self: Helmet, at: CFrame?)
	if at == nil and self._at == nil then
		return
	end
	self._at = at
	for _, part in self._parts do
		part.CFrame = at or AWAY
	end
end

function Helmet.Wear(self: Helmet, breath: number)
	local parts, settings = self._parts, self._settings
	if parts.Glass then
		parts.Glass.Transparency = math.max(CLEAREST, 1 - settings.Wear)
		parts.Lens.Transparency = 1 - settings.Thick
		parts.Fog.Transparency = 1 - settings.Fog * breath
	end
end

-- What of a line is on the picture (DrawLine takes nothing outside it); nil: nothing.
local function clip(from: Vector2, to: Vector2): (Vector2?, Vector2?)
	local way, first, last = to - from, 0, 1
	for _, e in { { from.X, way.X }, { from.Y, way.Y } } do
		local at, d = e[1], e[2]
		if math.abs(d) < 1e-6 then
			if at < 0 or at > PANE - 1 then
				return nil, nil
			end
		else
			local a, b = -at / d, (PANE - 1 - at) / d
			first, last = math.max(first, math.min(a, b)), math.min(last, math.max(a, b))
		end
	end
	if first >= last then
		return nil, nil
	end
	local low, high = Vector2.zero, Vector2.one * (PANE - 1)
	return (from + way * first):Max(low):Min(high), (from + way * last):Max(low):Min(high)
end

-- A line on the glass, in screen heights from its middle, y down, as many pixels thick as it must be.
function Helmet._line(self: Helmet, x0: number, y0: number, x1: number, y1: number, thick: number, color: Color3, alpha: number)
	local wide, high = HelmetShape.Pane(self._settings, self._tall, self._aspect)
	local across, down = self._tall * PANE / wide, self._tall * PANE / high -- pixels a screen height
	local from = Vector2.new(PANE / 2 + x0 * across, PANE / 2 + y0 * down)
	local to = Vector2.new(PANE / 2 + x1 * across, PANE / 2 + y1 * down)
	local way = to - from
	local side = if way.Magnitude > 1e-6 then Vector2.new(-way.Y, way.X).Unit else Vector2.xAxis
	local many = math.clamp(math.round(thick * (across + down) / 2), 1, 4)
	for k = 1, many do
		local off = side * (k - (many + 1) / 2)
		local a, b = clip(from + off, to + off)
		if a and b then
			self._pane:DrawLine(a, b, color, 1 - alpha, Enum.ImageCombineType.BlendSourceOver)
		end
	end
end

local CLEAR = Vector2.new(PANE, PANE)
function Helmet._redraw(self: Helmet)
	self._pane:DrawRectangle(Vector2.zero, CLEAR, Color3.new(1, 1, 1), 1, Enum.ImageCombineType.Overwrite)
	table.clear(self._drawn)
	self._share = 0
	for n = 1, self._cracks do
		for _, c in HelmetShape.Cracks(self._seed, n) do
			self:_line(c.X0, c.Y0, c.X1, c.Y1, c.Thick, CRACK, c.Alpha)
		end
	end
end

function Helmet.Crack(self: Helmet, seed: number, count: number)
	if self.Ready and (count ~= self._cracks or seed ~= self._seed) then
		self._cracks, self._seed = count, seed
		self:_redraw()
	end
end

function Helmet.Web(self: Helmet, strands: { any }, share: number, film: number)
	if not self.Ready then
		return
	end
	local white = self._parts.Film
	if white then
		white.Transparency = 1 - film
	end
	if share == self._share then
		return
	end
	if share < self._share then -- some of it tore: what is left, again
		self:_redraw()
	end
	self._share = share
	if share <= 0 then
		return
	end
	local drawn = self._drawn
	for k, s in strands do
		local part, was = WebVeil.Part(s, share), drawn[k] or 0
		if part > was then
			drawn[k] = part
			local dx, dy = s.X1 - s.X0, s.Y1 - s.Y0
			self:_line(s.X0 + dx * was, s.Y0 + dy * was, s.X0 + dx * part, s.Y0 + dy * part, s.Thick, if s.Band then SILK else THREAD, s.Alpha)
		end
	end
end

function Helmet.Destroy(self: Helmet)
	self._trove:Destroy()
end

return Helmet
