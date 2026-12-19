--[[
	LevelRebuild (local Studio plugin): a "Rebuild level" toolbar button that
	builds a Chapter place's Workspace.Level from the current, Rojo-synced
	LevelBuilder (ServerStorage.Source.Level.LevelBuilder), the same code every
	server runs on start.

	Your hand edits come with it: before building, it saves what you moved,
	rotated or changed on the built level (LevelEdits.Capture) into
	ServerStorage.LevelEdits, and the build applies them on top. The game
	applies the same saved edits on every server start (save and publish the
	place for players to get them). Deleted or added objects are not kept.

	"Clear level edits" forgets every saved edit and rebuilds from code alone.

	Packages: like a game server, it builds from the newest published version
	of every package in Level/LevelAssets (InsertService:LoadAsset), not the
	saved copies in ReplicatedStorage.Assets; a package that fails to load
	falls back to its saved copy (named in Output). The saved copies stay as
	they are (linked packages update through AutoUpdate).

	Only on demand: nothing rebuilds by itself. Ctrl+Z undoes a rebuild (and
	the saved edits) in one step.

	Install: copy this file to ~/Documents/Roblox/Plugins/LevelRebuild.lua
	(Plugins > Plugins Folder in Studio), then restart Studio once.
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
local InsertService = game:GetService("InsertService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local toolbar = plugin:CreateToolbar("String Bean")
local button = toolbar:CreateButton(
	"RebuildLevel",
	"Rebuild Workspace.Level from the current LevelBuilder code (undo with Ctrl+Z)",
	"rbxasset://textures/StudioToolbox/AssetPreview/rotate.png",
	"Rebuild level"
)
button.ClickableWhenViewportHidden = true
local clearButton = toolbar:CreateButton(
	"ClearLevelEdits",
	"Forget every saved hand edit (ServerStorage.LevelEdits) and rebuild from code alone (undo with Ctrl+Z)",
	"rbxasset://textures/StudioToolbox/AssetPreview/rotate.png",
	"Clear level edits"
)
clearButton.ClickableWhenViewportHidden = true

local busy = false

local function findBuilder(): ModuleScript?
	local source = ServerStorage:FindFirstChild("Source")
	local level = source and source:FindFirstChild("Level")
	local builder = level and level:FindFirstChild("LevelBuilder")
	return if builder and builder:IsA("ModuleScript") then builder else nil
end

local function findEdits(): ModuleScript?
	local builder = findBuilder()
	local edits = builder and builder.Parent and builder.Parent:FindFirstChild("LevelEdits")
	return if edits and edits:IsA("ModuleScript") then edits else nil
end

local LOAD_TIMEOUT = 60 -- seconds for all packages together

-- The newest version of every package (all loading at once), as LevelService
-- does on a server: { [set] = { [name] = Model } }, how many, and the failures.
local function loadLatest(assetsModule: ModuleScript): ({ [string]: { [string]: Model } }, number, { string })
	local LevelAssets = require(assetsModule:Clone()) :: any
	local templates: { [string]: { [string]: Model } } = {}
	local failed: { string } = {}
	local loaded, pending = 0, 0
	local done = Instance.new("BindableEvent")
	local finished = false
	local function finish()
		if not finished then
			finished = true
			done:Fire()
		end
	end
	for set, ids in LevelAssets do
		templates[set] = {}
		for name, id in ids do
			pending += 1
			task.spawn(function()
				local ok, container = pcall(InsertService.LoadAsset, InsertService, id)
				local root = if ok then container:FindFirstChild(name) else nil
				if root and root:IsA("Model") then
					root.Parent = nil
					templates[set][name] = root
					loaded += 1
				else
					table.insert(failed, string.format("%s.%s (%s)", set, name, if ok then "no model by that name" else tostring(container)))
				end
				if ok then
					container:Destroy()
				end
				pending -= 1
				if pending == 0 then
					finish()
				end
			end)
		end
	end
	if pending > 0 then
		task.delay(LOAD_TIMEOUT, finish)
		done.Event:Wait()
	end
	done:Destroy()
	table.sort(failed)
	return templates, loaded, failed
end

local function rebuild(clear: boolean)
	if busy then
		return
	end
	if not RunService:IsEdit() then
		warn("[Rebuild level] stop the playtest first, then press Rebuild level")
		return
	end
	local builder = findBuilder()
	if not builder then
		warn("[Rebuild level] no ServerStorage.Source.Level.LevelBuilder here (is this a Chapter place, and is Rojo connected?)")
		return
	end
	-- Load first: a script error stops here, before the level is touched.
	local loaded, B = pcall(require, builder:Clone())
	local editsModule = findEdits()
	local editsLoaded, LevelEdits = false, nil :: any
	if editsModule then
		editsLoaded, LevelEdits = pcall(require, editsModule:Clone())
	end
	if not loaded or not editsLoaded then
		warn("[Rebuild level] LevelBuilder/LevelEdits failed to load, level left as it was: " .. tostring(if loaded then LevelEdits else B))
		return
	end

	busy = true
	button:SetActive(true)
	local started = os.clock()

	-- Newest packages first (this only downloads; the level isn't touched yet).
	local assetsModule = builder.Parent and builder.Parent:FindFirstChild("LevelAssets")
	local latest, failed = 0, {} :: { string }
	if assetsModule and assetsModule:IsA("ModuleScript") then
		print("[Rebuild level] loading the newest packages...")
		local templates
		templates, latest, failed = loadLatest(assetsModule)
		B.UseTemplates(templates)
	else
		warn("[Rebuild level] no LevelAssets module: building from the saved copies in ReplicatedStorage.Assets")
	end

	local recording = ChangeHistoryService:TryBeginRecording("Rebuild level")
	local captured, kept = 0, 0
	local ok, result = pcall(function()
		local current = workspace:FindFirstChild("Level")
		if clear then
			LevelEdits.Save({})
		elseif current then
			-- Everything you changed on the built level since the last build
			-- (objects carry the stamps a Studio build puts on them).
			local edits, count, stamped = LevelEdits.Capture(current)
			if stamped > 0 then
				captured = count
				kept = LevelEdits.Save(edits)
			else
				-- Built before stamping: can't tell edits apart, keep what is saved.
				warn("[Rebuild level] this level has no build stamps, so edits made to it can't be kept; saved edits are left as they were")
			end
		end
		local report = B.Build("All")
		local backup = ServerStorage:FindFirstChild("Level_Backup")
		if backup then
			backup:Destroy() -- inside the recording: Ctrl+Z brings the old level back
		end
		return report
	end)
	if recording then
		ChangeHistoryService:FinishRecording(
			recording,
			if ok then Enum.FinishRecordingOperation.Commit else Enum.FinishRecordingOperation.Cancel
		)
	end
	B.UseTemplates(nil)
	busy = false
	button:SetActive(false)
	if #failed > 0 then
		warn(string.format("[Rebuild level] %d packages used their saved copy:\n  %s", #failed, table.concat(failed, "\n  ")))
	end

	if not ok then
		warn("[Rebuild level] build failed and was undone: " .. tostring(result))
		return
	end
	local level = workspace:FindFirstChild("Level")
	local check = select(2, pcall(B.Build, "Check"))
	local applied = string.match(tostring(result), "Edits: [^\n]*") or "Edits: ?"
	print(string.format(
		"[Rebuild level] done in %.1fs, %d instances, %d latest packages, %d saved copies. %s\n%s\n%s",
		os.clock() - started,
		if level then #level:GetDescendants() else 0,
		latest,
		#failed,
		if clear then "Saved edits cleared." else string.format("Kept %d hand edits (%d objects changed).", kept, captured),
		applied,
		tostring(check)
	))
end

button.Click:Connect(function()
	rebuild(false)
end)
clearButton.Click:Connect(function()
	rebuild(true)
end)
