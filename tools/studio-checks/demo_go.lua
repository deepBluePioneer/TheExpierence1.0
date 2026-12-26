-- A demo's second half (execute_luau, Server, timeout 60 s), once the recorder runs: lets it go, returns when it is over.
workspace:SetAttribute("DemoHold", nil)
local from = os.clock()
repeat
	task.wait(0.05) -- a command, not the game's code
	local state = workspace:GetAttribute("DemoState")
until (state ~= "Playing" and state ~= "Ready") or os.clock() - from > 29
return `{workspace:GetAttribute("DemoState")} after {math.round((os.clock() - from) * 10) / 10} s`
