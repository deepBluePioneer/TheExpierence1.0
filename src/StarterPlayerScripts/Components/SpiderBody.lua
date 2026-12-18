--!strict
--[[
	SpiderBody (client, visual only)

	Draws one spider: a local clone of ReplicatedStorage.Assets.Monsters.Spider
	(a skinned MeshPart with 45 bones, no animations) that follows the server's
	invisible root part (tag Spider), smoothed so it glides and curls over
	edges instead of snapping.

	Legs are procedural:
	  - Each of the 8 legs has a rest spot beside the body. Its foothold is
	    found by raycasting along the surface normal (down onto the floor, wall
	    or ceiling it's on; out to a wall beside it; back under an edge), so
	    feet land on whatever surface is really there.
	  - A planted foot stays put in the world. When it falls StepDistance
	    behind its foothold, it steps: an arc lifted along the body's up.
	  - A leg may only step while neither neighbour is stepping (the leg in
	    front, behind, and its twin on the other side), which gives the
	    alternating spider gait. A foot left far behind steps regardless.
	  - Analytic IK bends each 4-bone leg (A coxa, B femur, C tibia, D tarsus)
	    to reach its foot: the coxa rises from the body at CoxaLift, the
	    tarsus reaches down to the foot at TarsusAngle, and femur + tibia are
	    a two-bone solve with the knee bending up, away from the surface.
	  - Bones are posed through Bone.Transform from frames built along each
	    segment, so the rig's own bone axes don't matter.

	Patterns: component (one per tagged root, made by SpiderController).
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)

-- Legs front to back on each side, by bone prefix (the rig's names).
local LEG_ORDER = { "F1", "M2", "M1", "B" }
local SIDES = { "L", "R" }
local SEGMENTS = { "A", "B", "C", "D" }
local TARSUS_RATIO = 2.5 / 1.801 -- D's length / the C->D head spacing, from the Blender rig
local TELEPORT = 10 -- studs: further than this from the drawn body, jump instead of gliding

export type Settings = { [string]: any }

type Leg = {
	Name: string,
	Side: number, -- -1 left, 1 right (in body space, +X is right)
	Index: number, -- 1 front .. 4 back
	Bones: { Bone }, -- A, B, C, D
	Lengths: { number }, -- A..D
	Hip: Vector3, -- A's head in body space (rest)
	Out: Vector3, -- rest outward direction in body space (flat)
	Offsets: { CFrame }, -- per bone: segment frame -> bone frame (rest)
	Foot: Vector3, -- planted world position
	Target: Vector3, -- where it wants to stand (world)
	Stepping: boolean,
	From: Vector3,
	To: Vector3,
	T: number,
	Joints: { Vector3 }, -- last solved joints (gizmos)
}

local SpiderBody = {}
SpiderBody.__index = SpiderBody

export type SpiderBody = typeof(setmetatable(
	{} :: {
		Root: BasePart,
		Model: Model?,
		Legs: { Leg },
		Palps: { Leg }, -- the two short feelers in front (posed, never step)
		Body: CFrame, -- drawn body pose
		Velocity: Vector3,
		Ok: boolean,
		_settings: Settings,
		_trove: any,
		_bodyBone: Bone?,
		_pivotOffset: CFrame,
		_params: RaycastParams,
		_placed: boolean,
		_clock: number,
		_onStep: ((Vector3) -> ())?,
	},
	SpiderBody
))

-- A frame along a segment: X = the segment, Y = "up" within the leg's plane.
local function segmentFrame(at: Vector3, direction: Vector3, planeNormal: Vector3): CFrame
	local y = planeNormal:Cross(direction)
	if y.Magnitude < 1e-4 then
		return CFrame.new(at)
	end
	return CFrame.fromMatrix(at, direction, y.Unit)
end

local function flatten(v: Vector3, normal: Vector3): Vector3
	return v - normal * v:Dot(normal)
end

-- The rotation that turns unit vector a onto unit vector b.
local function rotationBetween(a: Vector3, b: Vector3): CFrame
	local axis = a:Cross(b)
	if axis.Magnitude < 1e-5 then
		return CFrame.identity
	end
	return CFrame.fromAxisAngle(axis.Unit, math.acos(math.clamp(a:Dot(b), -1, 1)))
end

local function measureLeg(name: string, index: number, bones: { Bone }): Leg
	local joints = {}
	for i, bone in bones do
		joints[i] = bone.WorldPosition -- body space: the pivot is at the origin
	end
	-- The tarsus tip: past D's head, along the (straight) rest leg.
	local last = (joints[4] - joints[3])
	joints[5] = joints[4] + last.Unit * last.Magnitude * TARSUS_RATIO
	local out = flatten(joints[5] - joints[1], Vector3.yAxis).Unit
	local planeNormal = out:Cross(Vector3.yAxis)
	local lengths, offsets = {}, {}
	for i = 1, 4 do
		local direction = joints[i + 1] - joints[i]
		lengths[i] = direction.Magnitude
		offsets[i] = segmentFrame(joints[i], direction.Unit, planeNormal):Inverse() * bones[i].WorldCFrame
	end
	return {
		Name = name,
		Side = if out.X < 0 then -1 else 1,
		Index = index,
		Bones = bones,
		Lengths = lengths,
		Hip = joints[1],
		Out = out,
		Offsets = offsets,
		Foot = Vector3.zero,
		Target = Vector3.zero,
		Stepping = false,
		From = Vector3.zero,
		To = Vector3.zero,
		T = 0,
		Joints = joints,
	}
end

function SpiderBody.new(root: BasePart, settings: Settings, onStep: ((Vector3) -> ())?): SpiderBody
	local self = setmetatable({
		Root = root,
		Model = nil :: Model?,
		Legs = {},
		Palps = {},
		Body = root.CFrame,
		Velocity = Vector3.zero,
		Ok = false,
		_settings = settings,
		_trove = Trove.new(),
		_bodyBone = nil :: Bone?,
		_pivotOffset = CFrame.identity,
		_params = RaycastParams.new(),
		_placed = false,
		_clock = 0,
		_onStep = onStep,
	}, SpiderBody)
	self._params.FilterType = Enum.RaycastFilterType.Exclude
	self._params.RespectCanCollide = true
	self:_build()
	return self
end

function SpiderBody._build(self: SpiderBody)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local monsters = assets and assets:FindFirstChild("Monsters")
	local template = monsters and monsters:FindFirstChild("Spider")
	if not (template and template:IsA("Model")) then
		warn("[SpiderBody] ReplicatedStorage.Assets.Monsters.Spider is missing")
		return
	end
	local model = self._trove:Add(template:Clone()) :: Model
	for _, d in model:GetDescendants() do
		if d:IsA("PackageLink") then
			d:Destroy()
		elseif d:IsA("BasePart") then
			d.Anchored = true
			d.CanCollide = false
			d.CanQuery = false
			d.CanTouch = false
		end
	end
	model.Name = "SpiderBody"
	-- This spider's size (the server sets Scale on its root).
	local scale = self._settings.Scale or 1
	if scale ~= 1 then
		model:ScaleTo(model:GetScale() * scale)
	end

	local mesh = model:FindFirstChildWhichIsA("MeshPart", true)
	if not mesh then
		warn("[SpiderBody] the spider template has no MeshPart")
		return
	end
	self._bodyBone = mesh:FindFirstChild("body", true) :: Bone?
	-- Body space from the bones, not the model's pivot (a package's pivot can
	-- be anything): origin at the body bone, -Z toward the fangs, +X toward
	-- the right legs, +Y up. Move the model so that frame sits at the origin,
	-- then every rest measurement below is in body space.
	local function at(name: string): Vector3?
		local bone = mesh:FindFirstChild(name, true)
		return if bone and bone:IsA("Bone") then bone.WorldPosition else nil
	end
	local origin, abdomen, leftTip, rightTip = at("body"), at("abdomen"), at("BLD"), at("BRD")
	if not (origin and abdomen and leftTip and rightTip) then
		warn("[SpiderBody] the spider rig is missing its body, abdomen or back leg bones")
		return
	end
	local look = (origin - abdomen).Unit
	local right = flatten(rightTip - leftTip, look).Unit
	local frame = CFrame.fromMatrix(origin, right, look:Cross(right) * -1)
	model:PivotTo(frame:Inverse() * model:GetPivot())
	self._pivotOffset = model:GetPivot() -- the model's pivot in body space
	for index, prefix in LEG_ORDER do
		for _, sideName in SIDES do
			local bones: { Bone } = {}
			for _, segment in SEGMENTS do
				local bone = mesh:FindFirstChild(prefix .. sideName .. segment, true)
				if bone and bone:IsA("Bone") then
					table.insert(bones, bone)
				end
			end
			if #bones == 4 then
				table.insert(self.Legs, measureLeg(prefix .. sideName, index, bones))
			end
		end
	end
	for _, sideName in SIDES do
		local bones: { Bone } = {}
		for _, segment in SEGMENTS do
			local bone = mesh:FindFirstChild("F2" .. sideName .. segment, true)
			if bone and bone:IsA("Bone") then
				table.insert(bones, bone)
			end
		end
		if #bones == 4 then
			table.insert(self.Palps, measureLeg("F2" .. sideName, 0, bones))
		end
	end
	model.Parent = Workspace
	self._params.FilterDescendantsInstances = { model }
	self.Model = model
	self.Ok = #self.Legs == 8
	if not self.Ok then
		warn("[SpiderBody] expected 8 legs, found " .. #self.Legs)
	end
end

---------------------------------------------------------------------------
-- Footholds
---------------------------------------------------------------------------

-- Where a leg joins the body, in body space: the rig's hips sit well out from
-- the body mesh, so HipInset pulls them in toward the body's centre line.
function SpiderBody._hip(self: SpiderBody, leg: Leg): Vector3
	local inset = math.clamp(self._settings.HipInset, 0, 0.95)
	return Vector3.new(leg.Hip.X * (1 - inset), leg.Hip.Y, leg.Hip.Z)
end

-- The rest spot beside the body for a leg, in body space.
function SpiderBody._restSpot(self: SpiderBody, leg: Leg): Vector3
	local s = self._settings
	local reach = leg.Lengths[1] + leg.Lengths[2] + leg.Lengths[3] + leg.Lengths[4]
	-- Splay: front legs reach forward (-Z), back legs back; middles a little.
	local t = (leg.Index - 2.5) / 1.5 -- -1 front .. 1 back
	local yaw = math.rad(s.LegSplay) * t * -leg.Side
	local out = CFrame.Angles(0, yaw, 0):VectorToWorldSpace(leg.Out)
	return self:_hip(leg) + out * reach * s.StanceReach - Vector3.yAxis * s.BodyHeight
end

-- Where a leg's foot should stand: on whatever surface is really there.
function SpiderBody._foothold(self: SpiderBody, leg: Leg, body: CFrame): Vector3
	local s = self._settings
	local up = body.UpVector
	local spot = body:PointToWorldSpace(self:_restSpot(leg))
	local height = s.BodyHeight
	-- Down onto the surface it walks on.
	local hit = Workspace:Raycast(spot + up * height * 1.2, -up * height * 2.4, self._params)
	if hit then
		return hit.Position
	end
	-- Out to a wall beside it (inside corners).
	local hip = body:PointToWorldSpace(self:_hip(leg))
	hit = Workspace:Raycast(hip, (spot - hip) * 1.3, self._params)
	if hit then
		return hit.Position
	end
	-- Back under an edge (outside corners).
	local under = spot - up * height
	hit = Workspace:Raycast(under, (body.Position - up * height - under) * 1.2, self._params)
	if hit then
		return hit.Position
	end
	return spot -- nothing there: hold it in the air
end

---------------------------------------------------------------------------
-- IK
---------------------------------------------------------------------------

function SpiderBody._solve(self: SpiderBody, leg: Leg, body: CFrame, foot: Vector3)
	local s = self._settings
	local up = body.UpVector
	-- The rig's leg pieces are shorter than the spacing between their joints
	-- (gaps even at rest), so each joint is set JointGap of a piece nearer the
	-- last: the pieces overlap at the knees instead of floating apart.
	local gap = 1 - math.clamp(s.JointGap, 0, 0.6)
	local L = { leg.Lengths[1] * gap, leg.Lengths[2] * gap, leg.Lengths[3] * gap, leg.Lengths[4] }
	local j0 = body:PointToWorldSpace(self:_hip(leg))
	local out = flatten(foot - j0, up)
	out = if out.Magnitude > 1e-3 then out.Unit else body:VectorToWorldSpace(leg.Out)

	-- Coxa rises from the body; tarsus reaches down to the foot.
	local lift = math.rad(s.CoxaLift)
	local j1 = j0 + (out * math.cos(lift) + up * math.sin(lift)) * L[1]
	local lean = math.rad(s.TarsusAngle)
	local tarsus = (-up * math.cos(lean) + out * math.sin(lean))
	local j3 = foot - tarsus * L[4]

	-- Femur + tibia: two-bone solve from j1 to j3, knee up.
	local span = j3 - j1
	local d = math.clamp(span.Magnitude, math.abs(L[2] - L[3]) + 1e-3, L[2] + L[3] - 1e-3)
	local axis = if span.Magnitude > 1e-4 then span.Unit else out
	local a = (L[2] * L[2] - L[3] * L[3] + d * d) / (2 * d)
	local h = math.sqrt(math.max(L[2] * L[2] - a * a, 0))
	local pole = flatten(up, axis)
	pole = if pole.Magnitude > 1e-3 then pole.Unit else up
	local j2 = j1 + axis * a + pole * h
	j3 = j1 + axis * d -- (stretched toward an out-of-reach foot)
	local j4 = j3 + tarsus * L[4]
	local joints = { j0, j1, j2, j3, j4 }
	leg.Joints = joints

	-- Pose the bones: each segment's frame times its rest offset.
	local planeNormal = out:Cross(up)
	local parentWorld = if self._bodyBone then self._bodyBone.WorldCFrame else body
	for i = 1, 4 do
		local bone = leg.Bones[i]
		local direction = joints[i + 1] - joints[i]
		if direction.Magnitude < 1e-4 then
			continue
		end
		local wanted = segmentFrame(joints[i], direction.Unit, planeNormal) * leg.Offsets[i]
		bone.Transform = (parentWorld * bone.CFrame):Inverse() * wanted
		parentWorld = wanted
	end
end

---------------------------------------------------------------------------
-- Per frame
---------------------------------------------------------------------------

function SpiderBody._neighboursStepping(self: SpiderBody, leg: Leg): boolean
	for _, other in self.Legs do
		if other ~= leg and other.Stepping then
			local sameSide = other.Side == leg.Side and math.abs(other.Index - leg.Index) == 1
			local twin = other.Side ~= leg.Side and other.Index == leg.Index
			if sameSide or twin then
				return true
			end
		end
	end
	return false
end

function SpiderBody.Update(self: SpiderBody, dt: number)
	local model = self.Model
	if not (self.Ok and model and self.Root.Parent) then
		return
	end
	local s = self._settings
	self._clock += dt

	-- Follow the server's root, smoothed (a curl over an edge, not a snap).
	local target = self.Root.CFrame
	local before = self.Body.Position
	if not self._placed or (target.Position - self.Body.Position).Magnitude > TELEPORT then
		self.Body = target
	else
		self.Body = self.Body:Lerp(target, 1 - math.exp(-s.BodySmoothing * dt))
	end
	self.Velocity = if dt > 0 then (self.Body.Position - before) / dt else Vector3.zero

	-- Tilt toward the plane of the planted feet, and bob while walking.
	local drawn = self.Body
	if self._placed and s.TiltFollow > 0 then
		local front, back, left, right = Vector3.zero, Vector3.zero, Vector3.zero, Vector3.zero
		for _, leg in self.Legs do
			if leg.Index <= 2 then
				front += leg.Foot
			else
				back += leg.Foot
			end
			if leg.Side < 0 then
				left += leg.Foot
			else
				right += leg.Foot
			end
		end
		local along, across = (front - back) / 4, (right - left) / 4
		local normal = across:Cross(along)
		if normal.Magnitude > 1e-3 and normal.Unit:Dot(drawn.UpVector) > 0.5 then
			local tilt = rotationBetween(drawn.UpVector, drawn.UpVector:Lerp(normal.Unit, s.TiltFollow).Unit)
			drawn = CFrame.new(drawn.Position) * tilt * drawn.Rotation
		end
	end
	local speed = self.Velocity.Magnitude
	if speed > 0.5 then
		drawn += drawn.UpVector * math.sin(self._clock * 18) * s.BobAmount
	end
	model:PivotTo(drawn * self._pivotOffset)

	-- Legs: footholds, steps, IK.
	for _, leg in self.Legs do
		leg.Target = self:_foothold(leg, drawn)
		if not self._placed then
			leg.Foot = leg.Target
		end
	end
	self._placed = true
	local lead = self.Velocity * s.StepTime * 0.8 -- step a little ahead of the body
	for _, leg in self.Legs do
		if leg.Stepping then
			leg.T += dt / math.max(s.StepTime, 0.02)
			if leg.T >= 1 then
				leg.Stepping = false
				leg.Foot = leg.To
				if self._onStep then
					self._onStep(leg.To)
				end
			else
				local lift = drawn.UpVector * math.sin(math.pi * leg.T) * s.StepHeight
				leg.Foot = leg.From:Lerp(leg.To, leg.T) + lift
			end
		else
			local drift = (leg.Foot - leg.Target).Magnitude
			local overdue = drift > s.StepDistance * 2
			if drift > s.StepDistance and (overdue or not self:_neighboursStepping(leg)) then
				leg.Stepping = true
				leg.T = 0
				leg.From = leg.Foot
				leg.To = leg.Target + lead
			end
		end
		self:_solve(leg, drawn, leg.Foot)
	end
	-- Pedipalps: curled forward and down in front of the fangs, feeling about.
	for i, palp in self.Palps do
		local sway = math.sin(self._clock * 3 + i * 2) * 0.12
		local spot = palp.Hip + (palp.Out * 0.15 + Vector3.new(sway * palp.Side, -0.5, -0.55 + sway)) * (s.Scale or 1)
		self:_solve(palp, drawn, drawn:PointToWorldSpace(spot))
	end
end

function SpiderBody.Destroy(self: SpiderBody)
	self._trove:Destroy()
	self.Model = nil
end

return SpiderBody
