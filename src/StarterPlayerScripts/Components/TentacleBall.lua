--!strict
--[[
	TentacleBall component (client, visual only).

	One per ball tagged Tags.TentacleBall. Covers the whole ball in jointed
	Verlet worms ("necklaces of beads") and renders them with pooled parts.
	Created and destroyed by TentacleBallController's tag handler, so it
	follows the ball streaming in and out.

	Per fixed step, for every worm:
	  integrate -> rest-pose pull -> squirm wave -> reach toward nearby player
	  -> twitch -> relax (lengths, joint bend, body sphere, floor)
	  -> world collision via the DistanceField -> push out of characters.
	Worm-vs-worm collision (SpatialHash) runs in the controller across all balls.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")

local VerletChain = require(ReplicatedStorage.Source.Verlet.VerletChain)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)

local GOLDEN_ANGLE = math.pi * (3 - math.sqrt(5))
local TAU = math.pi * 2

type PartCache = {
	GetPart: (self: PartCache) -> BasePart,
	ReturnPart: (self: PartCache, part: BasePart) -> (),
}

-- Which imgizmo groups to draw (shared with the Iris panel).
export type DebugDraw = {
	Enabled: boolean,
	Body: boolean,
	Velocity: boolean,
	Forward: boolean,
	Spin: boolean,
	Ground: boolean,
	Chains: boolean,
	Pushed: boolean,
	Label: boolean,
	Chunks: boolean,
}

export type StepContext = {
	Time: number,
	Field: DistanceField.DistanceField,
	Characters: { Vector3 }, -- character root positions (pushers)
	ReachTarget: Vector3?, -- nearest player's root, if any
}

type Limb = {
	Chain: VerletChain.VerletChain,
	LocalRoot: Vector3,
	LocalDirection: Vector3,
	LocalSideA: Vector3,
	LocalSideB: Vector3,
	Phase: number,
	SpeedScale: number, -- each worm squirms at its own pace
	NoiseSeed: number, -- drives its own bursts of squirming
	Rest: { number },
	Targets: { Vector3 },
	Bulb: BasePart,
	Segments: { BasePart },
	Joints: { BasePart },
}

local TentacleBall = {}
TentacleBall.__index = TentacleBall

type TentacleBallData = {
	Ball: BasePart,
	Radius: number,
	Limbs: { Limb },
	Chains: { VerletChain.VerletChain },
	Random: Random,
	StepCounter: number,
	FloorY: number,
	WiggleAmount: number, -- 0..1, fades out while rolling, returns when still
	Pushed: { Vector3 }, -- points the distance field pushed this frame (debug)
	_segmentCache: PartCache,
	_jointCache: PartCache,
	_settings: { [string]: any },
	_debugDraw: DebugDraw,
	_originalColor: Color3,
}

export type TentacleBall = typeof(setmetatable({} :: TentacleBallData, TentacleBall))

-- Settings lookup: ball attribute override -> live Tuning (Iris panel) -> default.
-- Overrides are read once; anything not overridden reads Tuning live via __index.
local function readSettings(ball: BasePart, tuning: { [string]: any }): { [string]: any }
	local overrides = {}
	for key, value in tuning do
		local override = ball:GetAttribute(key)
		if override ~= nil and typeof(override) == typeof(value) then
			overrides[key] = override
		end
	end
	return setmetatable(overrides, { __index = tuning }) :: any
end

-- Evenly spread directions over a sphere (Fibonacci lattice).
local function fibonacciDirection(index: number, count: number): Vector3
	local y = 1 - (index - 0.5) / count * 2
	local ring = math.sqrt(math.max(0, 1 - y * y))
	local phi = index * GOLDEN_ANGLE
	return Vector3.new(math.cos(phi) * ring, y, math.sin(phi) * ring)
end

local function perpendicular(direction: Vector3): Vector3
	local helper = if math.abs(direction.Y) < 0.9 then Vector3.yAxis else Vector3.xAxis
	return direction:Cross(helper).Unit
end

-- Enough worms that their root bulbs overlap over the whole surface.
-- Surface 4*pi*r^2 / bulb disc pi*(b/2)^2 = 16 r^2 / b^2, with b = ratio * r.
local function coverageLimbCount(s: { [string]: any }): number
	local needed = math.ceil(s.Coverage * 16 / (s.RootBulbRatio * s.RootBulbRatio))
	local count = if s.AutoLimbCount then math.max(s.LimbCount, needed) else s.LimbCount
	return math.min(count, s.MaxLimbs)
end

function TentacleBall.new(
	ball: BasePart,
	segmentCache: PartCache,
	jointCache: PartCache,
	tuning: { [string]: any },
	debugDraw: DebugDraw
): TentacleBall
	local settings = readSettings(ball, tuning)
	local radius = math.min(ball.Size.X, ball.Size.Y, ball.Size.Z) / 2

	local self: TentacleBallData = {
		Ball = ball,
		Radius = radius,
		Limbs = {},
		Chains = {},
		Random = Random.new(settings.Seed),
		StepCounter = 0,
		FloorY = -math.huge,
		WiggleAmount = 1,
		Pushed = {},
		_segmentCache = segmentCache,
		_jointCache = jointCache,
		_settings = settings,
		_debugDraw = debugDraw,
		_originalColor = ball.Color,
	}
	local object = setmetatable(self, TentacleBall)
	if settings.TintBody then
		-- Local-only tint so any gaps read as more worm, not ball.
		ball.Color = settings.JointColor
	end
	object:_buildLimbs()
	return object
end

function TentacleBall._buildLimbs(self: TentacleBall)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local segmentCount: number = s.Segments
	local limbCount = coverageLimbCount(s)
	local bulbSize = s.RootBulbRatio * self.Radius
	local rootThickness = math.max(s.Thickness, bulbSize * 0.55)

	for index = 1, limbCount do
		local localDirection = fibonacciDirection(index, limbCount)
		local localRoot = localDirection * (self.Radius * 0.95)
		local sideA = perpendicular(localDirection)
		local sideB = localDirection:Cross(sideA)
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

		local bulb = self._jointCache:GetPart()
		bulb.Size = Vector3.one * bulbSize
		bulb.Color = s.JointColor

		local segments, joints = {}, {}
		for segment = 1, segmentCount do
			local t = (segment - 1) / math.max(1, segmentCount - 1)
			local thickness = rootThickness + (s.TipThickness - rootThickness) * t

			local part = self._segmentCache:GetPart()
			part.Size = Vector3.new(thickness, thickness, lengths[segment])
			part.Color = s.LimbColor
			segments[segment] = part

			local joint = self._jointCache:GetPart()
			joint.Size = Vector3.one * (thickness * s.JointScale)
			joint.Color = s.JointColor
			joints[segment] = joint
		end

		table.insert(self.Limbs, {
			Chain = chain,
			LocalRoot = localRoot,
			LocalDirection = localDirection,
			LocalSideA = sideA,
			LocalSideB = sideB,
			Phase = self.Random:NextNumber(0, TAU),
			SpeedScale = self.Random:NextNumber(0.7, 1.3),
			NoiseSeed = self.Random:NextNumber(0, 1000),
			Rest = rest,
			Targets = table.create(segmentCount + 1, Vector3.zero),
			Bulb = bulb,
			Segments = segments,
			Joints = joints,
		})
		table.insert(self.Chains, chain)
	end
end

function TentacleBall.SetFloor(self: TentacleBall, floorY: number)
	self.FloorY = floorY
end

function TentacleBall.BeginFrame(self: TentacleBall)
	table.clear(self.Pushed)
end

function TentacleBall._collideWorld(self: TentacleBall, chain: VerletChain.VerletChain, ctx: StepContext)
	local s = self._settings
	local radius: number = s.PointRadius
	local keep = 1 - s.CollisionFriction
	local positions, previous = chain.Positions, chain.Previous
	local debugOn = self._debugDraw.Pushed and self:IsDebugOn()

	for i = 2, chain.Count do
		local p = positions[i]
		local distance, gradient = ctx.Field:Sample(p)
		if distance and gradient and distance < radius then
			p += gradient * (radius - distance)
			-- Kill velocity into the surface, keep some sliding along it.
			local velocity = p - previous[i]
			local normal = gradient * velocity:Dot(gradient)
			previous[i] = p - (velocity - normal) * keep
			if debugOn then
				table.insert(self.Pushed, p)
			end
		end

		for _, character in ctx.Characters do
			local offset = p - character
			local d = offset.Magnitude
			if d < s.CharacterPushRadius and d > 1e-4 then
				p = character + offset * (s.CharacterPushRadius / d)
			end
		end

		positions[i] = p
	end
end

-- One fixed physics step.
function TentacleBall.Step(self: TentacleBall, dt: number, ctx: StepContext)
	local s = self._settings
	local ballCFrame = self.Ball.CFrame
	local center = ballCFrame.Position
	local bodyRadius = self.Radius + s.BodyMargin
	local gravity = Vector3.new(0, -s.Gravity, 0)
	local dt2 = dt * dt

	-- Rolling worms just flop; squirming fades out with speed and creeps back when still.
	local speed = self.Ball.AssemblyLinearVelocity.Magnitude
	local span = math.max(s.WiggleFadeEnd - s.WiggleFadeStart, 1e-3)
	local still = 1 - math.clamp((speed - s.WiggleFadeStart) / span, 0, 1)
	still = still * still * (3 - 2 * still) -- smoothstep
	local tau = if still < self.WiggleAmount then s.WiggleFadeOutTime else s.WiggleFadeInTime
	self.WiggleAmount += (still - self.WiggleAmount) * (1 - math.exp(-dt / math.max(tau, 1e-3)))
	local wiggle = s.WiggleAmplitude * self.WiggleAmount

	local reach: Vector3? = nil
	if ctx.ReachTarget and (ctx.ReachTarget - center).Magnitude <= s.ReachDistance then
		reach = ctx.ReachTarget
	end

	for _, limb in self.Limbs do
		local chain = limb.Chain
		local count = chain.Count
		local positions = chain.Positions
		local root = ballCFrame:PointToWorldSpace(limb.LocalRoot)
		chain:Integrate(root, gravity, dt, s.Damping)

		if s.Stiffness > 0 then
			local outward = ballCFrame:VectorToWorldSpace(limb.LocalDirection)
			local targets = limb.Targets
			for i = 1, count do
				targets[i] = root + outward * limb.Rest[i]
			end
			chain:PullToward(targets, s.Stiffness)
		end

		-- Squirm: a sideways wave travelling from root to tip.
		-- Each worm has its own pace and goes through bursts and lulls (noise),
		-- so the ball never squirms in lockstep.
		if wiggle > 0.01 then
			local burst = 1
			if s.WiggleBurstiness > 0 then
				local n = math.noise(limb.NoiseSeed, ctx.Time * s.WiggleBurstRate)
				burst = math.clamp(1 + n * 2 * s.WiggleBurstiness, 0, 1 + s.WiggleBurstiness)
			end
			local amplitude = wiggle * burst
			if amplitude > 0.01 then
				local sideA = ballCFrame:VectorToWorldSpace(limb.LocalSideA)
				local sideB = ballCFrame:VectorToWorldSpace(limb.LocalSideB)
				local base = ctx.Time * s.WiggleSpeed * limb.SpeedScale * TAU + limb.Phase
				for i = 2, count do
					local phase = base - (i - 1) * s.WiggleWavelength
					local falloff = (i - 1) / (count - 1)
					local push = (sideA * math.sin(phase) + sideB * math.cos(phase * 1.3)) * (amplitude * falloff)
					chain:Nudge(i, push * dt2)
				end
			end
		end

		-- Reach: tips grope toward the nearest player.
		if reach then
			for i = math.max(2, count - 1), count do
				local toward = reach - positions[i]
				local distance = toward.Magnitude
				if distance > 1e-3 then
					local weight = if i == count then 1 else 0.5
					chain:Nudge(i, toward * (s.ReachStrength * weight * dt2 / distance))
				end
			end
		end

		if self.Random:NextNumber() < s.TwitchChance then
			chain:Nudge(count, self.Random:NextUnitVector() * s.TwitchStrength)
		end

		chain:Relax(s.Iterations, center, bodyRadius, self.FloorY, s.GroundFriction)
		self:_collideWorld(chain, ctx)
	end
end

-- Appends this ball's parts and CFrames to the shared BulkMoveTo batch.
function TentacleBall.Collect(self: TentacleBall, parts: { BasePart }, cframes: { CFrame })
	for _, limb in self.Limbs do
		local positions = limb.Chain.Positions
		table.insert(parts, limb.Bulb)
		table.insert(cframes, CFrame.new(positions[1]))
		for segment, part in limb.Segments do
			local a, b = positions[segment], positions[segment + 1]
			local mid = (a + b) * 0.5
			local cframe = if (b - a).Magnitude > 1e-4 then CFrame.lookAt(mid, b) else CFrame.new(mid)
			table.insert(parts, part)
			table.insert(cframes, cframe)
			table.insert(parts, limb.Joints[segment])
			table.insert(cframes, CFrame.new(b))
		end
	end
end

function TentacleBall.IsDebugOn(self: TentacleBall): boolean
	return self._debugDraw.Enabled
		or self._settings.Debug == true
		or self.Ball:GetAttribute("TentacleBallDebug") == true
		or workspace:GetAttribute("TentacleBallDebug") == true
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

	local draw = self._debugDraw

	if draw.Body then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 80))
		Ceive.Sphere:Draw(ball.CFrame, self.Radius, 16, 360)
	end

	-- Movement vector
	if draw.Velocity and velocity.Magnitude > 0.1 then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
		Ceive.Arrow:Draw(center, center + velocity * s.DebugVelocityScale, 0.15, 0.8, 8)
	end

	-- Forward direction and forward location
	if draw.Forward then
		local ahead = center + forward * (self.Radius + s.DebugLookAhead)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
		Ceive.Arrow:Draw(center, center + forward * (self.Radius + 2), 0.1, 0.6, 8)
		Ceive.Sphere:Draw(CFrame.new(ahead), 0.5, 8, 360)
	end

	-- Spin axis
	local spin = ball.AssemblyAngularVelocity
	if draw.Spin and spin.Magnitude > 0.1 then
		Ceive.PushProperty("Color3", Color3.fromRGB(200, 120, 255))
		local axis = spin.Unit * (self.Radius + 1.5)
		Ceive.Ray:Draw(center - axis, center + axis)
	end

	-- Ground contact
	if draw.Ground and self.FloorY > -math.huge then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
		Ceive.Ray:Draw(center, Vector3.new(center.X, self.FloorY, center.Z))
	end

	-- Worm chains
	if draw.Chains then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 200, 255))
		for _, limb in self.Limbs do
			local positions = limb.Chain.Positions
			for i = 1, limb.Chain.Count - 1 do
				Ceive.Ray:Draw(positions[i], positions[i + 1])
			end
		end
	end

	-- Points the distance field pushed out this frame
	if draw.Pushed then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 40, 40))
		for _, point in self.Pushed do
			Ceive.Sphere:Draw(CFrame.new(point), 0.2, 6, 360)
		end
	end

	if draw.Label then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 255, 255))
		Ceive.Text:Draw(
			center + Vector3.new(0, self.Radius + 3, 0),
			string.format("%.1f studs/s  %d worms  wiggle %d%%", speed, #self.Limbs, self.WiggleAmount * 100),
			18
		)
	end
end

function TentacleBall.Destroy(self: TentacleBall)
	for _, limb in self.Limbs do
		self._jointCache:ReturnPart(limb.Bulb)
		for _, part in limb.Segments do
			self._segmentCache:ReturnPart(part)
		end
		for _, joint in limb.Joints do
			self._jointCache:ReturnPart(joint)
		end
	end
	table.clear(self.Limbs)
	table.clear(self.Chains)
	if self._settings.TintBody and self.Ball.Parent then
		self.Ball.Color = self._originalColor
	end
end

return TentacleBall
