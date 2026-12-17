--!strict
--[[
	SecurityCamera (server component, one per Model tagged Tags.SecurityCamera)

	State machine (attribute CameraState, see Shared/SecurityCameras):
	  Sweep       turns left/right (pure function of server time, so clients
	              draw it without replication). A player in the cone and in
	              sight fills Detect over SpotTime.
	  Suspicious  Detect > 0: it turns toward the player it sees. In sight the
	              meter fills; out of sight it drains (DecayTime) back to Sweep.
	  Alarm       Detect reached 1: AlarmUntil = now + AlarmTime (pushed back each
	              time it sees them), drones launch (host:Dispatch), and the
	              tentacle ball is told where they are (host:AlertBall).
	  Cooldown    CooldownTime of not looking, then Sweep.
	  Off         cameras disabled (debug).
	Hidden players (HideSpotId set) are never seen.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local SecurityCameras = require(ReplicatedStorage.Source.Shared.SecurityCameras)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)

export type Host = {
	Tuning: { [string]: any },
	Enabled: boolean,
	Dispatch: (self: any, camera: Model, target: Player) -> (),
	AlertBall: (self: any, position: Vector3) -> (),
	IgnoreList: (self: any) -> { Instance },
}

local SecurityCamera = {}
SecurityCamera.__index = SecurityCamera

export type SecurityCamera = typeof(setmetatable(
	{} :: {
		Model: Model,
		Host: Host,
		State: string,
		Detect: number,
		Target: Player?,
		Yaw: number,
		Pitch: number,
		StateSince: number,
		AlarmUntil: number,
		LastAlert: number,
		LensOffset: CFrame,
		Seen: { [Player]: boolean }, -- debug: who it could see last step
	},
	SecurityCamera
))

local function setIfChanged(instance: Instance, name: string, value: any)
	if instance:GetAttribute(name) ~= value then
		instance:SetAttribute(name, value)
	end
end

function SecurityCamera.new(model: Model, host: Host): SecurityCamera
	local head = model:FindFirstChild("Head")
	local lens = model:FindFirstChild("Lens")
	local offset = CFrame.identity
	if head and lens and head:IsA("BasePart") and lens:IsA("BasePart") then
		offset = head.CFrame:ToObjectSpace(lens.CFrame)
	end
	model:SetAttribute("LensOffset", offset)
	local self = setmetatable({
		Model = model,
		Host = host,
		State = "Sweep",
		Detect = 0,
		Target = nil :: Player?,
		Yaw = 0,
		Pitch = 0,
		StateSince = Workspace:GetServerTimeNow(),
		AlarmUntil = 0,
		LastAlert = -math.huge,
		LensOffset = offset,
		Seen = {},
	}, SecurityCamera)
	self:_publish()
	return self
end

function SecurityCamera._lensCFrame(self: SecurityCamera, yaw: number, pitch: number): CFrame?
	local pivot = SecurityCameras.Pivot(self.Model)
	if pivot == nil then
		return nil
	end
	return SecurityCameras.HeadCFrame(pivot, yaw, pitch) * self.LensOffset
end

-- Points on a character it checks for sight (any one visible counts).
local function samplePoints(character: Model): { Vector3 }
	local out = {}
	for _, name in { "Head", "UpperTorso", "Torso", "HumanoidRootPart" } do
		local p = character:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			table.insert(out, p.Position)
		end
	end
	return out
end

function SecurityCamera._canSee(self: SecurityCamera, lens: CFrame, player: Player): (boolean, Vector3?)
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if character == nil or root == nil or humanoid == nil or humanoid.Health <= 0 then
		return false, nil
	end
	if HidingSpots.StateOf(root) ~= "" then
		return false, nil -- hidden in a cabinet / under a table
	end
	local tuning = self.Host.Tuning
	local cone = SecurityCameras.Get(self.Model, "ConeAngle", tuning) :: number
	local range = SecurityCameras.Get(self.Model, "Range", tuning) :: number
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self.Host:IgnoreList()
	for _, point in samplePoints(character) do
		if SecurityCameras.InCone(lens, point, cone, range) then
			local hit = Workspace:Raycast(lens.Position, point - lens.Position, params)
			if hit == nil or hit.Instance:IsDescendantOf(character) then
				return true, point
			end
		end
	end
	return false, nil
end

-- The closest player it can see from this lens pose, preferring its current target.
function SecurityCamera._look(self: SecurityCamera, lens: CFrame): (Player?, Vector3?)
	table.clear(self.Seen)
	local best, bestPoint, bestDistance = nil, nil, math.huge
	for _, player in Players:GetPlayers() do
		local seen, point = self:_canSee(lens, player)
		if seen and point then
			self.Seen[player] = true
			local distance = (point - lens.Position).Magnitude - (if player == self.Target then 1e4 else 0)
			if distance < bestDistance then
				best, bestPoint, bestDistance = player, point, distance
			end
		end
	end
	return best, bestPoint
end

function SecurityCamera._setState(self: SecurityCamera, state: string, now: number)
	if self.State ~= state then
		self.State = state
		self.StateSince = now
	end
end

-- Turns the head toward (yaw, pitch) at TrackSpeed.
function SecurityCamera._turnToward(self: SecurityCamera, yaw: number, pitch: number, dt: number)
	local tuning = self.Host.Tuning
	local maxYaw = (SecurityCameras.Get(self.Model, "SweepAngle", tuning) :: number) + 25
	yaw = math.clamp(yaw, -maxYaw, maxYaw)
	pitch = math.clamp(pitch, -10, 70)
	local step = (tuning.TrackSpeed :: number) * dt
	self.Yaw += math.clamp(yaw - self.Yaw, -step, step)
	self.Pitch += math.clamp(pitch - self.Pitch, -step, step)
end

function SecurityCamera.Step(self: SecurityCamera, dt: number)
	local now = Workspace:GetServerTimeNow()
	local tuning = self.Host.Tuning
	if not (self.Host.Enabled and tuning.Enabled) then
		self.Detect, self.Target = 0, nil
		self:_setState("Off", now)
		self:_publish()
		return
	end
	if self.State == "Off" then
		self:_setState("Sweep", now)
	end
	local pivot = SecurityCameras.Pivot(self.Model)
	if pivot == nil then
		return
	end

	if self.State == "Cooldown" then
		if now - self.StateSince >= tuning.CooldownTime then
			self:_setState("Sweep", now)
		end
		self:_publish()
		return
	end

	-- Where it's looking this step.
	if self.State == "Sweep" then
		self.Yaw = SecurityCameras.SweepYaw(self.Model, now, tuning)
		self.Pitch = SecurityCameras.Get(self.Model, "Pitch", tuning) :: number
	end
	local lens = self:_lensCFrame(self.Yaw, self.Pitch)
	if lens == nil then
		return
	end
	local seen, point = self:_look(lens)

	if seen and point then
		self.Target = seen
		local yaw, pitch = SecurityCameras.AimAt(pivot, point)
		self:_turnToward(yaw, pitch, dt)
	end

	if self.State == "Sweep" or self.State == "Suspicious" then
		if seen then
			self.Detect = math.min(1, self.Detect + dt / math.max(tuning.SpotTime, 0.05))
			self:_setState("Suspicious", now)
		else
			self.Detect = math.max(0, self.Detect - dt / math.max(tuning.DecayTime, 0.05))
			if self.Detect <= 0 then
				self.Target = nil
				self:_setState("Sweep", now)
			end
		end
		if self.Detect >= 1 and self.Target then
			self:Alarm(self.Target)
		end
	elseif self.State == "Alarm" then
		if seen and point then
			self.AlarmUntil = math.max(self.AlarmUntil, now + tuning.AlarmTime)
			if tuning.AlertBall and now - self.LastAlert >= tuning.AlertInterval then
				self.LastAlert = now
				self.Host:AlertBall(point)
			end
		end
		if now >= self.AlarmUntil then
			self.Detect, self.Target = 0, nil
			self:_setState("Cooldown", now)
		end
	end
	self:_publish()
end

-- Sounds the alarm on a player (also the debug panel's Force alarm).
function SecurityCamera.Alarm(self: SecurityCamera, target: Player)
	local now = Workspace:GetServerTimeNow()
	local tuning = self.Host.Tuning
	self.Target = target
	self.Detect = 1
	self.AlarmUntil = now + tuning.AlarmTime
	local wasAlarm = self.State == "Alarm"
	self:_setState("Alarm", now)
	if not wasAlarm then
		self.Host:Dispatch(self.Model, target)
		local root = target.Character and target.Character:FindFirstChild("HumanoidRootPart")
		if tuning.AlertBall and root and root:IsA("BasePart") then
			self.LastAlert = now
			self.Host:AlertBall(root.Position)
		end
	end
	self:_publish()
end

function SecurityCamera._publish(self: SecurityCamera)
	local model = self.Model
	setIfChanged(model, "CameraState", self.State)
	setIfChanged(model, "Detect", math.floor(self.Detect * 50 + 0.5) / 50)
	setIfChanged(model, "TargetUserId", if self.Target then self.Target.UserId else 0)
	setIfChanged(model, "AimYaw", math.floor(self.Yaw * 10 + 0.5) / 10)
	setIfChanged(model, "AimPitch", math.floor(self.Pitch * 10 + 0.5) / 10)
	setIfChanged(model, "AlarmUntil", if self.State == "Alarm" then self.AlarmUntil else 0)
end

function SecurityCamera.Destroy(self: SecurityCamera)
	table.clear(self.Seen)
end

return SecurityCamera
