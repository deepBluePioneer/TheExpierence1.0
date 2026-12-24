--!strict
--[[
	RoomService (server): which room something is in, and which rooms each player
	has been in. Everything on the server that asks "which room?" asks here.

	One ZoneRoot Zone holds a box over every piece of floor of every space (tag
	GridRoom), so a room of any shape has a zone of that shape. Levels without
	those (LevelConfig.Builder = "Museum") use their AmbienceZone boxes; where
	boxes overlap the smallest wins. It follows the level when that is rebuilt.

	  RoomService:At(position) -> string?       the room's name (its model's)
	  RoomService:Spaces() -> { Space }         every space of the level
	  RoomService:Space(name) -> Space?
	  RoomService:SpotIn(space, across, high) -> Vector3?
	    a place on its bare floor with that much clear space, near its middle
	  RoomService:Known(player) -> { [string]: boolean }   rooms they have been in
	    (rooms only, never corridors; kept if they leave and come back)
	  RoomService:Discovered() -> number        share of the rooms anyone has been in

	Player attribute Room: the room they are in.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)

local STEP = 0.5 -- seconds between looks at where everyone is
local OVER = 40 -- studs over a room's ceiling that are still that room (domes and glass roofs)
local UNDER = 2 -- and under its floor
local FLAT = 0.5 -- studs over the floor that still are the floor (a rug)
local SPOTS = 40 -- places SpotIn tries

export type Space = { Model: Model, Name: string, IsRoom: boolean, Low: Vector3, High: Vector3, Middle: Vector3 }

local RoomService = Knit.CreateService({ Name = "RoomService", Client = {} })

function RoomService:KnitInit()
	self._trove = Trove.new()
	self._zone = nil :: any
	self._stale = true -- the level changed since the zone was made
	self._spaces = {} :: { Space }
	self._byName = {} :: { [string]: Space }
	self._known = {} :: { [number]: { [string]: boolean } } -- by UserId
	self._floors = RaycastParams.new()
	self._floors.FilterType = Enum.RaycastFilterType.Include
end

---------------------------------------------------------------------------
-- The zone
---------------------------------------------------------------------------
-- A copy of a piece of floor, drawn out from just under it to over the ceiling.
local function over(floor: BasePart, high: number): BasePart
	local box = Instance.new(if floor:IsA("WedgePart") then "WedgePart" else "Part") :: BasePart
	local turn, size = floor.CFrame.Rotation, floor.Size
	local half = floor.ExtentsSize.Y / 2
	local bottom, top = floor.Position.Y - half - UNDER, high + OVER
	local tall = top - bottom
	-- (A wedge lies on its side: the axis that is upright is the one to stretch.)
	if math.abs(turn.RightVector.Y) > 0.9 then
		size = Vector3.new(tall, size.Y, size.Z)
	elseif math.abs(turn.UpVector.Y) > 0.9 then
		size = Vector3.new(size.X, tall, size.Z)
	else
		size = Vector3.new(size.X, size.Y, tall)
	end
	box.Size = size
	box.CFrame = turn + Vector3.new(floor.Position.X, (bottom + top) / 2, floor.Position.Z)
	return box
end

function RoomService:_survey()
	self._stale = false
	if self._zone then
		self._zone:destroy()
		self._zone = nil
	end
	local spaces: { Space } = {}
	local container = Instance.new("Model")
	container.Name = "Rooms"
	local function add(box: BasePart, room: string)
		box.Anchored = true
		box:SetAttribute("Room", room)
		box.Parent = container
	end
	for _, model in CollectionService:GetTagged(Tags.GridRoom) do
		local low, high = model:GetAttribute("RoomMin"), model:GetAttribute("RoomMax")
		if not (model:IsA("Model") and model:IsDescendantOf(Workspace) and low and high) then
			continue
		end
		table.insert(spaces, {
			Model = model,
			Name = model.Name,
			IsRoom = model:GetAttribute("Kind") == "Room",
			Low = low,
			High = high,
			Middle = Vector3.new((low.X + high.X) / 2, low.Y, (low.Z + high.Z) / 2),
		})
		for _, part in model:GetChildren() do
			if part:IsA("BasePart") and (part.Name == "Floor" or part.Name == "Step") then
				add(over(part, high.Y), model.Name)
			end
		end
	end
	if #spaces == 0 then
		for _, part in CollectionService:GetTagged(Tags.AmbienceZone) do
			local room = part:GetAttribute("Room")
			if part:IsA("BasePart") and part:IsDescendantOf(Workspace) and typeof(room) == "string" then
				local box = Instance.new("Part")
				box.Size, box.CFrame = part.Size + Vector3.one, part.CFrame
				add(box, room)
			end
		end
	end
	self._spaces = spaces
	table.clear(self._byName)
	local models = {}
	for _, space in spaces do
		self._byName[space.Name] = space
		table.insert(models, space.Model)
	end
	self._floors.FilterDescendantsInstances = models
	if #container:GetChildren() > 0 then
		local zone = Zone.new(container)
		zone:relocate() -- out of Workspace: nothing there bumps into it or sees it
		self._zone = zone
	end
end

function RoomService:At(position: Vector3): string?
	if self._stale then
		self:_survey()
	end
	if self._zone == nil then
		return nil
	end
	local inside, boxes = self._zone:findPoint(position)
	if not inside then
		return nil
	end
	local best, least = nil :: string?, math.huge
	for _, box in boxes do
		local volume = box.Size.X * box.Size.Y * box.Size.Z
		if volume < least then
			best, least = box:GetAttribute("Room"), volume
		end
	end
	return best
end

function RoomService:Spaces(): { Space }
	if self._stale then
		self:_survey()
	end
	return self._spaces
end

function RoomService:Space(name: string): Space?
	if self._stale then
		self:_survey()
	end
	return self._byName[name]
end

function RoomService:SpotIn(space: Space, across: number, high: number): Vector3?
	local random = Random.new()
	local best, least = nil :: Vector3?, math.huge
	for _ = 1, SPOTS do
		local x, z = random:NextNumber(space.Low.X, space.High.X), random:NextNumber(space.Low.Z, space.High.Z)
		local hit = Workspace:Raycast(Vector3.new(x, space.Low.Y + 4, z), Vector3.yAxis * -12, self._floors)
		if not (hit and hit.Normal.Y > 0.99 and hit.Instance:IsDescendantOf(space.Model)) then
			continue
		end
		if math.abs(hit.Position.Y - space.Low.Y) > FLAT then -- on top of something
			continue
		end
		local off = (hit.Position - space.Middle).Magnitude
		if off >= least then
			continue
		end
		local clear = true
		local at = CFrame.new(hit.Position + Vector3.yAxis * (high / 2 + 0.3))
		for _, part in Workspace:GetPartBoundsInBox(at, Vector3.new(across, high, across)) do
			clear = clear and not part.CanCollide
		end
		if clear then
			best, least = hit.Position, off
		end
	end
	return best
end

---------------------------------------------------------------------------
-- Who has been where
---------------------------------------------------------------------------
function RoomService:Known(player: Player): { [string]: boolean }
	local known = self._known[player.UserId]
	if not known then
		known = {}
		self._known[player.UserId] = known
	end
	return known
end

function RoomService:Discovered(): number
	local found, all = 0, 0
	for _, space in self:Spaces() do
		if space.IsRoom then
			all += 1
			for _, known in self._known do
				if known[space.Name] then
					found += 1
					break
				end
			end
		end
	end
	return if all > 0 then found / all else 0
end

function RoomService:_step()
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if not (root and root:IsA("BasePart") and humanoid and humanoid.Health > 0) then
			continue
		end
		local name = self:At(root.Position)
		if name then
			player:SetAttribute("Room", name)
			local space = self._byName[name]
			if space and space.IsRoom then
				self:Known(player)[name] = true
			end
		end
	end
end

function RoomService:KnitStart()
	local trove = self._trove
	local function changed()
		self._stale = true
	end
	for _, tag in { Tags.GridRoom, Tags.AmbienceZone } do
		trove:Connect(CollectionService:GetInstanceAddedSignal(tag), changed)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(tag), changed)
	end
	-- Another museum: nobody has been anywhere in it yet.
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelSeed"), function()
		self._stale = true
		table.clear(self._known)
	end)
	trove:AddPromise(Knit.GetService("LevelService"):OnReady():andThen(function()
		self._stale = true
		local clock = trove:Add(Timer.new(STEP))
		trove:Connect(clock.Tick, function()
			self:_step()
		end)
		clock:StartNow()
	end))
end

return RoomService
