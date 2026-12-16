--!strict
--[[
	TentacleBall component (client, visual only).

	One per ball tagged Tags.TentacleBall. Builds jointed Verlet limbs pinned over
	the ball's surface and renders them with pooled parts. Created and destroyed
	by TentacleBallController's tag handler, so it follows the ball streaming in
	and out.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local VerletChain = require(ReplicatedStorage.Source.Verlet.VerletChain)

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))

type PartCache = {
	GetPart: (self: PartCache) -> BasePart,
	ReturnPart: (self: PartCache, part: BasePart) -> (),
}

type Limb = {
	Chain: VerletChain.VerletChain,
	LocalRoot: Vector3, -- root point in the ball's object space
	LocalDirection: Vector3, -- outward direction in the ball's object space
	Rest: { number }, -- cumulative rest distance of each point from the root
	Targets: { Vector3 }, -- scratch: rest-pose target per point
	Segments: { BasePart },
	Joints: { BasePart },
}

local TentacleBall = {}
TentacleBall.__index = TentacleBall

type TentacleBallData = {
	Ball: BasePart,
	Radius: number,
	Limbs: { Limb },
	Random: Random,
	StepCounter: number,
	FloorY: number,
	_segmentCache: PartCache,
	_jointCache: PartCache,
	_settings: { [string]: any },
}

export type TentacleBall = typeof(setmetatable({} :: TentacleBallData, TentacleBall))

local function readSettings(ball: BasePart): { [string]: any }
	local settings = {}
	for key, default in Config do
		local override = ball:GetAttribute(key)
		settings[key] = if override ~= nil and typeof(override) == typeof(default) then override else default
	end
	return settings
end

-- Evenly spread directions over a sphere (Fibonacci lattice).
local function fibonacciDirection(index: number, count: number): Vector3
	local y = 1 - (index - 0.5) / count * 2
	local ring = math.sqrt(math.max(0, 1 - y * y))
	local phi = index * GOLDEN_ANGLE
	return Vector3.new(math.cos(phi) * ring, y, math.sin(phi) * ring)
end

function TentacleBall.new(ball: BasePart, segmentCache: PartCache, jointCache: PartCache): TentacleBall
	local settings = readSettings(ball)
	local radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2
	local random = Random.new(settings.Seed)

	local self: TentacleBallData = {
		Ball = ball,
		Radius = radius,
		Limbs = {},
		Random = random,
		StepCounter = 0,
		FloorY = -math.huge,
		_segmentCache = segmentCache,
		_jointCache = jointCache,
		_settings = settings,
	}
	local object = setmetatable(self, TentacleBall)
	object:_buildLimbs()
	return object
end

function TentacleBall._buildLimbs(self: TentacleBall)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local segmentCount: number = s.Segments

	for index = 1, s.LimbCount do
		local localDirection = fibonacciDirection(index, s.LimbCount)
		local localRoot = localDirection * (self.Radius * 0.95)
		local total = self.Random:NextNumber(s.MinLength, s.MaxLength)

		local lengths = {}
		local rest = { 0 }
		for segment = 1, segmentCount do
			local jitter = 1 + self.Random:NextNumber(-s.LengthJitter, s.LengthJitter)
			lengths[segment] = total / segmentCount * jitter
			rest[segment + 1] = rest[segment] + lengths[segment]
		end

		local chain = VerletChain.new(
			ballCFrame:PointToWorldSpace(localRoot),
			ballCFrame:VectorToWorldSpace(localDirection),
			lengths,
			s.BendRatio
		)

		local segments, joints = {}, {}
		for segment = 1, segmentCount do
			local t = (segment - 1) / math.max(1, segmentCount - 1)
			local thickness = s.Thickness + (s.TipThickness - s.Thickness) * t

			local part = self._segmentCache:GetPart()
			part.Size = Vector3.new(thickness, thickness, lengths[segment])
			part.Color = s.LimbColor
			segments[segment] = part

			local joint = self._jointCache:GetPart()
			local jointSize = thickness * s.JointScale
			joint.Size = Vector3.new(jointSize, jointSize, jointSize)
			joint.Color = s.JointColor
			joints[segment] = joint
		end

		table.insert(self.Limbs, {
			Chain = chain,
			LocalRoot = localRoot,
			LocalDirection = localDirection,
			Rest = rest,
			Targets = table.create(segmentCount + 1, Vector3.zero),
			Segments = segments,
			Joints = joints,
		})
	end
end

-- Called by the controller before stepping, with the ground height under the ball.
function TentacleBall.SetFloor(self: TentacleBall, floorY: number)
	self.FloorY = floorY
end

-- One fixed physics step.
function TentacleBall.Step(self: TentacleBall, dt: number)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local center = ballCFrame.Position
	local bodyRadius = self.Radius + s.BodyMargin
	local gravity = Vector3.new(0, -s.Gravity, 0)

	for _, limb in self.Limbs do
		local chain = limb.Chain
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		chain:Integrate(root, gravity, dt, s.Damping)

		if s.Stiffness > 0 then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local targets = limb.Targets
			for i = 1, chain.Count do
				targets[i] = root + outward * limb.Rest[i]
			end
			chain:PullToward(targets, s.Stiffness)
		end

		if self.Random:NextNumber() < s.TwitchChance then
			local kick = self.Random:NextUnitVector() * s.TwitchStrength
			chain:Nudge(chain.Count, kick)
		end

		chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
	end
end

-- Appends this ball's parts and CFrames to the shared BulkMoveTo batch.
function TentacleBall.Collect(self: TentacleBall, parts: { BasePart }, cframes: { CFrame })
	for _, limb in self.Limbs do
		local positions = limb.Chain.Positions
		for segment, part in limb.Segments do
			local a, b = positions[segment], positions[segment + 1]
			local mid = (a + b) * 0.5
			local delta = b - a
			local cframe = if delta.Magnitude > 1e-4 then CFrame.lookAt(mid, b) else CFrame.new(mid)
			table.insert(parts, part)
			table.insert(cframes, cframe)

			table.insert(parts, limb.Joints[segment])
			table.insert(cframes, CFrame.new(b))
		end
	end
end

function TentacleBall.IsDebugOn(self: TentacleBall): boolean
	return self._settings.Debug == true or self.Ball:GetAttribute("TentacleBallDebug") == true
end

-- imgizmo debug drawing (immediate mode: call every frame you want it visible).
function TentacleBall.DrawDebug(self: TentacleBall, Ceive: any)
	local s = self._settings
	local ball = self.Ball
	local center = ball.Position
	local velocity = ball.AssemblyLinearVelocity
	local flat = Vector3.new(velocity.X, 0, velocity.Z)
	local speed = flat.Magnitude
	local forward = if speed > 0.1 then flat.Unit else ball.CFrame.LookVector

	-- Body outline
	Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 80))
	Ceive.Sphere:Draw(ball.CFrame, self.Radius, 16, 360)

	-- Movement vector (scaled velocity)
	Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
	if velocity.Magnitude > 0.1 then
		Ceive.Arrow:Draw(center, center + velocity * s.DebugVelocityScale, 0.15, 0.8, 8)
	end

	-- Forward direction and the "forward location" marker ahead of the ball
	local ahead = center + forward * (self.Radius + s.DebugLookAhead)
	Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
	Ceive.Arrow:Draw(center, center + forward * (self.Radius + 2), 0.1, 0.6, 8)
	Ceive.Sphere:Draw(CFrame.new(ahead), 0.5, 8, 360)

	-- Spin axis
	local spin = ball.AssemblyAngularVelocity
	if spin.Magnitude > 0.1 then
		Ceive.PushProperty("Color3", Color3.fromRGB(200, 120, 255))
		local axis = spin.Unit * (self.Radius + 1.5)
		Ceive.Ray:Draw(center - axis, center + axis)
	end

	-- Ground contact
	if self.FloorY > -math.huge then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
		Ceive.Ray:Draw(center, Vector3.new(center.X, self.FloorY, center.Z))
	end

	-- Limb chains
	Ceive.PushProperty("Color3", Color3.fromRGB(80, 200, 255))
	for _, limb in self.Limbs do
		local positions = limb.Chain.Positions
		for i = 1, limb.Chain.Count - 1 do
			Ceive.Ray:Draw(positions[i], positions[i + 1])
		end
	end

	Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
	Ceive.Text:Draw(center + Vector3.new(0, self.Radius + 3, 0), string.format("%.1f studs/s", speed), 18)
end

function TentacleBall.Destroy(self: TentacleBall)
	for _, limb in self.Limbs do
		for _, part in limb.Segments do
			self._segmentCache:ReturnPart(part)
		end
		for _, joint in limb.Joints do
			self._jointCache:ReturnPart(joint)
		end
	end
	table.clear(self.Limbs)
end

return TentacleBall
