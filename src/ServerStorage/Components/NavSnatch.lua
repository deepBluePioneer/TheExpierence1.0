--!strict
--[[
	NavSnatch (server): the hunting ball's grab, made on the run. NavGrapple is
	the grab of a ball that stands still; this uses its arms, pins and rips, but
	with its own, quicker phases (numbers in HuntConfig), and never needs the ball
	to stop. NavHunt begins it and moves the ball meanwhile.

	  Warn    the limbs facing them rear back (SnatchWarn): the only warning.
	          A fake ends here, with nothing behind it (Begin's `fake`)
	  Coil    the first arm winds up (SnatchCoil), at their chest
	  Reach   it flies; it holds them, or misses
	  Miss    missed: it hangs limp a moment, then reels in
	  Volley  it holds them: the other arms, one right after another
	  Hold    all have landed; SnatchHold after the last catch it tears
	  Rip     as NavGrapple's

	Publishes what NavGrapple does (Strike, StrikeLook, StrikeShot..., GrabHit<n>,
	GrabRip<n>, GrabCaught, ArmTargetId, CapturedId), so clients draw it the same.
	Clients pick a limb per StrikeShot number: never two of them in one frame.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local MoveConfig = require(ReplicatedStorage.Source.Shared.NavCrawlerConfig)
local BallState = require(ReplicatedStorage.Source.Shared.BallState)
local NavGrapple = require(script.Parent.NavGrapple)

local CHEST = { UpperTorso = true, Torso = true }

local NavSnatch = setmetatable({}, { __index = NavGrapple }) :: any
NavSnatch.__index = NavSnatch

-- NavGrapple's fields, and: Faking, _config, _over (it ended with a catch).
export type NavSnatch = any

function NavSnatch.new(ball: BasePart, config: { [string]: any }): NavSnatch
	local self = NavGrapple.new(ball) :: any
	self.Faking = false
	self._config = config
	return setmetatable(self, NavSnatch)
end

local function rootOf(player: Player?): BasePart?
	local character = player and player.Parent and player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	return if root and root:IsA("BasePart") and humanoid and humanoid.Health > 0 then root else nil
end

function NavSnatch.IsReady(self: NavSnatch): boolean
	return self.Phase == "None" and Workspace:GetServerTimeNow() >= self._readyAt
end

-- Does it have hold of someone (or is it tearing)?
function NavSnatch.IsHolding(self: NavSnatch): boolean
	return self._caughtCount > 0 or self.Phase == "Rip"
end

-- `sudden`: without a warning, they walked into it.
function NavSnatch.Begin(self: NavSnatch, target: Player, fake: boolean, sudden: boolean?)
	local root = rootOf(target)
	if root == nil or not self:IsReady() then
		return
	end
	local config, ball = self._config, self.Ball
	self.Faking = fake
	self._target = target
	self._volley += 1
	self._queue = self:_limbsOf(target)
	for i, part in self._queue do
		if CHEST[part.Name] then
			table.remove(self._queue, i)
			table.insert(self._queue, 1, part)
			break
		end
	end
	self._shotCount, self._lastCatch, self._lastArrive = 0, 0, 0
	BallState.Set(ball, "ArmTargetId", target.UserId)
	BallState.Set(ball, "StrikeLook", root.Position)
	BallState.Set(ball, "StrikeShot", 0)
	BallState.Set(ball, "StrikeAimShot", 0)
	BallState.Set(ball, "Strike", "Telegraph")
	self:_setPhase("Warn", Workspace:GetServerTimeNow() + (if sudden then 0 else config.SnatchWarn))
end

-- Lets go, and rests for `rest` seconds.
function NavSnatch.End(self: NavSnatch, rest: number)
	local now = Workspace:GetServerTimeNow()
	self:_stop(now)
	self.Faking = false
	self._readyAt = now + rest
end

-- Called off: it lost sight of them before it had hold.
function NavSnatch.Cancel(self: NavSnatch)
	if self.Phase ~= "None" and not self:IsHolding() then
		self:End(self._config.SnatchMissRest)
	end
end

-- The next free part's arm winds up. False: every part has had one.
function NavSnatch._coil(self: NavSnatch, now: number, coil: number, phase: string): boolean
	local part: BasePart? = nil
	while part == nil and #self._queue > 0 do
		local nextPart = table.remove(self._queue, 1) :: BasePart
		if nextPart.Parent ~= nil and not self._caught[nextPart] then
			part = nextPart
		end
	end
	if part == nil then
		return false
	end
	self._aimed = part
	self._shotCount += 1
	local ball = self.Ball
	BallState.Set(ball, "StrikeLook", part.Position)
	BallState.Set(ball, "StrikeShotStart", now + coil)
	BallState.Set(ball, "StrikeShot", self._shotCount)
	self:_setPhase(phase, now + coil)
	return true
end

-- The arm that wound up flies at where its part is heading.
function NavSnatch._shoot(self: NavSnatch, now: number, center: Vector3)
	local part = self._aimed
	self._aimed = nil
	if part == nil or part.Parent == nil then
		return
	end
	local speed = self._config.SnatchSpeed
	local lead = part.AssemblyLinearVelocity * ((part.Position - center).Magnitude / speed * MoveConfig.GrabLead)
	if lead.Magnitude > MoveConfig.GrabMaxLead then
		lead = lead.Unit * MoveConfig.GrabMaxLead
	end
	local offset = part.Position + lead - center
	local hit = Workspace:Raycast(center, offset, self:_rayParams())
	local stop = if hit then hit.Position else center + offset
	local flight = (stop - center).Magnitude / speed
	local ball = self.Ball
	BallState.Set(ball, "StrikeShotTime", flight)
	BallState.Set(ball, "StrikeAimHit", true)
	BallState.Set(ball, "StrikeAim", stop)
	BallState.Set(ball, "StrikeAimShot", self._shotCount)
	self._lastArrive = math.max(self._lastArrive, now + flight)
	table.insert(
		self._shots,
		{ Number = self._shotCount, Part = part, To = stop, ArriveAt = now + flight, Blocked = hit ~= nil }
	)
end

function NavSnatch.Step(self: NavSnatch, _feet: Vector3, center: Vector3)
	local config, phase = self._config, self.Phase
	if phase == "None" then
		return
	end
	local now = Workspace:GetServerTimeNow()
	if phase == "Rip" then
		self:_stepRip(now)
		if now >= self._phaseEnd and #self._rips == 0 then
			self:End(MoveConfig.GrabCooldown)
		end
		return
	end
	local root = rootOf(self._target)
	if root == nil then
		self:End(MoveConfig.GrabCooldown)
		return
	end
	self:_resolve(now)
	if phase == "Reach" and self._caughtCount > 0 then
		phase = "Volley"
		self:_setPhase("Volley", now)
	end
	if now < self._phaseEnd then
		return
	end

	local away = (root.Position - center).Magnitude > config.SnatchReach
	if phase == "Warn" and self.Faking then
		self:End(config.FakeRest)
	elseif phase == "Miss" or away and (phase == "Warn" or phase == "Coil") then
		self:End(config.SnatchMissRest)
	elseif phase == "Warn" then
		BallState.Set(self.Ball, "Strike", "Volley")
		self:_coil(now, config.SnatchCoil, "Coil")
	elseif phase == "Coil" then
		self:_shoot(now, center)
		self:_setPhase("Reach", self._lastArrive + 0.05)
	elseif phase == "Reach" then
		self:_setPhase("Miss", now + config.SnatchLimp)
	elseif phase == "Volley" then
		if self._aimed then
			self:_shoot(now, center)
			self:_setPhase("Volley", now + config.SnatchGap)
		elseif not self:_coil(now, config.SnatchNextCoil, "Volley") then
			self:_setPhase("Hold", now)
		end
	elseif phase == "Hold" then
		if #self._shots == 0 and now >= self._lastCatch + config.SnatchHold then
			self:_beginRip(now)
		end
	end
end

return NavSnatch
