--!strict
--[[
	HuntHabits (server): what the hunting ball notices the people do again and again,
	all of them together, one night long. Moves in HuntMoves with Learn become likelier
	or less likely by it. A habit goes from 0 to 1 and halves every HabitHalf seconds:
	who changes their ways is forgotten. Never learned from anyone's death.

	  Hide   they hide: it saw someone get in, or found them in there
	  Exit   their way out: where it loses them, in squares. Exits() are the ones they
	         took more than once, to cut them off or wait for them there
	  Up     they look up: someone noticed it on a ceiling
]]

local Workspace = game:GetService("Workspace")

local SQUARE = 24 -- studs

type Exit = { Position: Vector3, Level: number, At: number }

type HabitsData = {
	_config: { [string]: any },
	_level: { [string]: number },
	_at: { [string]: number },
	_exits: { [string]: Exit },
}

local HuntHabits = {}
HuntHabits.__index = HuntHabits
export type HuntHabits = typeof(setmetatable({} :: HabitsData, HuntHabits))

function HuntHabits.new(config: { [string]: any }): HuntHabits
	local self: HabitsData = { _config = config, _level = {}, _at = {}, _exits = {} }
	return setmetatable(self, HuntHabits)
end

function HuntHabits._left(self: HuntHabits, level: number, since: number): number
	return level * 0.5 ^ ((Workspace:GetServerTimeNow() - since) / self._config.HabitHalf)
end

-- How much of a habit it is, 0 to 1.
function HuntHabits.Level(self: HuntHabits, name: string): number
	if name == "Exit" then
		local most = 0
		for _, exit in self._exits do
			most = math.max(most, self:_left(exit.Level, exit.At))
		end
		return most
	end
	return self:_left(self._level[name] or 0, self._at[name] or 0)
end

function HuntHabits.Notice(self: HuntHabits, name: string)
	self._level[name] = math.min(1, self:Level(name) + self._config.HabitStep)
	self._at[name] = Workspace:GetServerTimeNow()
end

-- It lost someone here.
function HuntHabits.Lost(self: HuntHabits, at: Vector3)
	local key = math.floor(at.X / SQUARE) .. "," .. math.floor(at.Z / SQUARE)
	local exit = self._exits[key]
	local level = if exit then self:_left(exit.Level, exit.At) else 0
	self._exits[key] = {
		Position = at,
		Level = math.min(1, level + self._config.ExitStep),
		At = Workspace:GetServerTimeNow(),
	}
end

-- Ways out near here that they keep taking, onwards the way they are going.
function HuntHabits.Exits(self: HuntHabits, from: Vector3, way: Vector3): { Vector3 }
	local found = {}
	for _, exit in self._exits do
		local off = exit.Position - from
		if
			self:_left(exit.Level, exit.At) >= self._config.ExitKnown
			and off.Magnitude <= self._config.ExitNear
			and off:Dot(way) > 0
		then
			table.insert(found, exit.Position)
		end
	end
	return found
end

return HuntHabits
