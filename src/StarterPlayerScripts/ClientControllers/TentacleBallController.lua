--!strict
--[[
	TentacleBallController (client, visual only)

	Watches CollectionService for Tags.TentacleBall and gives each tagged ball a
	TentacleBall component (Verlet limbs). One fixed-timestep loop on PreRender
	steps every ball, then moves every limb part in one BulkMoveTo call.

	Patterns: component per tag, object pool (partcache), fixed-timestep loop,
	data-driven config (TentacleBallConfig + attributes), Trove lifecycle.

	Debug: set Workspace attribute "TentacleBallDebug" = true (or the same
	attribute on one ball) to draw imgizmo gizmos: body, velocity, forward
	direction and look-ahead point, spin axis, ground contact, limb chains.
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local PartCache = require(ReplicatedStorage.Packages.partcache)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.TentacleBallConfig)
local TentacleBall = require(script.Parent.Parent.Components.TentacleBall)

local STEP = 1 / Config.StepRate
local FLOOR_RAY_LENGTH = 200
local PRECREATED_PARTS = 300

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
end

function TentacleBallController:KnitStart()
	local trove = self._trove

	-- Client-created visuals: not under a server instance, so they never stream out on their own.
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "TentacleBallVisuals"
	folder.Parent = Workspace
	self._folder = folder

	local segmentCache = PartCache.new(makeTemplate(Enum.PartType.Block), PRECREATED_PARTS, folder)
	local jointCache = PartCache.new(makeTemplate(Enum.PartType.Ball), PRECREATED_PARTS, folder)
	segmentCache.ExpansionSize = 100
	jointCache.ExpansionSize = 100
	trove:Add(function()
		segmentCache:Dispose()
		jointCache:Dispose()
	end)

	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude
	rayParams.FilterDescendantsInstances = { folder }
	self._rayParams = rayParams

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
	local origin = ball.Position
	self._rayParams.FilterDescendantsInstances = { self._folder, ball }
	local result = Workspace:Raycast(origin, Vector3.new(0, -FLOOR_RAY_LENGTH, 0), self._rayParams)
	return if result then result.Position.Y else -math.huge
end

function TentacleBallController:_onFrame(dt: number)
	if next(self._balls) == nil then
		return
	end

	local camera = Workspace.CurrentCamera
	local cameraPosition = if camera then camera.CFrame.Position else Vector3.zero
	local globalDebug = Workspace:GetAttribute("TentacleBallDebug") == true

	-- Level of detail: decide which balls simulate this frame.
	local active = {}
	for ball, component in self._balls do
		local distance = ((ball :: BasePart).Position - cameraPosition).Magnitude
		if distance <= Config.FreezeDistance then
			component.StepCounter += 1
			local halfRate = distance > Config.HalfRateDistance
			table.insert(active, { Component = component, HalfRate = halfRate })
			component:SetFloor(self:_floorUnder(ball :: BasePart))
		end
	end

	-- Fixed timestep.
	self._accumulator = math.min(self._accumulator + dt, STEP * Config.MaxStepsPerFrame)
	local steps = 0
	while self._accumulator >= STEP do
		self._accumulator -= STEP
		steps += 1
		for _, entry in active do
			if entry.HalfRate then
				if (entry.Component.StepCounter + steps) % 2 == 0 then
					entry.Component:Step(STEP * 2)
				end
			else
				entry.Component:Step(STEP)
			end
		end
	end

	-- Render: one BulkMoveTo for every limb part.
	local parts, cframes = self._batchParts, self._batchCFrames
	table.clear(parts)
	table.clear(cframes)
	for _, entry in active do
		entry.Component:Collect(parts, cframes)
		if globalDebug or entry.Component:IsDebugOn() then
			entry.Component:DrawDebug(Ceive)
		end
	end
	if #parts > 0 then
		Workspace:BulkMoveTo(parts, cframes, Enum.BulkMoveMode.FireCFrameChanged)
	end
end

function TentacleBallController:Destroy()
	self._trove:Destroy()
end

return TentacleBallController
