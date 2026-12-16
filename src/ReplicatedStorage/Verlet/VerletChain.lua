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
	SolveIK(target, iterations, pole, blend): FABRIK reach for grabbing limbs.
	TipPin: set to a world point to hold the last point there (a hand gripping
	a surface); the chain then hangs between the root and the grip.
	Append / RemovePoint / RecomputeBend: grow or shrink the chain at run time
	(a limb stretching out to grapple and reeling back in).
]]

local EPSILON = 1e-6

local VerletChain = {}
VerletChain.__index = VerletChain

type ChainData = {
	Positions: { Vector3 },
	Previous: { Vector3 },
	Lengths: { number },
	BendMin: { number },
	BendRatio: number,
	Count: number,
	TipPin: Vector3?, -- when set, the last point is held here (a grabbing hand)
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
		BendRatio = bendRatio,
		Count = #positions,
		TipPin = nil,
	}
	return setmetatable(self, VerletChain)
end

-- Adds a point after the last one: the old tip becomes a joint.
function VerletChain.Append(self: VerletChain, position: Vector3, length: number)
	local count = self.Count
	self.Positions[count + 1] = position
	self.Previous[count + 1] = position
	self.Lengths[count] = length
	self.Count = count + 1
	self:RecomputeBend(count - 1)
end

-- Removes a point between the root and the tip; its neighbours join up
-- (the segment before it now reaches the point after it).
function VerletChain.RemovePoint(self: VerletChain, index: number)
	local count = self.Count
	if index < 2 or index > count - 1 then
		return
	end
	table.remove(self.Positions, index)
	table.remove(self.Previous, index)
	table.remove(self.Lengths, index)
	self.Count = count - 1
	table.remove(self.BendMin)
	self:RecomputeBend(index - 2)
end

-- Refreshes the fold limits from `from` on, after lengths changed.
function VerletChain.RecomputeBend(self: VerletChain, from: number)
	local lengths, bendMin, ratio = self.Lengths, self.BendMin, self.BendRatio
	for i = math.max(1, from), self.Count - 2 do
		bendMin[i] = (lengths[i] + lengths[i + 1]) * ratio
	end
	for i = self.Count - 1, #bendMin do
		bendMin[i] = nil
	end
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

-- FABRIK (Forward And Backward Reaching IK): bend the chain so its tip reaches
-- `target` with the root fixed. `pole` (optional) is a point the joints should
-- bow toward (e.g. away from the body, like elbows). `blend` 0..1 mixes the IK
-- pose into the current pose (1 = exact IK). Velocity is kept in step so the
-- Verlet motion doesn't snap when IK lets go.
function VerletChain.SolveIK(self: VerletChain, target: Vector3, iterations: number, pole: Vector3?, blend: number)
	local positions, previous, lengths = self.Positions, self.Previous, self.Lengths
	local count = self.Count
	local root = positions[1]

	local total = 0
	for i = 1, count - 1 do
		total += lengths[i]
	end

	local solved = table.clone(positions)
	local toTarget = target - root
	local reach = toTarget.Magnitude

	if reach >= total or reach < EPSILON then
		-- Out of reach: lay the chain straight toward the target.
		local direction = if reach > EPSILON then toTarget / reach else (positions[2] - root).Unit
		for i = 2, count do
			solved[i] = solved[i - 1] + direction * lengths[i - 1]
		end
	else
		-- Pre-bend toward the pole so the solve settles on the outward bend.
		if pole then
			for i = 2, count - 1 do
				solved[i] = solved[i]:Lerp(pole, 0.35)
			end
		end
		for _ = 1, iterations do
			-- Backward: tip to target, walk to the root.
			solved[count] = target
			for i = count - 1, 1, -1 do
				local direction = solved[i] - solved[i + 1]
				local distance = direction.Magnitude
				if distance > EPSILON then
					solved[i] = solved[i + 1] + direction * (lengths[i] / distance)
				end
			end
			-- Forward: root back in place, walk to the tip.
			solved[1] = root
			for i = 2, count do
				local direction = solved[i] - solved[i - 1]
				local distance = direction.Magnitude
				if distance > EPSILON then
					solved[i] = solved[i - 1] + direction * (lengths[i - 1] / distance)
				end
			end
			if (solved[count] - target).Magnitude < 0.01 then
				break
			end
		end
	end

	for i = 2, count do
		local blended = positions[i]:Lerp(solved[i], blend)
		local shift = blended - positions[i]
		positions[i] = blended
		previous[i] += shift * 0.9 -- carry most of the IK move, not as new velocity
	end
end

local function solveDistance(
	positions: { Vector3 },
	a: number,
	b: number,
	target: number,
	onlyIfShorter: boolean,
	pinnedB: boolean
)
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
	if a == 1 and pinnedB then
		return -- both ends held
	elseif a == 1 then
		-- Root is pinned: the free point takes the whole correction.
		positions[b] = pb - delta * correction
	elseif pinnedB then
		-- Tip is gripping: the free point takes the whole correction.
		positions[a] = pa + delta * correction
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
	local pin = self.TipPin
	if pin then
		positions[count] = pin
		previous[count] = pin
	end

	for iteration = 1, iterations do
		for i = 1, count - 1 do
			solveDistance(positions, i, i + 1, lengths[i], false, pin ~= nil and i + 1 == count)
		end
		for i = 1, count - 2 do
			solveDistance(positions, i, i + 2, bendMin[i], true, pin ~= nil and i + 2 == count)
		end

		local lastIteration = iteration == iterations
		local lastFree = if pin then count - 1 else count
		for i = 2, lastFree do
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
