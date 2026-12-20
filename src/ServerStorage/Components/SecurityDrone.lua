--!strict
--[[
	SecurityDrone (server component)

	A small security helicopter a SecurityCamera's alarm launches from its
	DroneDock (one per room: the service retargets it rather than launching a
	second). The physics root is an invisible ball (stable collisions); the
	helicopter body (egg fuselage, nose light, tail boom + fin, skids, rotor
	mast) is welded to it, massless. Rotor blades are client-only and spun by
	SecurityCameraController (smooth, no replication).
	It is confined to its room: the dock's DroneArena box (a ZoneRoot zone says
	whether the player is in the room; every goal is clamped inside the box), so
	doorways never matter. If the player leaves the room the drones wait at the
	edge nearest them and shoot through the opening if they can see them.

	Flying = steering forces summed each step (STEP from the service):
	  seek       toward a hover slot around the player: DroneKeepDistance out,
	             DroneHover up, at the drone's own slot angle (drones spread
	             around the player) that slowly orbits (DroneOrbitSpeed)
	  keep away  pushed off the player when closer than the keep distance
	  separate   pushed off other drones within DroneSeparation
	  field      the shared signed distance field (Verlet/DistanceField, built
	             lazily around the drones by the service): sampled here and
	             ahead along the velocity; closer than DroneClearance to any
	             wall/prop pushes out along the field's gradient
	  feelers    three long raycasts fanned ahead (DroneFeelerLength): a hit
	             pushes along its normal, for walls beyond the field's reach
	  contain    pulled back inside the arena box (minus DroneArenaMargin)
	The sum is capped at DroneSpeed, low-passed (DroneSmoothing seconds), and
	the commanded velocity turns toward it at most DroneAccel studs/s². Smooth
	flight: a VectorForce cancels gravity and the LinearVelocity's force is
	capped to that acceleration, so the physics engine eases between the
	service's 20 Hz steps instead of snapping. Attitude like a helicopter: yaw
	toward the player (else along its flight), nose down with forward speed,
	rolled with sideways speed (DroneTilt degrees at full speed).

	Aggressive: while a camera in its room is in Alarm, it knows where the
	target is even out of sight (the camera network relays it); otherwise it
	uses its own sight. Every time it sees a player it reports the sighting
	(host:ReportSighting), which keeps or re-raises the room's alarm, so a bot
	in a fight keeps the alarm going. Hidden players can't be found.

	Losing them: after DroneLoseTime without a fix it switches to Search: it
	flies to where it last saw them, then hops between points around there
	(DroneSearchRadius, growing over time; a new point every DroneSearchHop
	seconds or on arrival), slower (DroneSearchSpeed) and slowly turning to
	scan. Any visible player in the room becomes its target (back to Hunt).
	It only flies home when the room's security is back to normal: every camera
	with its DockId is in Sweep (or Off). There is no time limit while the
	security level is raised (Suspicious, Alarm or Cooldown).
	Stuck (barely moving, far from the goal, DroneStuckTime): it switches to the
	opposite slot and lifts.

	States (attribute DroneState, part tagged Tags.SecurityDrone): Hunt, Search, Return.
	Debug attributes: Goal (Vector3), TargetUserId.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)

local Tags = require(ReplicatedStorage.Source.Tags)
local HidingSpots = require(ReplicatedStorage.Source.Shared.HidingSpots)

export type Arena = { CFrame: CFrame, Size: Vector3, Zone: any? }

export type Host = {
	Tuning: { [string]: any },
	IgnoreList: (self: any) -> { Instance },
	Shoot: (self: any, drone: BasePart, origin: Vector3, direction: Vector3) -> (),
	Drones: (self: any) -> { any },
	Field: (self: any) -> any, -- DistanceField (Sample(position) -> distance?, gradient?)
	-- The room's security level: alarm = a camera with this DockId is in Alarm;
	-- raised = any of them is not back to Sweep/Off.
	RoomSecurity: (self: any, dockId: string) -> (boolean, boolean),
	-- The drone saw this player: keep (or re-raise) the room's alarm.
	ReportSighting: (self: any, dockId: string, camera: Model, player: Player) -> (),
}

local SecurityDrone = {}
SecurityDrone.__index = SecurityDrone

export type SecurityDrone = typeof(setmetatable(
	{} :: {
		Part: BasePart,
		Host: Host,
		Camera: Model,
		Dock: CFrame,
		Arena: Arena?,
		Target: Player?,
		State: string,
		Born: number,
		LastSeen: Vector3?,
		LastSeenTime: number,
		LostFor: number,
		NextBurst: number,
		Slot: number, -- radians around the player
		Seed: number,
		Velocity: Vector3, -- commanded velocity
		Desired: Vector3, -- low-passed steering result
		DockId: string,
		StuckFor: number,
		SearchGoal: Vector3?,
		SearchUntil: number,
		SearchSince: number,
		NextReport: number,
		Mover: LinearVelocity,
		Turn: AlignOrientation,
		Random: Random,
		Trove: any,
		Dead: boolean,
	},
	SecurityDrone
))

-- Long feelers fanned around the heading (yaw, pitch in degrees).
local FAN = { { 0, 0 }, { 30, 8 }, { -30, 8 } }
-- Field samples: now and this many seconds ahead along the velocity.
local LOOKAHEAD = { 0, 0.2, 0.45 }

local BODY_COLOR = Color3.fromRGB(38, 40, 46)
local TRIM_COLOR = Color3.fromRGB(205, 160, 40)

-- A massless visual part welded to the root at an offset.
local function piece(root: BasePart, name: string, size: Vector3, offset: CFrame, color: Color3, material: Enum.Material, shape: Enum.PartType?): BasePart
	local p = Instance.new("Part")
	p.Name = name
	p.Size = size
	if shape then
		p.Shape = shape
	end
	p.Color = color
	p.Material = material
	p.CanCollide = false
	p.CanQuery = false
	p.CanTouch = false
	p.Massless = true
	p.CastShadow = false
	p.CFrame = root.CFrame * offset
	local weld = Instance.new("WeldConstraint")
	weld.Part0, weld.Part1 = root, p
	weld.Parent = p
	p.Parent = root
	return p
end

local function build(dock: CFrame, trove: any): (BasePart, LinearVelocity, AlignOrientation)
	-- Physics root: an invisible ball.
	local root = trove:Add(Instance.new("Part"))
	root.Name = "SecurityDrone"
	root.Shape = Enum.PartType.Ball
	root.Size = Vector3.new(2.4, 2.4, 2.4)
	root.Transparency = 1
	root.CFrame = dock
	root.CanCollide = true
	root.CanTouch = false
	root.CustomPhysicalProperties = PhysicalProperties.new(0.5, 0.3, 0.1, 1, 1)

	-- Helicopter body (visual, massless). Forward = -Z (LookVector).
	local body = piece(root, "Body", Vector3.new(1.7, 1.5, 2.8), CFrame.identity, BODY_COLOR, Enum.Material.SmoothPlastic)
	local mesh = Instance.new("SpecialMesh")
	mesh.MeshType = Enum.MeshType.Sphere
	mesh.Parent = body
	local nose = piece(root, "Eye", Vector3.new(0.75, 0.75, 0.75), CFrame.new(0, -0.1, -1.25), Color3.fromRGB(255, 40, 40), Enum.Material.Neon, Enum.PartType.Ball)
	local light = Instance.new("SpotLight")
	light.Color = Color3.fromRGB(255, 60, 50)
	light.Angle = 35
	light.Range = 22
	light.Brightness = 3
	light.Face = Enum.NormalId.Front
	light.Parent = nose
	piece(root, "TailBoom", Vector3.new(0.35, 0.35, 2.6), CFrame.new(0, 0.25, 2.4), BODY_COLOR, Enum.Material.Plastic)
	piece(root, "TailFin", Vector3.new(0.12, 0.9, 0.6), CFrame.new(0, 0.6, 3.5), TRIM_COLOR, Enum.Material.SmoothPlastic)
	piece(root, "TailHub", Vector3.new(0.3, 0.3, 0.3), CFrame.new(0.25, 0.5, 3.55), BODY_COLOR, Enum.Material.Plastic, Enum.PartType.Ball)
	for _, side in { -1, 1 } do
		piece(root, "Skid", Vector3.new(0.15, 0.15, 2.6), CFrame.new(side * 0.75, -1.05, 0), TRIM_COLOR, Enum.Material.Plastic)
		piece(root, "Strut", Vector3.new(0.12, 0.5, 0.12), CFrame.new(side * 0.65, -0.8, -0.6), BODY_COLOR, Enum.Material.Plastic)
		piece(root, "Strut", Vector3.new(0.12, 0.5, 0.12), CFrame.new(side * 0.65, -0.8, 0.6), BODY_COLOR, Enum.Material.Plastic)
	end
	piece(root, "Mast", Vector3.new(0.25, 0.45, 0.25), CFrame.new(0, 0.95, 0), BODY_COLOR, Enum.Material.Plastic)

	local attachment = Instance.new("Attachment")
	attachment.Parent = root
	-- Hover: cancel gravity (the root carries all the mass; the body is massless).
	local lift = Instance.new("VectorForce")
	lift.Attachment0 = attachment
	lift.RelativeTo = Enum.ActuatorRelativeTo.World
	lift.ApplyAtCenterOfMass = true
	lift.Force = Vector3.new(0, root:GetMass() * Workspace.Gravity, 0)
	lift.Parent = root
	local mover = Instance.new("LinearVelocity")
	mover.Attachment0 = attachment
	mover.RelativeTo = Enum.ActuatorRelativeTo.World
	mover.VelocityConstraintMode = Enum.VelocityConstraintMode.Vector
	mover.ForceLimitMode = Enum.ForceLimitMode.Magnitude
	mover.MaxForce = root:GetMass() * 100
	mover.VectorVelocity = Vector3.zero
	mover.Parent = root
	local turn = Instance.new("AlignOrientation")
	turn.Mode = Enum.OrientationAlignmentMode.OneAttachment
	turn.Attachment0 = attachment
	turn.Responsiveness = 9
	turn.MaxAngularVelocity = 4
	turn.MaxTorque = 20000
	turn.CFrame = dock.Rotation
	turn.Parent = root
	root:AddTag(Tags.SecurityDrone)
	return root, mover, turn
end

function SecurityDrone.new(host: Host, camera: Model, dock: CFrame, arena: Arena?, target: Player, parent: Instance, seed: number, slot: number): SecurityDrone
	local trove = Trove.new()
	local part, mover, turn = build(dock, trove)
	local tuning = host.Tuning
	local self = setmetatable({
		Part = part,
		Host = host,
		Camera = camera,
		Dock = dock,
		Arena = arena,
		Target = target :: Player?,
		State = "Hunt",
		Born = time(),
		LastSeen = nil :: Vector3?,
		LastSeenTime = time(),
		LostFor = 0,
		NextBurst = time() + 1, -- a moment to get clear of the dock
		Slot = slot,
		Seed = seed,
		Velocity = dock.LookVector * tuning.DroneSpeed * 0.4, -- launch out of the dock
		Desired = dock.LookVector * tuning.DroneSpeed * 0.4,
		DockId = tostring(camera:GetAttribute("DockId")),
		StuckFor = 0,
		SearchGoal = nil :: Vector3?,
		SearchUntil = 0,
		SearchSince = 0,
		NextReport = 0,
		Mover = mover,
		Turn = turn,
		Random = Random.new(seed),
		Trove = trove,
		Dead = false,
	}, SecurityDrone)
	mover.VectorVelocity = self.Velocity
	part:SetAttribute("DroneState", "Hunt")
	part:SetAttribute("TargetUserId", target.UserId)
	part.Parent = parent
	return self
end

---------------------------------------------------------------------------
-- Knowing where the target is
---------------------------------------------------------------------------
local function aimPoint(character: Model): Vector3?
	for _, name in { "UpperTorso", "Torso", "HumanoidRootPart", "Head" } do
		local p = character:FindFirstChild(name)
		if p and p:IsA("BasePart") then
			return p.Position
		end
	end
	return nil
end

function SecurityDrone._params(self: SecurityDrone): RaycastParams
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = self.Host:IgnoreList()
	return params
end

-- The target's aim point if they can be found at all (alive, not hidden), and
-- whether this drone has a clear line of sight to it.
function SecurityDrone._locate(self: SecurityDrone, params: RaycastParams, who: Player?): (Vector3?, boolean)
	local target = who or self.Target
	local character = target and target.Parent and target.Character
	if character == nil then
		return nil, false
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if humanoid == nil or humanoid.Health <= 0 or root == nil or HidingSpots.StateOf(root) ~= "" then
		return nil, false
	end
	local point = aimPoint(character)
	if point == nil then
		return nil, false
	end
	local from = self.Part.Position
	local hit = Workspace:Raycast(from, point - from, params)
	return point, hit == nil or hit.Instance:IsDescendantOf(character)
end

function SecurityDrone._inRoom(self: SecurityDrone, point: Vector3): boolean
	local arena = self.Arena
	if arena == nil then
		return true
	end
	if arena.Zone then
		return arena.Zone:findPoint(point) == true
	end
	local p = arena.CFrame:PointToObjectSpace(point)
	local h = arena.Size / 2
	return math.abs(p.X) <= h.X and math.abs(p.Y) <= h.Y and math.abs(p.Z) <= h.Z
end

-- Clamps a point into the arena box shrunk by the margin.
function SecurityDrone._clamp(self: SecurityDrone, point: Vector3): Vector3
	local arena = self.Arena
	if arena == nil then
		return point
	end
	local margin = self.Host.Tuning.DroneArenaMargin
	local h = arena.Size / 2 - Vector3.one * margin
	h = Vector3.new(math.max(h.X, 0), math.max(h.Y, 0), math.max(h.Z, 0))
	local p = arena.CFrame:PointToObjectSpace(point)
	return arena.CFrame:PointToWorldSpace(Vector3.new(math.clamp(p.X, -h.X, h.X), math.clamp(p.Y, -h.Y, h.Y), math.clamp(p.Z, -h.Z, h.Z)))
end

-- The nearest player in the room this drone can see right now (not hidden).
function SecurityDrone._spot(self: SecurityDrone, params: RaycastParams): (Player?, Vector3?)
	local range = self.Host.Tuning.DroneFireRange
	local position = self.Part.Position
	local best, bestPoint, bestDistance = nil, nil, math.huge
	for _, player in Players:GetPlayers() do
		local point, visible = self:_locate(params, player)
		if point and visible and self:_inRoom(point) then
			local distance = (point - position).Magnitude
			if distance <= range and distance < bestDistance then
				best, bestPoint, bestDistance = player, point, distance
			end
		end
	end
	return best, bestPoint
end

-- Next point to search: around where it last saw them, widening over time.
function SecurityDrone._nextSearchPoint(self: SecurityDrone, now: number): Vector3
	local t = self.Host.Tuning
	local centre = self.LastSeen or self.Part.Position
	local widen = math.clamp((now - self.SearchSince) / 10, 0, 1) -- reaches full radius after 10 s
	local radius = t.DroneSearchRadius * (0.35 + 0.65 * widen)
	local angle = self.Random:NextNumber(0, math.pi * 2)
	local reach = self.Random:NextNumber(0.4, 1) * radius
	local offset = Vector3.new(math.cos(angle) * reach, t.DroneHover + self.Random:NextNumber(-1.5, 2.5), math.sin(angle) * reach)
	return self:_clamp(centre + offset)
end

---------------------------------------------------------------------------
-- Steering
---------------------------------------------------------------------------
-- Hover slot around a known player position.
function SecurityDrone._slotGoal(self: SecurityDrone, point: Vector3, now: number): Vector3
	local t = self.Host.Tuning
	local angle = self.Slot + math.rad(t.DroneOrbitSpeed) * now
	local ring = Vector3.new(math.cos(angle), 0, math.sin(angle)) * t.DroneKeepDistance
	local bob = math.sin(now * 2.1 + self.Seed) * 0.6
	return self:_clamp(point + ring + Vector3.new(0, t.DroneHover + bob, 0))
end

local function capped(v: Vector3, max: number): Vector3
	local m = v.Magnitude
	if m > max and m > 1e-6 then
		return v * (max / m)
	end
	return v
end

function SecurityDrone._steer(self: SecurityDrone, goal: Vector3, player: Vector3?, params: RaycastParams): Vector3
	local t = self.Host.Tuning
	local position = self.Part.Position
	local speed = if self.State == "Search" then t.DroneSpeed * t.DroneSearchSpeed else t.DroneSpeed

	-- Seek (slowing in the last few studs).
	local toGoal = goal - position
	local distance = toGoal.Magnitude
	local force = if distance > 1e-3 then toGoal.Unit * speed * math.clamp(distance / 6, 0, 1) else Vector3.zero

	-- Keep away from the player.
	if player then
		local away = position - player
		local flat = Vector3.new(away.X, 0, away.Z)
		local keep = t.DroneKeepDistance * 0.75
		if flat.Magnitude < keep and flat.Magnitude > 1e-3 then
			force += flat.Unit * speed * (1 - flat.Magnitude / keep) * 1.5
		end
	end

	-- Separation from the other drones.
	for _, other in self.Host:Drones() do
		if other ~= self and other.Part.Parent then
			local offset = position - other.Part.Position
			local d = offset.Magnitude
			if d < t.DroneSeparation and d > 1e-3 then
				force += offset.Unit * speed * (1 - d / t.DroneSeparation) * t.DroneSeparationWeight
			end
		end
	end

	-- Distance field: keep DroneClearance from every surface, here and ahead.
	local field = self.Host:Field()
	local clearance = t.DroneClearance
	for i, ahead in LOOKAHEAD do
		local sampleAt = position + self.Velocity * ahead
		local d, gradient = field:Sample(sampleAt)
		if d and gradient and d < clearance and gradient.Magnitude > 1e-3 then
			local weight = if i == 1 then 1 else 0.6 -- what's here matters most
			force += gradient.Unit * speed * (1 - math.max(d, 0) / clearance) * t.DroneAvoidWeight * weight
		end
	end

	-- Long feelers ahead (the field only reaches a few studs).
	local heading = if self.Velocity.Magnitude > 1 then self.Velocity.Unit elseif distance > 1e-3 then toGoal.Unit else Vector3.zAxis
	local frame = CFrame.lookAt(Vector3.zero, heading, if math.abs(heading.Y) > 0.95 then Vector3.xAxis else Vector3.yAxis)
	local length = t.DroneFeelerLength
	for _, f in FAN do
		local direction = (frame * CFrame.Angles(math.rad(f[2]), math.rad(f[1]), 0)).LookVector
		local hit = Workspace:Raycast(position, direction * length, params)
		if hit then
			local closeness = 1 - (hit.Position - position).Magnitude / length
			force += hit.Normal * speed * closeness * t.DroneAvoidWeight * 0.7
		end
	end

	-- Stay in the room (not while flying home: the dock is on the room's wall).
	if self.State ~= "Return" then
		local inside = self:_clamp(position)
		if (inside - position).Magnitude > 0.1 then
			force += (inside - position).Unit * speed * 2
		end
	end

	return capped(force, speed)
end

---------------------------------------------------------------------------
-- Shooting
---------------------------------------------------------------------------
function SecurityDrone._burst(self: SecurityDrone)
	local t = self.Host.Tuning
	for i = 0, math.max(1, math.floor(t.DroneBurst)) - 1 do
		self.Trove:AddPromise(Promise.delay(i * t.DroneShotGap):andThen(function()
			if self.Dead then
				return
			end
			local point, visible = self:_locate(self:_params())
			if point == nil or not visible then
				return
			end
			local origin = self.Part.Position + (point - self.Part.Position).Unit * 1.6
			local spread = math.rad(t.DroneSpread)
			local direction = (CFrame.lookAt(origin, point) * CFrame.Angles(
				self.Random:NextNumber(-spread, spread),
				self.Random:NextNumber(-spread, spread),
				0
			)).LookVector
			self.Host:Shoot(self.Part, origin, direction)
		end))
	end
end

-- A new alarm in its room: chase this player (the room keeps one bot).
function SecurityDrone.Retarget(self: SecurityDrone, camera: Model, target: Player)
	self.Camera = camera
	self.Target = target
	self.State = "Hunt"
	self.LostFor = 0
	self.SearchGoal = nil
	self.Born = time()
	self.Part:SetAttribute("TargetUserId", target.UserId)
end

---------------------------------------------------------------------------
-- Step
---------------------------------------------------------------------------
-- Returns false once the drone is home (the host then destroys it).
function SecurityDrone.Step(self: SecurityDrone, dt: number): boolean
	if self.Dead or self.Part.Parent == nil then
		return false
	end
	local t = self.Host.Tuning
	local now = time()
	local position = self.Part.Position
	local params = self:_params()
	local alarm, raised = self.Host:RoomSecurity(self.DockId)

	local point, visible = nil, false
	if self.State ~= "Return" then
		point, visible = self:_locate(params)
		if not visible then
			-- Anyone else in sight in the room becomes the target.
			local other, otherPoint = self:_spot(params)
			if other and otherPoint then
				self.Target, point, visible = other, otherPoint, true
				self.Part:SetAttribute("TargetUserId", other.UserId)
			end
		end
		local inRoom = point ~= nil and self:_inRoom(point)
		if point and (visible or alarm) then
			-- Seen, or relayed by the alarm: a live fix on them. Out of the room
			-- the slot is clamped to the room's edge nearest them (they wait there).
			self.LastSeen = point
			self.LastSeenTime = now
		else
			point = nil
		end
		if visible and self.Target and now >= self.NextReport then
			self.NextReport = now + 0.5
			self.Host:ReportSighting(self.DockId, self.Camera, self.Target)
		end
		-- The clock to searching runs unless they can see them or they're in the room.
		if visible or (point ~= nil and inRoom) then
			self.LostFor = 0
			if self.State == "Search" then
				self.State = "Hunt"
				self.SearchGoal = nil
			end
		else
			self.LostFor += dt
			if self.State == "Hunt" and self.LostFor >= t.DroneLoseTime then
				self.State = "Search"
				self.SearchSince = now
				self.SearchGoal = self.LastSeen and self:_clamp(self.LastSeen + Vector3.new(0, t.DroneHover, 0))
				self.SearchUntil = now + t.DroneSearchHop * 2 -- time to get to the last sighting
			end
		end
		-- Home only once the room's security is back to normal.
		if not raised then
			self.State = "Return"
		end
	end

	local goal: Vector3
	local player: Vector3? = nil
	if self.State == "Return" then
		-- Home = close to the dock (it's on a wall, inside the clearance the field keeps).
		goal = self.Dock.Position + self.Dock.LookVector * 2
		if (position - self.Dock.Position).Magnitude < t.DroneClearance + 2.5 then
			return false
		end
	elseif self.State == "Search" then
		local searchGoal = self.SearchGoal
		if searchGoal == nil or now >= self.SearchUntil or (searchGoal - position).Magnitude < 4 then
			searchGoal = self:_nextSearchPoint(now)
			self.SearchGoal = searchGoal
			self.SearchUntil = now + t.DroneSearchHop
		end
		goal = searchGoal :: Vector3
	else
		player = point or self.LastSeen
		goal = if player then self:_slotGoal(player, now) else position
		if visible and point and now >= self.NextBurst and (point - position).Magnitude <= t.DroneFireRange then
			self.NextBurst = now + t.DroneFireInterval
			self:_burst()
		end
	end

	-- Fly: low-pass the steering, then turn the commanded velocity toward it at
	-- most DroneAccel. The LinearVelocity's force is capped to that acceleration
	-- (plus a margin), so physics eases between steps.
	local steer = self:_steer(goal, player, params)
	self.Desired = self.Desired:Lerp(steer, 1 - math.exp(-dt / math.max(t.DroneSmoothing, 0.01)))
	local change = capped(self.Desired - self.Velocity, t.DroneAccel * dt)
	self.Velocity = capped(self.Velocity + change, t.DroneSpeed)
	self.Mover.VectorVelocity = self.Velocity
	self.Mover.MaxForce = self.Part:GetMass() * t.DroneAccel * 1.5

	-- Stuck: barely moving while far from the goal.
	if (goal - position).Magnitude > 4 and self.Part.AssemblyLinearVelocity.Magnitude < 2 then
		self.StuckFor += dt
		if self.StuckFor >= t.DroneStuckTime then
			self.StuckFor = 0
			self.Slot += math.pi
			self.Desired += Vector3.new(0, t.DroneSpeed * 0.5, 0) -- eased in like any steering
		end
	else
		self.StuckFor = 0
	end

	-- Helicopter attitude: yaw toward the player while hunting (else along its
	-- flight), nose down with forward speed, rolled with sideways speed.
	local lookAt = if player and self.State == "Hunt" then player else position + self.Velocity
	if self.State == "Search" and self.Velocity.Magnitude < 4 then
		-- Hovering on a search point: turn slowly to scan the room.
		local scan = now * 0.9 + self.Seed
		lookAt = position + Vector3.new(math.cos(scan), 0, math.sin(scan)) * 10
	end
	local flat = Vector3.new(lookAt.X - position.X, 0, lookAt.Z - position.Z)
	if flat.Magnitude > 0.5 then
		local yawFrame = CFrame.lookAt(Vector3.zero, flat.Unit)
		local speed = math.max(t.DroneSpeed, 1)
		local forward = yawFrame.LookVector:Dot(self.Velocity) / speed
		local side = yawFrame.RightVector:Dot(self.Velocity) / speed
		local tilt = math.rad(t.DroneTilt)
		self.Turn.CFrame = yawFrame * CFrame.Angles(-forward * tilt, 0, -side * tilt)
	end

	if self.Part:GetAttribute("DroneState") ~= self.State then
		self.Part:SetAttribute("DroneState", self.State)
	end
	self.Part:SetAttribute("Goal", goal)
	return true
end

function SecurityDrone.Destroy(self: SecurityDrone)
	self.Dead = true
	self.Trove:Destroy()
end

return SecurityDrone
