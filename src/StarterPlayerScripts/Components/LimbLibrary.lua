--!strict
--[[
	LimbLibrary (client, visual only)

	Collects body parts from every folder tagged Tags.LimbDonor (one folder per
	character in ReplicatedStorage.Assets.LimbDonors, holding that character's
	Head, arm and leg parts) and hands out pooled clones of them.

	Patterns: object pool keyed by template; tag-driven (donors can be added
	or removed at any time, Changed fires so worms can rebuild).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Tags = require(ReplicatedStorage.Source.Tags)

local ARM_SIDES = { { "LeftUpperArm", "LeftLowerArm", "LeftHand" }, { "RightUpperArm", "RightLowerArm", "RightHand" } }
local LEG_SIDES = { { "LeftUpperLeg", "LeftLowerLeg", "LeftFoot" }, { "RightUpperLeg", "RightLowerLeg", "RightFoot" } }
local PARKED = CFrame.new(0, -10000, 0)

-- One limb as a chain of templates, shoulder/hip first.
export type LimbChain = { BasePart } -- { Upper, Lower, HandOrFoot }

export type Donor = {
	Name: string,
	Head: BasePart?,
	Arms: { LimbChain },
	Legs: { LimbChain },
}

local LimbLibrary = {}
LimbLibrary.__index = LimbLibrary

type LibraryData = {
	Donors: { Donor },
	Changed: any, -- Signal
	_folder: Instance,
	_free: { [BasePart]: { BasePart } }, -- template -> parked clones
	_templateOf: { [BasePart]: BasePart }, -- clone -> template
	_meshScale: { [BasePart]: Vector3 }, -- template -> original SpecialMesh scale
	_skin: Skin?,
	_trove: any,
}

export type Skin = { Material: Enum.Material, Variant: string, Color: Color3 }

export type LimbLibrary = typeof(setmetatable({} :: LibraryData, LimbLibrary))

local function readChain(folder: Instance, names: { string }): LimbChain?
	local chain = {}
	for _, name in names do
		local part = folder:FindFirstChild(name)
		if not (part and part:IsA("BasePart")) then
			return nil
		end
		table.insert(chain, part)
	end
	return chain
end

local function readDonor(folder: Instance): Donor
	local head = folder:FindFirstChild("Head")
	local donor: Donor = {
		Name = folder.Name,
		Head = if head and head:IsA("BasePart") then head else nil,
		Arms = {},
		Legs = {},
	}
	for _, names in ARM_SIDES do
		local chain = readChain(folder, names)
		if chain then
			table.insert(donor.Arms, chain)
		end
	end
	for _, names in LEG_SIDES do
		local chain = readChain(folder, names)
		if chain then
			table.insert(donor.Legs, chain)
		end
	end
	return donor
end

function LimbLibrary.new(visualsFolder: Instance): LimbLibrary
	local trove = Trove.new()
	local self: LibraryData = {
		Donors = {},
		Changed = trove:Construct(Signal),
		_folder = visualsFolder,
		_free = {},
		_templateOf = {},
		_meshScale = {},
		_skin = nil,
		_trove = trove,
	}
	local library = setmetatable(self, LimbLibrary)

	local function refresh()
		table.clear(library.Donors)
		for _, folder in CollectionService:GetTagged(Tags.LimbDonor) do
			table.insert(library.Donors, readDonor(folder))
		end
		table.sort(library.Donors, function(a, b)
			return a.Name < b.Name -- same order on every client, so seeds pick the same parts
		end)
		library.Changed:Fire()
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.LimbDonor), refresh)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.LimbDonor), refresh)
	refresh()

	return library
end

-- Every piece but the heads wears this skin (a MaterialVariant), their own
-- textures cleared so it shows. Applies to clones made from now on and to
-- the ones already made.
function LimbLibrary.SetSkin(self: LimbLibrary, skin: Skin?)
	self._skin = skin
	for part, template in self._templateOf do
		self:_applySkin(part, template)
	end
end

function LimbLibrary._applySkin(self: LimbLibrary, part: BasePart, template: BasePart)
	local skin = self._skin
	if template.Name == "Head" then
		return -- heads keep their faces
	end
	if skin then
		part.Material = skin.Material
		part.MaterialVariant = skin.Variant
		part.Color = skin.Color
		if part:IsA("MeshPart") then
			part.TextureID = ""
		end
	else
		part.Material = template.Material
		part.MaterialVariant = template.MaterialVariant
		part.Color = template.Color
		if part:IsA("MeshPart") and template:IsA("MeshPart") then
			part.TextureID = template.TextureID
		end
	end
end

-- The skin the pieces wear now (nil: their own looks).
function LimbLibrary.GetSkin(self: LimbLibrary): Skin?
	return self._skin
end

function LimbLibrary.HasDonors(self: LimbLibrary): boolean
	return #self.Donors > 0
end

-- A pooled clone of `template`, scaled uniformly by `scale` (meshes included).
function LimbLibrary.Acquire(self: LimbLibrary, template: BasePart, scale: number, thickness: number): BasePart
	local free = self._free[template]
	local part = if free then table.remove(free) else nil
	if part == nil then
		part = template:Clone()
		local mesh = template:FindFirstChildOfClass("SpecialMesh")
		if mesh and self._meshScale[template] == nil then
			self._meshScale[template] = mesh.Scale
		end
		self._templateOf[part] = template
		self:_applySkin(part, template)
		part.Parent = self._folder
	end
	self:_scale(part, template, scale, thickness)
	return part
end

-- Re-sizes a part from Acquire (as Acquire would with these numbers).
function LimbLibrary.Rescale(self: LimbLibrary, part: BasePart, scale: number, thickness: number)
	local template = self._templateOf[part]
	if template then
		self:_scale(part, template, scale, thickness)
	end
end

function LimbLibrary._scale(self: LimbLibrary, part: BasePart, template: BasePart, scale: number, thickness: number)
	local size = template.Size
	part.Size = Vector3.new(size.X * scale * thickness, size.Y * scale, size.Z * scale * thickness)
	local mesh = part:FindFirstChildOfClass("SpecialMesh")
	local original = self._meshScale[template]
	if mesh and original and mesh.MeshType == Enum.MeshType.FileMesh then
		-- File meshes don't follow part size; scale them by hand.
		mesh.Scale = Vector3.new(original.X * scale * thickness, original.Y * scale, original.Z * scale * thickness)
	end
end


function LimbLibrary.Release(self: LimbLibrary, part: BasePart)
	local template = self._templateOf[part]
	if template == nil then
		part:Destroy()
		return
	end
	part.CFrame = PARKED
	local free = self._free[template]
	if free == nil then
		free = {}
		self._free[template] = free
	end
	table.insert(free, part)
end

function LimbLibrary.Destroy(self: LimbLibrary)
	for part in self._templateOf do
		part:Destroy()
	end
	table.clear(self._templateOf)
	table.clear(self._free)
	self._trove:Destroy()
end

return LimbLibrary
