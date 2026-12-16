--!strict
--[[
	VerletChain: a pinned chain of points solved with Verlet integration and
	constraint relaxation (Jakobsen, "Advanced Character Physics").

	Pure maths: no Instances, no yielding. Point 1 is the pinned root.

	Each step:
	  1. Integrate(root, acceleration, dt, damping)  -- move points by their implied velocity
	  2. PullToward(targets, strength)                -- optional soft "rest pose" spring
	  3. Relax(iterations, sphereCenter, sphereRadius, floorY, friction)
	       - distance constraints between neighbours (segment lengths)
	       - minimum distance between point i and i+2 (stops a limb folding flat,
	         so it bends at joints like an arm)
	       - push out of a sphere (the body) and above a floor height
	       - optional `collide` callback each iteration (world collision)
]]

local EPSILON = 1e-6

local VerletChain = {}
VerletChain.__index = VerletChain

type ChainData = {
	Positions: { Vector3 },
	Previous: { Vector3 },
	Lengths: { number },
	BendMin: { number },
	Count: number,
}

export type VerletChain = typeof(setmetatable({} :: ChainData, VerletChain))

-- lengths[i] is the rest length between point i and i + 1.
-- bendRatio (0..1): how far apart point i and i + 2 must stay, as a fraction of the
-- two segments' combined length. 0 = can fold completely, 1 = always straight.
function VerletChain.new(root: Vector3, direction: Vector3, lengths: { number }, bendRatio: number): VerletChain
	local positions = { root }
	local previous = { root }
	local point = root
	for i, length in lengths do
		point += direction * length
		positions[i + 1] = point
		previous[i + 1] = point
	end

	local bendMin = {}
	for i = 1, #lengths - 1 do
		bendMin[i] = (lengths[i] + lengths[i + 1]) * bendRatio
	end

	local self: ChainData = {
		Positions = positions,
		Previous = previous,
		Lengths = lengths,
		BendMin = bendMin,
		Count = #positions,
	}
	return setmetatable(self, VerletChain)
end

-- Moves the root to `root`, then advances every free point by its implied velocity.
function VerletChain.Integrate(self: VerletChain, root: Vector3, acceleration: Vector3, dt: number, damping: number)
	local positions, previous = self.Positions, self.Previous
	positions[1] = root
	previous[1] = root

	local accelerationStep = acceleration * (dt * dt)
	for i = 2, self.Count do
		local position = positions[i]
		local velocity = (position - previous[i]) * damping
		previous[i] = position
		positions[i] = position + velocity + accelerationStep
	end
end

-- Adds velocity to one point (for twitches and impulses).
function VerletChain.Nudge(self: VerletChain, index: number, offset: Vector3)
	if index < 2 or index > self.Count then
		return
	end
	self.Previous[index] -= offset
end

-- Soft spring toward a target pose. Strongest near the root, fading to the tip.
function VerletChain.PullToward(self: VerletChain, targets: { Vector3 }, strength: number)
	if strength <= 0 then
		return
	end
	local positions = self.Positions
	local count = self.Count
	for i = 2, count do
		local weight = strength * (1 - (i - 2) / count)
		positions[i] = positions[i]:Lerp(targets[i], weight)
	end
end

local function solveDistance(positions: { Vector3 }, a: number, b: number, target: number, onlyIfShorter: boolean)
	local pa, pb = positions[a], positions[b]
	local delta = pb - pa
	local distance = delta.Magnitude
	if distance < EPSILON then
		return
	end
	if onlyIfShorter and distance >= target then
		return
	end
	local correction = (distance - target) / distance
	if a == 1 then
		-- Root is pinned: the free point takes the whole correction.
		positions[b] = pb - delta * correction
	else
		local half = delta * (correction * 0.5)
		positions[a] = pa + half
		positions[b] = pb - half
	end
end

function VerletChain.Relax(
	self: VerletChain,
	iterations: number,
	sphereCenter: Vector3,
	sphereRadius: number,
	floorY: number,
	friction: number,
	collide: ((lastIteration: boolean, iteration: number) -> ())?
)
	local positions, previous = self.Positions, self.Previous
	local lengths, bendMin = self.Lengths, self.BendMin
	local count = self.Count

	for iteration = 1, iterations do
		for i = 1, count - 1 do
			solveDistance(positions, i, i + 1, lengths[i], false)
		end
		for i = 1, count - 2 do
			solveDistance(positions, i, i + 2, bendMin[i], true)
		end

		local lastIteration = iteration == iterations
		for i = 2, count do
			local position = positions[i]

			local offset = position - sphereCenter
			local distance = offset.Magnitude
			if distance < sphereRadius and distance > EPSILON then
				position = sphereCenter + offset * (sphereRadius / distance)
			end

			if position.Y < floorY then
				position = Vector3.new(position.X, floorY, position.Z)
				if lastIteration then
					-- Ground friction: bleed off horizontal velocity.
					local before = previous[i]
					previous[i] = Vector3.new(
						before.X + (position.X - before.X) * friction,
						before.Y,
						before.Z + (position.Z - before.Z) * friction
					)
				end
			end

			positions[i] = position
		end

		-- World collision inside the loop, so the length constraints can't
		-- drag points back into walls after they were pushed out.
		if collide then
			collide(lastIteration, iteration)
		end
	end
end

return VerletChain
