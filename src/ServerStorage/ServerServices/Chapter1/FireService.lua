--!strict
--[[
	FireService (server): what the flamethrower does to things. Ten times a
	second it looks at who is firing (Simulation/Flame's attribute) and at what
	stands in their flame with nothing solid between, and burns it by
	Shared/BurnFeel:

	  Painting   (every one: RestorationService's) loses its fee as it chars, and is gone once it has burnt through
	  Mascot     (the Theater's cast) its shell burns away, a scale at a time (Machines/Shell), down to its machine. It plays on
	  the ball   runs from whoever set it alight (NavHunt:Scorch), and is none the worse
	The spiders are HatchlingService's: SwarmMind kills those in a flame.

	What clients are told (BurnController draws it):
	  Tags.Alight     on what burns now: a painting's root, a mascot's root, the ball
	  attribute Burn  0 to 1 on a painting's and a mascot's root, once it has begun; tag Scorched goes with it

	  EyesOf(player, root) -> at, way          where they look from, and which way
	  FireOf(player, root) -> { number }?      the flame they make: x, y, z, dx, dy, dz, reach

	Dev only (Studio / DebugConfig.AllowedUserIds), from the debug window's
	"Fire" section: SetTuning(kind or "", key, value), Command("Douse").

	Patterns: Knit service; state machine (BurnFeel's) for each thing; Timer.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local BurnConfig = require(ReplicatedStorage.Source.Shared.BurnConfig)
local BurnFeel = require(ReplicatedStorage.Source.Shared.BurnFeel)
local DevAccess = require(ReplicatedStorage.Source.Shared.DevAccess)

local EYE = Vector3.new(0, 1.5, 0) -- from the middle of a character to their eyes
local EYE_FAR = 12 -- studs from their body a camera may be and still be their eyes
local MASCOT = Vector3.new(0, 5, 0) -- from a mascot's feet to its middle
local SLACK = 1 -- studs before a thing at which the way to it counts as clear
local SHOWN = 0.02 -- how much more must have burnt before clients are told

type Thing = { Kind: string, Root: BasePart, State: BurnFeel.State, Painting: any?, Told: number }

local FireService = Knit.CreateService({
	Name = "FireService",
	Client = {
		SetTuning = Knit.CreateSignal(), -- (kind: string, key: string, value: number), dev only
		Command = Knit.CreateSignal(), -- (name: string), dev only
	},
})

function FireService:KnitInit()
	self.Tuning = TableUtil.Copy(BurnConfig, true) :: any
	self._trove = Trove.new()
	self._things = {} :: { [BasePart]: Thing } -- those that a flame has touched
	self._params = RaycastParams.new()
	self._params.FilterType = Enum.RaycastFilterType.Exclude
end

-- Where somebody's eyes are and the way they look, as their own screen has it. Their camera is what their client
-- says, so it counts only if it is by their head.
function FireService:EyesOf(player: Player, root: BasePart): (Vector3, Vector3)
	local at, way = root.Position + EYE, root.CFrame.LookVector
	local fine, state = pcall(function()
		return (player :: any):GetCameraState()
	end)
	local camera = if fine and state then state.CFrame else nil
	if typeof(camera) == "CFrame" and (camera.Position - root.Position).Magnitude <= EYE_FAR then
		at, way = camera.Position, camera.LookVector
	end
	return at, way
end

function FireService:FireOf(player: Player, root: BasePart): { number }?
	if root:GetAttribute("Firing") ~= true then
		return nil
	end
	local at, way = self:EyesOf(player, root)
	return { at.X, at.Y, at.Z, way.X, way.Y, way.Z, self._hatchlings.Tuning.Swarm.Flame }
end

-- Is it in one of these flames, with nothing in the way? Whose.
function FireService:_lit(fires: { [Player]: { number } }, at: Vector3, radius: number, own: Instance): Player?
	for player, fire in fires do
		if not BurnFeel.InFlame(self.Tuning, fire, at.X, at.Y, at.Z, radius) then
			continue
		end
		local from = Vector3.new(fire[1], fire[2], fire[3])
		local way = at - from
		local far = way.Magnitude - SLACK
		if far <= 0.1 then
			return player
		end
		local ignored = self._bodies
		ignored[#self._crew + 1] = own
		self._params.FilterDescendantsInstances = ignored
		if Workspace:Raycast(from, way.Unit * far, self._params) == nil then
			return player
		end
	end
	return nil
end

function FireService:_thing(kind: string, root: BasePart, painting: any?): Thing
	local thing = self._things[root]
	if not thing then
		thing = { Kind = kind, Root = root, State = BurnFeel.New(), Painting = painting, Told = 0 }
		self._things[root] = thing
	end
	return thing
end

function FireService:_tell(thing: Thing)
	local root, state = thing.Root, thing.State
	if state.Alight ~= root:HasTag(Tags.Alight) then
		if state.Alight then
			root:AddTag(Tags.Alight)
		else
			root:RemoveTag(Tags.Alight)
		end
	end
	if state.Burn - thing.Told >= SHOWN or state.Burn >= 1 and thing.Told < 1 then
		thing.Told = state.Burn
		root:SetAttribute("Burn", state.Burn)
		root:AddTag(Tags.Scorched)
		if thing.Painting then
			self._restoration:Scorch(thing.Painting, state.Burn)
		end
	end
end

function FireService:_step(dt: number)
	local fires, any = {} :: { [Player]: { number } }, false
	local crew = {}
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if character and root and root:IsA("BasePart") then
			table.insert(crew, character)
			local fire = self:FireOf(player, root)
			if fire then
				fires[player], any = fire, true
			end
		end
	end
	local hot = {} :: { [BasePart]: Player }
	if any then
		self._crew, self._bodies = crew, table.clone(crew)
		for _, painting in self._restoration:Paintings() do
			local canvas = painting.Canvas
			if canvas:IsDescendantOf(Workspace) then
				local at = canvas.Position + canvas.CFrame.LookVector * 0.3
				local by = self:_lit(fires, at, math.min(canvas.Size.X, canvas.Size.Y) * 0.4, painting.Root.Parent)
				if by then
					self:_thing("Painting", painting.Root, painting)
					hot[painting.Root] = by
				end
			end
		end
		for kind, tag in { Mascot = Tags.Mascot, Ball = Tags.TentacleBall } do
			for _, root in CollectionService:GetTagged(tag) do
				if root:IsA("BasePart") and root:IsDescendantOf(Workspace) then
					local at = if kind == "Mascot" then root.Position + MASCOT else root.Position
					local by = self:_lit(fires, at, self.Tuning.Kinds[kind].Radius, root)
					if by then
						self:_thing(kind, root)
						hot[root] = by
					end
				end
			end
		end
	end
	for root, thing in self._things do
		if not root:IsDescendantOf(Workspace) then
			self._things[root] = nil
			continue
		end
		local by = hot[root]
		local turned = BurnFeel.Step(self.Tuning, thing.Kind, thing.State, by ~= nil, dt)
		if thing.Kind == "Ball" and by and thing.State.Alight then
			local hunter = self._balls:HunterOf(root)
			if hunter then
				hunter:Scorch(by, self.Tuning.Flee)
			end
		end
		self:_tell(thing)
		if turned == "Gone" then
			self._things[root] = nil
			self._restoration:Ruin(thing.Painting)
		elseif not thing.State.Alight and thing.State.Heat <= 0 and thing.State.Burn <= 0 then
			self._things[root] = nil
		end
	end
end

-- Everything is out, and the cast is whole again. (What has burnt of a painting stays burnt.)
function FireService:_douse()
	for root, thing in self._things do
		thing.State.Alight, thing.State.Heat, thing.State.Left = false, 0, 0
		if thing.Kind == "Mascot" then
			thing.State.Burn, thing.Told = 0, 0
			root:SetAttribute("Burn", 0)
		end
		self:_tell(thing)
	end
end

function FireService:KnitStart()
	self._restoration = Knit.GetService("RestorationService")
	self._hatchlings = Knit.GetService("HatchlingService")
	self._balls = Knit.GetService("TentacleBallService")
	local trove = self._trove
	trove:AddPromise(self._restoration:OnIndexed():andThen(function()
		local timer = trove:Add(Timer.new(BurnConfig.Step))
		trove:Connect(timer.Tick, function()
			self:_step(BurnConfig.Step)
		end)
		timer:Start()
	end))
	trove:Connect(self.Client.SetTuning, function(player: Player, kind: unknown, key: unknown, value: unknown)
		if not DevAccess.Allowed(player) or typeof(kind) ~= "string" or typeof(key) ~= "string" then
			return
		end
		local target = if kind == "" then self.Tuning else self.Tuning.Kinds[kind]
		if target and typeof(target[key]) == "number" and typeof(value) == "number" and value == value and value >= 0 and value <= 1000 then
			target[key] = value
		end
	end)
	trove:Connect(self.Client.Command, function(player: Player, name: unknown)
		if DevAccess.Allowed(player) and name == "Douse" then
			self:_douse()
		end
	end)
	Knit.GetService("DemoService"):On("Douse", function()
		self:_douse()
	end)
end

return FireService
