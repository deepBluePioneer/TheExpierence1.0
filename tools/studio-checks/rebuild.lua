-- Rebuilds the museum shown in Edit mode from the code as it is now, with the seed and rooms it had
-- (after any change to the level's code). One call: the command bar, or execute_luau with a timeout of 400 s.
-- Says how the Lobby's roof came out, as a quick look that the build is whole.
-- Edit keeps every module as it was first required, the shared ones too (EggModel, the Machines), and the museum's
-- code asks for ReplicatedStorage.Source by name: so a fresh copy stands in under that name while it builds.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local Museum = game:GetService("ServerStorage").Source.Museum

local level = workspace:FindFirstChild("Level")
local seed = level and level:GetAttribute("Seed") or 7
local rooms = level and level:GetAttribute("Rooms") or 30
local copy = Museum:Clone() -- Edit keeps a module as it was first required
copy.Name = "MuseumFresh"
copy.Parent = Museum.Parent
local kept = ReplicatedStorage.Source
local fresh = kept:Clone()
kept.Name = "SourceKept"
fresh.Name = "Source"
fresh.Parent = ReplicatedStorage
local recording = ChangeHistoryService:TryBeginRecording("Rebuild museum preview")
local done, failed = false, nil
local started = os.clock()
local ok, problem = pcall(function()
	require(copy.Level).Build(seed, rooms, true):andThen(function()
		done = true
	end, function(e)
		failed, done = tostring(e), true
	end)
end)
while ok and not done and os.clock() - started < 300 do
	task.wait(0.5) -- a command, not the game's code: it has to stay in this call until the build ends
end
fresh:Destroy()
kept.Name = "Source"
copy:Destroy()
if recording then
	ChangeHistoryService:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
end
if not ok or failed or not done then
	error(`the build failed: {problem or failed or "it did not end in 300 s"}`)
end
local built = workspace:FindFirstChild("Level")
return `seed {seed}, {rooms} rooms: {built and #built:GetDescendants() or 0} instances in {math.round(
	os.clock() - started
)} s`
