--!strict
--[[
	WebCover (client): the spider web over one painting (a component on each
	Tags.Carryable root). A Decal over the artwork's own, so the artwork is
	never changed.

	Untouched paintings share one of the WebImages. The first wipe (this
	player's, or another's arriving as the root's WebMask attribute) gives the
	painting its own copy, which is then erased where the cloth went. When Web
	stops being "Webbed" the rest fades away.

	  :Wipe(ax, ay, bx, by, radius)   this player's stroke, drawn at once
	  :Share()                        how much is wiped off, 0..1
	  :Reconcile()                    put back anything the server didn't accept
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local TweenService = game:GetService("TweenService")

local Trove = require(ReplicatedStorage.Packages.Trove)
local WebMask = require(ReplicatedStorage.Source.Shared.WebMask)

local FADE = TweenInfo.new(0.6, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
local SETTLE = 1.5 -- seconds after this player's last wipe before the server's mask may put web back

local WebCover = {}
WebCover.__index = WebCover

export type WebCover = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		Canvas: BasePart?,
		_trove: any,
		_base: EditableImage?,
		_resolution: number,
		_image: EditableImage?,
		_decal: Decal?,
		_mask: buffer,
		_wipedAt: number,
	},
	WebCover
))

local function hash(text: string): number
	local h = 0
	for i = 1, #text do
		h = (h * 31 + string.byte(text, i)) % 1000003
	end
	return h
end

function WebCover.new(root: BasePart, images: { EditableImage }?, resolution: number): WebCover
	local id = tostring(root:GetAttribute("CarryId"))
	local self = setmetatable({
		Root = root,
		Canvas = nil,
		_trove = Trove.new(),
		_base = if images then images[hash(id) % #images + 1] else nil,
		_resolution = resolution,
		_image = nil,
		_decal = nil,
		_mask = WebMask.New(),
		_wipedAt = -math.huge,
	}, WebCover) :: any
	local holder = root.Parent
	if holder then
		-- The canvas can stream in after the frame.
		self._trove:Connect(holder.DescendantAdded, function(child: Instance)
			if child.Name == "Canvas" and child:IsA("BasePart") then
				self:_cover(child)
			end
		end)
		local canvas = holder:FindFirstChild("Canvas", true)
		if canvas and canvas:IsA("BasePart") then
			self:_cover(canvas)
		end
	end
	self._trove:Connect(root:GetAttributeChangedSignal("Web"), function()
		if not self:_webbed() then
			self:_fade()
		end
	end)
	self._trove:Connect(root:GetAttributeChangedSignal("WebMask"), function()
		self:_followServer()
	end)
	return self
end

function WebCover._webbed(self: WebCover): boolean
	local web = self.Root:GetAttribute("Web")
	return web == nil or web == "Webbed"
end

function WebCover._cover(self: WebCover, canvas: BasePart)
	self.Canvas = canvas
	if not self:_webbed() or self._base == nil then
		return
	end
	if self._decal then
		self._decal:Destroy()
	end
	local decal = self._trove:Add(Instance.new("Decal"))
	decal.Name = "SpiderWeb"
	decal.Face = Enum.NormalId.Front
	decal.ZIndex = 5 -- over the artwork
	decal.ColorMapContent = Content.fromObject(self._image or self._base :: EditableImage)
	decal.Parent = canvas
	self._decal = decal
	self:_followServer()
end

-- This painting's own copy of its web, in the painting's proportions.
function WebCover._own(self: WebCover): EditableImage?
	if self._image or self._base == nil or self.Canvas == nil then
		return self._image
	end
	local size = self.Canvas.Size
	local long = math.max(size.X, size.Y)
	local pixels = Vector2.new(
		math.max(16, math.round(self._resolution * size.X / long)),
		math.max(16, math.round(self._resolution * size.Y / long))
	)
	local base = self._base :: EditableImage
	local ok, image = pcall(function()
		local copy = AssetService:CreateEditableImage({ Size = pixels })
		copy:DrawImageTransformed(Vector2.zero, pixels / base.Size, 0, base, {
			CombineType = Enum.ImageCombineType.Overwrite,
			PivotPoint = Vector2.zero,
		})
		return copy
	end)
	if not ok or image == nil then
		return nil -- out of image memory: progress still counts, it just isn't drawn
	end
	self._image = image
	self._trove:Add(image, "Destroy") -- (Trove only knows Instances by itself)
	if self._decal then
		self._decal.ColorMapContent = Content.fromObject(image)
	end
	return image
end

local function erase(image: EditableImage, at: Vector2, radius: number)
	image:DrawCircle(at, math.max(1, math.round(radius)), Color3.new(1, 1, 1), 1, Enum.ImageCombineType.Overwrite)
end

function WebCover.Wipe(self: WebCover, ax: number, ay: number, bx: number, by: number, radius: number)
	local canvas = self.Canvas
	if canvas == nil or not self:_webbed() then
		return
	end
	local spanX, spanY = WebMask.Span(canvas.Size.X, canvas.Size.Y)
	WebMask.Wipe(self._mask, ax, ay, bx, by, spanX, spanY, radius)
	self._wipedAt = os.clock()
	local image = self:_own()
	if image then
		local from, to = Vector2.new(ax, ay) * image.Size, Vector2.new(bx, by) * image.Size
		local pixels = radius * image.Size.X / spanX
		local steps = math.clamp(math.ceil((to - from).Magnitude / math.max(pixels * 0.3, 1)), 1, 60)
		for i = 0, steps do
			erase(image, from:Lerp(to, i / steps), pixels)
		end
	end
end

function WebCover._eraseCell(self: WebCover, image: EditableImage, index: number)
	local cell = image.Size / WebMask.Size
	local at = Vector2.new(index % WebMask.Size + 0.5, index // WebMask.Size + 0.5) * cell
	erase(image, at, math.max(cell.X, cell.Y) * 0.8)
end

-- Cells other players wiped (or that were wiped before this client saw the painting).
function WebCover._followServer(self: WebCover)
	local text = self.Root:GetAttribute("WebMask")
	if text == nil or not self:_webbed() then
		return
	end
	local theirs = WebMask.Decode(text)
	local image: EditableImage? = nil
	for index = 0, WebMask.Cells - 1 do
		if buffer.readu8(theirs, index) == 1 and buffer.readu8(self._mask, index) == 0 then
			buffer.writeu8(self._mask, index, 1)
			image = image or self:_own()
			if image then
				self:_eraseCell(image, index)
			end
		end
	end
	self:Settle()
end

-- Once the last strokes have had time to come back: web the server didn't count
-- as wiped (a wipe faster than WipeSpeed) shows again, so it can be found.
function WebCover.Settle(self: WebCover)
	if os.clock() - self._wipedAt > SETTLE then
		self:Reconcile()
	end
end

function WebCover.Reconcile(self: WebCover)
	if not self:_webbed() then
		return
	end
	local theirs = WebMask.Decode(self.Root:GetAttribute("WebMask"))
	local extra = false
	for index = 0, WebMask.Cells - 1 do
		if buffer.readu8(self._mask, index) == 1 and buffer.readu8(theirs, index) == 0 then
			extra = true
			break
		end
	end
	if not extra then
		return
	end
	if self._image then
		self._trove:Remove(self._image)
		self._image = nil
	end
	self._mask = theirs
	local image = self:_own()
	if image then
		for index = 0, WebMask.Cells - 1 do
			if buffer.readu8(theirs, index) == 1 then
				self:_eraseCell(image, index)
			end
		end
	end
end

function WebCover.Share(self: WebCover): number
	return if self:_webbed() then WebMask.Share(self._mask) else 1
end

function WebCover._fade(self: WebCover)
	local decal = self._decal
	if decal == nil then
		return
	end
	self._decal = nil
	local tween = self._trove:Add(TweenService:Create(decal, FADE, { Transparency = 1 }), "Cancel")
	self._trove:Connect(tween.Completed, function()
		self._trove:Remove(decal)
		if self._image then
			self._trove:Remove(self._image)
			self._image = nil
		end
	end)
	tween:Play()
end

-- Call back when an attribute of the painting changes, for as long as the cover lives.
function WebCover.Watch(self: WebCover, attribute: string, callback: () -> ())
	self._trove:Connect(self.Root:GetAttributeChangedSignal(attribute), callback)
end

-- Keep something (an effect on the canvas) no longer than the cover itself.
function WebCover.Add(self: WebCover, object: any)
	self._trove:Add(object)
end

function WebCover.Destroy(self: WebCover)
	self._trove:Destroy()
end

return WebCover
