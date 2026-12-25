--!strict
--[[
	SoundStageService (server, SoundMix place only): builds the walk-through
	when the place starts: one stand per SoundConfig key, in a row per area, and
	the pad that sound scenes play around. Nothing is placed by hand, so a new
	key gets its stand by itself.

	A stand (Model tagged SoundStand, attribute Key) has a Plinth, the Speaker
	part its sound plays from, a Sign whose "Status" label the client fills in,
	and a PromptLocation. SoundMixController does everything you press and hear.

	Client: GoTo(key?) puts the caller in front of that key's stand, or on the
	scene pad with no key.
]]

local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)

local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)
local Stage = require(ReplicatedStorage.Source.Shared.SoundMixConfig).Stage

local GO_COOLDOWN = 0.5 -- seconds between one player's GoTo calls
local Tags = require(ReplicatedStorage.Source.Tags)

-- Rows, nearest the spawn first: { title, key prefixes }. A prefix that isn't
-- listed gets a row of its own at the back.
local AREAS: { { any } } = {
	{ "Ambience", { "Ambience" } },
	{ "Music", { "Music" } },
	{ "Lights and doors", { "Light", "Lights", "Door", "Key" } },
	{ "Elevator", { "Elevator" } },
	{ "Hiding", { "Hide" } },
	{ "Carrying and restoring", { "Carry", "Restore" } },
	{ "Ball monster", { "Ball" } },
	{ "Cage and lab", { "Cage", "Lab" } },
	{ "Spiders", { "Spider" } },
	{ "Cameras and bots", { "Camera", "Bot" } },
	{ "Storm", { "Storm" } },
	{ "Screen", { "Ui" } },
}

local BUS_COLORS: { [string]: Color3 } = {
	Ambience = Color3.fromRGB(88, 140, 190),
	Sfx = Color3.fromRGB(200, 140, 70),
	Music = Color3.fromRGB(150, 110, 190),
	Ui = Color3.fromRGB(110, 170, 120),
	Weather = Color3.fromRGB(90, 160, 170),
}

local SoundStageService = Knit.CreateService({ Name = "SoundStageService", Client = {} })

local function part(parent: Instance, name: string, size: Vector3, position: Vector3, color: Color3): Part
	local p = Instance.new("Part")
	p.Name = name
	p.Anchored = true
	p.Size = size
	p.Position = position
	p.Color = color
	p.Material = Enum.Material.SmoothPlastic
	p.TopSurface = Enum.SurfaceType.Smooth
	p.BottomSurface = Enum.SurfaceType.Smooth
	p.Parent = parent
	return p
end

local function label(gui: SurfaceGui, name: string, text: string, y: number, height: number, color: Color3, bold: boolean): TextLabel
	local l = Instance.new("TextLabel")
	l.Name = name
	l.BackgroundTransparency = 1
	l.Position = UDim2.fromScale(0.04, y)
	l.Size = UDim2.fromScale(0.92, height)
	l.Font = if bold then Enum.Font.GothamBold else Enum.Font.Gotham
	l.Text = text
	l.TextColor3 = color
	l.TextScaled = true
	l.Parent = gui
	return l
end

-- A board facing the spawn (+Z).
local function board(parent: Instance, name: string, size: Vector2, position: Vector3): SurfaceGui
	local p = part(parent, name, Vector3.new(size.X, size.Y, 0.3), position, Color3.fromRGB(28, 30, 34))
	local gui = Instance.new("SurfaceGui")
	gui.Face = Enum.NormalId.Back
	gui.SizingMode = Enum.SurfaceGuiSizingMode.PixelsPerStud
	gui.PixelsPerStud = 40
	gui.Parent = p
	return gui
end

local function promptLocation(parent: Instance, at: Vector3, action: string, object: string)
	local p = part(parent, "PromptLocation", Vector3.one * 0.5, at, Color3.new(1, 1, 1))
	p.Transparency = 1
	p.CanCollide = false
	p.CanTouch = false
	p.CanQuery = false
	p:SetAttribute("ActionText", action)
	p:SetAttribute("ObjectText", object)
end

local function buildStand(parent: Instance, key: string, at: Vector3)
	local entry = SoundConfig.Sounds[key]
	local model = Instance.new("Model")
	model.Name = key
	model:SetAttribute("Key", key)
	model.ModelStreamingMode = Enum.ModelStreamingMode.Atomic -- the client needs its parts as soon as the tag arrives
	local plinth = part(model, "Plinth", Vector3.new(3, 3, 3), at + Vector3.new(0, 1.5, 0), Color3.fromRGB(64, 66, 72))
	local speaker = part(model, "Speaker", Vector3.one * 1.6, at + Vector3.new(0, 3.8, 0), BUS_COLORS[entry.Bus] or Color3.new(1, 1, 1))
	speaker.Shape = Enum.PartType.Ball
	speaker.Material = Enum.Material.Neon
	local gui = board(model, "Sign", Vector2.new(9, 3), at + Vector3.new(0, 7.2, -1.2))
	label(gui, "Title", key, 0.06, 0.42, Color3.new(1, 1, 1), true)
	label(gui, "Info", entry.Bus .. " · " .. (if entry.Loop then "loop" else "one-shot"), 0.5, 0.2, Color3.fromRGB(180, 185, 195), false)
	label(gui, "Status", "", 0.73, 0.2, Color3.fromRGB(240, 190, 90), false)
	promptLocation(model, at + Vector3.new(0, 3.8, 1.6), "Play", key)
	model.PrimaryPart = plinth
	model.Parent = parent
	model:AddTag(Tags.SoundStand)
end

function SoundStageService:_build()
	local stage = self._trove:Add(Instance.new("Folder"))
	stage.Name = "SoundStage"

	local areaOf: { [string]: number } = {}
	local titles: { string } = {}
	local rows: { { string } } = {}
	for i, area in AREAS do
		titles[i], rows[i] = area[1], {}
		for _, prefix in area[2] do
			areaOf[prefix] = i
		end
	end
	local keys = {}
	for key in SoundConfig.Sounds do
		table.insert(keys, key)
	end
	table.sort(keys)
	for _, key in keys do
		local prefix = string.match(key, "^[^%.]+") or key
		local index = areaOf[prefix]
		if index == nil then
			index = #rows + 1
			titles[index], rows[index], areaOf[prefix] = prefix, {}, index
		end
		table.insert(rows[index], key)
	end

	local row = 0
	for i, list in rows do
		if #list == 0 then
			continue
		end
		local z = Stage.FirstRow - row * Stage.RowStep
		row += 1
		local left = -(#list - 1) * Stage.StandStep / 2
		local folder = Instance.new("Folder")
		folder.Name = titles[i]
		folder.Parent = stage
		for j, key in list do
			local at = Vector3.new(left + (j - 1) * Stage.StandStep, 0, z)
			buildStand(folder, key, at)
			self._at[key] = at
		end
		label(board(folder, "AreaSign", Vector2.new(14, 4), Vector3.new(left - 16, 8, z - 1.2)), "Title", titles[i], 0.2, 0.6, Color3.fromRGB(255, 220, 130), true)
	end

	local pad = part(stage, "ScenePad", Vector3.new(10, 0.4, 10), Stage.PadAt + Vector3.new(0, 0.2, 0), Color3.fromRGB(190, 160, 80))
	pad:AddTag(Tags.SoundScenePad)
	label(board(stage, "PadSign", Vector2.new(16, 3), Stage.PadAt + Vector3.new(0, 9, -24)), "Title", "Scenes play around this pad", 0.25, 0.5, Color3.new(1, 1, 1), true)

	stage.Parent = Workspace
	print(string.format("[SoundStageService] %d stands in %d rows", #keys, row))
end

function SoundStageService:KnitInit()
	self._trove = Trove.new()
	self._at = {} :: { [string]: Vector3 } -- key -> where its stand is
	self._went = setmetatable({}, { __mode = "k" }) :: any -- player -> when they last went (weak: gone with the player)
	self:_build()
end

function SoundStageService.Client:GoTo(player: Player, key: any): boolean
	-- No faster than twice a second each: every call asks for streaming and moves them.
	local now = os.clock()
	if now - (self.Server._went[player] or 0) < GO_COOLDOWN then
		return false
	end
	self.Server._went[player] = now
	return self.Server:GoTo(player, key)
end

function SoundStageService:GoTo(player: Player, key: any): boolean
	local at = Stage.PadAt
	if key ~= nil then
		local place = if typeof(key) == "string" then self._at[key] else nil
		if place == nil then
			return false
		end
		at = place + Vector3.new(0, 0, Stage.ViewDistance)
	end
	self._trove:AddPromise(Promise.new(function(resolve)
		player:RequestStreamAroundAsync(at)
		resolve()
	end)
		:catch(function() end) -- go anyway: it streams in on arrival
		:andThen(function()
			local character = player.Character
			if character then
				character:PivotTo(CFrame.lookAlong(at + Vector3.new(0, 4, 0), Vector3.new(0, 0, -1)))
			end
		end))
	return true
end

return SoundStageService
