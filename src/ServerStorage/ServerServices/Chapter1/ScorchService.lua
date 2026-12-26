--!strict
--[[
	ScorchService (server): the burn marks the flamethrower leaves on the
	museum, kept for the whole night. Ten times a second it looks where every
	flame lands (rays inside its cone) and chars floors, walls, ceilings and
	furniture there by Shared/Scorch. Everyone sees the same marks, whoever
	joins later too (ScorchController draws them).

	Not charred: what moves or burns by itself (doors, paintings, the cast, the
	ball, eggs, players), glass, and spots too small or uneven for a mark.

	  Client.Marks    signal (packet: Scorch.Pack): marks that are new or have changed, five times a second
	  Client:All()    every mark there is, the same way

	Dev only, from the debug window's "Fire" section: SetTuning(key, value) for
	BurnConfig.ScorchSliders, Command("Clean").

	Patterns: Knit service; Timer; the marks themselves are plain data (Shared/Scorch).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local BurnConfig = require(ReplicatedStorage.Source.Shared.BurnConfig)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)
local Scorch = require(ReplicatedStorage.Source.Shared.Scorch)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)

local SEND = 0.2 -- seconds between two packets
local OUT = 0.3 -- studs off the surface that the flat round a mark is looked for from
local EVEN = 0.06 -- studs it may differ
local CLEAR = 0.6 -- how see-through a part may be and still be charred
local CORNERS = { { 1, 0 }, { -1, 0 }, { 0, 1 }, { 0, -1 }, { 0.7, 0.7 }, { -0.7, 0.7 }, { 0.7, -0.7 }, { -0.7, -0.7 } }

local ScorchService = Knit.CreateService({
	Name = "ScorchService",
	Client = {
		Marks = Knit.CreateSignal(), -- (packet: buffer); an empty one: every mark is gone
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
		Command = Knit.CreateSignal(), -- (name), dev only
	},
})

function ScorchService:KnitInit()
	self.Tuning = TableUtil.Copy(BurnConfig, true) :: any
	self._trove = Trove.new()
	self._marks = Scorch.New()
	self._changed = {} :: { [number]: Scorch.Mark }
	self._layout = nil :: any
	self._random = Random.new()
	self._params = RaycastParams.new()
	self._params.FilterType = Enum.RaycastFilterType.Exclude
end

function ScorchService.Client:All(_player: Player): buffer
	return self.Server:_all()
end

function ScorchService:_all(): buffer
	local list = {}
	for _, mark in self._marks.List do
		table.insert(list, mark)
	end
	return Scorch.Pack(list)
end

function ScorchService:Clean()
	self._marks = Scorch.New()
	table.clear(self._changed)
	self.Client.Marks:FireAll(buffer.create(0))
end

-- Whether what a flame hit keeps a mark.
local function takes(part: BasePart): boolean
	if not part.Anchored or part.Transparency > CLEAR or part.Material == Enum.Material.Glass or part:GetAttribute("CarryId") ~= nil then
		return false
	end
	local at: Instance? = part
	while at and at ~= Workspace do
		if at:HasTag(Tags.Door) or at:HasTag(Tags.Egg) or at:HasTag(Tags.TentacleBall) or at:HasTag(Tags.Mascot) or at:HasTag(Tags.Carryable) then
			return false
		end
		at = at.Parent
	end
	return true
end

-- How many studs round a point are flat.
function ScorchService:_room(at: Vector3, normal: Vector3): number
	local across = normal:Cross(if math.abs(normal.Y) > 0.9 then Vector3.xAxis else Vector3.yAxis).Unit
	local along = normal:Cross(across)
	local s = self.Tuning.Scorch
	for _, share in { 1, 0.65, 0.4, 0.22 } do
		local far, flat = s.Large * share, true
		for _, corner in CORNERS do
			local from = at + normal * OUT + (across * corner[1] + along * corner[2]) * far * 0.8
			local hit = Workspace:Raycast(from, normal * -OUT * 2, self._params)
			if not hit or math.abs(hit.Distance - OUT) > EVEN or not takes(hit.Instance) then
				flat = false
				break
			end
		end
		if flat then
			return far
		end
	end
	return 0
end

function ScorchService:_step()
	if MuseumLevel.Made ~= self._layout then -- another museum
		self._layout = MuseumLevel.Made
		self:Clean()
	end
	local fires, bodies = {}, {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root:IsA("BasePart") then
			table.insert(bodies, character)
			local fire = self._fire:FireOf(player, root)
			if fire then
				table.insert(fires, fire)
			end
		end
	end
	if #fires == 0 then
		return
	end
	for _, tag in { Tags.Mascot, Tags.TentacleBall } do
		for _, thing in CollectionService:GetTagged(tag) do
			table.insert(bodies, thing)
		end
	end
	self._params.FilterDescendantsInstances = bodies
	local s, random = self.Tuning.Scorch, self._random
	for _, fire in fires do
		local from = Vector3.new(fire[1], fire[2], fire[3])
		for _ = 1, s.Rays do
			local way = Vector3.new(Scorch.Way(self.Tuning, fire, random:NextNumber(), random:NextNumber()))
			local hit = Workspace:Raycast(from, way * fire[7] * s.Reach, self._params)
			if hit and takes(hit.Instance) then
				local at, normal = hit.Position, hit.Normal
				local mark = Scorch.Touch(self.Tuning, self._marks, at.X, at.Y, at.Z, normal.X, normal.Y, normal.Z, Scorch.Heat(self.Tuning, fire, hit.Distance), function()
					return self:_room(at, normal)
				end, random:NextNumber())
				if mark then
					self._changed[mark.Id] = mark
				end
			end
		end
	end
end

function ScorchService:_send()
	local list = {}
	for _, mark in self._changed do
		table.insert(list, mark)
	end
	table.clear(self._changed)
	if #list > 0 then
		self.Client.Marks:FireAll(Scorch.Pack(list))
	end
	Workspace:SetAttribute("ScorchMarks", self._marks.Count)
end

function ScorchService:KnitStart()
	self._fire = Knit.GetService("FireService")
	local trove = self._trove
	local look = trove:Add(Timer.new(BurnConfig.Step))
	trove:Connect(look.Tick, function()
		self:_step()
	end)
	look:Start()
	local send = trove:Add(Timer.new(SEND))
	trove:Connect(send.Tick, function()
		self:_send()
	end)
	send:Start()
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		if not DevAccess.Allowed(player) or typeof(value) ~= "number" or value ~= value then
			return
		end
		for _, e in BurnConfig.ScorchSliders do
			if e[1] == key and value >= e[2] and value <= e[3] then
				self.Tuning.Scorch[e[1]] = value
			end
		end
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if DevAccess.Allowed(player) and name == "Clean" then
			self:Clean()
		end
	end)
	Knit.GetService("DemoService"):On("Clean", function()
		self:Clean()
	end)
end

return ScorchService
