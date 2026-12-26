--!strict
--[[
	Mascot (client, visual only): one of the Theater's cast, drawn on this
	screen: a mechanical figure of Shared/Machines (DodoFigure, OwlFigure or
	MaestroFigure), as plain parts. The museum's Builder leaves an invisible
	root at its feet (a Part tagged Mascot, attribute Figure), which the server
	moves (CastService); this makes the figure's parts in a Model under it, the
	first time it is drawn, and poses them from a tape of its machine by
	Shared/Machines/Machine and Figure. Nothing of it collides.

	It glides between the places the server sends. A tape that walks goes on as
	far as the figure does, not by the clock, so its feet keep to the floor
	whatever its speed; and one tape runs into the next over Blend seconds.
	The post it is docked to on the stage stays there (attribute Home).

	Its shell is smooth meshes that fire eats holes into (Shared/Machines/SkinMesh).
	Where they can't be made, or MascotConfig.Skin.Smooth is off, it is plain
	parts, and once some of it has burnt scales take their place and go one by one
	(Shared/Machines/Shell). Its eyes glow by its state.

	  Step(settings, tape, t, near, state, burn, hot)
	      every frame it is seen: t seconds into a tape. tape "": switched off, hanging as MascotConfig.Off says.
	      near = false: it stays as it was drawn last (off, if it never was). state: CastMind's; burn: 0 to 1, how
	      much of it has burnt; hot: it is on fire
	  Root, At, Machine, Playing      its root, its feet as drawn, its machine (for its tapes), the tape it shows

	Patterns: component (one per tagged Part, made by MascotController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Body = require(ReplicatedStorage.Source.Shared.Machines.Body)
local Figure = require(ReplicatedStorage.Source.Shared.Machines.Figure)
local Machine = require(ReplicatedStorage.Source.Shared.Machines.Machine)
local Shell = require(ReplicatedStorage.Source.Shared.Machines.Shell)
local Skin = require(ReplicatedStorage.Source.Shared.Machines.Skin)
local SkinMesh = require(ReplicatedStorage.Source.Shared.Machines.SkinMesh)

-- The cast, by the name a root gives (attribute Figure).
local FIGURES: { [string]: any } = {
	Dodo = require(ReplicatedStorage.Source.Shared.Machines.DodoFigure),
	Owl = require(ReplicatedStorage.Source.Shared.Machines.OwlFigure),
	Maestro = require(ReplicatedStorage.Source.Shared.Machines.MaestroFigure),
}

local JUMP = 12 -- studs: further than this from where it is drawn, it is put there
local WALKS = 0.1 -- metres a second: a tape that carries it faster than this walks
local TURNS = 1.6 -- studs of steps it takes to turn one radian
local FIXED = 0 -- the bone of its dock: all else hangs on its pelvis
local COOLS = 0.8 -- seconds for the embers on it to go dark
local STANDS = 0.3 -- seconds without a step after which one that should walk stands

local Mascot = {}
Mascot.__index = Mascot

export type Mascot = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		At: Vector3,
		Machine: Machine.Machine,
		Playing: string,
		_def: any,
		_scale: number,
		_face: number,
		_walked: number, -- studs, on the tape it plays
		_idle: number, -- seconds since its last step
		_stood: number, -- seconds it has stood waiting
		_clock: number,
		_input: { number }, -- as it is drawn
		_want: { number }, -- as the tape has it
		_from: { number }, -- as it was when this tape began
		_share: number, -- 0 to 1: how far it has gone over to it
		_place: { number },
		_list: { Figure.Part }?,
		_body: Body.Body?,
		_model: Model?,
		_dock: { [number]: Figure.Part }, -- the parts that stay on its mark, by their place in the list
		_still: boolean, -- it has not moved since it was drawn
		_shine: Shell.Shine,
		_burn: number, -- as it is drawn
		_hot: number, -- 0 to 1: how much its embers glow
		_shell: Shell.Shell?,
		_scales: { Figure.Part }?,
		_scaled: Body.Body?,
		_skin: SkinMesh.SkinMesh?,
		_smooth: boolean?, -- its shell is drawn as smooth meshes
	},
	Mascot
))

local function turned(root: BasePart): number
	local look = root.CFrame.LookVector
	return math.atan2(look.Z, look.X)
end

function Mascot.new(root: BasePart): Mascot?
	local def = FIGURES[root:GetAttribute("Figure") :: any]
	if not def then
		return nil
	end
	local self = setmetatable({}, Mascot) :: Mascot
	local inputs = Figure.Inputs(def)
	self.Root = root
	self.At = root.Position
	self.Machine = Machine.Of(def)
	self.Playing = "?"
	self._def = def
	self._scale = 1 / def.Stud -- studs to a metre of its model
	self._face = turned(root)
	self._walked, self._idle, self._stood, self._clock, self._share = 0, 0, 0, os.clock(), 1
	self._input, self._want, self._from = table.create(inputs, 0), table.create(inputs, 0), table.create(inputs, 0)
	self._place = table.create(12, 0)
	self._still, self._shine, self._burn, self._hot = false, Shell.Shine(), 0, 0
	-- Where its dock stands, whatever it does.
	self._dock = {}
	local home = root:GetAttribute("Home")
	local mark = if typeof(home) == "CFrame" then home else root.CFrame
	local at = mark.Position
	Figure.Place(at.X, at.Y, at.Z, math.atan2(mark.LookVector.Z, mark.LookVector.X), self._place)
	for n, part in Figure.Parts(def, self._want, self._place, self._scale) do
		if def.Parts[n] and def.Parts[n][1] == FIXED then
			self._dock[n] = part
		end
	end
	return self
end

function Mascot.Step(self: Mascot, settings: any, tape: string, t: number, near: boolean, state: string, burn: number, hot: boolean)
	local now = os.clock()
	local dt = math.min(now - self._clock, 1)
	self._clock = now
	if not near and self._body then
		return
	end

	-- Where it is.
	local to, face = self.Root.Position, turned(self.Root)
	local was, off = self.At, (face - self._face + math.pi) % (2 * math.pi) - math.pi
	if (to - was).Magnitude > JUMP then
		self.At, self._face, was, off = to, face, to, 0
	else
		local share = 1 - math.exp(-settings.Follow * dt)
		self.At = was:Lerp(to, share)
		self._face += off * share
		off *= share
	end
	local stepped = ((self.At - was) * Vector3.new(1, 0, 1)).Magnitude + math.abs(off) * TURNS
	self._idle = if stepped > 0.6 * dt then 0 else self._idle + dt

	-- What it plays.
	local clip = self.Machine.Clip(tape)
	local walks = clip ~= nil and clip.Loop and clip.Pace > WALKS
	if walks and self._idle > STANDS then
		tape, walks = settings.Stands, false
		self._stood += dt
		t = self._stood
		clip = self.Machine.Clip(tape)
	else
		self._stood = 0
	end
	if tape ~= self.Playing then
		self.Playing = tape
		self._from, self._input = self._input, self._from
		self._share, self._walked = if self._body then 0 else 1, 0
	end
	self._walked += stepped
	local ahead, side = 0, 0 -- studs its body is before and beside where an even walk would have it
	local want = self._want
	if clip == nil then
		self.Machine.Pose(settings.Off.Tape, settings.Off.At, want)
	elseif walks then
		t = self._walked / self._scale / clip.Pace
		local x, z = self.Machine.Pose(tape, t, want)
		ahead, side = (z - clip.Pace * t) * self._scale, (x - clip.Side / clip.Len * t) * self._scale
	else
		self.Machine.Pose(tape, t, want)
	end
	local moving = self._share < 1 or clip ~= nil or stepped > 1e-4
	local changed = Shell.Ease(settings.Glow, self._shine, state, dt)
	local skin = self._skin
	local smooth = settings.Skin.Smooth and skin ~= nil and skin.Ready
	if self._smooth ~= smooth or skin and smooth and skin:Busy() then
		self._smooth = smooth
		changed = true
	end
	if self._burn ~= burn then
		-- (Whole again at once; and what comes in steps from the server goes on evenly.)
		local far = burn - self._burn
		self._burn = if burn <= 0 or far < 0.002 or not self._body then burn else self._burn + far * (1 - math.exp(-settings.Burn.Follow * dt))
		changed = true
	end
	if hot or self._hot > 0 then
		self._hot = math.clamp(self._hot + (if hot then dt else -dt) / COOLS, 0, 1)
		changed = true
	end
	if not moving and self._still and not changed then
		return
	end
	self._still = not moving
	self._share = math.min(1, self._share + dt / math.max(settings.Blend, 0.01))
	local share = self._share * self._share * (3 - 2 * self._share)
	local input, from = self._input, self._from
	for n, v in want do
		input[n] = from[n] + (v - from[n]) * share
	end
	ahead, side = ahead * share, side * share
	local fx, fz = math.cos(self._face), math.sin(self._face)
	Figure.Place(self.At.X + fx * ahead + fz * side, self.At.Y, self.At.Z + fz * ahead - fx * side, self._face, self._place)

	local worn = self._burn > 0 and not smooth
	local list = Figure.Parts(self._def, input, self._place, self._scale, if worn or smooth then Shell.HIDES else 0, self._list)
	self._list = list
	for n, part in self._dock do
		local own = list[n]
		for k = 1, 3 do
			own.At[k], own.Right[k], own.Up[k] = part.At[k], part.Right[k], part.Up[k]
		end
	end
	if smooth then
		Skin.Bare(self._def, list)
	end
	local shell = self._shell or Shell.Of(self._def, settings.Burn)
	self._shell = shell
	for _, k in shell.Lit do
		Shell.Light(self._shine, list[k], self._def.Parts[k], settings.Glow.Eyes)
	end
	local body = self._body
	if not body then
		local model = Instance.new("Model")
		model.Name = "MascotBody"
		body = Body.new(list, model)
		model.Parent = self.Root
		self._model, self._body = model, body
		self._skin = SkinMesh.new(self._def, settings.Skin, model, settings.Burn)
	end
	(body :: Body.Body):Draw(list)
	self:_wear(settings, shell, worn)
	if skin then
		skin:Show(smooth)
		if smooth then
			skin:Draw(input, self._place, self._scale)
			skin:Burn(self._burn, self._hot)
		end
	end
end

-- The scales in place of its shell, made the first time it burns.
function Mascot._wear(self: Mascot, settings: any, shell: Shell.Shell, worn: boolean)
	local scaled = self._scaled
	if not worn then
		if scaled then
			scaled:Show(false)
		end
		return
	end
	local scales = Figure.Parts(shell.Skin, self._input, self._place, self._scale, 0, self._scales)
	self._scales = scales
	Shell.Wear(shell, settings.Burn, scales, self._burn, self._hot)
	if not scaled then
		scaled = Body.new(scales, self._model :: Model)
		self._scaled = scaled
	end
	(scaled :: Body.Body):Show(true);
	(scaled :: Body.Body):Draw(scales)
end

function Mascot.Destroy(self: Mascot)
	if self._skin then
		self._skin:Destroy()
	end
	if self._model then
		self._model:Destroy()
	end
end

return Mascot
