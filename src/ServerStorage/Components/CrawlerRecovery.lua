--!strict
--[[
	CrawlerRecovery (server)

	The tentacle ball's last line of defence when it is wedged or inside
	geometry (a door closed on it, physics shoved it into a wall, a bad
	spawn). TentacleCrawler runs it every Heartbeat before the brain; while it
	is recovering it drives the ball itself.

	  Watch     a few times a second: is the centre inside something solid?
	            (overlap probe) and remember recent safe spots (free space
	            near a surface)
	  Squeeze   inside geometry: slide out to the nearest free point, with
	            collisions off so it isn't fighting the wall it's inside
	  Return    wedged but not inside (the brain's unstuck moves failed
	            RecoverAfterUnstucks times): crawl back to a recent safe spot
	  Teleport  still not free after TeleportAfter seconds: jump to a safe
	            spot, but only while no player can see the ball or the spot.
	            Until then it keeps squeezing / returning.

	The brain counts failed unstuck attempts in bb.UnstuckFailures.
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CrawlerRecovery = {}
CrawlerRecovery.__index = CrawlerRecovery

-- 26 directions: the axes, edge and corner diagonals of a cube.
local ESCAPE_DIRECTIONS = {}
for x = -1, 1 do
	for y = -1, 1 do
		for z = -1, 1 do
			if x ~= 0 or y ~= 0 or z ~= 0 then
				table.insert(ESCAPE_DIRECTIONS, Vector3.new(x, y, z).Unit)
			end
		end
	end
end

export type Phase = "None" | "Squeeze" | "Return"

-- What the crawler should do this frame while recovering.
export type Command = {
	Behavior: string,
	Target: Vector3,
	Speed: number,
	Ghost: boolean, -- collisions off (sliding out of a wall)
}

type RecoveryData = {
	Ball: BasePart,
	Radius: number,
	Phase: Phase,
	Target: Vector3?,
	SafeSpots: { Vector3 },
	Teleports: number,
	_tuning: { [string]: any },
	_probe: Part,
	_overlap: OverlapParams,
	_rayParams: RaycastParams,
	_sampleTimer: number,
	_embeddedSamples: number,
	_flagged: boolean,
	_since: number,
	_retargetAt: number,
	_failAnchor: Vector3?,
	_canCollide: boolean,
}

export type CrawlerRecovery = typeof(setmetatable({} :: RecoveryData, CrawlerRecovery))

function CrawlerRecovery.new(ball: BasePart, radius: number, tuning: { [string]: any }): CrawlerRecovery
	-- Never parented: overlap queries work with a part outside the DataModel.
	local probe = Instance.new("Part")
	probe.Shape = Enum.PartType.Ball
	probe.Anchored = true
	probe.CanCollide = false
	probe.CanQuery = false
	probe.CanTouch = false

	local overlap = OverlapParams.new()
	overlap.FilterType = Enum.RaycastFilterType.Exclude
	overlap.RespectCanCollide = true

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.IgnoreWater = true

	local self: RecoveryData = {
		Ball = ball,
		Radius = radius,
		Phase = "None",
		Target = nil,
		SafeSpots = {},
		Teleports = 0,
		_tuning = tuning,
		_probe = probe,
		_overlap = overlap,
		_rayParams = rayParams,
		_sampleTimer = 0,
		_embeddedSamples = 0,
		_flagged = false,
		_since = 0,
		_retargetAt = 0,
		_failAnchor = nil,
		_canCollide = ball.CanCollide,
	}
	return setmetatable(self, CrawlerRecovery)
end

-- Pathfinding said the start point isn't empty: check right away.
function CrawlerRecovery.FlagEmbedded(self: CrawlerRecovery)
	self._flagged = true
end

-- Anything solid overlapping a sphere of `scale` x the body at `position`?
function CrawlerRecovery._blocked(self: CrawlerRecovery, position: Vector3, scale: number): boolean
	local probe = self._probe
	probe.Size = Vector3.one * (self.Radius * 2 * scale)
	probe.CFrame = CFrame.new(position)
	return #Workspace:GetPartsInPart(probe, self._overlap) > 0
end

-- Nearest point (in ESCAPE_DIRECTIONS, EscapeStep apart) where the whole body fits.
-- Slightly prefers the way back to the newest safe spot.
function CrawlerRecovery._findEscape(self: CrawlerRecovery, position: Vector3): Vector3?
	local t = self._tuning
	local step = math.max(t.EscapeStep, 0.25)
	local steps = math.max(math.floor(t.EscapeSearchDistance / step), 1)
	local newest = self.SafeSpots[#self.SafeSpots]
	local home = if newest and (newest - position).Magnitude > 1e-3 then (newest - position).Unit else nil
	local best, bestScore = nil, math.huge
	for _, direction in ESCAPE_DIRECTIONS do
		for k = 1, steps do
			local distance = k * step
			if distance >= bestScore + 2 then
				break -- can't beat the best even with the full preference bonus
			end
			local point = position + direction * distance
			if not self:_blocked(point, t.SafeFit) then
				local score = distance - (if home then home:Dot(direction) * 2 else 0)
				if score < bestScore then
					best, bestScore = point, score
				end
				break
			end
		end
	end
	return best
end

-- Remember where it was last fine: free, with a surface just below, not too close to the last one.
function CrawlerRecovery._recordSafe(self: CrawlerRecovery, position: Vector3)
	local t = self._tuning
	local spots = self.SafeSpots
	local newest = spots[#spots]
	if newest and (newest - position).Magnitude < t.SafeSpotSpacing then
		return
	end
	if self:_blocked(position, t.SafeFit) then
		return
	end
	if not Workspace:Raycast(position, Vector3.new(0, -(self.Radius + 3), 0), self._rayParams) then
		return -- in the air (falling or clinging to a ceiling): not a spot to come back to
	end
	table.insert(spots, position)
	while #spots > math.max(math.floor(t.SafeSpotCount), 1) do
		table.remove(spots, 1)
	end
end

-- Can any player see this point? (Close enough and a clear line from their head.)
function CrawlerRecovery._seen(self: CrawlerRecovery, point: Vector3): boolean
	local range: number = self._tuning.TeleportHiddenRange
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local head = character and character:FindFirstChild("Head")
		if head and head:IsA("BasePart") then
			local offset = point - head.Position
			if offset.Magnitude < range and not Workspace:Raycast(head.Position, offset, self._rayParams) then
				return true
			end
		end
	end
	return false
end

-- Newest safe spot nobody can see (and that isn't right here).
function CrawlerRecovery._hiddenSpot(self: CrawlerRecovery, position: Vector3): Vector3?
	local spots = self.SafeSpots
	for i = #spots, 1, -1 do
		local spot = spots[i]
		if (spot - position).Magnitude > self.Radius and not self:_seen(spot) and not self:_blocked(spot, self._tuning.SafeFit) then
			return spot
		end
	end
	return nil
end

function CrawlerRecovery._setGhost(self: CrawlerRecovery, ghost: boolean)
	local ball = self.Ball
	if ghost then
		if ball.CanCollide then
			self._canCollide = true
			ball.CanCollide = false
		end
	elseif self._canCollide and not ball.CanCollide then
		ball.CanCollide = true
	end
end

function CrawlerRecovery._enter(self: CrawlerRecovery, phase: Phase, target: Vector3?, now: number)
	if self.Phase == "None" then
		self._since = now
	end
	self.Phase = phase
	self.Target = target
	self._retargetAt = now + self._tuning.SqueezeRetarget
	self:_setGhost(phase == "Squeeze")
end

function CrawlerRecovery._finish(self: CrawlerRecovery, bb: { [string]: any })
	self.Phase = "None"
	self.Target = nil
	self._embeddedSamples = 0
	self._flagged = false
	self:_setGhost(false)
	bb.UnstuckFailures = 0
	bb.Stuck = false
	bb.StuckSampleTime = nil
end

function CrawlerRecovery._teleport(self: CrawlerRecovery, spot: Vector3, bb: { [string]: any })
	local ball = self.Ball
	ball:PivotTo(CFrame.new(spot) * ball.CFrame.Rotation)
	ball.AssemblyLinearVelocity = Vector3.zero
	ball.AssemblyAngularVelocity = Vector3.zero
	self.Teleports += 1
	self:_finish(bb)
end

-- Call every Heartbeat. Returns a command while recovering (the crawler drives
-- the ball with it and skips the brain), and whether it teleported this frame.
function CrawlerRecovery.Step(
	self: CrawlerRecovery,
	dt: number,
	now: number,
	bb: { [string]: any },
	exclude: { Instance }
): (Command?, boolean)
	local t = self._tuning
	if not t.RecoveryEnabled then
		if self.Phase ~= "None" then
			self:_finish(bb)
		end
		return nil, false
	end
	local position = self.Ball.Position
	self._overlap.FilterDescendantsInstances = exclude
	self._rayParams.FilterDescendantsInstances = exclude

	-- A failed unstuck that it has since crawled well away from doesn't count any more.
	local failures: number = bb.UnstuckFailures or 0
	if failures > 0 then
		local anchor = self._failAnchor
		if anchor == nil then
			self._failAnchor = position
		elseif (position - anchor).Magnitude > t.SafeSpotSpacing * 2 then
			bb.UnstuckFailures = 0
			failures = 0
			self._failAnchor = nil
		end
	else
		self._failAnchor = nil
	end

	self._sampleTimer += dt
	local sample = self._flagged or self._sampleTimer >= 1 / math.max(t.RecoverySampleRate, 0.5)
	if sample then
		self._sampleTimer = 0
		local embedded = self:_blocked(position, t.EmbedFit)
		self._embeddedSamples = if embedded then self._embeddedSamples + 1 else 0
		if self._flagged then
			self._embeddedSamples = math.max(self._embeddedSamples, if embedded then 2 else 0)
			self._flagged = false
		end
		if self.Phase == "None" and not embedded and (bb.Stuck ~= true) then
			self:_recordSafe(position)
		end
	end

	-- Escalate.
	if self.Phase ~= "Squeeze" and self._embeddedSamples >= 2 then
		self:_enter("Squeeze", self:_findEscape(position), now)
	elseif self.Phase == "None" and failures >= t.RecoverAfterUnstucks then
		local spot = nil
		for i = #self.SafeSpots, 1, -1 do
			if (self.SafeSpots[i] - position).Magnitude > self.Radius then
				spot = self.SafeSpots[i]
				break
			end
		end
		self:_enter("Return", spot, now)
	end
	if self.Phase == "None" then
		return nil, false
	end

	-- Done?
	if self.Phase == "Squeeze" and sample and not self:_blocked(position, t.SafeFit) then
		self:_finish(bb)
		return nil, false
	end
	local target = self.Target
	if self.Phase == "Return" and target and (target - position).Magnitude < self.Radius * 0.5 + 1 then
		self:_finish(bb)
		return nil, false
	end

	-- Taking too long: teleport to a safe spot when nobody is looking.
	if now - self._since > t.TeleportAfter and sample and not self:_seen(position) then
		local spot = self:_hiddenSpot(position)
		if spot then
			self:_teleport(spot, bb)
			return nil, true
		end
	end

	-- Squeeze target went stale (moved, or none found): look again.
	if self.Phase == "Squeeze" and (target == nil or now >= self._retargetAt) then
		target = self:_findEscape(position)
		self.Target = target
		self._retargetAt = now + t.SqueezeRetarget
	end
	if target == nil then
		-- Nowhere to go (no escape in range / no safe spot yet): push straight up and wait for the teleport.
		target = position + Vector3.new(0, self.Radius * 2, 0)
	end
	local behavior = if self.Phase == "Squeeze" then "Recover:Squeeze" else "Recover:Return"
	return { Behavior = behavior, Target = target, Speed = t.RecoverSpeed, Ghost = self.Phase == "Squeeze" }, false
end

function CrawlerRecovery.Destroy(self: CrawlerRecovery)
	self:_setGhost(false)
	self._probe:Destroy()
end

return CrawlerRecovery
