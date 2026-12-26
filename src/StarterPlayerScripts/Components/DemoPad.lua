--!strict
--[[
	DemoPad (client, Studio only): an emulated keyboard and mouse for your own
	character (DemoController uses it for the demos and for tests). Keys go in
	where real ones do: walking and every key of the game's own InputActions
	through their Scriptable bindings, ProximityPrompts that are on screen by
	their own key. So the game can't tell the difference, and one script can
	walk, look and click at the same time.

	A script is a line of text; one thing after another, with ";":
	  "W 2"            hold a key so many seconds (a tap if it says none)
	  "W+D 1.5"        keys together
	  "look 90 -10 1"  turn right 90 degrees and down 10, in 1 second
	  "click 2"        hold the left mouse button; "rclick" the right one
	  "tool Map"       take one of your tools in hand
	  "wait 1"
	and "&" for at the same time: "W 3 & look 180 0 1.5; E; click 2"

	  DemoPad.new()
	  pad:Play(script) -> number?, string?   how long it takes, or what it can't read
	  pad:Playing() -> boolean
	  pad:Turned() -> boolean      whether its script has the view (a look)
	  pad:Look(right, up)          turn by so many radians this frame, whatever its script does
	  pad:Walk(way?)               walk this way in the world, until told otherwise (nil: stop)
	  pad:Step(dt)                 every frame, after the real keys
	  pad:Turn(camera)             every frame, just before the camera moves
	  pad:Release()                lets everything go

	What it can't press: buttons of screen UI, and code that listens to
	UserInputService itself. For those there are Studio's own real keys and
	mouse (tools/studio-checks/demo.md).
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")

local Trove = require(game:GetService("ReplicatedStorage").Packages.Trove)

local TAP = 0.12 -- seconds a tap holds a key
local PITCH = math.rad(80) -- the furthest up and down you can look
local FLAT = Vector3.new(1, 0, 1)
local WALK = { W = Vector2.new(0, 1), S = Vector2.new(0, -1), A = Vector2.new(-1, 0), D = Vector2.new(1, 0) }
local MOUSE = { click = Enum.KeyCode.MouseLeftButton, rclick = Enum.KeyCode.MouseRightButton }

type Act = { Kind: string, Keys: { Enum.KeyCode }, Walk: Vector2, Turn: Vector2, Tool: string, Seconds: number }

local DemoPad = {}
DemoPad.__index = DemoPad

function DemoPad.new()
	local self = setmetatable({}, DemoPad) :: any
	self._trove = Trove.new()
	self._groups = {} :: { { Act } } -- what is still to come; the acts of a group run together
	self._at = 0 -- seconds into the first group
	self._begun = false
	self._down = {} :: { [Enum.KeyCode]: boolean }
	self._prompts = {} :: { [ProximityPrompt]: boolean }
	self._way = nil :: Vector3?
	self._moving = false
	self._look = Vector2.zero -- radians still to turn this frame
	self._turned = false
	self._trove:Connect(ProximityPromptService.PromptShown, function(prompt: ProximityPrompt)
		self._prompts[prompt] = true
	end)
	self._trove:Connect(ProximityPromptService.PromptHidden, function(prompt: ProximityPrompt)
		self._prompts[prompt] = nil
	end)
	return self
end

---------------------------------------------------------------------------
-- Reading a script
---------------------------------------------------------------------------
local function keyNamed(name: string): Enum.KeyCode?
	local wanted = string.lower(name)
	for _, key in Enum.KeyCode:GetEnumItems() do
		if string.lower(key.Name) == wanted then
			return key
		end
	end
	return nil
end

local function read(text: string): (Act?, string?)
	local words = {}
	for word in string.gmatch(text, "%S+") do
		table.insert(words, word)
	end
	local first = string.lower(words[1] or "")
	local act: Act = { Kind = "Keys", Keys = {}, Walk = Vector2.zero, Turn = Vector2.zero, Tool = "", Seconds = 0 }
	if first == "look" then
		local right, up = tonumber(words[2]), tonumber(words[3] or "0")
		if not (right and up) then
			return nil, text
		end
		act.Kind, act.Turn, act.Seconds = "Look", Vector2.new(math.rad(right), math.rad(up)), tonumber(words[4]) or 0.5
	elseif first == "wait" then
		act.Kind, act.Seconds = "Wait", tonumber(words[2]) or 0
	elseif first == "tool" and words[2] then
		act.Kind, act.Tool, act.Seconds = "Tool", table.concat(words, " ", 2), 0.4
	else
		for _, name in string.split(words[1] or "", "+") do
			local key = MOUSE[string.lower(name)] or keyNamed(name)
			if WALK[string.upper(name)] then
				act.Walk += WALK[string.upper(name)]
			elseif key then
				table.insert(act.Keys, key)
			else
				return nil, text
			end
		end
		act.Seconds = tonumber(words[2]) or TAP
	end
	return act, nil
end

function DemoPad:Play(script: string): (number?, string?)
	local groups, total = {}, 0
	for _, part in string.split(script, ";") do
		local group, longest = {}, 0
		for _, text in string.split(part, "&") do
			if string.match(text, "%S") then
				local act, bad = read(text)
				if not act then
					return nil, bad
				end
				table.insert(group, act)
				longest = math.max(longest, act.Seconds)
			end
		end
		if #group > 0 then
			table.insert(groups, group)
			total += longest
		end
	end
	self:Release()
	self._groups = groups
	return total, nil
end

function DemoPad:Playing(): boolean
	return #self._groups > 0
end

function DemoPad:Turned(): boolean
	return self._turned
end

---------------------------------------------------------------------------
-- Pressing
---------------------------------------------------------------------------
-- The Scriptable bindings of the actions this fits, in the contexts that are on.
local function each(fits: (InputAction) -> boolean, fn: (InputBinding) -> ())
	for _, action in Players.LocalPlayer:GetDescendants() do
		if action:IsA("InputAction") and action.Enabled and fits(action) then
			local context = action:FindFirstAncestorWhichIsA("InputContext")
			for _, binding in if context and context.Enabled then action:GetChildren() else {} do
				if binding:IsA("InputBinding") and string.find(binding.Name, "Scriptable") then
					fn(binding)
					break
				end
			end
		end
	end
end

function DemoPad:_press(key: Enum.KeyCode, down: boolean)
	if (self._down[key] == true) == down then
		return
	end
	self._down[key] = if down then true else nil
	each(function(action)
		if action.Type ~= Enum.InputActionType.Bool then
			return false
		end
		for _, binding in action:GetChildren() do
			if binding:IsA("InputBinding") and binding.KeyCode == key then
				return true
			end
		end
		return false
	end, function(binding)
		binding:Fire(down)
	end)
	for prompt in self._prompts do
		if prompt.KeyboardKeyCode == key then
			if down then
				prompt:InputHoldBegin()
			else
				prompt:InputHoldEnd()
			end
		end
	end
end

-- right, ahead: -1..1, as WASD.
function DemoPad:_move(way: Vector2)
	if way == Vector2.zero and not self._moving then
		return
	end
	self._moving = way ~= Vector2.zero
	each(function(action)
		return action.Name == "MoveAction"
	end, function(binding)
		binding:Fire(way)
	end)
end

function DemoPad:Walk(way: Vector3?)
	self._way = way
end

---------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------
function DemoPad:_begin(act: Act)
	for _, key in act.Keys do
		self:_press(key, true)
	end
	if act.Kind == "Tool" then
		local player = Players.LocalPlayer
		local backpack, character = player:FindFirstChildOfClass("Backpack"), player.Character
		local tool = backpack and backpack:FindFirstChild(act.Tool)
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid and tool and tool:IsA("Tool") then
			humanoid:EquipTool(tool)
		end
	end
end

function DemoPad:Step(dt: number)
	local way = Vector2.zero
	local group = self._groups[1]
	if group then
		if not self._begun then
			self._begun = true
			for _, act in group do
				self:_begin(act)
			end
		end
		local before = self._at
		self._at += dt
		local over = true
		for _, act in group do
			local share = if act.Seconds > 0 then math.min(self._at / act.Seconds, 1) - math.min(before / act.Seconds, 1) else 1
			if act.Kind == "Look" then
				self._look += act.Turn * share
				self._turned = true
			end
			if before < act.Seconds then
				way += act.Walk
			end
			if self._at >= act.Seconds then
				for _, key in act.Keys do
					self:_press(key, false)
				end
			else
				over = false
			end
		end
		if over then
			table.remove(self._groups, 1)
			self._at, self._begun = 0, false
		end
	end
	local camera = workspace.CurrentCamera
	if way == Vector2.zero and self._way and camera then
		-- A way in the world, as the keys that go there from how you look now.
		local ahead = camera.CFrame.LookVector * FLAT
		ahead = if ahead.Magnitude > 0.01 then ahead.Unit else Vector3.zAxis
		way = Vector2.new(self._way:Dot(ahead:Cross(Vector3.yAxis)), self._way:Dot(ahead))
	end
	self:_move(if way.Magnitude > 1 then way.Unit else way)
end

function DemoPad:Look(right: number, up: number)
	self._look += Vector2.new(right, up)
	self._turned = true
end

function DemoPad:Turn(camera: Camera)
	if self._look == Vector2.zero then
		return
	end
	local pitch, yaw = camera.CFrame:ToEulerAnglesYXZ()
	camera.CFrame = CFrame.new(camera.CFrame.Position)
		* CFrame.fromEulerAnglesYXZ(math.clamp(pitch + self._look.Y, -PITCH, PITCH), yaw - self._look.X, 0)
	self._look = Vector2.zero
end

function DemoPad:Release()
	self._groups, self._at, self._begun = {}, 0, false
	self._way, self._look, self._turned = nil, Vector2.zero, false
	for key in table.clone(self._down) do
		self:_press(key, false)
	end
	self:_move(Vector2.zero)
end

function DemoPad:Destroy()
	self:Release()
	self._trove:Destroy()
end

return DemoPad
