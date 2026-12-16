--!strict
--[[
	CrawlerStrike (server)

	The tentacle ball's ranged attack. The brain's Strike branch asks for it
	(bb.StrikeRequest) when a player is in sight between StrikeMinRange and
	StrikeMaxRange; while it runs the brain holds the ball still, facing them.

	  Telegraph  stands still and rears up (StrikeTelegraphTime)
	  Windup     one limb coils and shivers (StrikeWindupTime): the shot is
	             announced now, so clients can show which limb is coming
	  Fire       aims where the player is heading (StrikeLead), a ray from the
	             body decides where the limb stops (the first wall, or
	             StrikeOvershoot past the player): cover blocks it. When the tip
	             arrives, the player within StrikeHitRadius of its line is hit.
	             Then a random gap (StrikeIntervalMin..Max) and the next limb
	             winds up, until StrikeShotsMin..Max shots have gone.
	  Hold       the last limb stays out StrikeHoldTime, then everything reels
	             in (Strike = "") and it cools down (StrikeCooldown).

	Published for the clients: Strike ("Telegraph" | "Volley" | ""), StrikeLook
	(where the player was when it chose them), StrikeShot (shot number, set at
	wind-up), StrikeShotStart (server time that shot fires), StrikeAim and
	StrikeAimShot (set when it fires), StrikeAimHit (it stops on a surface: the
	tip sticks; otherwise it goes limp and falls), StrikeShotTime (flight time),
	StrikeHits.
	Hits only count (and deal StrikeDamage / StrikeKnockback, 0 by default).
]]

local Players = game:GetService("Players")
local Workspace = game:GetService("Workspace")

local CrawlerStrike = {}
CrawlerStrike.__index = CrawlerStrike

export type Phase = "None" | "Telegraph" | "Windup" | "Gap" | "Hold"

export type Context = {
	Position: Vector3,
	Blackboard: { [string]: any },
	RayParams: RaycastParams,
	Target: BasePart?,
}

type Shot = { ArriveAt: number, From: Vector3, To: Vector3 }

type Publish = (name: string, value: any) -> ()

type StrikeData = {
	Ball: BasePart,
	Radius: number,
	Phase: Phase,
	Hits: number,
	Shots: { Shot }, -- in flight, waiting to arrive (debug + hit checks)
	LastAim: Vector3?,
	_tuning: { [string]: any },
	_publish: Publish,
	_rng: Random,
	_phaseEnd: number,
	_shotCount: number,
	_shotsWanted: number,
	_lastArrive: number,
}

export type CrawlerStrike = typeof(setmetatable({} :: StrikeData, CrawlerStrike))

function CrawlerStrike.new(ball: BasePart, radius: number, tuning: { [string]: any }, publish: Publish): CrawlerStrike
	local self: StrikeData = {
		Ball = ball,
		Radius = radius,
		Phase = "None",
		Hits = 0,
		Shots = {},
		LastAim = nil,
		_tuning = tuning,
		_publish = publish,
		_rng = Random.new(),
		_phaseEnd = 0,
		_shotCount = 0,
		_shotsWanted = 0,
		_lastArrive = 0,
	}
	return setmetatable(self, CrawlerStrike)
end

function CrawlerStrike.IsActive(self: CrawlerStrike): boolean
	return self.Phase ~= "None"
end

function CrawlerStrike._setPhase(self: CrawlerStrike, phase: Phase, ends: number)
	self.Phase = phase
	self._phaseEnd = ends
end

-- Stops (finished, or something more important took over) and cools down.
function CrawlerStrike.Stop(self: CrawlerStrike, now: number, bb: { [string]: any }, cooldownScale: number?)
	if self.Phase == "None" then
		return
	end
	self:_setPhase("None", 0)
	table.clear(self.Shots)
	bb.Striking = false
	bb.StrikeRequest = false
	bb.StrikeReadyAt = now + self._tuning.StrikeCooldown * (cooldownScale or 1)
	self._publish("Strike", "")
end

-- The next limb starts winding up; announced now so clients can show it.
function CrawlerStrike._announceShot(self: CrawlerStrike, now: number)
	local t = self._tuning
	self._shotCount += 1
	self._publish("StrikeShotStart", Workspace:GetServerTimeNow() + t.StrikeWindupTime)
	self._publish("StrikeShot", self._shotCount)
	self:_setPhase("Windup", now + t.StrikeWindupTime)
end

-- Where the player is heading, from where they are.
function CrawlerStrike._aim(self: CrawlerStrike, ctx: Context): Vector3?
	local t = self._tuning
	local target = ctx.Target
	local position = ctx.Position
	local point: Vector3? = if target then target.Position else ctx.Blackboard.LastSeen
	if point == nil then
		return nil
	end
	if target then
		local flight = (point - position).Magnitude / math.max(t.StrikeShotSpeed, 1)
		local velocity = target.AssemblyLinearVelocity
		local lead = Vector3.new(velocity.X, 0, velocity.Z) * (flight * t.StrikeLead)
		if lead.Magnitude > t.StrikeMaxLead then
			lead = lead.Unit * t.StrikeMaxLead
		end
		point += lead
	end
	return point
end

-- Fires the limb that wound up: where it stops, and when it gets there.
function CrawlerStrike._fire(self: CrawlerStrike, now: number, ctx: Context)
	local t = self._tuning
	local position = ctx.Position
	local aim = self:_aim(ctx)
	if aim == nil or (aim - position).Magnitude < 1e-3 then
		return
	end
	local offset = aim - position
	local direction = offset.Unit
	local length = math.min(offset.Magnitude + t.StrikeOvershoot, t.StrikeMaxRange + t.StrikeOvershoot)
	-- Characters are excluded from these rays: the limb stops at walls, not at the player.
	local hit = Workspace:Raycast(position, direction * length, ctx.RayParams)
	local stop = if hit then hit.Position else position + direction * length
	local flight = (stop - position).Magnitude / math.max(t.StrikeShotSpeed, 1)
	self.LastAim = stop
	self._publish("StrikeShotTime", flight)
	self._publish("StrikeAimHit", hit ~= nil)
	self._publish("StrikeAim", stop)
	self._publish("StrikeAimShot", self._shotCount)
	self._lastArrive = now + flight
	table.insert(self.Shots, { ArriveAt = now + flight, From = position, To = stop })
end

local function distanceToSegment(point: Vector3, a: Vector3, b: Vector3): number
	local ab = b - a
	local lengthSquared = ab:Dot(ab)
	if lengthSquared < 1e-6 then
		return (point - a).Magnitude
	end
	local along = math.clamp((point - a):Dot(ab) / lengthSquared, 0, 1)
	return (point - (a + ab * along)).Magnitude
end

-- Limbs that have arrived: anyone on their line is hit.
function CrawlerStrike._resolve(self: CrawlerStrike, now: number)
	local t = self._tuning
	local shots = self.Shots
	local i = 1
	while i <= #shots do
		local shot = shots[i]
		if now < shot.ArriveAt then
			i += 1
			continue
		end
		table.remove(shots, i)
		for _, player in Players:GetPlayers() do
			local character = player.Character
			local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
			local humanoid = if character then character:FindFirstChildOfClass("Humanoid") else nil
			if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then
				if distanceToSegment(root.Position, shot.From, shot.To) <= t.StrikeHitRadius then
					self.Hits += 1
					self._publish("StrikeHits", self.Hits)
					if t.StrikeDamage > 0 then
						humanoid:TakeDamage(t.StrikeDamage)
					end
					if t.StrikeKnockback > 0 then
						local away = shot.To - shot.From
						local push = Vector3.new(away.X, 0, away.Z)
						if push.Magnitude > 1e-3 then
							root.AssemblyLinearVelocity += push.Unit * t.StrikeKnockback + Vector3.new(0, t.StrikeKnockback * 0.3, 0)
						end
					end
				end
			end
		end
	end
end

function CrawlerStrike.Step(self: CrawlerStrike, now: number, ctx: Context)
	local t = self._tuning
	local bb = ctx.Blackboard
	if not t.StrikeEnabled then
		self:Stop(now, bb, 0)
		return
	end

	if self.Phase == "None" then
		if bb.StrikeRequest ~= true then
			return
		end
		bb.StrikeRequest = false
		local look = self:_aim(ctx)
		if look == nil then
			return
		end
		bb.Striking = true
		self._shotCount = 0
		self._shotsWanted = self._rng:NextInteger(math.max(1, t.StrikeShotsMin), math.max(t.StrikeShotsMin, t.StrikeShotsMax))
		self._publish("StrikeLook", look)
		self._publish("StrikeShot", 0)
		self._publish("StrikeAimShot", 0) -- so last strike's aim can't be taken for this one's
		self._publish("Strike", "Telegraph")
		self:_setPhase("Telegraph", now + t.StrikeTelegraphTime)
		return
	end

	self:_resolve(now)
	if now < self._phaseEnd then
		return
	end

	if self.Phase == "Telegraph" then
		self._publish("Strike", "Volley")
		self:_announceShot(now)
	elseif self.Phase == "Windup" then
		self:_fire(now, ctx)
		if self._shotCount >= self._shotsWanted then
			self:_setPhase("Hold", math.max(now, self._lastArrive) + t.StrikeHoldTime)
		else
			self:_setPhase("Gap", now + self._rng:NextNumber(t.StrikeIntervalMin, math.max(t.StrikeIntervalMin, t.StrikeIntervalMax)))
		end
	elseif self.Phase == "Gap" then
		self:_announceShot(now)
	elseif self.Phase == "Hold" then
		self:_resolve(math.huge) -- anything still flying lands now
		self:Stop(now, bb)
	end
end

function CrawlerStrike.Destroy(self: CrawlerStrike)
	table.clear(self.Shots)
end

return CrawlerStrike
