-- A playtest's health in one Server call (execute_luau, Server, timeout 200 s), right after starting it:
-- waits for the level and the players, then says what is there and what the server's log holds.
-- It also waits out the first 20 s after the level is ready, so the next call can be a Client one:
-- a Client call made while the game still loads leaves the camera stuck where the player came in.
local LogService = game:GetService("LogService")
local Players = game:GetService("Players")

local SETTLE = 20 -- seconds after the level is ready
local started = os.clock()
while os.clock() - started < 150 do
	local ready = workspace:GetAttribute("LevelReady") == true
	local here = #Players:GetPlayers() > 0
	for _, player in Players:GetPlayers() do
		here = here and player.Character ~= nil
	end
	if ready and here then
		if not workspace:GetAttribute("ProbeReadyAt") then
			workspace:SetAttribute("ProbeReadyAt", time())
		end
		if time() - workspace:GetAttribute("ProbeReadyAt") >= SETTLE then
			break
		end
	end
	task.wait(0.5) -- a command, not the game's code
end

local level = workspace:FindFirstChild("Level")
local lines = {
	`level ready: {workspace:GetAttribute("LevelReady") == true}, seed {level and level:GetAttribute("Seed")}, {level and level:GetAttribute(
		"Rooms"
	)} rooms, {level and #level:GetDescendants() or 0} instances, after {math.round(time())} s`,
}
for _, player in Players:GetPlayers() do
	table.insert(lines, `{player.Name}: lives {player:GetAttribute("Lives")}, character {player.Character ~= nil}`)
end
-- The ball monster, and how full its attributes are (an instance holds about 1024 bytes of them: BallState.lua).
for _, ball in game:GetService("CollectionService"):GetTagged("TentacleBall") do
	local count = 0
	for _ in ball:GetAttributes() do
		count += 1
	end
	local holders = {}
	for _, child in ball:GetChildren() do
		if child:IsA("Configuration") then
			local held = 0
			for _ in child:GetAttributes() do
				held += 1
			end
			table.insert(holders, `{child.Name} {held}`)
		end
	end
	table.insert(
		lines,
		`ball: {ball:GetAttribute("Behavior")} in {ball:GetAttribute("Room")}, {count} attributes; {table.concat(
			holders,
			", "
		)}`
	)
end
local counts, order = {}, {}
for _, entry in LogService:GetLogHistory() do
	if entry.messageType == Enum.MessageType.MessageError or entry.messageType == Enum.MessageType.MessageWarning then
		local kind = if entry.messageType == Enum.MessageType.MessageError then "error" else "warning"
		-- Assets this account can't load are known: one line for all of them.
		local key = if string.sub(entry.message, 1, 10) == "ContentId:"
			then "warning: an asset that did not load"
			else `{kind}: {string.sub(entry.message, 1, 140)}`
		if not counts[key] then
			counts[key] = 0
			table.insert(order, key)
		end
		counts[key] += 1
	end
end
table.insert(lines, `server log: {#order} different errors and warnings`)
for n = 1, math.min(#order, 12) do
	table.insert(lines, `  {counts[order[n]]}x {order[n]}`)
end
return table.concat(lines, "\n")
