--!strict
--[[
	EggFeel: how a Hatchery egg wakes, shivers, opens and closes again, as plain
	maths over EggConfig's numbers. The game's client and the level viewer
	(tools/level-viewer) both run it, so both feel alike.

	An egg sleeps until someone is within Range. It waits its own share of Wave,
	shivers for ShiverTime, then its flaps open over OpenTime, one after the
	other. Once everyone has been gone for Linger it closes over CloseTime; come
	back while it closes and it opens again from where it is.

	  New() -> State                                 a sleeping egg
	  Near(settings, was, far) -> boolean            whether someone that far counts as near (the game's server asks)
	  Step(settings, state, own, far, dt) -> string? moves it on. own: the egg's own number, 0 to 1 (Museum/Eggs);
	                                                 far: studs to the nearest person
	                                                 (the game's client: 0 or math.huge, as the server says). "Wake" as it starts to
	                                                 shiver, "Open" as its flaps part, "Close" as they start back
	  Asleep(state) -> boolean                       shut and still: nothing to draw anew
	  Pose(settings, state, own, t) -> flaps, swayX, swayZ, glow
	      flaps: { 0 to 1 } for each of the four; sway: radians it rocks; glow: how bright the inside is
	  Changes(defaults, tuning) -> string            the numbers that differ, to copy into EggConfig
]]

export type State = {
	Phase: string, -- "Asleep", "Waiting", "Shiver", "Opening", "Open" or "Closing"
	Open: number, -- 0 to 1: how far it has opened
	Clock: number, -- seconds in this phase
	Away: number, -- seconds since anyone was near, while open
	Near: boolean,
}

local TAU = 2 * math.pi

local EggFeel = {}

function EggFeel.New(): State
	return { Phase = "Asleep", Open = 0, Clock = 0, Away = 0, Near = false }
end

-- Whether someone `far` studs away counts as near it: within Range, or not yet Leave further once they were.
function EggFeel.Near(settings: any, was: boolean, far: number): boolean
	return far <= settings.Range or was and far <= settings.Range + settings.Leave
end

function EggFeel.Step(settings: any, state: State, own: number, far: number, dt: number): string?
	local near = EggFeel.Near(settings, state.Near, far)
	state.Near = near
	local phase = state.Phase
	if phase == "Asleep" then
		if near then
			state.Phase, state.Clock = "Waiting", 0
		end
	elseif phase == "Waiting" then
		state.Clock += dt
		if not near then
			state.Phase = "Asleep"
		elseif state.Clock >= own * settings.Wave then
			state.Phase, state.Clock = "Shiver", 0
			return "Wake"
		end
	elseif phase == "Shiver" then
		state.Clock += dt
		if state.Clock >= settings.ShiverTime then
			state.Phase, state.Clock = "Opening", 0
			return "Open"
		end
	elseif phase == "Opening" then
		state.Open = math.min(1, state.Open + dt / math.max(settings.OpenTime, 0.001))
		if state.Open >= 1 then
			state.Phase, state.Away = "Open", 0
		end
	elseif phase == "Open" then
		state.Away = if near then 0 else state.Away + dt
		if state.Away >= settings.Linger then
			state.Phase = "Closing"
			return "Close"
		end
	else -- closing
		if near then
			state.Phase = "Opening"
			return "Open"
		end
		state.Open = math.max(0, state.Open - dt / math.max(settings.CloseTime, 0.001))
		if state.Open <= 0 then
			state.Phase = "Asleep"
		end
	end
	return nil
end

function EggFeel.Asleep(state: State): boolean
	return state.Phase == "Asleep" or state.Phase == "Waiting"
end

local function smooth(v: number): number
	local t = math.clamp(v, 0, 1)
	return t * t * (3 - 2 * t)
end

function EggFeel.Pose(settings: any, state: State, own: number, t: number): ({ number }, number, number, number)
	-- Each flap starts a little after the one before; which goes first is the egg's own.
	local stagger, first = settings.Stagger, math.floor(own * 4)
	local flaps = table.create(4, 0)
	for k = 1, 4 do
		local turn = (k - 1 + first) % 4
		flaps[k] = smooth(state.Open * (1 + 3 * stagger) - turn * stagger)
	end
	local swayX, swayZ = 0, 0
	if state.Phase == "Shiver" then
		local rock = math.rad(settings.Shiver) * math.sin(math.pi * math.min(1, state.Clock / math.max(settings.ShiverTime, 0.001)))
		local at = t * TAU * settings.ShiverSpeed + own * 40
		swayX, swayZ = rock * math.sin(at), rock * math.sin(at * 1.31 + 1.7)
	end
	local pulse = 1 + settings.Pulse * math.sin(t * TAU * settings.PulseSpeed + own * 9)
	return flaps, swayX, swayZ, settings.Glow * state.Open * state.Open * pulse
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
