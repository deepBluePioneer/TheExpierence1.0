--!strict
--[[
	Mascot (client, visual only): one of the Theater's cast, drawn on this
	screen: a mechanical figure of Shared/Machines (DodoFigure, OwlFigure or
	MaestroFigure), as plain parts. The museum's Builder leaves an invisible
	root at its feet on the stage (a Part tagged Mascot, attribute Figure); this
	makes the figure's parts in a Model under it, the first time it is drawn,
	and poses them from a tape of its machine by Shared/Machines/Machine and
	Figure. It stays on its mark whatever the tape: nothing of it collides.

	  Step(tape, t, damage, moving)   every frame: t seconds into a tape. moving = false: it stands still, valves
	                                  shut (drawn so once, then left)
	  Root, At, Machine               its root, its feet, its machine (for its tapes)

	Patterns: component (one per tagged Part, made by MascotController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Body = require(ReplicatedStorage.Source.Shared.Machines.Body)
local Figure = require(ReplicatedStorage.Source.Shared.Machines.Figure)
local Machine = require(ReplicatedStorage.Source.Shared.Machines.Machine)

-- The cast, by the name a root gives (attribute Figure).
local FIGURES: { [string]: any } = {
	Dodo = require(ReplicatedStorage.Source.Shared.Machines.DodoFigure),
	Owl = require(ReplicatedStorage.Source.Shared.Machines.OwlFigure),
	Maestro = require(ReplicatedStorage.Source.Shared.Machines.MaestroFigure),
}

local Mascot = {}
Mascot.__index = Mascot

export type Mascot = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		At: Vector3,
		Machine: Machine.Machine,
		_def: any,
		_scale: number,
		_input: { number },
		_place: { number },
		_list: { Figure.Part }?,
		_body: Body.Body?,
		_model: Model?,
		_still: number?, -- the damage it was drawn at, standing still
	},
	Mascot
))

function Mascot.new(root: BasePart): Mascot?
	local def = FIGURES[root:GetAttribute("Figure") :: any]
	if not def then
		return nil
	end
	local self = setmetatable({}, Mascot) :: Mascot
	local look = root.CFrame.LookVector
	self.Root = root
	self.At = root.Position
	self.Machine = Machine.Of(def)
	self._def = def
	self._scale = 1 / def.Stud -- studs to a metre of its model
	self._input = table.create(Figure.Inputs(def), 0)
	self._place = Figure.Place(self.At.X, self.At.Y, self.At.Z, math.atan2(look.Z, look.X))
	return self
end

function Mascot.Step(self: Mascot, tape: string, t: number, damage: number, moving: boolean)
	if not moving and self._still == damage then
		return
	end
	local input = self._input
	if moving and self.Machine.Clip(tape) then
		self.Machine.Pose(tape, t, input) -- where the tape would carry it is left: it stays on its mark
		self._still = nil
	else
		self.Machine.Rest(input)
		self._still = damage
	end
	local list = Figure.Parts(self._def, input, self._place, self._scale, damage, self._list)
	self._list = list
	local body = self._body
	if not body then
		local model = Instance.new("Model")
		model.Name = "MascotBody"
		body = Body.new(list, model)
		model.Parent = self.Root
		self._model, self._body = model, body
	end
	(body :: Body.Body):Draw(list)
end

function Mascot.Destroy(self: Mascot)
	if self._model then
		self._model:Destroy()
	end
end

return Mascot
