--!strict
--[[
	LevelService (server, Chapter 1): builds the level when the server starts.

	Loads the latest version of every package in Level/LevelAssets
	(InsertService:LoadAsset, which always returns the newest published
	version), then runs LevelBuilder.BuildRuntime(), which replaces the Studio
	preview in Workspace.Level. A package that fails to load is built from its
	copy saved in ReplicatedStorage.Assets instead.

	LevelConfig.Builder = "Generated" makes a new museum from a seed instead
	(ServerStorage Museum/Level, no assets). In Studio the debug panel's "Grid
	level" section can build another (Client:RebuildMuseum).

	LevelConfig.Builder = "Grid" builds the tile-grid level instead
	(GridLevel: rooms and how they connect, no assets). In Studio the debug
	panel's "Grid level" section rebuilds it with new settings
	(Client:RebuildGrid; refused outside Studio).

	The build runs in the background from KnitStart, so Knit finishes
	starting at once (clients connect straight away instead of waiting the
	whole build). It's event-driven: when it's done Workspace LevelReady goes
	true and OnReady() resolves. Services that save positions of level
	objects when they first see them (doors, paintings, the elevator zone)
	start watching their tags in LevelService:OnReady():andThen(...), so
	they only ever see the finished level (later passes still move some
	things, e.g. Dock and Organize). Characters don't load until it's built
	(LivesService).

	Template(set, name) gives other services a package's newest model (the
	flashlight tool), or its saved copy.

	Workspace attribute LevelReady is true once built. The debug panel reads
	the Report property: { Ready, Seconds, Latest, Fallback = { "Set.Name" },
	Error? } (attribute strings are capped at 50 characters, so the names and
	any error go here instead).
]]

local InsertService = game:GetService("InsertService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Promise = require(ReplicatedStorage.Packages.promise)

local Config = require(ReplicatedStorage.Source.Shared.LevelConfig)
local LevelAssets = require(ServerStorage.Source.Level.LevelAssets)
local LevelBuilder = require(ServerStorage.Source.Level.LevelBuilder)
local DemoConfig = require(ReplicatedStorage.Source.Shared.DemoConfig)
local GridConfig = require(ReplicatedStorage.Source.Shared.GridConfig)
local GridLevel = require(ServerStorage.Source.GridLevel.GridLevel)
local MuseumLevel = require(ServerStorage.Source.Museum.Level)

-- Grid settings a Studio rebuild may change, and their allowed ranges (GridLevelController shows the same).
local GRID_TUNABLES: { [string]: { number } } = {
	WallThickness = { 0.2, 4 },
	FloorThickness = { 0.2, 4 },
	CeilingThickness = { 0.2, 4 },
	DoorHeight = { 8, 32 },
	DoorWidth = { 1, 6 },
	OpenEnd = { 1, 8 },
}

local ROOMS = { 8, 30 } -- a generated museum's: fewest and most

type Templates = { [string]: { [string]: Model } }

-- Sets the client clones itself (LevelBuilder never places them). The newest
-- versions replace the saved copies in ReplicatedStorage.Assets, so clients
-- get them too, not only the server's level build.
local CLIENT_SETS: { [string]: boolean } = { Monsters = true }

local LevelService = Knit.CreateService({
	Name = "LevelService",
	Client = {
		Report = Knit.CreateProperty({ Ready = false, Seconds = 0, Latest = 0, Fallback = {} }),
		-- The build's report text (LevelConfig.Builder = "Grid" or "Generated"), "" otherwise.
		GridReport = Knit.CreateProperty(""),
		-- The settings the grid level was built with (its GRID_TUNABLES), so clients
		-- can work out the same map for the debug grid gizmos.
		GridSettings = Knit.CreateProperty({}),
	},
})

-- Replace the saved copies of client-side sets with the newest versions.
local function shareWithClients(templates: Templates)
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	if not assets then
		return
	end
	for set, models in templates do
		local folder = assets:FindFirstChild(set)
		if CLIENT_SETS[set] and folder then
			for name, model in models do
				local saved = folder:FindFirstChild(name)
				if saved then
					saved:Destroy()
				end
				model:Clone().Parent = folder
			end
		end
	end
end

-- The newest version of one package: LoadAsset returns a Model holding it.
local function loadPackage(name: string, id: number)
	return Promise.retry(function()
		return Promise.new(function(resolve, reject)
			local container = InsertService:LoadAsset(id)
			local root = container:FindFirstChild(name)
			if root and root:IsA("Model") then
				root.Parent = nil
				container:Destroy()
				resolve(root)
			else
				container:Destroy()
				reject(string.format("package %d has no model named %s", id, name))
			end
		end):timeout(Config.LoadTimeout)
	end, Config.LoadRetries)
end

-- Every package's newest version, plus the names that failed (built from
-- the saved copies instead).
local function loadTemplates(): (Templates, { string })
	local templates: Templates = {}
	local failed: { string } = {}
	local loads = {}
	for set, ids in LevelAssets do
		templates[set] = {}
		for name, id in ids do
			table.insert(
				loads,
				loadPackage(name, id)
					:andThen(function(model: Model)
						templates[set][name] = model
					end)
					:catch(function(err)
						warn(string.format("[LevelService] %s.%s: using the saved copy (%s)", set, name, tostring(err)))
						table.insert(failed, set .. "." .. name)
					end)
			)
		end
	end
	Promise.all(loads):await()
	table.sort(failed)
	return templates, failed
end

function LevelService:KnitInit()
	self._gridSettings = GridConfig :: { [string]: any }
	self._busy = false -- rebuilding a museum
	self._templates = nil :: Templates? -- the newest packages, once loaded
	Workspace:SetAttribute("LevelReady", false)
	-- Resolves once the level is built (made here, so every service's KnitStart can wait on it).
	self._ready = Promise.fromEvent(Workspace:GetAttributeChangedSignal("LevelReady"), function()
		return Workspace:GetAttribute("LevelReady") == true
	end)
end

-- A Promise that resolves once the level is built (at once if it already is).
function LevelService:OnReady(): any
	if Workspace:GetAttribute("LevelReady") == true then
		return Promise.resolve()
	end
	return self._ready
end

-- A template other services build from (e.g. the flashlight tool): the newest
-- version loaded for this server, else the copy saved in ReplicatedStorage.Assets.
-- Only after OnReady(). Clone it; never parent the template itself.
function LevelService:Template(set: string, name: string): Model?
	local loaded = self._templates and self._templates[set] and self._templates[set][name]
	if loaded then
		return loaded
	end
	local assets = ReplicatedStorage:FindFirstChild("Assets")
	local folder = assets and assets:FindFirstChild(set)
	local saved = folder and folder:FindFirstChild(name)
	return if saved and saved:IsA("Model") then saved else nil
end

-- Builds the level (yields: package loads and the build itself).
function LevelService:_build()
	local started = os.clock()

	local latest, failed = 0, {} :: { string }
	if Config.UseLatestPackages then
		local templates
		templates, failed = loadTemplates()
		for _, set in templates do
			for _ in set do
				latest += 1
			end
		end
		LevelBuilder.UseTemplates(templates)
		shareWithClients(templates)
		self._templates = templates
	end

	local ok, err
	if Config.Builder == "Generated" then
		-- Studio: Workspace's DemoMuseum, set before Play, asks for the small one the demos run in (DemoService).
		local demo = RunService:IsStudio() and Workspace:GetAttribute("DemoMuseum") == true
		local of = if demo then DemoConfig else Config
		ok, err = self:_buildMuseum(of.Seed, of.Rooms)
	elseif Config.Builder == "Grid" then
		ok, err = pcall(function()
			self.Client.GridReport:Set(GridLevel.Build(self._gridSettings))
			self:_shareGridSettings()
		end)
	else
		ok, err = pcall(LevelBuilder.BuildRuntime)
	end
	LevelBuilder.UseTemplates(nil)
	if not ok then
		warn("[LevelService] level build failed: " .. tostring(err))
	end

	local seconds = os.clock() - started
	self.Client.Report:Set({
		Ready = true,
		Seconds = math.floor(seconds * 100) / 100,
		Latest = latest,
		Fallback = failed,
		Error = if ok then nil else tostring(err),
	})
	Workspace:SetAttribute("LevelReady", true)
	print(
		string.format(
			"[LevelService] level built in %.1fs (%d latest packages, %d saved copies)",
			seconds,
			latest,
			#failed
		)
	)
end

function LevelService:_shareGridSettings()
	local shared = {}
	for key in GRID_TUNABLES do
		shared[key] = self._gridSettings[key]
	end
	self.Client.GridSettings:Set(shared)
end

function LevelService:_buildMuseum(seed: number, rooms: number): (boolean, string)
	local ok, report = MuseumLevel.Build(seed, rooms):await()
	if ok then
		self.Client.GridReport:Set(report)
		Workspace:SetAttribute("LevelSeed", Workspace.Level:GetAttribute("Seed"))
		print("[LevelService] " .. report)
	end
	return ok, tostring(report)
end

-- Studio only: another museum in place of this one (the debug panel). seed 0: any.
function LevelService.Client:RebuildMuseum(_player: Player, seed: unknown, rooms: unknown): string
	if not RunService:IsStudio() then
		return "Rebuild is Studio only"
	elseif Config.Builder ~= "Generated" or Workspace:GetAttribute("LevelReady") ~= true or self.Server._busy then
		return if Config.Builder ~= "Generated" then "LevelConfig.Builder isn't Generated" else "Still building"
	elseif typeof(seed) ~= "number" or seed % 1 ~= 0 or seed < 0 or seed > 1e9 then
		return "The seed is a whole number from 0"
	elseif typeof(rooms) ~= "number" or rooms % 1 ~= 0 or rooms < ROOMS[1] or rooms > ROOMS[2] then
		return string.format("%d to %d rooms", ROOMS[1], ROOMS[2])
	end
	self.Server._busy = true
	local ok, report = self.Server:_buildMuseum(seed, rooms)
	self.Server._busy = false
	if ok then
		Knit.GetService("LivesService"):Refill(true) -- everyone starts in the new elevator
	end
	return report
end

-- Studio only: rebuild the grid level with new settings (the debug panel).
-- Only GRID_TUNABLES numbers inside their ranges are taken; the rest stay.
function LevelService.Client:RebuildGrid(_player: Player, tuning: any): string
	if not RunService:IsStudio() then
		return "Rebuild is Studio only"
	end
	if Config.Builder ~= "Grid" then
		return "LevelConfig.Builder isn't Grid"
	end
	local settings = table.clone(GridConfig) :: { [string]: any }
	if typeof(tuning) == "table" then
		for key, range in GRID_TUNABLES do
			local v = tuning[key]
			if typeof(v) == "number" and v == v and v >= range[1] and v <= range[2] then
				settings[key] = if key == "DoorWidth"
						or key == "OpenEnd"
						or key == "DoorHeight"
					then math.round(v)
					else v
			end
		end
	end
	self.Server._gridSettings = settings
	self.Server:_shareGridSettings()
	local ok, result = pcall(GridLevel.Build, settings)
	local report = if ok then result else "Rebuild failed: " .. tostring(result)
	self.Server.Client.GridReport:Set(report)
	return report
end

function LevelService:KnitStart()
	-- Build in the background; Knit carries on starting meanwhile.
	Promise.defer(function(resolve)
		self:_build()
		resolve()
	end):catch(function(err)
		warn("[LevelService] level build crashed: " .. tostring(err))
		Workspace:SetAttribute("LevelReady", true) -- let the game go on with what there is
	end)
end

return LevelService
