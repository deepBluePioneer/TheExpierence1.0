--!strict
--[[
	FlameFeel: how the flamethrower's fire catches, surges, flickers and shakes,
	as plain maths over FlameConfig's numbers. The game's client and the level
	viewer (tools/level-viewer) both run it, so both feel alike.

	  New() -> State                                 a cold flamethrower
	  Step(settings, state, firing, dt) -> string?   moves it on; "Start" as it catches, "Stop" as it is let go
	  Rate(settings, layer, state, held, t) -> number   particles a second of a layer right now
	  Reach(settings, state, t) -> number            share of its speed that the stream has
	  Sway(settings, t) -> CFrame                    how far the stream points off its way
	  Carry(settings, layer, velocity) -> Vector3    what its particles take along of the speed of whoever holds it
	  Light(settings, state, t) -> number            times its light, 0 when there is none
	  Stray(settings, t) -> Vector3                  how far the light in the stream has wandered
	  Nudge(settings, state, t) -> CFrame            how the tool moves in the hand, seen from the eye
	  Shake(settings, state) -> number               degrees your view shakes
	  Solid(layer, solid) -> number                  a Fades value as Roblox's Transparency
	  Changes(defaults, tuning) -> string            the numbers that differ, to copy into FlameConfig
]]

export type State = {
	Firing: boolean,
	Power: number, -- 0 to 1: how far the stream has come up
	Bang: number, -- 0 to about 1: the push as it catches
	BangSpeed: number,
	Heat: number, -- 0 to 1: the nozzle's
}

local SURGE_REACH = 0.25 -- a surge changes the stream's speed this much as strongly as its particles

local FlameFeel = {}

function FlameFeel.New(): State
	return { Firing = false, Power = 0, Bang = 0, BangSpeed = 0, Heat = 0 }
end

function FlameFeel.Step(settings: any, state: State, firing: boolean, dt: number): string?
	local turned: string? = nil
	if firing ~= state.Firing then
		state.Firing = firing
		turned = if firing then "Start" else "Stop"
	end
	-- One push that swings out and settles, the same at any frame rate; what is left of the last one counts towards it.
	local long = math.max(settings.BangTime, 0.001)
	if turned == "Start" then
		state.BangSpeed = math.max(1 - state.Bang, 0) * math.exp(1) / long
	end
	local pull, left = state.BangSpeed + state.Bang / long, math.exp(-dt / long)
	state.Bang = (state.Bang + pull * dt) * left
	state.BangSpeed = (state.BangSpeed - pull * dt / long) * left
	if firing then
		state.Power = math.min(1, state.Power + dt / math.max(settings.BuildTime, 0.001))
		state.Heat = math.min(1, state.Heat + dt / math.max(settings.HeatTime, 0.001))
	else
		state.Power = math.max(0, state.Power - dt / math.max(settings.FadeTime, 0.001))
		state.Heat = math.max(0, state.Heat - dt / math.max(settings.CoolTime, 0.001))
	end
	return turned
end

-- Noise about n times a second, -1 to 1; row: which of several that have nothing to do with each other.
local function wobble(t: number, n: number, row: number): number
	return math.clamp(math.noise(t * n, row * 7.31 + 0.5, 0.5) * 2, -1, 1)
end

local function surge(settings: any, t: number): number
	return settings.Surge * wobble(t, settings.SurgeSpeed, 8)
end

function FlameFeel.Rate(settings: any, layer: any, state: State, held: boolean, t: number): number
	if not held then
		return 0
	elseif layer.When == "Held" then
		return layer.Rate
	elseif layer.When == "Cooling" then
		return if state.Firing then 0 else layer.Rate * state.Heat
	end
	return if layer.When == "Firing" and state.Firing then layer.Rate * (1 + surge(settings, t)) else 0
end

function FlameFeel.Reach(settings: any, state: State, t: number): number
	return (settings.StartReach + (1 - settings.StartReach) * state.Power) * (1 + SURGE_REACH * surge(settings, t))
end

function FlameFeel.Sway(settings: any, t: number): CFrame
	local n, turn = settings.SurgeSpeed, math.rad(settings.Sway)
	return CFrame.Angles(wobble(t, n, 9) * turn, wobble(t, n, 10) * turn, 0)
end

-- The air slows a particle and not whoever fires, so it leaves with more than their speed: as much as keeps it as far
-- ahead of them at the end of its life as if they stood still. Smoke off a nozzle that cools is left behind.
function FlameFeel.Carry(settings: any, layer: any, velocity: Vector3): Vector3
	if layer.When == "Cooling" then
		return Vector3.zero
	end
	local slowed = layer.Drag * math.log(2) * (layer.LifeMin + layer.LifeMax) / 2
	local times = if slowed > 0.01 then slowed / (1 - math.exp(-slowed)) else 1
	times = math.min(times, settings.CarryMost) * settings.Carry
	return Vector3.new(velocity.X * times, 0, velocity.Z * times)
end

function FlameFeel.Light(settings: any, state: State, t: number): number
	local n = settings.FlickerSpeed
	local dip = 0.5 + 0.35 * wobble(t, n, 1) + 0.15 * wobble(t, n * 2.7, 2)
	return state.Power * (1 - settings.Flicker * dip) * (1 + settings.BangLight * state.Bang)
end

function FlameFeel.Stray(settings: any, t: number): Vector3
	local n, far = settings.StraySpeed, settings.Stray
	return Vector3.new(wobble(t, n, 11) * far, wobble(t, n, 12) * far, wobble(t, n, 13) * far)
end

function FlameFeel.Nudge(settings: any, state: State, t: number): CFrame
	local power, bang = state.Power, state.Bang
	local n, far, turn = settings.TrembleSpeed, settings.Tremble * power, math.rad(settings.TrembleTurn) * power
	return CFrame.new(
		wobble(t, n, 3) * far,
		wobble(t, n, 4) * far,
		wobble(t, n, 5) * far + settings.Kick * power + settings.BangKick * bang
	) * CFrame.Angles(wobble(t, n, 6) * turn + math.rad(settings.BangTurn) * bang, wobble(t, n, 7) * turn, 0)
end

function FlameFeel.Shake(settings: any, state: State): number
	return settings.Shake * (1 + settings.BangShake * state.Bang)
end

function FlameFeel.Solid(layer: any, solid: number): number
	return 1 - math.clamp(solid * layer.Strength, 0, 1)
end

function FlameFeel.Changes(defaults: any, tuning: any): string
	local lines = {}
	local function compare(sliders: any, before: any, now: any, name: string)
		for _, slider in sliders do
			local key = slider[1]
			if math.abs(before[key] - now[key]) > 1e-6 then
				-- To a ten thousandth: what a slider leaves behind that is not worth copying.
				table.insert(lines, name .. key .. " = " .. tostring(math.round(now[key] * 10000) / 10000))
			end
		end
	end
	compare(defaults.Sliders, defaults, tuning, "")
	for _, name in defaults.Order do
		compare(defaults.LayerSliders, defaults.Layers[name], tuning.Layers[name], name .. ".")
	end
	return if #lines > 0 then table.concat(lines, "\n") else "Nothing changed."
end

return FlameFeel
