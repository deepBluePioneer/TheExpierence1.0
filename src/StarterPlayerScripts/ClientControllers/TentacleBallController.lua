--!strict
--[[
	TentacleBallController (client, visual only)

	Watches CollectionService for Tags.TentacleBall and gives each tagged ball a
	TentacleBall component (Verlet worms covering the ball). One fixed-timestep
	loop on PreRender steps every ball, then moves every worm part in one
	BulkMoveTo call.

	Techniques (see "This pile of worms should melt your computer"):
	  - worms are necklaces of beads (VerletChain), not rigid bodies
	  - world collision reads a lazily built distance field (DistanceField)
	  - worm-vs-worm collision uses a spatial hash (SpatialHash)
	  - "brain" is just squirm + pull toward the nearest player

	Patterns: component per tag, object pool (partcache), fixed-timestep loop,
	data-driven config (TentacleBallConfig + attributes), Trove lifecycle.

	Debug: Workspace attribute "TentacleBallDebug" = true draws imgizmo gizmos.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local PartCache = require(ReplicatedStorage.Packages.partcache)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local DistanceField = require(ReplicatedStorage.Source.Verlet.DistanceField)
local SpatialHash = require(ReplicatedStorage.Source.Verlet.SpatialHash)
local TentacleBall = require(script.Parent.Parent.Components.TentacleBall)

local STEP = 1 / Config.StepRate
local FLOOR_RAY_LENGTH = 200
local PRECREATED_SEGMENTS = 400
local PRECREATED_JOINTS = 500

local TentacleBallController = Knit.CreateController({ Name = "TentacleBallController" })

local function makeTemplate(shape: Enum.PartType): Part
	local part = Instance.new("Part")
	part.Shape = shape
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = true
	part.Massless = true
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	return part
end

function TentacleBallController:KnitInit()
	self._trove = Trove.new()
	self._balls = {} :: { [Instance]: any }
	self._accumulator = 0
	self._batchParts = {} :: { BasePart }
	self._batchCFrames = {} :: { CFrame }
	self._chains = {} :: { any }
	self._characters = {} :: { Vector3 }
end

function TentacleBallController:KnitStart()
	local trove = self._trove

	-- Client-created visuals: not under a server instance, so they never stream out on their own.
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "TentacleBallVisuals"
	folder.Parent = Workspace
	self._folder = folder

	local segmentCache = PartCache.new(makeTemplate(Enum.PartType.Block), PRECREATED_SEGMENTS, folder)
	local jointCache = PartCache.new(makeTemplate(Enum.PartType.Ball), PRECREATED_JOINTS, folder)
	segmentCache.ExpansionSize = 100
	jointCache.ExpansionSize = 100
	trove:Add(function()
		segmentCache:Dispose()
		jointCache:Dispose()
	end)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	self._rayParams = rayParams

	self._field = DistanceField.new({
		CellSize = Config.FieldCellSize,
		ChunkCells = Config.FieldChunkCells,
		MaxDistance = Config.FieldMaxDistance,
		ChunksPerFrame = Config.FieldChunksPerFrame,
		Exclude = { folder },
	})
	self._hash = SpatialHash.new(Config.PointRadius)

	-- Rebuild distance-field chunks when static parts stream in or out.
	local function onWorldChanged(instance: Instance)
		if instance:IsA("BasePart") and instance.Anchored and not instance:IsDescendantOf(folder) then
			self._field:Invalidate(instance)
		end
	end
	trove:Connect(Workspace.DescendantAdded, onWorldChanged)
	trove:Connect(Workspace.DescendantRemoving, onWorldChanged)

	-- Tag handler: one component per ball, created on stream-in, destroyed on stream-out.
	local function onAdded(instance: Instance)
		if not instance:IsA("BasePart") or self._balls[instance] then
			return
		end
		self._balls[instance] = TentacleBall.new(instance, segmentCache, jointCache)
	end
	local function onRemoved(instance: Instance)
		local component = self._balls[instance]
		if component then
			self._balls[instance] = nil
			component:Destroy()
		end
	end

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.TentacleBall), onAdded)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.TentacleBall), onRemoved)
	for _, instance in CollectionService:GetTagged(Tags.TentacleBall) do
		onAdded(instance)
	end
	trove:Add(function()
		for instance in self._balls do
			onRemoved(instance)
		end
	end)

	trove:Connect(RunService.PreRender, function(dt: number)
		self:_onFrame(dt)
	end)
end

function TentacleBallController:_floorUnder(ball: BasePart): number
	self._rayParams.FilterDescendantsInstances = { self._folder, ball }
	local result = Workspace:Raycast(ball.Position, Vector3.new(0, -FLOOR_RAY_LENGTH, 0), self._rayParams)
	return if result then result.Position.Y else -math.huge
end

function TentacleBallController:_gatherCharacters(): { Vector3 }
	local characters = self._characters
	table.clear(characters)
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if root and root:IsA("BasePart") then
			table.insert(characters, root.Position)
		end
	end
	return characters
end

local function nearest(points: { Vector3 }, to: Vector3): Vector3?
	local best, bestDistance = nil, math.huge
	for _, point in points do
		local distance = (point - to).Magnitude
		if distance < bestDistance then
			best, bestDistance = point, distance
		end
	end
	return best
end

function TentacleBallController:_onFrame(dt: number)
	if next(self._balls) == nil then
		return
	end

	local camera = Workspace.CurrentCamera
	local cameraPosition = if camera then camera.CFrame.Position else Vector3.zero
	local characters = self:_gatherCharacters()
	local field = self._field
	local now = time()

	-- Level of detail + per-ball context
	local active = {}
	local chains = self._chains
	table.clear(chains)
	for ball, component in self._balls do
		local part = ball :: BasePart
		local distance = (part.Position - cameraPosition).Magnitude
		if distance <= Config.FreezeDistance then
			component.StepCounter += 1
			component:BeginFrame()
			component:SetFloor(self:_floorUnder(part))
			field:EnsureAround(part.Position, component.Radius + Config.MaxLength + Config.FieldMaxDistance)
			table.insert(active, {
				Component = component,
				HalfRate = distance > Config.HalfRateDistance,
				Context = {
					Time = now,
					Field = field,
					Characters = characters,
					ReachTarget = nearest(characters, part.Position),
				},
			})
			for _, chain in component.Chains do
				table.insert(chains, chain)
			end
		end
	end
	field:Process()

	-- Fixed timestep
	self._accumulator = math.min(self._accumulator + dt, STEP * Config.MaxStepsPerFrame)
	local steps = 0
	while self._accumulator >= STEP do
		self._accumulator -= STEP
		steps += 1
		for _, entry in active do
			if not entry.HalfRate then
				entry.Component:Step(STEP, entry.Context)
			elseif (entry.Component.StepCounter + steps) % 2 == 0 then
				entry.Component:Step(STEP * 2, entry.Context)
			end
		end
		if Config.SelfCollision and #chains > 0 then
			self._hash:Solve(chains)
		end
	end

	-- Render: one BulkMoveTo for every worm part
	local parts, cframes = self._batchParts, self._batchCFrames
	table.clear(parts)
	table.clear(cframes)
	local anyDebug = false
	for _, entry in active do
		entry.Component:Collect(parts, cframes)
		if entry.Component:IsDebugOn() then
			anyDebug = true
			entry.Component:DrawDebug(Ceive)
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end

	-- Debug: outline built distance-field chunks
	if anyDebug then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 120, 255))
		local size = field.ChunkSize
		for _, origin in field.Built do
			Ceive.Box:Draw(CFrame.new(origin + Vector3.one * (size / 2)), Vector3.one * size, false)
		end
	end
end

function TentacleBallController:Destroy()
	self._trove:Destroy()
end

return TentacleBallController
