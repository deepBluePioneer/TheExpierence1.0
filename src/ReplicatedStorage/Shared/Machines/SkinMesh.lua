--!strict
--[[
	SkinMesh: a figure's Skin as Roblox MeshParts, made in code on this machine
	(EditableMesh): nothing is uploaded and nothing is loaded. Client only: the
	level viewer draws the same Skin itself.

	Whole, a figure's meshes are baked (opaque content of this session), once for
	every kind of figure and one kind at a time, and each figure has copies: that costs no editable
	memory. The spiders and the eggs have only those. The first time one burns it gets meshes of its own that can change,
	one a frame, and fire eats into those.

	A device has little memory for these. One that may still grow counts as if it
	were full, so there is room for about seven (in Studio's client): only one
	is open at a time, while it is baked. One read back from what was baked, of fixed size,
	counts for what it holds: 57 of 2,600 triangles. It can't lose a triangle, so one
	that is gone has its three corners put in one point. Baking puts points and
	triangles in another order: each point carries its number (as its UV, which nothing shows).
	A published game may use editable meshes only while "Allow Mesh / Image APIs" is on (Experience Settings, Security).
	Where one can't be made Failed is set, and the figure is drawn without.

	  SkinMesh.Warm(def, settings)         bakes it now, so that the first one that needs it does not wait
	  SkinMesh.new(def, settings, parent, burn?) -> SkinMesh | nil     settings: a config's Skin; burn: MascotConfig.Burn, for
	                                       one that burns; nil: that figure has no Skin
	  .Ready, .Failed                      its parts are there; they can't be made
	  :Draw(input, place, scale, batch?)   where they are now (as Figure.Parts has them; batch: Body's)
	  :Burn(burn, hot)                     burnt so far (hot: 0 to 1, how much of a fire there is on it). Less burnt than
	                                       before: whole again
	  :Busy() -> boolean                   Draw has more to do, though nothing of the figure changes
	  :Show(shown), :Away(batch?)          Away: out of sight until the next Draw, as Body's
	  :Biggest() -> BasePart | nil         the one with the most triangles, for a shadow
	  :Destroy()
]]

local AssetService = game:GetService("AssetService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Promise = require(ReplicatedStorage.Packages.promise)

local Body = require(script.Parent.Body)
local Figure = require(script.Parent.Figure)
local Skin = require(script.Parent.Skin)

local FIRST = 0.05 -- the burn at which the first of one goes that has no settings for it
local PART = { CollisionFidelity = Enum.CollisionFidelity.Box }

type Open = { Mesh: EditableMesh, Points: { number }, Colors: { number }, Faces: { number }, Worn: Skin.Worn }

local SkinMesh = {}
SkinMesh.__index = SkinMesh

export type SkinMesh = typeof(setmetatable(
	{} :: {
		Ready: boolean,
		Failed: boolean,
		_name: string,
		_fire: any, -- MascotConfig.Burn
		_skin: Skin.Skin,
		_scale: number, -- studs to a metre in its meshes
		_parent: Instance,
		_baked: { MeshPart },
		_model: Model?,
		_body: Body.Body?,
		_list: { Figure.Part }?,
		_open: { Open },
		_opening: boolean,
		_burn: number,
		_shown: boolean,
	},
	SkinMesh
))

-- Its meshes baked, one part to each: a promise, the same one for every figure of a kind.
local whole: { [any]: any } = {}
local told: { [string]: boolean } = {}
local queue: any = Promise.resolve() -- one figure's after another's: few may be open at once

local function vectors(flat: { number }, scale: number): { Vector3 }
	local out = table.create(#flat // 3)
	for k = 1, #flat // 3 do
		out[k] = Vector3.new(flat[k * 3 - 2], flat[k * 3 - 1], flat[k * 3]) * scale
	end
	return out
end

local function shade(c: { number }, k: number): Color3
	return Color3.new(math.clamp(c[k * 3 - 2], 0, 1), math.clamp(c[k * 3 - 1], 0, 1), math.clamp(c[k * 3], 0, 1))
end

-- Point k's number, as a UV: small whole numbers, which come back exactly.
local function numbered(k: number): Vector2
	return Vector2.new(k % 128, k // 128)
end

-- One mesh, as content that can't be changed. Errors where a device has no room for it.
local function baked(mesh: Skin.Mesh, scale: number): Content
	local made = AssetService:CreateEditableMesh()
	if not made then
		error("no room for an editable mesh", 0)
	end
	local ok, content = pcall(function(): Content
		local count = #mesh.P // 3
		local tints, numbers = table.create(count), table.create(count)
		for k = 1, count do
			tints[k], numbers[k] = shade(mesh.C, k), numbered(k)
		end
		local kinds = {
			made:BatchAdd(Enum.MeshAttribute.Vertex, vectors(mesh.P, scale)),
			made:BatchAdd(Enum.MeshAttribute.Normal, vectors(mesh.N, 1)),
			made:BatchAdd(Enum.MeshAttribute.Color, tints, table.create(count, 1)),
			made:BatchAdd(Enum.MeshAttribute.UV, numbers),
		}
		local faces
		for n, ids in kinds do
			local corners = table.create(#mesh.F // 3)
			for f = 1, #mesh.F // 3 do
				corners[f] = { ids[mesh.F[f * 3 - 2]], ids[mesh.F[f * 3 - 1]], ids[mesh.F[f * 3]] }
			end
			if n == 1 then
				faces = made:BatchAdd(Enum.MeshAttribute.Face, corners)
			else
				made:BatchSetFaceAttributes(faces, corners)
			end
		end
		local result, out = AssetService:CreateDataModelContentAsync(Content.fromObject(made))
		if result ~= Enum.CreateContentResult.Success then
			error(`a mesh could not be baked: {result}`, 0)
		end
		return out
	end)
	made:Destroy()
	if not ok then
		error(content, 0)
	end
	return content
end

local function key(a: number, b: number, c: number): number
	local low, high = math.min(a, b, c), math.max(a, b, c)
	return (low * 65536 + (a + b + c - low - high)) * 65536 + high
end

-- A baked mesh again, to change: with its points, their colours and its triangles found by their numbers.
local function edit(mesh: Skin.Mesh, content: Content): Open
	local made = AssetService:CreateEditableMeshAsync(content, { FixedSize = true })
	if not made then
		error("no room for an editable mesh", 0)
	end
	local ok, open = pcall(function(): Open
		local number: { [number]: number } = {}
		local uvs = made:GetUVs()
		for n, uv in made:BatchGetValues(uvs) do
			number[uvs[n]] = math.round(uv.X) + 128 * math.round(uv.Y)
		end
		local place: { [number]: number } = {}
		for f = 1, #mesh.F // 3 do
			place[key(mesh.F[f * 3 - 2], mesh.F[f * 3 - 1], mesh.F[f * 3])] = f
		end
		local count = #mesh.P // 3
		local points, colors, faces = table.create(count, 0), table.create(count, 0), table.create(#mesh.F // 3, 0)
		local all = made:GetFaces()
		local tints, numbers = made:BatchGetFaceAttributes(Enum.MeshAttribute.Color, all), made:BatchGetFaceAttributes(Enum.MeshAttribute.UV, all)
		for n, corners in made:BatchGetFaceAttributes(Enum.MeshAttribute.Vertex, all) do
			local k = {}
			for c = 1, 3 do
				k[c] = number[numbers[n][c]]
				points[k[c]], colors[k[c]] = corners[c], tints[n][c]
			end
			faces[place[key(k[1], k[2], k[3])]] = all[n]
		end
		if table.find(points, 0) or table.find(faces, 0) then
			error("a baked mesh lost some of its points", 0)
		end
		return { Mesh = made, Points = points, Colors = colors, Faces = faces, Worn = Skin.Whole(mesh) }
	end)
	if not ok then
		made:Destroy()
		error(open, 0)
	end
	return open
end

local function partOf(content: Content): MeshPart
	local part = AssetService:CreateMeshPartAsync(content, PART)
	part.Anchored = true
	part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
	part.CastShadow = false
	part.DoubleSided = true -- you see into it through its holes
	part.Material = Enum.Material.SmoothPlastic
	part.Color = Color3.new(1, 1, 1) -- (its points have the colours)
	return part
end

-- Its meshes baked, one part to each.
local function bake(def: any, skin: Skin.Skin, scale: number): any
	local old = whole[def]
	if old then
		return old
	end
	local made = queue:andThen(function()
		local parts = {}
		for n, mesh in skin.Meshes do
			local part = partOf(baked(mesh, scale))
			part.Name = "P" .. n
			parts[n] = part
		end
		return parts
	end)
	whole[def] = made
	queue = made:catch(function() end)
	return made
end

function SkinMesh.Warm(def: any, settings: any)
	local skin = Skin.Of(def, settings, FIRST)
	if skin then
		bake(def, skin, 1 / def.Stud):catch(function() end) -- (whoever needs it says so)
	end
end

function SkinMesh.new(def: any, settings: any, parent: Instance, burn: any?): SkinMesh?
	local skin = Skin.Of(def, settings, if burn then burn.First else FIRST)
	if not skin then
		return nil
	end
	local self = setmetatable({}, SkinMesh) :: SkinMesh
	self.Ready, self.Failed = false, false
	self._name, self._fire, self._skin, self._scale, self._baked, self._parent = def.Name, burn, skin, 1 / def.Stud, {}, parent
	self._open, self._opening, self._burn, self._shown = {}, false, 0, false
	bake(def, skin, self._scale)
		:andThen(function(parts)
			if self.Failed then
				return -- destroyed meanwhile
			end
			local model = Instance.new("Model")
			model.Name = "Skin"
			self._baked = parts
			for _, part in parts do
				part:Clone().Parent = model
			end
			model.Parent = if self._shown then parent else nil
			self._model = model
			self.Ready = true
		end)
		:catch(function(why)
			self:_fail(why)
		end)
	return self
end

function SkinMesh._fail(self: SkinMesh, why: any)
	if not self.Failed and not told[self._name] then
		told[self._name] = true -- (once for all of a kind)
		warn(`SkinMesh: {self._name} keeps its plain shell: {why}`)
	end
	self.Failed, self.Ready = true, false
	self:_close()
	if self._model then
		self._model:Destroy()
		self._model, self._body = nil, nil
	end
end

function SkinMesh._close(self: SkinMesh)
	for _, open in self._open do
		open.Mesh:Destroy()
	end
	table.clear(self._open)
end

-- Mesh n of its own, in the part that showed the baked one.
function SkinMesh._change(self: SkinMesh, n: number)
	self._opening = true
	Promise.try(function()
		local open = edit(self._skin.Meshes[n], self._baked[n].MeshContent)
		local ok, part = pcall(partOf, Content.fromObject(open.Mesh))
		local model = self._model
		if not ok or not model then
			open.Mesh:Destroy()
			error(if ok then "it is gone" else part, 0)
		end
		(model:FindFirstChild("P" .. n) :: MeshPart):ApplyMesh(part)
		part:Destroy()
		self._open[n] = open
	end)
		:catch(function(why)
			if self._model then
				self:_fail(why)
			end
		end)
		:finally(function()
			self._opening = false
		end)
end

-- As if it had never burnt: the baked ones again.
function SkinMesh._mend(self: SkinMesh, model: Model)
	for n in self._open do
		(model:FindFirstChild("P" .. n) :: MeshPart):ApplyMesh(self._baked[n])
	end
	self:_close()
end

function SkinMesh.Draw(self: SkinMesh, input: { number }, place: { number }, scale: number, batch: Body.Batch?)
	local model = self._model
	if not self.Ready or not model then
		return
	end
	local list = Figure.Parts(self._skin.Boxes, input, place, scale, 0, self._list)
	self._list = list
	local body = self._body or Body.new(list, model, true)
	self._body = body
	body:Draw(list, nil, batch)
end

function SkinMesh.Burn(self: SkinMesh, burn: number, hot: number)
	local model = self._model
	if not self.Ready or not model or self._opening then
		return
	end
	if burn < self._burn - 1e-3 then
		self:_mend(model)
	end
	self._burn = burn
	if burn <= 0 then
		return
	end
	if #self._open < #self._skin.Meshes then
		self:_change(#self._open + 1)
	end
	for n, open in self._open do
		self:_eat(self._skin.Meshes[n], open, burn, hot)
	end
end

-- What fire did to one since it was last drawn.
function SkinMesh._eat(self: SkinMesh, mesh: Skin.Mesh, open: Open, burn: number, hot: number)
	local worn, made = open.Worn, open.Mesh
	local dead = worn.Dead
	if not Skin.Burn(mesh, worn, self._fire, burn, hot) then
		return
	end
	if worn.Dead > dead then
		local at = open.Points[1]
		local nowhere = { at, at, at }
		made:BatchSetFaceAttributes(table.move(open.Faces, dead + 1, worn.Dead, 1, {}), table.create(worn.Dead - dead, nowhere))
	end
	local ids, to = {}, {} :: { any }
	for n, k in worn.Moved do
		ids[n], to[n] = open.Points[k], Vector3.new(worn.P[k * 3 - 2], worn.P[k * 3 - 1], worn.P[k * 3]) * self._scale
	end
	if #ids > 0 then
		made:BatchSetValues(ids, to)
	end
	ids, to = {}, {}
	for n, k in worn.Shaded do
		ids[n], to[n] = open.Colors[k], shade(worn.C, k)
	end
	if #ids > 0 then
		made:BatchSetValues(ids, to)
	end
end

function SkinMesh.Show(self: SkinMesh, shown: boolean)
	if self._shown == shown then
		return
	end
	self._shown = shown
	if self._model then
		self._model.Parent = if shown then self._parent else nil
	end
end

function SkinMesh.Away(self: SkinMesh, batch: Body.Batch?)
	if self._body then
		self._body:Away(batch)
	end
end

function SkinMesh.Biggest(self: SkinMesh): BasePart?
	local best, most = 1, 0
	for n, mesh in self._skin.Meshes do
		if #mesh.F > most then
			best, most = n, #mesh.F
		end
	end
	return if self._model then self._model:FindFirstChild("P" .. best) :: BasePart? else nil
end

-- Whether Draw has more to do, though nothing of the figure changes.
function SkinMesh.Busy(self: SkinMesh): boolean
	local last = self._open[#self._skin.Meshes]
	return self.Ready and self._burn > 0 and (last == nil or last.Worn.Burn < self._burn)
end

function SkinMesh.Destroy(self: SkinMesh)
	self.Ready, self.Failed = false, true
	self:_close()
	if self._model then
		self._model:Destroy()
		self._model, self._body = nil, nil
	end
end

return SkinMesh
