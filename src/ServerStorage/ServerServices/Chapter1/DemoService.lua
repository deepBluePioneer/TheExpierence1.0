--!strict
--[[
	DemoService (server, Studio only): puts you before a feature and lets it
	happen, so that it can be looked at or filmed (Shared/DemoConfig lists the
	demos; DemoController is the view). Nothing of it runs in a live server.

	Start one by its name, or "Room, Tag, seconds", on the server:
	  Workspace:SetAttribute("Demo", "Eggs")
	or from the debug window's "Demos" section. While Workspace's DemoHold is
	true it waits, ready, until that is taken away (so a recorder can start).

	Published on Workspace:
	  DemoState   "Placing" -> "Ready" -> "Playing" -> "Done", or "Failed: why"

	Placing one ends the elevator's ride, keeps the ball monster asleep from then
	on (GameFlowService:KeepAsleep), lights the room and opens every door that
	has no lock, streams the place in and stands you there.

	  DemoService:On(step, fn)    a feature's own step: fn(player, value), called
	                              when a demo with that step comes to it

	Patterns: Knit service, state machine, data-driven config, a registry of
	steps (so this knows nothing of any feature).
]]

local CollectionService = game:GetService("CollectionService")
local PathfindingService = game:GetService("PathfindingService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Promise = require(ReplicatedStorage.Packages.promise)
local Trove = require(ReplicatedStorage.Packages.Trove)

local DemoConfig = require(ReplicatedStorage.Source.Shared.DemoConfig)
local Tags = require(ReplicatedStorage.Source.Tags)

local BODY = Vector3.new(3, 5, 3) -- studs that must be free where you stand
local EYES = 4.5 -- studs over the floor
local STREAM = 5 -- seconds at most to stream the place in
local DOWN = 30 -- studs a floor is looked for
local TURNS = { 0, 12, -12, 25, -25, 40, -40 } -- degrees to the side of straight before a thing
local BACK = { 0, 3, -3, 6, -6 } -- and studs further from it

type Way = { At: Vector3, In: Vector3 } -- a way into the room, on the floor; In: towards the room

local DemoService = Knit.CreateService({
	Name = "DemoService",
	Client = {
		Play = Knit.CreateSignal(), -- (text) from the debug window
		Start = Knit.CreateSignal(), -- (text, look: Vector3?, points: { Vector3 }): stand ready; it plays at Workspace's DemoAt
	},
})

function DemoService:KnitInit()
	self._trove = Trove.new()
	self._steps = {} :: { [string]: (Player, any) -> () }
	self._run = nil :: any -- the Trove of the demo that is on
end

function DemoService:On(step: string, fn: (Player, any) -> ())
	self._steps[step] = fn
end

local function state(name: string)
	Workspace:SetAttribute("DemoState", string.sub(name, 1, 50)) -- (an attribute holds no more here)
end

---------------------------------------------------------------------------
-- Where
---------------------------------------------------------------------------
local function placeOf(instance: Instance): CFrame?
	if instance:IsA("Model") then
		return instance:GetPivot()
	end
	return if instance:IsA("BasePart") then instance.CFrame else nil
end

-- The floor under a point, if someone fits there.
local function standing(at: Vector3): Vector3?
	local params = RaycastParams.new()
	params.RespectCanCollide = true
	local hit = Workspace:Raycast(at + Vector3.yAxis * 3, Vector3.yAxis * -DOWN, params)
	if not hit then
		return nil
	end
	local middle = CFrame.new(hit.Position + Vector3.yAxis * (BODY.Y / 2 + 0.6))
	for _, part in Workspace:GetPartBoundsInBox(middle, BODY) do
		if part.CanCollide and not part:FindFirstAncestorWhichIsA("Model"):FindFirstChildOfClass("Humanoid") then
			return nil
		end
	end
	return hit.Position
end

-- The way into a room that leaves most space before it.
function DemoService:_way(space: any): Way?
	local best: Way?, most = nil, -math.huge
	for _, marker in CollectionService:GetTagged(Tags.Doorway) do
		if not (marker:IsA("BasePart") and marker:IsDescendantOf(Workspace)) then
			continue
		end
		local at = marker.Position - Vector3.yAxis * marker.Size.Y / 2
		local look = marker.CFrame.LookVector
		for _, way in { look, -look } do
			local into = self._rooms:At(at + way * 4 + Vector3.yAxis * 3) == space.Name
			local out = into and standing(at - way * 10)
			if into then
				local score = (if out then 100 else 0) - math.abs(at.Y - space.Low.Y)
				if score > most then
					best, most = { At = at, In = way }, score
				end
			end
		end
	end
	return best
end

-- What a demo looks at: its middle, and the way it faces.
function DemoService:_things(look: DemoConfig.Spot, space: any, from: Vector3): (Vector3?, Vector3)
	local sum, facing, count = Vector3.zero, Vector3.zero, 0
	local nearest, least, face = nil :: Vector3?, math.huge, Vector3.zero
	for _, thing in CollectionService:GetTagged(look.Tag :: string) do
		local place = placeOf(thing)
		if not place or not thing:IsDescendantOf(Workspace) or self._rooms:At(place.Position + Vector3.yAxis) ~= space.Name then
			continue
		end
		sum, facing, count = sum + place.Position, facing + place.LookVector, count + 1
		local far = (place.Position - from).Magnitude
		if far < least then
			nearest, least, face = place.Position, far, place.LookVector
		end
	end
	if count == 0 then
		return nil, Vector3.zero
	elseif look.Nearest then
		return nearest, face
	end
	return sum / count, facing / count
end

-- Free floor before a thing, inside its room.
function DemoService:_before(at: Vector3, facing: Vector3, far: number, space: any): Vector3?
	local flat = facing * Vector3.new(1, 0, 1)
	flat = if flat.Magnitude > 0.1 then flat.Unit else Vector3.zAxis
	local level = Vector3.new(at.X, math.max(space.Low.Y, math.min(at.Y, space.Low.Y + 4)), at.Z)
	for _, way in { flat, -flat } do
		for _, more in BACK do
			for _, turn in TURNS do
				local spot = level + CFrame.Angles(0, math.rad(turn), 0):VectorToWorldSpace(way) * (far + more)
				local floor = if self._rooms:At(spot + Vector3.yAxis) == space.Name then standing(spot) else nil
				if floor then
					return floor
				end
			end
		end
	end
	return nil
end

-- The way a walker takes to a room ("": the furthest there is a way to).
local function route(from: Vector3, rooms: { any }, name: string): { Vector3 }
	local order = {}
	for _, space in rooms do
		if space.IsRoom and (name == "" or space.Name == name) then
			table.insert(order, space)
		end
	end
	table.sort(order, function(a, b)
		return (a.Middle - from).Magnitude > (b.Middle - from).Magnitude
	end)
	for n = 1, math.min(#order, 4) do
		local path = PathfindingService:CreatePath({ AgentRadius = 1.5, AgentHeight = 5, AgentCanJump = false })
		local ok = pcall(function()
			path:ComputeAsync(from, order[n].Middle)
		end)
		if ok and path.Status == Enum.PathStatus.Success then
			local points = {}
			for _, point in path:GetWaypoints() do
				table.insert(points, point.Position)
			end
			return points
		end
	end
	return {}
end

---------------------------------------------------------------------------
-- A demo
---------------------------------------------------------------------------
function DemoService:_do(player: Player, step: DemoConfig.Step)
	local fn = self._steps[step[2]]
	if fn then
		fn(player, step[3])
	end
end

function DemoService:_ready(player: Player, demo: DemoConfig.Demo)
	local space = self._rooms:Space(demo.Room)
	assert(space, "no room " .. demo.Room)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	local root = character and character:FindFirstChild("HumanoidRootPart")
	assert(character and humanoid and root and root:IsA("BasePart"), "you have no character")

	self._flow:KeepAsleep()
	self._flow:Command("SkipToDoors")
	local lit = {}
	for _, other in self._rooms:Spaces() do
		if demo.Walk and demo.Walk.Room or other == space then
			self._lights:SetRoom(other.Name, true)
		end
	end
	for _, door in CollectionService:GetTagged(Tags.Door) do
		local id = door:GetAttribute("DoorId")
		if typeof(id) == "string" and not lit[id] and door:GetAttribute("Locked") ~= true then
			lit[id] = true
			self._doors:SetOpen(id, true)
		end
	end

	local stand, look, walk = demo.Stand, demo.Look, demo.Walk
	local way = self:_way(space)
	local function through(studs: number): Vector3
		assert(way, "no way into " .. demo.Room)
		return way.At + way.In * studs
	end
	local target: Vector3?, facing = nil, Vector3.zero
	if look and look.Tag then
		target, facing = self:_things(look, space, space.Middle)
		assert(target, `nothing tagged {look.Tag} in {demo.Room}`)
	elseif look and look.Door then
		target = through(look.Door)
	end
	local spot: Vector3?
	if stand and stand.Door then
		spot = through(stand.Door)
		spot = standing(spot :: Vector3) or spot
	elseif stand and stand.Front and target then
		spot = self:_before(target, facing, stand.Front, space)
	end
	spot = spot or self._rooms:SpotIn(space, 4, 6)
	assert(spot, "nowhere to stand in " .. demo.Room)
	if look and target then
		target += Vector3.yAxis * (look.Up or 0)
	end

	player:RequestStreamAroundAsync(spot, STREAM)
	local points = {}
	if walk and walk.Door then
		points = { through(walk.Door) }
	elseif walk and walk.Room then
		points = route(spot, self._rooms:Spaces(), walk.Room)
	end
	local ahead = (target or points[math.min(#points, 2)] or space.Middle) - spot
	ahead *= Vector3.new(1, 0, 1)
	local from = spot + Vector3.yAxis * (humanoid.HipHeight + root.Size.Y / 2)
	humanoid.Sit = false
	character:PivotTo(CFrame.lookAlong(from, if ahead.Magnitude > 0.1 then ahead.Unit else Vector3.zAxis))
	for _, step in demo.Setup do
		self:_do(player, step)
	end
	self.Client.Start:Fire(player, demo.Name, target or (if #points == 0 then spot + ahead.Unit * 10 + Vector3.yAxis * EYES else nil), points)
end

function DemoService:_play(player: Player, demo: DemoConfig.Demo)
	local run = self._run
	local began, nextStep = Workspace:GetServerTimeNow(), 1
	Workspace:SetAttribute("DemoAt", began)
	state("Playing")
	run:Connect(RunService.Heartbeat, function()
		local t = Workspace:GetServerTimeNow() - began
		while demo.Steps[nextStep] and demo.Steps[nextStep][1] <= t do
			nextStep += 1
			self:_do(player, demo.Steps[nextStep - 1])
		end
		if t >= math.min(demo.Seconds, DemoConfig.MaxSeconds) then
			self:_stop("Done")
		end
	end)
end

function DemoService:_stop(why: string)
	if self._run then
		self._run:Destroy()
		self._run = nil
	end
	state(why)
end

function DemoService:Play(player: Player, text: string)
	self:_stop("Placing")
	local run = Trove.new()
	self._run = run
	Workspace:SetAttribute("DemoAt", nil)
	local demo = DemoConfig.Of(text)
	if not demo then
		self:_stop("Failed: no demo " .. text)
		return
	end
	run:AddPromise(Knit.GetService("LevelService")
		:OnReady()
		:andThen(function()
			self:_ready(player, demo)
		end)
		:andThen(function()
			return Promise.delay(DemoConfig.Settle)
		end)
		:andThen(function()
			state("Ready")
			local function go()
				if Workspace:GetAttribute("DemoHold") ~= true then
					self:_play(player, demo)
					return true
				end
				return false
			end
			if not go() then
				run:Connect(Workspace:GetAttributeChangedSignal("DemoHold"), go)
			end
		end)
		:catch(function(err)
			warn("[DemoService] " .. tostring(err))
			self:_stop("Failed: " .. tostring(err))
		end))
end

function DemoService:KnitStart()
	if not RunService:IsStudio() then
		return
	end
	local trove = self._trove
	self._rooms = Knit.GetService("RoomService")
	self._flow = Knit.GetService("GameFlowService")
	self._lights = Knit.GetService("LightSwitchService")
	self._doors = Knit.GetService("DoorService")
	-- Everyone's own tools, by name ("": put away).
	self:On("Hold", function(player: Player, name: any)
		local backpack, character = player:FindFirstChildOfClass("Backpack"), player.Character
		local tool = backpack and backpack:FindFirstChild(name)
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and tool and tool:IsA("Tool") then
			humanoid:EquipTool(tool)
		elseif humanoid and name == "" then
			humanoid:UnequipTools()
		end
	end)
	trove:Connect(Workspace:GetAttributeChangedSignal("Demo"), function()
		local text, player = Workspace:GetAttribute("Demo"), Players:GetPlayers()[1]
		if typeof(text) == "string" and player then
			Workspace:SetAttribute("Demo", nil) -- (so the same one can be asked for again)
			self:Play(player, text)
		end
	end)
	trove:Connect(self.Client.Play, function(player: Player, text: unknown)
		if typeof(text) == "string" and #text < 100 then
			self:Play(player, text)
		end
	end)
end

return DemoService
