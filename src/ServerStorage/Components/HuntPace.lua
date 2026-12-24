--!strict
--[[
	HuntPace (server): how strong and in what temper the hunting ball is now,
	laid over the numbers it goes by (its own copy of HuntConfig: NavHunt.Config).
	Used by HuntService in the game and by the night simulator (hunter.mjs).

	  HuntPace.new(config)
	    :Strength(part, bold, more)   part: 0 to 1, while the night builds up (Built);
	                                  bold: 1 or more (Boldness)
	    :Temper(name?, share?)        of the rooms it is in (HuntTempers); share: how
	                                  much of it, 0 to 1
	    :Tune(key, value)             another value for one of its numbers, from now
	                                  on. "Moves.Lurk.Share": Share in the table Lurk
	                                  in the table Moves; "Cones.2.Range": of its
	                                  second one
	    :Calm(director, center, seconds)   it goes off now, and leaves everyone alone that long
	    :Step(director)               every now and then while it does
	  HuntPace.Built(minutes, build, weakest) -> part
	  HuntPace.Boldness(bold, explore, restored, discovered) -> bold
	  HuntPace.Groups(count, start, rooms, far) -> { [n] = temper }
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local HuntTempers = require(ReplicatedStorage.Source.Shared.HuntTempers)

-- How fast it goes about, searches and rushes grows with its strength, up to FASTEST times as
-- much. Not EasePace, its slow spells in a chase: they are what someone who runs gets away in.
local PACES = { "SweepPace", "StalkPace", "HurryPace", "WithdrawPace", "AwayPace", "RushPace", "CirclePace" }
local FASTEST = 1.4
local ROOMS = 4 -- about this many rooms to a group...
local GROUPS = 3 -- ...and at least this many groups
local TEMPERS = { "Fierce", "Wild" } -- and every third has none

-- What it gains at full strength, as shares: how much faster it moves, how much further it sees and
-- hears, how far its sight widens (1: all round), how much more often it scares people.
export type More = { Faster: number?, Senses: number?, Round: number?, Scares: number? }

type PaceData = {
	_config: { [string]: any },
	_base: { [string]: number }, -- what the numbers it changes are by themselves
	_by: { [string]: number }, -- x this for its strength...
	_times: { [string]: number }, -- ...and this for its temper
	_strength: number,
	_calmTo: number?,
	_grace: number,
	_provoke: number,
}
local HuntPace = {}
HuntPace.__index = HuntPace
export type HuntPace = typeof(setmetatable({} :: PaceData, HuntPace))

function HuntPace.new(config: { [string]: any }): HuntPace
	local self: PaceData = {
		_config = config,
		_base = {},
		_by = {},
		_times = {},
		_strength = -1,
		_calmTo = nil,
		_grace = config.LeaveGrace,
		_provoke = config.ProvokeRange,
	}
	return setmetatable(self, HuntPace)
end

function HuntPace._find(self: HuntPace, key: string): ({ [any]: any }, any)
	local names = string.split(key, ".")
	local at = self._config
	for n = 1, #names - 1 do
		at = at[tonumber(names[n]) or names[n]]
	end
	return at, tonumber(names[#names]) or names[#names]
end

function HuntPace._lay(self: HuntPace, key: string)
	local at, name = self:_find(key)
	local base = self._base[key]
	if base == nil then
		base = at[name]
		self._base[key] = base
	end
	at[name] = base * (self._by[key] or 1) * (self._times[key] or 1)
end

function HuntPace.Strength(self: HuntPace, part: number, bold: number, more: More)
	local all = part * bold
	if math.abs(all - self._strength) < 0.01 then
		return
	end
	self._strength = all
	local config = self._config
	config.Strength = math.min(1, all)
	config.SightWide = math.min(1, (more.Round or 0) * all)
	local function change(keys: { string }, by: number)
		for _, key in keys do
			self._by[key] = by
			self:_lay(key)
		end
	end
	change({ "SightRange", "WalkLoudness" }, (0.4 + 0.6 * all) * (1 + (more.Senses or 0) * all))
	change(PACES, math.min(FASTEST, 0.7 + 0.3 * part + (more.Faster or 0) * all))
	local scares = 1 / (1 + (more.Scares or 0) * all)
	change({ "TerrorApartMin", "TerrorApartMax", "TerrorAfterMin", "TerrorAfterMax" }, scares)
	change({ "SweepMin", "SweepMax" }, part)
	change({ "AwayMin", "AwayMax" }, 1 / all)
end

function HuntPace.Tune(self: HuntPace, key: string, value: any)
	if key == "LeaveGrace" then
		self._grace = value
	elseif key == "ProvokeRange" then
		self._provoke = value
	end
	if self._calmTo and (key == "LeaveGrace" or key == "ProvokeRange") then
		return -- not until it may come back (Step)
	end
	if self._base[key] ~= nil then
		self._base[key] = value
		self:_lay(key)
	else
		local at, name = self:_find(key)
		at[name] = value
	end
end

function HuntPace.Temper(self: HuntPace, name: string?, share: number?)
	local was = self._times
	self._times = {}
	if name then
		for key, times in (HuntTempers :: any)[name].Times do
			self._times[key] = math.max(0.1, 1 + (times - 1) * (share or 1))
		end
	end
	for key in was do
		self:_lay(key)
	end
	for key in self._times do
		self:_lay(key)
	end
end

function HuntPace.Calm(self: HuntPace, director: any, center: Vector3, seconds: number)
	director:Leave(center, true)
	self._config.LeaveGrace = seconds + 5 -- (it counts from when it left: until _calmTo, in Step)
	self._config.ProvokeRange = 0
	self._calmTo = Workspace:GetServerTimeNow() + seconds
end

function HuntPace.Step(self: HuntPace, director: any)
	local calmTo = self._calmTo
	if calmTo == nil then
		return
	end
	if Workspace:GetServerTimeNow() >= calmTo then
		self._calmTo = nil
		self._config.LeaveGrace, self._config.ProvokeRange = self._grace, self._provoke
	elseif director.Stage == "Away" and director._until < calmTo then
		director._until = calmTo -- it stays away until then, however short a rest it meant to take
	end
end

function HuntPace.Built(minutes: number, build: number, weakest: number): number
	return if build > 0 then math.clamp(weakest + (1 - weakest) * minutes / build, weakest, 1) else 1
end

-- bold, explore: shares. discovered: of all the rooms, 0 to 1.
function HuntPace.Boldness(bold: number, explore: number, restored: number, discovered: number): number
	return 1 + bold * restored / 10 + explore * discovered
end

-- Groups of spaces next to each other, about four rooms each: where they start is one without
-- a temper, the furthest from it Fierce, the next Wild, then none again. Spaces are numbers up to
-- count; far(a, b): how far it is to walk, or math.huge.
function HuntPace.Groups(
	count: number,
	start: number,
	rooms: number,
	far: (number, number) -> number
): { [number]: string }
	local reach: { number } = {}
	for k = 1, count do
		if far(start, k) < math.huge then
			table.insert(reach, k)
		end
	end
	local groups = { start }
	while #groups < math.max(GROUPS, math.floor(rooms / ROOMS + 0.5)) do
		local furthest, most = nil :: number?, -math.huge
		for _, k in reach do
			local least = math.huge
			for _, group in groups do
				least = math.min(least, far(group, k))
			end
			if least > most then
				furthest, most = k, least
			end
		end
		if furthest == nil then
			break
		end
		table.insert(groups, furthest)
	end
	local found: { [number]: string } = {}
	for _, k in reach do
		local nearest = 1
		for n = 2, #groups do
			if far(groups[n], k) < far(groups[nearest], k) then
				nearest = n
			end
		end
		found[k] = TEMPERS[(nearest - 1) % (#TEMPERS + 1)]
	end
	return found
end

return HuntPace
