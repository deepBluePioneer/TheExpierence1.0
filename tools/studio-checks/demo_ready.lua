-- A demo's first half (execute_luau, Server, timeout 120 s): waits for the museum, then puts the player there and
-- holds the demo, ready. Set NAME: a demo of Shared/DemoConfig, or "Room, Tag, seconds". The routine is in demo.md.
local NAME = "Eggs"
local Players = game:GetService("Players")
local began = os.clock()
local function wait(seconds: number, done: () -> boolean)
	local from = os.clock()
	while os.clock() - from < seconds and not done() do
		task.wait(0.05) -- a command, not the game's code
	end
end
wait(100, function()
	local player = Players:GetPlayers()[1]
	return workspace:GetAttribute("LevelReady") == true and player ~= nil and player.Character ~= nil
end)
workspace:SetAttribute("DemoState", nil)
workspace:SetAttribute("DemoHold", true)
workspace:SetAttribute("Demo", NAME)
wait(30, function()
	local state = workspace:GetAttribute("DemoState")
	return state ~= nil and state ~= "Placing"
end)
return `{NAME}: {workspace:GetAttribute("DemoState")} after {math.round((os.clock() - began) * 10) / 10} s`
