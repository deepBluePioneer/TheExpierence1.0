--!strict
--[[
	ArmTiming: where the tip of the proving grounds' arm (NavArm) is, shared by
	the server (which plans it) and the client (which draws it), so both agree.

	Going out, speed isn't constant: the server gives each route point the time
	the tip reaches it ("Time1..N" on the ProbeRoute holder: slower into bends,
	surging on straights, now and then a dead stop). TipOut interpolates them.

	Coming back it starts fast and slows as it nears the ball, catching now and
	then (TipBack: an eased curve with a little noise; the same seed gives the
	same stutter on both sides).

	  TipOut(times, cumulative, elapsed)          distance out, `elapsed` s after it set off
	  TipBack(from, duration, elapsed, seed)      distance out while retracting
]]

local ArmTiming = {}

function ArmTiming.TipOut(times: { number }, cumulative: { number }, elapsed: number): number
	local count = math.min(#times, #cumulative)
	if count == 0 or elapsed <= 0 then
		return 0
	end
	if elapsed >= times[count] then
		return cumulative[count]
	end
	-- Binary search for the segment the tip is on.
	local low, high = 1, count
	while high - low > 1 do
		local mid = (low + high) // 2
		if times[mid] <= elapsed then
			low = mid
		else
			high = mid
		end
	end
	local a, b = times[low], times[high]
	local t = if b > a then (elapsed - a) / (b - a) else 1
	return cumulative[low] + (cumulative[high] - cumulative[low]) * t
end

function ArmTiming.TipBack(from: number, duration: number, elapsed: number, seed: number): number
	if duration <= 0 then
		return 0
	end
	local u = math.clamp(elapsed / duration, 0, 1)
	-- Catches: the progress hitches back and forth a little, less near the end.
	local catch = 0.035 * math.noise(u * 7, seed % 97, 0.5) * (1 - u)
	local v = math.clamp(u + catch, 0, 1)
	-- Fast out of the gate, slowing as it reaches the ball.
	return from * (1 - v) * (1 - v)
end

return ArmTiming
