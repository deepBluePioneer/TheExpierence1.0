--!strict
--[[
	Hatchling (client, visual only): a body for one spider of the swarm: the
	mechanical spider of Shared/Machines/SpiderFigure as plain parts, whole or
	with fewer of them (Shared/HatchlingPose), which nothing collides with. Its
	shell is smooth meshes (Machines/SkinMesh); until those are made, or where
	they can't be, it is parts as well.
	HatchlingController keeps a pool of these and lends one to each spider that
	can be seen, so none is made anew in a fight.

	  Hatchling.new(detail, parent) -> Hatchling   detail: 1 whole to 3 plainest
	  hatchling:Draw(seen, clock, settings, batch) as that one (SwarmWire's Seen) is now. clock: the swarm's; batch:
	                                               Machines/Body's, which the controller moves once for all
	  hatchling:Away(batch)                        out of sight, until it is lent again
	  hatchling.Id                                 whom it is lent to; HatchlingController's

	Patterns: component; object pool (the controller's).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Body = require(ReplicatedStorage.Source.Shared.Machines.Body)
local Figure = require(ReplicatedStorage.Source.Shared.Machines.Figure)
local Shell = require(ReplicatedStorage.Source.Shared.Machines.Shell)
local Skin = require(ReplicatedStorage.Source.Shared.Machines.Skin)
local SkinMesh = require(ReplicatedStorage.Source.Shared.Machines.SkinMesh)
local HatchlingPose = require(ReplicatedStorage.Source.Shared.HatchlingPose)
local SwarmWire = require(ReplicatedStorage.Source.Shared.SwarmWire)

local Hatchling = {}
Hatchling.__index = Hatchling

export type Hatchling = typeof(setmetatable(
	{} :: {
		Id: number?,
		Detail: number,
		_parent: Instance,
		_model: Model?,
		_body: Body.Body?,
		_list: { Figure.Part }?,
		_skin: SkinMesh.SkinMesh?,
	},
	Hatchling
))

local place = table.create(12, 0) -- what it is worked out in: one will do for all of them

function Hatchling.new(detail: number, parent: Instance): Hatchling
	local self = setmetatable({}, Hatchling) :: Hatchling
	self.Detail = detail
	self._parent = parent
	return self
end

function Hatchling.Draw(self: Hatchling, seen: SwarmWire.Seen, clock: number, settings: any, batch: Body.Batch)
	local input = HatchlingPose.Shared(seen.Phase, seen.Since, seen.Moving, clock, seen.Id)
	HatchlingPose.Place(seen.X, seen.Y, seen.Z, seen.NX, seen.NY, seen.NZ, seen.FX, seen.FY, seen.FZ, place)
	local size, damage, skin = seen.Size * (seen.Grown or 1), math.floor(settings.Damage), self._skin
	local smooth = settings.Skin.Smooth and damage == 0 and skin ~= nil and skin.Ready
	local list = HatchlingPose.Parts(self.Detail, input, place, size, if smooth then Shell.HIDES else damage, self._list)
	self._list = list
	if smooth then
		Skin.Bare(HatchlingPose.Defs[self.Detail], list)
	end
	if skin then
		skin:Show(smooth)
		if smooth then
			skin:Draw(input, place, HatchlingPose.Scale(size), batch)
		end
	end
	local body = self._body
	if not body then
		local model = Instance.new("Model")
		model.Name = "Hatchling" .. self.Detail
		body = Body.new(list, model)
		model.Parent = self._parent
		self._model, self._body = model, body
		local fine = HatchlingPose.Skin(self.Detail, settings)
		self._skin = if fine then SkinMesh.new(HatchlingPose.Defs[self.Detail], fine, model) else nil
	end
	(body :: Body.Body):Draw(list, settings.Eye, batch)
end

function Hatchling.Away(self: Hatchling, batch: Body.Batch)
	if self._body then
		self._body:Away(batch)
	end
	if self._skin then
		self._skin:Away(batch)
	end
end

function Hatchling.Destroy(self: Hatchling)
	if self._skin then
		self._skin:Destroy()
	end
	if self._model then
		self._model:Destroy()
	end
	self._model, self._body, self._skin = nil, nil, nil
end

return Hatchling
