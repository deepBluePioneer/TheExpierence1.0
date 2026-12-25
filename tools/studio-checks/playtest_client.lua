-- The client's side in one call (execute_luau, Client, timeout 60 s), after playtest_server.lua has returned:
-- the camera, what culling skips (CullController's own counts, over a few seconds), and the client's log.
-- Data only: it does not move the camera or the player.
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")

local SECONDS = 4
local camera = workspace.CurrentCamera
local character = Players.LocalPlayer.Character
local head = character and character:FindFirstChild("Head")
local lines = {
	`camera: {camera.CameraType.Name}, {head and math.round((camera.CFrame.Position - head.Position).Magnitude * 10) / 10 or "?"} studs from the head`,
}
workspace:SetAttribute("CullDebug", true)
local frames, started = 0, os.clock()
local seen = {}
while os.clock() - started < SECONDS do
	task.wait() -- a command, not the game's code
	frames += 1
	local counts = workspace:GetAttribute("CullCounts")
	if counts and seen[#seen] ~= counts then
		table.insert(seen, counts)
	end
end
workspace:SetAttribute("CullDebug", nil)
table.insert(
	lines,
	`{math.round(frames / SECONDS)} frames a second; culling on: {workspace:GetAttribute("CullEnabled") ~= false}`
)
for _, counts in seen do
	table.insert(lines, `  stepped/all: {counts}`)
end
local counts, order = {}, {}
for _, entry in LogService:GetLogHistory() do
	if entry.messageType == Enum.MessageType.MessageError or entry.messageType == Enum.MessageType.MessageWarning then
		local key = if string.sub(entry.message, 1, 10) == "ContentId:"
			then "an asset that did not load"
			else string.sub(entry.message, 1, 140)
		if not counts[key] then
			counts[key] = 0
			table.insert(order, key)
		end
		counts[key] += 1
	end
end
table.insert(lines, `client log: {#order} different errors and warnings`)
for n = 1, math.min(#order, 12) do
	table.insert(lines, `  {counts[order[n]]}x {order[n]}`)
end
return table.concat(lines, "\n")
