--!strict
--[[
	LightFlicker: pure, deterministic maths for flickering lights and swaying
	chandeliers. Same seed + same time gives the same answer on every client,
	so feeding in workspace:GetServerTimeNow() keeps all players in sync with
	no network traffic.
]]

-- Steady: only flickers when the ball is near.
export type Style = "Steady" | "Buzz" | "Stutter" | "Dying"

local LightFlicker = {}

-- Repeatable pseudo-random number in [0, 1) for (seed, n).
function LightFlicker.Hash(seed: number, n: number): number
	local r = math.sin(seed * 12.9898 + n * 78.233) * 43758.5453
	return r - math.floor(r)
end

-- Brightness factor in [0, 1] for a lamp at time t. `closeness` is 0 (ball far
-- away) to 1 (ball right under the lamp).
function LightFlicker.Factor(seed: number, style: Style, t: number, tuning: any, closeness: number): number
	local hash = LightFlicker.Hash
	local factor = if style == "Steady"
		then 1
		else 1 - tuning.BuzzAmount * (0.5 + 0.5 * math.noise(seed * 0.37, t * tuning.BuzzRate))

	if style == "Stutter" or style == "Dying" then
		local window = math.max(tuning.WindowTime, 0.1)
		local shifted = t + hash(seed, 0) * window
		local slot = math.floor(shifted / window)
		local into = shifted - slot * window

		if style == "Dying" and hash(seed, slot + 0.5) < tuning.DropoutChance then
			if into < tuning.DropoutTime then
				return 0.02
			elseif into < tuning.DropoutTime + tuning.SputterTime then
				local on = hash(seed, math.floor(t * tuning.StutterRate) + slot * 977) > 0.55
				return if on then factor * 0.8 else 0.05
			end
		end
		if hash(seed, slot) < tuning.StutterChance and into < tuning.StutterTime then
			local on = hash(seed, math.floor(t * tuning.StutterRate) + slot * 613) > 0.45
			factor *= if on then 1 else 0.08
		end
	end

	if closeness > 0 then
		local chaos = math.clamp(closeness, 0, 1) * tuning.BallFlicker
		if hash(seed, math.floor(t * 18) + 31) < chaos * 0.6 then
			factor *= 0.05
		else
			factor *= 1 - chaos * 0.35 * (0.5 + 0.5 * math.noise(seed, t * 13))
		end
	end
	return math.clamp(factor, 0, 1)
end

-- Swing angles (radians, about X and Z) for a chandelier at time t.
function LightFlicker.Sway(seed: number, t: number, tuning: any, closeness: number): (number, number)
	local base = math.rad(tuning.SwayDegrees)
	local near = math.rad(tuning.SwayNearBallDegrees)
	local wander = 0.65 + 0.35 * math.noise(seed * 0.21, t * 0.06)
	local amplitude = (base + (near - base) * math.clamp(closeness, 0, 1)) * wander
	local period = math.max(tuning.SwayPeriod, 0.5) * (0.9 + 0.2 * LightFlicker.Hash(seed, 7))
	local phase = LightFlicker.Hash(seed, 3) * math.pi * 2
	local w = 2 * math.pi / period
	return amplitude * math.sin(w * t + phase), amplitude * 0.6 * math.sin(w * 1.13 * t + phase * 1.7)
end

return LightFlicker
