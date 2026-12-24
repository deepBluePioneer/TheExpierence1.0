--!strict
--[[
	MoveDeck (server): picks the hunting ball's moves (HuntMoves, in its config as
	Moves).

	  deck:Pick("Scare", { "Show", "Haunt" })   one of these, or nil if none may be made now
	  deck:May("Climb")                         whether to make this one now, by its chance
	  deck:Used("Climb")                        it is really making it: from here on it rests
	  deck:Count("CheckHiding")                 players did what teaches it that one
	  deck:Learn("CheckHiding")                 it knows it now

	Pick and May say nothing about whether there is room for a move: ask with what
	is possible. What was picked but came to nothing isn't Used.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HuntMoves = require(ReplicatedStorage.Source.Shared.HuntMoves)
local HuntHabits = require(script.Parent.HuntHabits)

local VARIES = {}
for _, group in HuntMoves.Groups do
	VARIES[group.Name] = group.Varies
end

type DeckData = {
	Habits: HuntHabits.HuntHabits, -- what players keep doing
	Learned: { [string]: boolean },
	Counts: { [string]: number }, -- of what teaches it a move
	Times: { [string]: number }, -- how often it made each
	_config: { [string]: any },
	_random: Random,
	_bornAt: number,
	_at: { [string]: number }, -- when it last did
	_last: { [string]: string }, -- by group: the last one
}

local MoveDeck = {}
MoveDeck.__index = MoveDeck
export type MoveDeck = typeof(setmetatable({} :: DeckData, MoveDeck))

local function clock(): number
	return Workspace:GetServerTimeNow()
end

function MoveDeck.new(config: { [string]: any }, random: Random): MoveDeck
	local self: DeckData = {
		Habits = HuntHabits.new(config),
		Learned = {},
		Counts = {},
		Times = {},
		_config = config,
		_random = random,
		_bornAt = clock(),
		_at = {},
		_last = {},
	}
	return setmetatable(self, MoveDeck)
end

-- ---------------------------------------------------------------- what it knows

function MoveDeck.Learn(self: MoveDeck, name: string)
	self.Learned[name] = true
end

function MoveDeck.Count(self: MoveDeck, name: string)
	local count = (self.Counts[name] or 0) + 1
	self.Counts[name] = count
	if count >= self._config.Moves[name].After.Count then
		self:Learn(name)
	end
end

-- Now and then: some it learns by itself in time.
function MoveDeck.Step(self: MoveDeck)
	local minutes = (clock() - self._bornAt) / 60
	for name, move in self._config.Moves do
		if move.After and not self.Learned[name] and minutes >= move.After.Minutes then
			self:Learn(name)
		end
	end
end

-- ---------------------------------------------------------------- picking

-- May it be made at all now?
function MoveDeck.IsOpen(self: MoveDeck, name: string): boolean
	local move = self._config.Moves[name]
	return move.On
		and self._config.Strength >= move.From
		and (move.After == nil or self.Learned[name] == true)
		and clock() - (self._at[name] or -math.huge) >= move.Rest
end

-- Its share, as things are.
function MoveDeck.Weight(self: MoveDeck, name: string): number
	local config = self._config
	local move = config.Moves[name]
	local share = move.Share
	if move.Learn then
		share *= 1 + (move.Learn.Times - 1) * self.Habits:Level(move.Learn.Habit)
	end
	if VARIES[move.Group] then
		local at = self._at[name]
		share *= if at == nil
			then config.MoveNew
			else math.min(1, config.MoveStale + (1 - config.MoveStale) * (clock() - at) / config.MoveFresh)
	end
	return share
end

function MoveDeck.Pick(self: MoveDeck, group: string, can: { string }): string?
	local total, open = 0, {}
	for _, name in can do
		if self._config.Moves[name].Group == group and self:IsOpen(name) and self:Weight(name) > 0 then
			table.insert(open, name)
		end
	end
	local last = if VARIES[group] and #open > 1 then table.find(open, self._last[group]) else nil
	if last then
		table.remove(open, last) -- never twice running
	end
	for _, name in open do
		total += self:Weight(name)
	end
	local pick = self._random:NextNumber(0, total)
	for _, name in open do
		pick -= self:Weight(name)
		if pick <= 0 then
			return name
		end
	end
	return open[#open]
end

-- `seconds`: its chance is for every second, and this many have gone by.
function MoveDeck.May(self: MoveDeck, name: string, seconds: number?): boolean
	return self:IsOpen(name) and self._random:NextNumber() < self:Weight(name) * (seconds or 1)
end

function MoveDeck.Used(self: MoveDeck, name: string)
	self._at[name] = clock()
	self._last[self._config.Moves[name].Group] = name
	self.Times[name] = (self.Times[name] or 0) + 1
end

return MoveDeck
