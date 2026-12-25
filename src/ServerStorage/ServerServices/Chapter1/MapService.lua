--!strict
--[[
	MapService (server): the Map tool, the museum's plan and where everyone is.

	Every character gets a Map Tool when it spawns (HandTool: put away while
	carrying or wiping), a plain sheet as a stand-in, tagged MapTool and
	HeldItem (the arm holds it, HoldConfig pose "Map"). While it is in your hand
	MapController shows the minimap.

	  GetPlan() (client)   the museum's floor plan, packed (Shared/MapPlan), made once
	                       for each museum from Museum/Level.Made; nil without one
	  PlanChanged          fires when another museum is ready: ask again
	  Player attribute MapAt (Vector3)   where each player who is in (LivesState "In")
	                       is, written Rate times a second while anyone holds a map,
	                       cleared otherwise. A far player's character isn't streamed
	                       to a client, so the map can't read it there.

	Dev only (Studio / DebugConfig.AllowedUserIds): SetTuning(key, value) for a
	MapConfig slider; the server only uses Rate.

	Patterns: Knit service; Timer for the periodic step; data-driven config.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Timer = require(ReplicatedStorage.Packages.timer)
local Trove = require(ReplicatedStorage.Packages.Trove)

local Tags = require(ReplicatedStorage.Source.Tags)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local MapConfig = require(ReplicatedStorage.Source.Shared.MapConfig)
local MapPlan = require(ReplicatedStorage.Source.Shared.MapPlan)
local HandTool = require(ServerStorage.Source.Components.HandTool)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)

local PAPER = Color3.fromRGB(226, 214, 184)
local FOLD = Color3.fromRGB(150, 136, 104)

-- What the debug window may change, and between what (MapConfig.Sliders).
local TUNABLE: { [string]: { number } } = {}
for _, e in MapConfig.Sliders do
	TUNABLE[e[1]] = { e[2], e[3] }
end

local MapService = Knit.CreateService({
	Name = "MapService",
	Client = {
		PlanChanged = Knit.CreateSignal(), -- ()
		SetTuning = Knit.CreateSignal(), -- (key, value), dev only
	},
})

function MapService:KnitInit()
	self.Tuning = TableUtil.Copy(MapConfig, true) :: any
	self._trove = Trove.new()
	self._layout = nil :: any -- the museum the packed plan is of
	self._packed = nil :: buffer?
	self._shown = false -- whether MapAt is being written
end

local function canTune(player: Player): boolean
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, player.UserId) ~= nil
end

-- The sheet: a Tool with a paper Handle (held by its near edge, +Z) and a fold across it.
local function makeTool(): Tool
	local size = MapConfig.Sheet
	local tool = Instance.new("Tool")
	tool.Name = MapConfig.ToolName
	tool.ToolTip = "Hold it to see the museum's plan"
	tool.CanBeDropped = false
	tool.RequiresHandle = true
	tool.ManualActivationOnly = true -- a click does nothing with it
	tool.Grip = MapConfig.Grip
	local handle = Instance.new("Part")
	handle.Name = "Handle"
	handle.Size = Vector3.new(size[1], size[2], size[3])
	handle.Material = Enum.Material.SmoothPlastic
	handle.Color = PAPER
	local fold = Instance.new("Part")
	fold.Name = "Fold"
	fold.Size = Vector3.new(0.03, size[2] + 0.01, size[3])
	fold.Material = Enum.Material.SmoothPlastic
	fold.Color = FOLD
	fold.CFrame = handle.CFrame
	for _, part in { handle, fold } do
		part.Anchored = false
		part.CanCollide, part.CanQuery, part.CanTouch = false, false, false
		part.CastShadow = false
		part.Massless = true
		part.TopSurface, part.BottomSurface = Enum.SurfaceType.Smooth, Enum.SurfaceType.Smooth
		part.Parent = tool
	end
	local weld = Instance.new("WeldConstraint")
	weld.Part0 = handle
	weld.Part1 = fold
	weld.Parent = handle
	tool:SetAttribute("Hold", "Map")
	tool:AddTag(Tags.HeldItem)
	tool:AddTag(Tags.MapTool)
	return tool
end

-- The plan of the museum that stands, packed; nil without one.
function MapService:_plan(): buffer?
	local L = MuseumLevel.Made
	if L ~= self._layout then
		self._layout = L
		self._packed = nil
		if L and L.floors and L.walls and L.spaces then
			self._packed = MapPlan.Pack(MapPlan.Of(L))
		end
	end
	return if Workspace:GetAttribute("LevelReady") == true then self._packed else nil
end

function MapService.Client:GetPlan(_player: Player): buffer?
	return self.Server:_plan()
end

local function anyHeld(): boolean
	for _, tool in CollectionService:GetTagged(Tags.MapTool) do
		local holder = tool.Parent
		if holder and holder:IsA("Model") and holder:FindFirstChildOfClass("Humanoid") then
			return true
		end
	end
	return false
end

-- Where everyone who is in stands, for the maps; nothing while nobody holds one.
function MapService:_tell()
	local show = anyHeld()
	if not show and not self._shown then
		return
	end
	self._shown = show
	for _, player in Players:GetPlayers() do
		local at: Vector3? = nil
		if show and player:GetAttribute("LivesState") == "In" then
			local character = player.Character
			local root = character and character:FindFirstChild("HumanoidRootPart")
			if root and root:IsA("BasePart") then
				local p = root.Position
				at = Vector3.new(math.round(p.X * 2) / 2, math.round(p.Y * 2) / 2, math.round(p.Z * 2) / 2)
			end
		end
		if player:GetAttribute("MapAt") ~= at then
			player:SetAttribute("MapAt", at)
		end
	end
end

function MapService:KnitStart()
	local trove = self._trove
	-- Characters only spawn once the level is ready.
	Knit.GetService("LevelService"):OnReady():andThen(function()
		local function give(player: Player)
			HandTool.Give(trove, player, makeTool, false)
		end
		trove:Connect(Players.PlayerAdded, give)
		for _, player in Players:GetPlayers() do
			give(player)
		end
	end)

	-- Another museum: every client asks for its plan.
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelReady"), function()
		if Workspace:GetAttribute("LevelReady") == true then
			self.Client.PlanChanged:FireAll()
		end
	end)

	local clock = trove:Add(Timer.new(1 / self.Tuning.Rate))
	trove:Connect(clock.Tick, function()
		self:_tell()
	end)
	clock:Start()

	-- Dev tools: validate everything, the client may send anything.
	trove:Connect(self.Client.SetTuning, function(player: Player, key: unknown, value: unknown)
		local range = if typeof(key) == "string" then TUNABLE[key] else nil
		if not canTune(player) or range == nil then
			return
		end
		if typeof(value) ~= "number" or value ~= value or value < range[1] or value > range[2] then
			return
		end
		self.Tuning[key :: string] = value
		clock.Interval = 1 / self.Tuning.Rate
	end)
end

return MapService
