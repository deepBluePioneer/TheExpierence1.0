--!strict
--[[
	SpectateController (client): once you are out of lives (LivesService,
	LivesState "Out") you watch the players who are still in, one after another,
	and then the monster, from behind them.

	It goes on to the next by itself every SwitchAfter seconds until you choose
	one: Q / E or the arrow keys, L1 / R1, or the arrows on screen (the cursor is
	free meanwhile). Whoever you watch running out too moves it on.

	It tells the server whom you watch (LivesService Watch), so that the museum
	streams in round them; until it has, the camera waits where it was.
	The camera's settings are in LivesConfig, sliders under "Lives" (F4).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)

local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)
local Tags = require(ReplicatedStorage.Source.Tags)

local STEP_NAME = "Spectate"
local MONSTER = 0 -- in place of a UserId
local BODY = 0.6 -- studs: how big the camera is, for walls
local JUMP = 40 -- studs: further than this it cuts instead of following
local MOVING = 2 -- studs/s: the monster faces the way it goes from this speed

local SpectateController = Knit.CreateController({ Name = "SpectateController" })

function SpectateController:KnitInit()
	self._trove = Trove.new()
	self._watch = nil :: any -- a Trove while you are out
	self._whom = nil :: number?
	self._since = 0
	self._chosen = false -- you picked someone yourself
	self._eye = nil :: Vector3? -- the camera, and what it looks at
	self._at = nil :: Vector3?
	self._ahead = Vector3.zAxis -- where they face
	self._last = nil :: Vector3? -- where the monster was
end

---------------------------------------------------------------------------
-- Whom
---------------------------------------------------------------------------
local function playing(player: Player): boolean
	local state = player:GetAttribute("LivesState")
	return state == "In" or state == "Waiting"
end

local function choices(): { number }
	local list = {}
	for _, player in Players:GetPlayers() do
		if player ~= Players.LocalPlayer and playing(player) then
			table.insert(list, player.UserId)
		end
	end
	table.sort(list)
	if Workspace:GetAttribute("FlowMonsterAwake") == true then
		table.insert(list, MONSTER)
	end
	return list
end

function SpectateController:_go(whom: number?)
	self._since = os.clock()
	if whom == self._whom then
		return
	end
	self._whom, self._last = whom, nil
	if whom then
		self._service.Watch:Fire(whom)
	end
end

-- The next one along (1), or the one before (-1).
function SpectateController:_turn(by: number)
	local list = choices()
	local at = table.find(list, self._whom or -1)
	if #list == 0 then
		self:_go(nil)
	elseif at then
		self:_go(list[(at - 1 + by) % #list + 1])
	else
		self:_go(list[1])
	end
end

-- The part to follow, if it has streamed in.
local function bodyOf(whom: number): BasePart?
	if whom == MONSTER then
		for _, part in CollectionService:GetTagged(Tags.TentacleBall) do
			if part:IsA("BasePart") and part:IsDescendantOf(Workspace) then
				return part
			end
		end
		return nil
	end
	local player = Players:GetPlayerByUserId(whom)
	local root = player and player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

---------------------------------------------------------------------------
-- Every frame
---------------------------------------------------------------------------
function SpectateController:_camera(dt: number, body: BasePart, monster: boolean)
	local camera = Workspace.CurrentCamera
	local t = self._lives:Tuning()
	local position = body.Position
	local ahead = Vector3.new(body.CFrame.LookVector.X, 0, body.CFrame.LookVector.Z)
	if monster then -- it rolls, so its own front says nothing
		local gone = if self._last then position - self._last else Vector3.zero
		ahead = Vector3.new(gone.X, 0, gone.Z)
		if ahead.Magnitude < MOVING * dt then
			ahead = Vector3.zero
		end
		self._last = position
	end
	if ahead.Magnitude > 0 then
		local turned = self._ahead:Lerp(ahead.Unit, 1 - math.exp(-t.Turn * dt))
		self._ahead = if turned.Magnitude > 0.05 then turned.Unit else ahead.Unit
	end

	local cut = self._at == nil or (position - self._at :: Vector3).Magnitude > JUMP
	local follow = if cut then 1 else 1 - math.exp(-t.Follow * dt)
	if cut and ahead.Magnitude > 0 then
		self._ahead = ahead.Unit
	end
	local at = if cut then position else (self._at :: Vector3):Lerp(position, follow)
	self._at = at
	local behind, above = t.Behind, t.Above
	local side = t.Side
	if monster then
		behind, above, side = t.BallBehind, t.BallAbove, 0
	end
	local right = self._ahead:Cross(Vector3.yAxis)
	local reach = right * side + Vector3.yAxis * above - self._ahead * behind
	-- Not through walls.
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.RespectCanCollide = true
	local ignore: { Instance } = { body }
	for _, player in Players:GetPlayers() do
		if player.Character then
			table.insert(ignore, player.Character)
		end
	end
	params.FilterDescendantsInstances = ignore
	local hit = Workspace:Spherecast(at, BODY, reach, params)
	if hit then
		reach = reach.Unit * hit.Distance
	end
	local looks = at + Vector3.yAxis * 1.5 + self._ahead * 4
	camera.CFrame = CFrame.lookAt(at + reach, looks)
	camera.Focus = CFrame.new(at)
	camera.FieldOfView = t.Fov
end

function SpectateController:_step(dt: number)
	local list = choices()
	local t = self._lives:Tuning()
	if self._whom == nil or not table.find(list, self._whom) then
		self._chosen = false
		self:_go(list[1])
	elseif not self._chosen and t.SwitchAfter > 0 and os.clock() - self._since > t.SwitchAfter then
		self:_turn(1)
	end
	Workspace.CurrentCamera.CameraType = Enum.CameraType.Scriptable
	local whom = self._whom
	local body = if whom then bodyOf(whom) else nil
	if body then
		self:_camera(dt, body, whom == MONSTER)
	end
	self:_label(whom, body ~= nil)
end

function SpectateController:_label(whom: number?, here: boolean)
	local name, detail = "Nobody is left to watch", ""
	if whom == MONSTER then
		name, detail = "The Monster", if here then "" else "Looking for it\u{2026}"
	elseif whom then
		local player = Players:GetPlayerByUserId(whom)
		name = if player then player.DisplayName else ""
		local room = player and player:GetAttribute("Room")
		if player and player:GetAttribute("LivesState") == "Waiting" then
			detail = "Caught, coming back soon"
		elseif not here then
			detail = "Looking for them\u{2026}"
		elseif typeof(room) == "string" then
			detail = RoomName(room)
		end
	end
	local shown = self._hud.Watching:get(false)
	if Workspace:GetAttribute("FlowState") ~= "Play" then
		if shown then
			self._hud.Watching:set(nil)
		end
	elseif not shown or shown.Name ~= name or shown.Detail ~= detail then
		self._hud.Watching:set({ Name = name, Detail = detail })
	end
end

---------------------------------------------------------------------------
-- In and out of it
---------------------------------------------------------------------------
-- What to press, by what they play with (nothing on a touch screen: they tap the arrows).
function SpectateController:_showKeys()
	local input = UserInputService.PreferredInput
	local keys = { Back = "", Next = "" }
	if input == Enum.PreferredInput.Gamepad then
		keys = { Back = "L1", Next = "R1" }
	elseif input == Enum.PreferredInput.KeyboardAndMouse then
		keys = {
			Back = UserInputService:GetStringForKeyCode(Enum.KeyCode.Q),
			Next = UserInputService:GetStringForKeyCode(Enum.KeyCode.E),
		}
	end
	self._hud.Keys:set(keys)
end

function SpectateController:_start()
	local watch = Trove.new()
	self._watch = watch
	self._whom, self._chosen, self._at = nil, false, nil

	local context = watch:Add(Instance.new("InputContext"))
	context.Name = "SpectateContext"
	for name, set in
		{
			Back = {
				By = -1,
				Keys = { Enum.KeyCode.Q, Enum.KeyCode.Left, Enum.KeyCode.ButtonL1 },
				Button = self._hud.Back,
			},
			Next = {
				By = 1,
				Keys = { Enum.KeyCode.E, Enum.KeyCode.Right, Enum.KeyCode.ButtonR1 },
				Button = self._hud.Next,
			},
		}
	do
		local action = Instance.new("InputAction")
		action.Name = name
		action.Type = Enum.InputActionType.Bool
		for _, key in set.Keys do
			local binding = Instance.new("InputBinding")
			binding.KeyCode = key
			binding.Parent = action
		end
		local tap = Instance.new("InputBinding")
		tap.UIButton = set.Button
		tap.Parent = action
		action.Parent = context
		watch:Connect(action.Pressed, function()
			self._chosen = true
			self:_turn(set.By)
		end)
	end
	context.Parent = Players.LocalPlayer

	self:_showKeys()
	watch:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), function()
		self:_showKeys()
	end)
	watch:Add(Knit.GetController("CursorController"):Free("Spectating"))

	local fov = Workspace.CurrentCamera.FieldOfView
	-- After the game's own camera has had its turn.
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		self:_step(dt)
	end)
	watch:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
		self._hud.Watching:set(nil)
		local camera = Workspace.CurrentCamera
		camera.CameraType = Enum.CameraType.Custom
		camera.FieldOfView = fov
	end)
end

function SpectateController:_sync()
	local out = Players.LocalPlayer:GetAttribute("LivesState") == "Out"
	if out and not self._watch then
		self:_start()
	elseif not out and self._watch then
		self._watch:Destroy()
		self._watch = nil
	end
end

function SpectateController:KnitStart()
	self._service = Knit.GetService("LivesService")
	self._lives = Knit.GetController("LivesController")
	self._hud = self._lives:Hud()
	self._trove:Connect(Players.LocalPlayer:GetAttributeChangedSignal("LivesState"), function()
		self:_sync()
	end)
	self:_sync()
end

return SpectateController
