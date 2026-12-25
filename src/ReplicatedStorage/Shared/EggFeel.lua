--!strict
--[[
	EggFeel: how a Hatchery egg bursts: which of its tapes it plays, and how far
	in (Shared/Machines/EggFigure has the tapes, EggModel its machine). The
	game's clients and server and the level viewer (tools/level-viewer) all run
	it, so all feel alike.

	An egg sleeps, shut and dark, until someone in its room is within Range. It
	waits its own share of Wave, then plays "burst", once and for all: it
	shivers, its petals fly open, its lift comes up and a puff of air throws out
	each spider of its brood in turn (SwarmMind). Then "empty", ever after: open,
	its lamp low.

	  New() -> State                                 a sleeping egg
	  Step(settings, state, own, far, dt) -> string? moves it on. own: the egg's own number, 0 to 1 (Museum/Eggs);
	                                                 far: studs to the nearest person. "Burst" as it starts to shiver
	  Hatched(state, since)                          it began to burst `since` seconds ago
	  Asleep(state) -> boolean                       shut and still: nothing to draw anew
	  Tape(state) -> string?, number                 the tape it plays and the seconds into it; none: at rest
	  Pose(settings, state, input) -> glow           fills input (EggModel.Parts takes it); glow: how bright its lamp is
	  Wakes(k) -> number                             seconds into "burst" at which the kth spider comes out
	  Changes(defaults, tuning) -> string            the numbers that differ, to copy into a config
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local EggModel = require(ReplicatedStorage.Source.Shared.EggModel)

export type State = {
	Phase: string, -- "Asleep", "Waiting", "Bursting" or "Empty"
	Clock: number, -- seconds in this phase
}

local TAPES = { Bursting = "burst", Empty = "empty" }
local X_BYTE = string.byte("x")

local Def = EggModel.Def
local EggFeel = {}

-- Which input a valve's cylinder is.
local function inputOf(id: string): number
	for k, ch in Def.Channels do
		if ch[1] == id then
			return #Def.Joints + k
		end
	end
	error("the egg has no valve " .. id)
end
local LAMP = inputOf("lamp")

local lens: { [string]: number } = {}
local function lenOf(id: string): number
	local len = lens[id]
	if not len then
		len = (EggModel.Machine().Clip(id) :: any).Len
		lens[id] = len
	end
	return len
end

-- Seconds into a tape at which a valve first opens.
local function firstOn(id: string, valve: string): number
	for _, c in Def.Clips do
		if c.Id == id then
			local row = c.Rows[valve]
			for st = 1, if row then #row else 0 do
				if string.byte(row, st) == X_BYTE then
					return (st - 1) * 60 / c.Bpm / 4
				end
			end
		end
	end
	return 0
end

function EggFeel.New(): State
	return { Phase = "Asleep", Clock = 0 }
end

function EggFeel.Step(settings: any, state: State, own: number, far: number, dt: number): string?
	local phase = state.Phase
	if phase == "Asleep" then
		if far <= settings.Range then
			state.Phase, state.Clock = "Waiting", 0
		end
	elseif phase == "Waiting" then -- it is too late to turn back
		state.Clock += dt
		if state.Clock >= own * settings.Wave then
			state.Phase, state.Clock = "Bursting", 0
			return "Burst"
		end
	else
		state.Clock += dt
		if phase == "Bursting" and state.Clock >= lenOf("burst") then
			state.Phase, state.Clock = "Empty", state.Clock - lenOf("burst")
		end
	end
	return nil
end

function EggFeel.Hatched(state: State, since: number)
	local len = lenOf("burst")
	if since >= len then
		state.Phase, state.Clock = "Empty", since - len
	else
		state.Phase, state.Clock = "Bursting", math.max(0, since)
	end
end

function EggFeel.Asleep(state: State): boolean
	return state.Phase == "Asleep" or state.Phase == "Waiting"
end

function EggFeel.Tape(state: State): (string?, number)
	return TAPES[state.Phase], state.Clock
end

function EggFeel.Pose(settings: any, state: State, input: { number }): number
	local tape = TAPES[state.Phase]
	if tape then
		EggModel.Machine().Pose(tape, state.Clock, input)
	else
		EggModel.Machine().Rest(input)
	end
	return settings.Glow * input[LAMP]
end

local wakes: { number } = {}
function EggFeel.Wakes(k: number): number
	local at = wakes[k]
	if not at then
		at = firstOn("burst", "air" .. k)
		wakes[k] = at
	end
	return at
end

function EggFeel.Changes(defaults: any, tuning: any): string
	local lines = {}
	for _, slider in defaults.Sliders do
		local key = slider[1]
		if math.abs(defaults[key] - tuning[key]) > 1e-6 then
			-- To a ten thousandth: what a slider leaves behind that is not worth copying.
			table.insert(lines, key .. " = " .. tostring(math.round(tuning[key] * 10000) / 10000))
		end
	end
	return if #lines > 0 then table.concat(lines, "\n") else "Nothing changed."
end

return EggFeel
