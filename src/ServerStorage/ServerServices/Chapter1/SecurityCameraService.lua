--!strict
--[[
	SecurityCameraService (server)

	Gives every Model tagged Tags.SecurityCamera a SecurityCamera component
	(sweep, vision cone, spotted meter, alarm) and runs the SecurityDrone
	component (a small helicopter) an alarm launches from the camera's DroneDock
	(Tags.DroneDock, matched by DockId). One bot per room: a second alarm in
	the room retargets the bot that's out. Drones are confined to their dock's room: the
	DroneArena part with the same DockId (a ZoneRoot zone built from its box,
	relocated out of Workspace so it never blocks rays). Drones steer around
	walls with one shared signed distance field (Verlet/DistanceField) the
	service builds lazily around them. Drone bullets are FastCast rays; a hit on
	a player's character deals DroneDamage. Clients get Shot(drone, origin, direction)
	to draw tracers.

	The alarm also tells the tentacle ball where the player is
	(TentacleBallService:Alert), when AlertBall is on.

	Steps on a Timer (STEP). Dev only (Studio / DebugConfig.AllowedUserIds):
	SetTuning, SetEnabled, ForceAlarm(camera), RecallDrones.
	workspace attribute SecurityCamerasEnabled shows the on/off state.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local FastCast = require(ReplicatedStorage.CustomPackages.FastCastFolder.FastCastRedux)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.SecurityCameraConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local SecurityCamera = require(ServerStorage.Source.Components.SecurityCamera)
local SecurityDrone = require(ServerStorage.Source.Components.SecurityDrone)

local STEP = 1 / 20 -- seconds between camera + drone steps

local SecurityCameraService = Knit.CreateService({
	Name = "SecurityCameraService",
	Client = {
		Shot = Knit.CreateSignal(), -- (drone: BasePart?, origin: Vector3, direction: Vector3) to every client
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		SetEnabled = Knit.CreateSignal(), -- (enabled: boolean), dev only
		ForceAlarm = Knit.CreateSignal(), -- (camera: Model), dev only: alarms on the caller
		RecallDrones = Knit.CreateSignal(), -- (), dev only
	},
})

function SecurityCameraService:KnitInit()
	self._trove = Trove.new()
	self._cameras = {} :: { [Model]: any }
	self._drones = {} :: { any }
	self._droneFolder = nil :: Folder?
	self._arenas = {} :: { [BasePart]: { CFrame: CFrame, Size: Vector3, Zone: any } }
	self._field = nil :: any
	self._seed = 0
	self.Tuning = table.clone(Config)
	self.Enabled = true
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

-- What sight rays and bullets pass through: cameras, docks, drones.
function SecurityCameraService:IgnoreList(): { Instance }
	local list: { Instance } = {}
	for model in self._cameras do
		table.insert(list, model)
	end
	for _, tag in { Tags.DroneDock, Tags.SecurityDrone, Tags.DroneArena } do
		for _, instance in CollectionService:GetTagged(tag) do
			table.insert(list, instance)
		end
	end
	return list
end

function SecurityCameraService:Drones(): { any }
	return self._drones
end

function SecurityCameraService:Field(): any
	return self._field
end

-- A room's security level (cameras sharing the DockId): alarm = one is in
-- Alarm; raised = one is not back to Sweep/Off. Its bot flies home when not raised.
function SecurityCameraService:RoomSecurity(dockId: string): (boolean, boolean)
	local alarm, raised = false, false
	for model, camera in self._cameras do
		if tostring(model:GetAttribute("DockId")) == dockId then
			local state = camera.State
			alarm = alarm or state == "Alarm"
			raised = raised or (state ~= "Sweep" and state ~= "Off")
		end
	end
	return alarm, raised
end

-- A bot saw this player: push back the room's alarm, or raise it again
-- (through the bot's camera) if it had ended.
function SecurityCameraService:ReportSighting(dockId: string, camera: Model, player: Player)
	local now = Workspace:GetServerTimeNow()
	local extended = false
	for model, component in self._cameras do
		if tostring(model:GetAttribute("DockId")) == dockId and component.State == "Alarm" then
			component.AlarmUntil = math.max(component.AlarmUntil, now + self.Tuning.AlarmTime)
			extended = true
		end
	end
	local own = self._cameras[camera]
	if not extended and own and own.State ~= "Off" then
		own:Alarm(player)
	end
end

-- The room box a dock's drones stay in (ZoneRoot zone made on first use).
function SecurityCameraService:_arena(id: unknown): { CFrame: CFrame, Size: Vector3, Zone: any }?
	for _, part in CollectionService:GetTagged(Tags.DroneArena) do
		if part:IsA("BasePart") and part:GetAttribute("DockId") == id and part:IsDescendantOf(Workspace) then
			local arena = self._arenas[part]
			if arena == nil then
				arena = { CFrame = part.CFrame, Size = part.Size, Zone = Zone.fromRegion(part.CFrame, part.Size) }
				self._arenas[part] = arena
			end
			return arena
		end
	end
	return nil
end

local function findDock(id: unknown): BasePart?
	for _, dock in CollectionService:GetTagged(Tags.DroneDock) do
		if dock:IsA("BasePart") and dock:GetAttribute("DockId") == id and dock:IsDescendantOf(Workspace) then
			return dock
		end
	end
	return nil
end

-- Launches the room's bot at a player (one per room / DockId).
function SecurityCameraService:Dispatch(camera: Model, target: Player)
	local dock = findDock(camera:GetAttribute("DockId"))
	if dock == nil then
		warn("[SecurityCameraService] " .. camera:GetFullName() .. " has no DroneDock with DockId " .. tostring(camera:GetAttribute("DockId")))
		return
	end
	local arena = self:_arena(camera:GetAttribute("DockId"))
	if arena == nil then
		warn("[SecurityCameraService] no DroneArena for DockId " .. tostring(camera:GetAttribute("DockId")) .. ": its drones won't be kept in the room")
	end
	-- One bot per room: if this dock's bot is already out, send it after this player.
	local id = tostring(camera:GetAttribute("DockId"))
	for _, drone in self._drones do
		if drone.DockId == id and not drone.Dead then
			drone:Retarget(camera, target)
			return
		end
	end
	self._seed += 1
	local spawn = dock.CFrame * CFrame.new(0, 0, -2.5)
	local slot = self._seed * 2.4 -- where on the ring around the player it holds
	table.insert(self._drones, SecurityDrone.new(self, camera, spawn, arena, target, self._droneFolder :: Folder, self._seed, slot))
end

function SecurityCameraService:AlertBall(position: Vector3)
	local ok, ball = pcall(Knit.GetService, "TentacleBallService")
	if ok and ball and ball.Alert then
		ball:Alert(position)
	end
end

function SecurityCameraService:Shoot(drone: BasePart, origin: Vector3, direction: Vector3)
	local t = self.Tuning
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self:IgnoreList()
	local behavior = FastCast.newBehavior()
	behavior.RaycastParams = params
	behavior.MaxDistance = t.DroneFireRange * 1.5
	self._caster:Fire(origin, direction, t.DroneBulletSpeed, behavior)
	-- The drone too: clients start the tracer at the drone as they see it
	-- (replication puts it a little behind the server's position).
	self.Client.Shot:FireAll(drone, origin, direction)
end

function SecurityCameraService:_onBulletHit(result: RaycastResult)
	local model = result.Instance:FindFirstAncestorOfClass("Model")
	local humanoid = model and model:FindFirstChildOfClass("Humanoid")
	if model and humanoid and Players:GetPlayerFromCharacter(model) and humanoid.Health > 0 then
		humanoid:TakeDamage(self.Tuning.DroneDamage)
	end
end

function SecurityCameraService:RecallDrones()
	for _, drone in self._drones do
		drone.State = "Return"
		table.clear(drone.Waypoints)
		drone.NextPath = 0
	end
end

function SecurityCameraService:SetEnabled(enabled: boolean)
	self.Enabled = enabled
	if not enabled then
		for _, drone in self._drones do
			drone:Destroy()
		end
		table.clear(self._drones)
	end
	Workspace:SetAttribute("SecurityCamerasEnabled", enabled)
end

function SecurityCameraService:_step(dt: number)
	for _, camera in self._cameras do
		camera:Step(dt)
	end
	-- Keep the distance field built around every drone (a few chunks per step).
	for _, drone in self._drones do
		if drone.Part.Parent then
			self._field:EnsureAround(drone.Part.Position, self.Tuning.DroneClearance + 6)
		end
	end
	self._field:Process()
	for i = #self._drones, 1, -1 do
		local drone = self._drones[i]
		if not drone:Step(dt) then
			drone:Destroy()
			table.remove(self._drones, i)
		end
	end
end

function SecurityCameraService:KnitStart()
	local trove = self._trove
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "SecurityDrones"
	folder.Parent = Workspace
	self._droneFolder = folder
	self._field = DistanceField.new({
		CellSize = 2,
		ChunkCells = 8,
		MaxDistance = 8,
		ChunksPerFrame = 4,
		Exclude = { folder },
	})
	trove:Add(function()
		for _, arena in self._arenas do
			arena.Zone:destroy()
		end
		table.clear(self._arenas)
	end)

	self._caster = FastCast.new()
	trove:Connect(self._caster.RayHit, function(_cast, result: RaycastResult)
		self:_onBulletHit(result)
	end)

	-- Tag pattern: cameras stream in and out.
	local function onAdded(instance: Instance)
		if instance:IsA("Model") and self._cameras[instance] == nil then
			self._cameras[instance] = SecurityCamera.new(instance, self)
		end
	end
	local function onRemoved(instance: Instance)
		local camera = self._cameras[instance :: Model]
		if camera then
			self._cameras[instance :: Model] = nil
			camera:Destroy()
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.SecurityCamera), onAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.SecurityCamera), onRemoved)
	for _, instance in CollectionService:GetTagged(Tags.SecurityCamera) do
		onAdded(instance)
	end

	local stepTimer = trove:Add(Timer.new(STEP))
	trove:Connect(stepTimer.Tick, function()
		self:_step(STEP)
	end)
	stepTimer:StartNow()
	trove:Add(function()
		for _, drone in self._drones do
			drone:Destroy()
		end
		table.clear(self._drones)
	end)

	Workspace:SetAttribute("SecurityCamerasEnabled", self.Enabled)

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not canTune(player) or typeof(key) ~= "string" or Config[key] == nil then
			return
		end
		if typeof(value) ~= typeof(Config[key]) then
			return
		end
		if typeof(value) == "number" and (value ~= value or math.abs(value) > 1e5) then
			return
		end
		self.Tuning[key] = value
	end)
	trove:Connect(self.Client.SetEnabled, function(player: Player, enabled: unknown)
		if canTune(player) and typeof(enabled) == "boolean" then
			self:SetEnabled(enabled)
		end
	end)
	trove:Connect(self.Client.ForceAlarm, function(player: Player, model: unknown)
		if not canTune(player) or typeof(model) ~= "Instance" then
			return
		end
		local camera = self._cameras[model :: Model]
		if camera and self.Enabled then
			camera:Alarm(player)
		end
	end)
	trove:Connect(self.Client.RecallDrones, function(player: Player)
		if canTune(player) then
			self:RecallDrones()
		end
	end)
end

return SecurityCameraService
