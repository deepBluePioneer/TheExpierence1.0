--!strict
--[[
	SoundMixRules: which sound settings can be changed outside the code, and
	what counts as a valid value. Shared by SoundMixService (checks what clients
	send and what the data store holds) and the client's mixer (slider ranges).

	A "delta" holds only what differs from SoundConfig:
	  key delta  { Volume = 0.4, Asset = "rbxassetid://1" }
	  mix delta  { Master = 0.9 }
	So a sound nobody has changed keeps following the code.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)

export type Range = { Min: number, Max: number, Step: number }
export type Candidate = { Asset: string, Name: string, Source: string?, Licence: string? }
export type Mix = {
	Version: number,
	Keys: { [string]: { [string]: any } },
	Mix: { [string]: number },
	Candidates: { [string]: { Candidate } },
}

local function range(min: number, max: number, step: number): Range
	return table.freeze({ Min = min, Max = max, Step = step })
end

local SoundMixRules = {}

-- Number fields of a key, in the order the mixer shows them. Bus and Loop stay
-- in code: features rely on them.
SoundMixRules.FieldOrder = table.freeze({ "Volume", "Min", "Max", "Pitch", "PitchJitter", "Cooldown", "Length", "MaxVoices" })
SoundMixRules.Fields = table.freeze({
	Volume = range(0, 3, 0.01),
	Min = range(0, 300, 1),
	Max = range(1, 600, 1),
	Pitch = range(0.25, 3, 0.01),
	PitchJitter = range(0, 0.5, 0.01),
	Cooldown = range(0, 10, 0.05),
	Length = range(0, 60, 0.1),
	MaxVoices = range(0, 32, 1),
}) :: { [string]: Range }

-- Bus volumes and effects (SoundConfig.Mix).
SoundMixRules.Mix = table.freeze({
	Master = range(0, 2, 0.05),
	Ambience = range(0, 2, 0.05),
	Sfx = range(0, 2, 0.05),
	Music = range(0, 2, 0.05),
	Ui = range(0, 2, 0.05),
	Weather = range(0, 2, 0.05),
	MuffleDb = range(-60, 0, 1),
	WeatherNearDb = range(-60, 0, 1),
	WeatherFarDb = range(-60, 0, 1),
	WeatherMidFarDb = range(-40, 0, 1),
	WeatherMuffleStart = range(0, 30, 0.5),
	WeatherMuffleEnd = range(5, 120, 1),
	WeatherDecay = range(0.1, 8, 0.1),
	WeatherWet = range(-60, 0, 1),
	FadeTime = range(0, 10, 0.1),
}) :: { [string]: Range }

SoundMixRules.MaxCandidates = 12 -- per key

local function round(value: number): number
	return math.round(value * 1000) / 1000
end

-- `value` rounded, if it's a real number inside the range; otherwise nil.
local function number(value: any, limits: Range): number?
	if typeof(value) ~= "number" or value ~= value then
		return nil
	end
	local rounded = round(value)
	return if rounded >= limits.Min and rounded <= limits.Max then rounded else nil
end

-- "rbxassetid://123" from that, "123" or a Roblox library link; nil if there's no id in it.
function SoundMixRules.ParseAsset(text: any): string?
	if typeof(text) ~= "string" or #text > 200 then
		return nil
	end
	local id = string.match(text, "^%s*(%d+)%s*$")
		or string.match(text, "^%s*rbxassetid://(%d+)%s*$")
		or string.match(text, "roblox%.com/[%w%-/]-/(%d+)")
	return if id and #id <= 20 and tonumber(id) ~= 0 then "rbxassetid://" .. id else nil
end

function SoundMixRules.IsAsset(value: any): boolean
	return value == "" or (typeof(value) == "string" and #value <= 40 and string.match(value, "^rbxassetid://%d+$") ~= nil)
end

-- The parts of `fields` that are valid and differ from SoundConfig, and
-- whether everything in it was valid. nil for a key that doesn't exist.
function SoundMixRules.CleanKey(key: any, fields: any): ({ [string]: any }?, boolean)
	local base = if typeof(key) == "string" then SoundConfig.Sounds[key] :: any else nil
	if base == nil or typeof(fields) ~= "table" then
		return nil, false
	end
	local delta, valid = {}, true
	for field, value in fields do
		local clean: any = nil
		if field == "Asset" then
			clean = if SoundMixRules.IsAsset(value) then value else nil
		elseif field == "RandomStart" then
			clean = if typeof(value) == "boolean" then value else nil
		elseif SoundMixRules.Fields[field] then
			clean = number(value, SoundMixRules.Fields[field])
			if clean and field == "MaxVoices" then
				clean = math.round(clean)
			end
		end
		if clean == nil then
			valid = false
		elseif typeof(clean) ~= "number" and clean ~= base[field] then
			delta[field] = clean
		elseif typeof(clean) == "number" and math.abs(clean - base[field]) > 5e-4 then
			delta[field] = clean
		end
	end
	return delta, valid
end

-- The same for bus volumes and effects.
function SoundMixRules.CleanMix(values: any): ({ [string]: number }, boolean)
	local delta: { [string]: number } = {}
	if typeof(values) ~= "table" then
		return delta, false
	end
	local valid = true
	for name, value in values do
		local limits = SoundMixRules.Mix[name]
		local clean = if limits then number(value, limits) else nil
		if clean == nil then
			valid = false
		elseif math.abs(clean - (SoundConfig.Mix :: any)[name]) > 5e-4 then
			delta[name] = clean
		end
	end
	return delta, valid
end

local function text(value: any, limit: number): string?
	return if typeof(value) == "string" and value ~= "" and utf8.len(value) ~= nil then string.sub(value, 1, limit) else nil
end

function SoundMixRules.CleanCandidates(list: any): { Candidate }
	local clean: { Candidate } = {}
	if typeof(list) ~= "table" then
		return clean
	end
	local seen = {}
	for _, item in ipairs(list) do
		if #clean >= SoundMixRules.MaxCandidates then
			break
		end
		if typeof(item) == "table" and item.Asset ~= "" and SoundMixRules.IsAsset(item.Asset) and not seen[item.Asset] then
			seen[item.Asset] = true
			table.insert(clean, { Asset = item.Asset, Name = text(item.Name, 100) or item.Asset })
		end
	end
	return clean
end

function SoundMixRules.Empty(): Mix
	return { Version = 0, Keys = {}, Mix = {}, Candidates = {} }
end

-- Whatever a data store returned, as a valid Mix (unknown keys and bad values dropped).
function SoundMixRules.Clean(saved: any): Mix
	local mix = SoundMixRules.Empty()
	if typeof(saved) ~= "table" then
		return mix
	end
	mix.Version = if typeof(saved.Version) == "number" then saved.Version else 0
	if typeof(saved.Keys) == "table" then
		for key, fields in saved.Keys do
			local delta = SoundMixRules.CleanKey(key, fields)
			if delta and next(delta) ~= nil then
				mix.Keys[key] = delta
			end
		end
	end
	mix.Mix = (SoundMixRules.CleanMix(saved.Mix))
	if typeof(saved.Candidates) == "table" then
		for key, list in saved.Candidates do
			if SoundConfig.Sounds[key] then
				local clean = SoundMixRules.CleanCandidates(list)
				if #clean > 0 then
					mix.Candidates[key] = clean
				end
			end
		end
	end
	return mix
end

return table.freeze(SoundMixRules)
