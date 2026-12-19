--[[
	LevelRebuild (local Studio plugin): a "Rebuild level" toolbar button that
	builds a Chapter place's Workspace.Level from the current, Rojo-synced
	LevelBuilder (ServerStorage.Source.Level.LevelBuilder), the same code every
	server runs on start.

	Only on demand: nothing rebuilds by itself, so hand edits to the level are
	safe until you press it. A rebuild replaces the whole level; Ctrl+Z undoes
	it (the old level comes back from the backup the build keeps, which this
	removes inside the same undo step).

	Install: copy this file to ~/Documents/Roblox/Plugins/LevelRebuild.lua
	(Plugins > Plugins Folder in Studio), then restart Studio once.
]]

local ChangeHistoryService = game:GetService("ChangeHistoryService")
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

local busy = false

local function findBuilder(): ModuleScript?
	local source = ServerStorage:FindFirstChild("Source")
	local level = source and source:FindFirstChild("Level")
	local builder = level and level:FindFirstChild("LevelBuilder")
	return if builder and builder:IsA("ModuleScript") then builder else nil
end

local function rebuild()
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
	if not loaded then
		warn("[Rebuild level] LevelBuilder failed to load, level left as it was: " .. tostring(B))
		return
	end

	busy = true
	button:SetActive(true)
	local started = os.clock()
	local recording = ChangeHistoryService:TryBeginRecording("Rebuild level")
	local ok, result = pcall(function()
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
	busy = false
	button:SetActive(false)

	if not ok then
		warn("[Rebuild level] build failed and was undone: " .. tostring(result))
		return
	end
	local level = workspace:FindFirstChild("Level")
	local check = select(2, pcall(B.Build, "Check"))
	print(string.format(
		"[Rebuild level] done in %.1fs, %d instances\n%s",
		os.clock() - started,
		if level then #level:GetDescendants() else 0,
		tostring(check)
	))
end

button.Click:Connect(rebuild)
