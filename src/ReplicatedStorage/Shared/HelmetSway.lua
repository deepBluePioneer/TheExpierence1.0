--!strict
--[[
	HelmetSway: how the helmet hangs behind your head: it lags as you turn, swings
	past and settles, tips into a turn, bobs as you walk and lifts as you breathe.
	One spring to each way it can turn. The game and the level viewer both run it.

	  New() -> Sway
	  Step(sway, settings, right, up, walked, dt)     right, up: degrees the head turned since the last step; walked:
	                                                  studs. Any dt gives the same swing
	    sway.Yaw, .Pitch, .Roll      degrees the helmet is turned from where you look (to the left, up, to the left)
	    sway.X, .Y                   studs it is off, to the right and up
]]

export type Sway = { Yaw: number, Pitch: number, Roll: number, X: number, Y: number, _yaw: number, _pitch: number, _walked: number, _going: number, _clock: number }

local STEP = 1 / 240
local LONGEST = 0.25 -- seconds: a longer frame than this was a stop

local Sway = {}

function Sway.New(): Sway
	return { Yaw = 0, Pitch = 0, Roll = 0, X = 0, Y = 0, _yaw = 0, _pitch = 0, _walked = 0, _going = 0, _clock = 0 }
end

function Sway.Step(sway: Sway, settings: any, right: number, up: number, walked: number, dt: number)
	if dt <= 0 then
		return
	end
	if dt > LONGEST then
		right, up, walked, dt = 0, 0, 0, LONGEST
	end
	local most = settings.SwayMost
	-- It would like to be so far behind: that many seconds of the turn.
	local wantYaw = math.clamp(right / dt * settings.SwayTurn, -most, most)
	local wantPitch = math.clamp(-up / dt * settings.SwayTurn, -most, most)
	local steps = math.max(1, math.ceil(dt / STEP))
	local h = dt / steps
	for _ = 1, steps do
		sway._yaw += ((wantYaw - sway.Yaw) * settings.SwayStiff - sway._yaw * settings.SwayDamp) * h
		sway._pitch += ((wantPitch - sway.Pitch) * settings.SwayStiff - sway._pitch * settings.SwayDamp) * h
		sway.Yaw += sway._yaw * h
		sway.Pitch += sway._pitch * h
	end
	sway.Roll = -sway.Yaw * settings.SwayRoll
	sway._clock += dt
	sway._walked += walked
	sway._going += ((if walked / dt > 1 then 1 else 0) - sway._going) * (1 - math.exp(-6 * dt))
	local step = sway._walked * settings.BobRate
	local breath = math.sin(sway._clock * 2 * math.pi / settings.BreathTime) * settings.Breath
	sway.Y = math.abs(math.sin(step)) * -settings.BobUp * sway._going + breath
	sway.X = math.sin(step) * settings.BobUp * 0.6 * sway._going
end

return Sway
