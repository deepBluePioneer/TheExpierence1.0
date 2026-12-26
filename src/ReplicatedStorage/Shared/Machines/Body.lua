--!strict
--[[
	Body: a machine figure's Roblox parts. Figure says where every part of a
	figure is, as plain data (the level viewer draws the same list); this makes
	a Part for each and moves them. Roblox only: the level viewer never loads it.

	  Body.Make(part) -> BasePart       one part of Figure's list: anchored, it only shows (nothing walks into it)
	  Body.Build(list, parent) -> { BasePart }   one for each, named as Figure names them, where the list has them
	  Body.new(list, parent, found?) -> Body     found: the parts are in parent already (the server built them);
	                                             else they are made there
	  body:Draw(list, glow?, batch?)    moves, sizes, lights and hides them to match the list (only what changed).
	                                    glow: { r, g, b } a part that lights goes to, from dark. batch: they are
	                                    moved by Body.Move(batch), with those of others
	  Body.Batch() -> Batch             for many bodies in one frame: moving all at once costs less
	  Body.Move(batch)                  moves all that was drawn or put away with it, and empties it
	  body:Show(shown)                  all of them, shown or not
	  body:Away(batch?)                 out of sight until the next Draw, for less than Show costs (they are moved far off)
	  body.Parts, body.Lit              its parts, in the list's order; the first that lights (for a light to sit in)

	A "Rod" is a Cylinder, which lies along its X: its CFrame's X is the part's
	Up. A "Ball" that is not round, and a rod that is not, are a Part with a
	mesh as big as it is.
]]

local Workspace = game:GetService("Workspace")

local Figure = require(script.Parent.Figure)

local AWAY = CFrame.new(0, 20000, 0) -- where nobody ever sees them
local DARK = Color3.new(0.08, 0.1, 0.07) -- a part that lights, unlit
local MATERIALS: { [string]: Enum.Material } = { Plastic = Enum.Material.SmoothPlastic, Metal = Enum.Material.Metal, Neon = Enum.Material.Neon }

local Body = {}
Body.__index = Body

export type Body = typeof(setmetatable(
	{} :: {
		Parts: { BasePart },
		Lit: BasePart?,
		_last: { number }, -- where each was put: At, Up and Right, 9 numbers a part
		_sizes: { number }, -- 3 numbers a part
		_glow: { number },
		_shade: { number },
		_gone: { boolean },
		_own: Batch,
		_shown: boolean,
		_made: boolean,
	},
	Body
))

export type Batch = { Parts: { BasePart }, To: { CFrame } }

local function color(c: { number }): Color3
	return Color3.new(math.clamp(c[1], 0, 1), math.clamp(c[2], 0, 1), math.clamp(c[3], 0, 1))
end

local function sizeOf(p: Figure.Part): Vector3
	local s = p.Size
	return if p.Shape == "Rod" then Vector3.new(s[2], s[1], s[3]) else Vector3.new(s[1], s[2], s[3])
end

local function frameOf(p: Figure.Part): CFrame
	local at = Vector3.new(p.At[1], p.At[2], p.At[3])
	local right, up = Vector3.new(p.Right[1], p.Right[2], p.Right[3]), Vector3.new(p.Up[1], p.Up[2], p.Up[3])
	return if p.Shape == "Rod" then CFrame.fromMatrix(at, up, right) else CFrame.fromMatrix(at, right, up)
end

function Body.Make(p: Figure.Part): BasePart
	local part: any = Instance.new(if p.Shape == "Wedge" then "WedgePart" else "Part")
	part.Name = p.Name
	part.Anchored = true
	part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
	part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
	part.Material = if p.Glow ~= nil then Enum.Material.SmoothPlastic else MATERIALS[p.Mat] or Enum.Material.SmoothPlastic
	part.Color = if p.Glow ~= nil then DARK else color(p.Color)
	part.CastShadow = false
	local s = p.Size
	if p.Shape == "Ball" then
		if math.abs(s[1] - s[2]) < 0.04 * s[1] and math.abs(s[1] - s[3]) < 0.04 * s[1] then
			part.Shape = Enum.PartType.Ball
		else
			local round = Instance.new("SpecialMesh") -- an ellipsoid as big as the part
			round.MeshType = Enum.MeshType.Sphere
			round.Parent = part
		end
	elseif p.Shape == "Rod" then
		part.Shape = Enum.PartType.Cylinder
	end
	part.Size = sizeOf(p)
	part.CFrame = frameOf(p)
	return part
end

function Body.Build(list: { Figure.Part }, parent: Instance): { BasePart }
	local parts = table.create(#list)
	for k, p in list do
		local part = Body.Make(p)
		part.Parent = parent
		parts[k] = part
	end
	return parts
end

function Body.new(list: { Figure.Part }, parent: Instance, found: boolean?): Body
	local self = setmetatable({}, Body) :: Body
	self._made = not found
	if found then
		self.Parts = table.create(#list)
		for k, p in list do
			local part = parent:FindFirstChild(p.Name)
			if part and part:IsA("BasePart") then
				self.Parts[k] = part
			end
		end
	else
		self.Parts = Body.Build(list, parent)
	end
	self._last = table.create(#list * 9, math.huge)
	self._sizes = table.create(#list * 3, math.huge)
	self._glow, self._shade, self._gone = {}, {}, {}
	self._own = Body.Batch()
	self._shown = true
	for k, p in list do
		if p.Glow ~= nil and self.Parts[k] and not self.Lit then
			self.Lit = self.Parts[k]
		end
	end
	return self
end

function Body.Batch(): Batch
	return { Parts = {}, To = {} }
end

function Body.Move(batch: Batch)
	if #batch.Parts > 0 then
		Workspace:BulkMoveTo(batch.Parts, batch.To, Enum.BulkMoveMode.FireCFrameChanged)
		table.clear(batch.Parts)
		table.clear(batch.To)
	end
end

function Body.Draw(self: Body, list: { Figure.Part }, glow: { number }?, batch: Batch?)
	local parts, last, sizes = self.Parts, self._last, self._sizes
	local into = batch or self._own
	local moved, to = into.Parts, into.To
	for k, p in list do
		local part = parts[k]
		if not part then
			continue
		end
		if self._gone[k] ~= p.Gone then
			self._gone[k] = p.Gone
			part.Transparency = if p.Gone then 1 else 0
		end
		if p.Gone then
			continue
		end
		local at, up, right, n = p.At, p.Up, p.Right, (k - 1) * 9
		if
			math.abs(last[n + 1] - at[1]) > 1e-4
			or math.abs(last[n + 2] - at[2]) > 1e-4
			or math.abs(last[n + 3] - at[3]) > 1e-4
			or math.abs(last[n + 4] - up[1]) > 1e-4
			or math.abs(last[n + 5] - up[2]) > 1e-4
			or math.abs(last[n + 6] - up[3]) > 1e-4
			or math.abs(last[n + 7] - right[1]) > 1e-4
			or math.abs(last[n + 8] - right[2]) > 1e-4
			or math.abs(last[n + 9] - right[3]) > 1e-4
		then
			last[n + 1], last[n + 2], last[n + 3] = at[1], at[2], at[3]
			last[n + 4], last[n + 5], last[n + 6] = up[1], up[2], up[3]
			last[n + 7], last[n + 8], last[n + 9] = right[1], right[2], right[3]
			table.insert(moved, part)
			table.insert(to, frameOf(p))
		end
		local size, m = p.Size, (k - 1) * 3
		if
			math.abs(sizes[m + 1] - size[1]) > 1e-3
			or math.abs(sizes[m + 2] - size[2]) > 1e-3
			or math.abs(sizes[m + 3] - size[3]) > 1e-3
		then
			sizes[m + 1], sizes[m + 2], sizes[m + 3] = size[1], size[2], size[3]
			part.Size = sizeOf(p)
		end
		local shade = p.Shade
		if shade ~= nil and self._shade[k] ~= shade then
			self._shade[k] = shade
			part.Color = color(p.Color)
			part.Material = MATERIALS[p.Mat]
		end
		local lit = p.Glow
		if lit ~= nil and math.abs((self._glow[k] or -1) - lit) > 0.02 then
			self._glow[k] = lit
			local bright = if glow then color(glow) else color(p.Color)
			part.Color = DARK:Lerp(bright, math.clamp(lit, 0, 1))
			part.Material = if lit > 0.05 then Enum.Material.Neon else Enum.Material.SmoothPlastic
		end
	end
	if not batch then
		Body.Move(self._own)
	end
end

function Body.Show(self: Body, shown: boolean)
	if self._shown == shown then
		return
	end
	self._shown = shown
	for k, part in self.Parts do
		part.Transparency = if shown and not self._gone[k] then 0 else 1
	end
	if not shown then
		table.clear(self._gone) -- so that Draw puts every one right again
	end
end

function Body.Away(self: Body, batch: Batch?)
	local into = batch or self._own
	local moved, to = into.Parts, into.To
	for _, part in self.Parts do
		table.insert(moved, part)
		table.insert(to, AWAY)
	end
	for n in self._last do
		self._last[n] = math.huge -- so that Draw puts every one right again
	end
	if not batch then
		Body.Move(self._own)
	end
end

function Body.Destroy(self: Body)
	if self._made then
		for _, part in self.Parts do
			part:Destroy()
		end
	end
	table.clear(self.Parts)
end

return Body
