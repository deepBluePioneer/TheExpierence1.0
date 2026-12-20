--!strict
--[[
	ButtonLock (client component): the padlock or latch on a locked door's button
	(ServerStorage LockModel builds it; DoorController has one per button with a
	KeyId). Follows the button's attributes:

	  DoorLocked goes false   Padlock: the keyhole turns, the shackle pops up and
	                          the lock drops away. Latch: the bar swings up and stays.
	  DoorLocked goes true    back as it was, at once
	  PressedAt, still locked the padlock rattles

	  ButtonLock.new(button, settings) -> ButtonLock?   nil without a Lock beside it
	  lock:Step(now)                                    every frame
	  lock:Destroy()

	settings (live): LockTurnTime, LockPopTime, LockDropTime, LatchTime,
	RattleTime, RattleAngle (DoorConfig). Moves anchored parts on this client only.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)

local POP = 0.16 -- studs the shackle jumps up
local DROP = 2.2 -- studs the padlock falls while it fades
local TILT = math.rad(35) -- ... and leans
local RATTLE_SHAKES = 4

export type Settings = {
	LockTurnTime: number,
	LockPopTime: number,
	LockDropTime: number,
	LatchTime: number,
	RattleTime: number,
	RattleAngle: number,
}
type Piece = { Part: BasePart, Offset: CFrame, Group: string }
type State = "Locked" | "Opening" | "Open"

local ButtonLock = {}
ButtonLock.__index = ButtonLock

local function done(now: number, from: number, length: number): number
	return math.clamp((now - from) / math.max(length, 1e-3), 0, 1)
end

function ButtonLock.new(button: BasePart, settings: Settings)
	local model = button.Parent and button.Parent:FindFirstChild("Lock")
	if not (model and model:IsA("Model")) then
		return nil
	end
	local base = model:GetPivot()
	local pieces: { Piece } = {}
	local plug, top = CFrame.identity, CFrame.identity -- what the keyhole turns about; what the lock swings from
	for _, part in model:GetChildren() do
		if part:IsA("BasePart") then
			local offset = base:ToObjectSpace(part.CFrame)
			table.insert(pieces, { Part = part, Offset = offset, Group = (part:GetAttribute("Piece") :: string?) or "Fixed" })
			if part.Name == "Emblem" then
				plug = CFrame.new(offset.Position)
			elseif part.Name == "ShackleArch" and offset.Position.Y > top.Position.Y then
				top = CFrame.new(0, offset.Position.Y, offset.Position.Z)
			end
		end
	end
	local pivot = model:GetAttribute("Pivot")
	local self = setmetatable({
		_settings = settings,
		_trove = Trove.new(),
		_kind = model:GetAttribute("Kind") :: string?,
		_base = base,
		_pieces = pieces,
		_plug = plug,
		_top = top,
		_pivot = if typeof(pivot) == "CFrame" then pivot else CFrame.identity,
		_state = "Locked" :: State,
		_openedAt = 0,
		_rattledAt = nil :: number?,
	}, ButtonLock)

	local function locked(): boolean
		return button:GetAttribute("DoorLocked") ~= false -- built locked; the server says otherwise
	end
	self._trove:Connect(button:GetAttributeChangedSignal("DoorLocked"), function()
		if locked() then
			self:_set("Locked")
		elseif self._state == "Locked" then
			self._openedAt = time()
			self:_set("Opening")
		end
	end)
	self._trove:Connect(button:GetAttributeChangedSignal("PressedAt"), function()
		if self._state == "Locked" and self._kind == "Padlock" then
			self._rattledAt = time()
		end
	end)
	if not locked() then
		self:_set("Open") -- unlocked before we got here: no show
	end
	return self
end

export type ButtonLock = typeof(assert(ButtonLock.new(nil :: any, nil :: any)))

function ButtonLock._set(self: ButtonLock, state: State)
	self._state = state
	self._rattledAt = nil
	if state == "Locked" then
		self:_pose(0, 0, 0, 0)
	elseif state == "Open" then
		self:_pose(1, 1, 1, 0)
	end
end

-- turn, pop and drop run 0..1 (a latch only uses turn); rattle is an angle.
function ButtonLock._pose(self: ButtonLock, turn: number, pop: number, drop: number, rattle: number)
	local whole = self._base
	if self._kind == "Padlock" then
		whole *= CFrame.new(0, -DROP * drop * drop, -0.5 * drop) * self._top * CFrame.Angles(0, 0, rattle + TILT * drop) * self._top:Inverse()
	end
	for _, piece in self._pieces do
		local at = whole
		if piece.Group == "Plug" then
			at *= self._plug * CFrame.Angles(0, 0, turn * math.pi / 2) * self._plug:Inverse()
		elseif piece.Group == "Shackle" then
			at *= CFrame.new(0, POP * pop, 0)
		elseif piece.Group == "Bar" then
			at *= self._pivot * CFrame.Angles(0, 0, -turn * math.pi / 2) * self._pivot:Inverse()
		end
		piece.Part.CFrame = at * piece.Offset
		if self._kind == "Padlock" then
			piece.Part.LocalTransparencyModifier = math.clamp(drop * 2 - 1, 0, 1) -- fades in the second half of its fall
		end
	end
end

function ButtonLock.Step(self: ButtonLock, now: number)
	local settings = self._settings
	if self._state == "Opening" then
		local since = self._openedAt
		if self._kind == "Latch" then
			local t = done(now, since, settings.LatchTime)
			self:_pose(1 - (1 - t) ^ 3, 0, 0, 0)
			if t >= 1 then
				self:_set("Open")
			end
			return
		end
		local popAt = since + settings.LockTurnTime
		local dropAt = popAt + settings.LockPopTime
		local drop = done(now, dropAt, settings.LockDropTime)
		self:_pose(done(now, since, settings.LockTurnTime), done(now, popAt, settings.LockPopTime), drop, 0)
		if drop >= 1 then
			self:_set("Open")
		end
	elseif self._rattledAt then
		local t = done(now, self._rattledAt, settings.RattleTime)
		self:_pose(0, 0, 0, math.sin(t * RATTLE_SHAKES * 2 * math.pi) * (1 - t) * math.rad(settings.RattleAngle))
		if t >= 1 then
			self._rattledAt = nil
		end
	end
end

function ButtonLock.Destroy(self: ButtonLock)
	self._trove:Destroy()
end

return ButtonLock
