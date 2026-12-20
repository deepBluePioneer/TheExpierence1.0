--!strict
--[[
	WipeView (client): the close view of a painting on an easel, and the cloth.

	Moves the camera square in front of the canvas, frees the cursor, and turns
	dragging over the canvas into strokes:
	  mouse    hold the left button and drag
	  touch    drag a finger on the painting (the thumbstick still walks)
	  gamepad  the right stick moves the cloth, R2 wipes
	Walking stays on: the controller closes the view when the player has walked
	StepAway, so running from the monster needs no extra button. Right mouse or
	B also steps back (OnLeave).

	OnStroke(ax, ay, bx, by) is called for each piece of a stroke, in (u, v).
	  .Pointer  Fusion Value: the cloth's place on screen (nil = off the canvas)
	  .Radius   Fusion Value: its size in pixels
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local WebMask = require(ReplicatedStorage.Source.Shared.WebMask)

local STEP_NAME = "WipeView"
local EDGE = 0.12 -- a stroke may start and run this far outside the canvas (share of it)
local STICK_DEADZONE = 0.15

export type Options = {
	Canvas: BasePart,
	Tuning: { [string]: any },
	OnStroke: (ax: number, ay: number, bx: number, by: number) -> (),
	OnLeave: () -> (),
}

local WipeView = {}
WipeView.__index = WipeView

export type WipeView = typeof(setmetatable(
	{} :: {
		Pointer: any,
		Radius: any,
		Wiping: boolean,
		_options: Options,
		_trove: any,
		_from: CFrame,
		_startedAt: number,
		_held: boolean, -- mouse button or R2
		_touch: InputObject?,
		_last: Vector2?, -- the stroke's last point, (u, v)
		_stick: Vector2, -- the gamepad cloth, (u, v)
		_aim: InputAction,
		_wipe: InputAction,
	},
	WipeView
))

function WipeView.new(options: Options): WipeView
	local camera = Workspace.CurrentCamera
	local trove = Trove.new()
	local context = Instance.new("InputContext")
	context.Name = "WipeContext"
	local function action(name: string, kind: Enum.InputActionType, key: Enum.KeyCode): InputAction
		local made = Instance.new("InputAction")
		made.Name = name
		made.Type = kind
		local binding = Instance.new("InputBinding")
		binding.KeyCode = key
		binding.Parent = made
		made.Parent = context
		return made
	end
	local aim = action("WipeAim", Enum.InputActionType.Direction2D, Enum.KeyCode.Thumbstick2)
	local wipe = action("WipePress", Enum.InputActionType.Bool, Enum.KeyCode.ButtonR2)
	local leave = action("WipeLeave", Enum.InputActionType.Bool, Enum.KeyCode.ButtonB)
	context.Parent = Players.LocalPlayer
	trove:Add(context)

	local self: WipeView = setmetatable({
		Pointer = Fusion.Value(nil),
		Radius = Fusion.Value(20),
		Wiping = false,
		_options = options,
		_trove = trove,
		_from = camera.CFrame,
		_startedAt = os.clock(),
		_held = false,
		_touch = nil,
		_last = nil,
		_stick = Vector2.new(0.5, 0.5),
		_aim = aim,
		_wipe = wipe,
	}, WipeView) :: any

	camera.CameraType = Enum.CameraType.Scriptable
	trove:Add(function()
		local current = Workspace.CurrentCamera
		if current then
			current.CameraType = Enum.CameraType.Custom
		end
	end)

	trove:Connect(UserInputService.InputBegan, function(input: InputObject, processed: boolean)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			-- Even when a window took the click: the chat often lies over the canvas's corner.
			self._held = true
		elseif processed then
			return
		elseif input.UserInputType == Enum.UserInputType.MouseButton2 then
			options.OnLeave()
		elseif
			input.UserInputType == Enum.UserInputType.Touch
			and self._touch == nil
			and self:_onCanvas(self:_pointAt(Vector2.new(input.Position.X, input.Position.Y), true))
		then
			self._touch = input
		end
	end)
	trove:Connect(UserInputService.InputEnded, function(input: InputObject)
		if input.UserInputType == Enum.UserInputType.MouseButton1 then
			self._held = false
		elseif input == self._touch then
			self._touch = nil
		end
	end)
	trove:Connect(leave.Pressed, options.OnLeave)

	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Camera.Value + 2, function(dt: number)
		self:_step(dt)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
	end)
	return self
end

-- Where the camera sits: square on, far enough back to fit the whole canvas.
function WipeView._viewCFrame(self: WipeView, camera: Camera): CFrame
	local canvas = self._options.Canvas
	local size = canvas.Size
	local half = math.tan(math.rad(camera.FieldOfView) / 2)
	local aspect = camera.ViewportSize.X / math.max(camera.ViewportSize.Y, 1)
	local distance = math.max(size.Y / 2 / half, size.X / 2 / (half * aspect)) * self._options.Tuning.ViewMargin
	local normal = canvas.CFrame.LookVector
	return CFrame.lookAt(canvas.Position + normal * math.max(distance, 1.5), canvas.Position, canvas.CFrame.UpVector)
end

-- The (u, v) under a point on screen. inset: `at` leaves out the top bar (touch positions do).
function WipeView._pointAt(self: WipeView, at: Vector2, inset: boolean): Vector2?
	local camera = Workspace.CurrentCamera
	local canvas = self._options.Canvas
	local ray = if inset then camera:ScreenPointToRay(at.X, at.Y) else camera:ViewportPointToRay(at.X, at.Y)
	local origin = canvas.CFrame:PointToObjectSpace(ray.Origin)
	local direction = canvas.CFrame:VectorToObjectSpace(ray.Direction)
	if math.abs(direction.Z) < 1e-4 then
		return nil
	end
	local t = (-canvas.Size.Z / 2 - origin.Z) / direction.Z
	local hit = origin + direction * t
	if t < 0 then
		return nil
	end
	-- The viewer faces the canvas's front, so its +X is on their left.
	return Vector2.new(0.5 - hit.X / canvas.Size.X, 0.5 - hit.Y / canvas.Size.Y)
end

function WipeView._onCanvas(_self: WipeView, point: Vector2?): boolean
	return point ~= nil and point.X > -EDGE and point.X < 1 + EDGE and point.Y > -EDGE and point.Y < 1 + EDGE
end

function WipeView._worldAt(self: WipeView, point: Vector2): Vector3
	local canvas = self._options.Canvas
	return canvas.CFrame
		* Vector3.new((0.5 - point.X) * canvas.Size.X, (0.5 - point.Y) * canvas.Size.Y, -canvas.Size.Z / 2)
end

function WipeView._step(self: WipeView, dt: number)
	local camera = Workspace.CurrentCamera
	local canvas = self._options.Canvas
	if camera == nil or canvas.Parent == nil then
		self._options.OnLeave()
		return
	end
	local tuning = self._options.Tuning
	local share = math.clamp((os.clock() - self._startedAt) / math.max(tuning.ViewTime, 0.01), 0, 1)
	local eased = 1 - (1 - share) ^ 3
	if camera.CameraType ~= Enum.CameraType.Scriptable then
		camera.CameraType = Enum.CameraType.Scriptable -- something (a respawn, a tool) took it back
	end
	camera.CFrame = self._from:Lerp(self:_viewCFrame(camera), eased)

	-- Nobody cleaning here stands in the way of the view.
	for _, player in Players:GetPlayers() do
		local character = player.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if
			character
			and root
			and root:IsA("BasePart")
			and (
				player == Players.LocalPlayer
				or (root.Position - canvas.Position).Magnitude < 14 and (root:GetAttribute("Restoring") or "") ~= ""
			)
		then
			for _, part in character:GetDescendants() do
				if part:IsA("BasePart") then
					part.LocalTransparencyModifier = 1
				end
			end
		end
	end

	-- The cloth.
	local spanX, spanY = WebMask.Span(canvas.Size.X, canvas.Size.Y)
	local point: Vector2?, pressed = nil, false
	local preferred = UserInputService.PreferredInput
	if preferred == Enum.PreferredInput.Gamepad then
		local stick = self._aim:GetState()
		if typeof(stick) == "Vector2" and stick.Magnitude > STICK_DEADZONE then
			local move = stick * tuning.StickSpeed * dt
			self._stick = Vector2.new(
				math.clamp(self._stick.X + move.X / spanX, 0, 1),
				math.clamp(self._stick.Y - move.Y / spanY, 0, 1)
			)
		end
		point = self._stick
		pressed = self._wipe:GetState() == true
	elseif self._touch then
		point = self:_pointAt(Vector2.new(self._touch.Position.X, self._touch.Position.Y), true)
		pressed = true
	elseif preferred ~= Enum.PreferredInput.Touch then
		point = self:_pointAt(UserInputService:GetMouseLocation(), false)
		pressed = self._held
	end
	if point and not self:_onCanvas(point) then
		point = nil
	end

	if point then
		local at = camera:WorldToViewportPoint(self:_worldAt(point))
		self.Pointer:set(Vector2.new(at.X, at.Y))
		local studs = tuning.BrushRadius * math.sqrt(canvas.Size.X * canvas.Size.Y)
		local half = math.tan(math.rad(camera.FieldOfView) / 2)
		self.Radius:set(studs / math.max(at.Z * half, 0.01) * camera.ViewportSize.Y / 2)
	elseif self.Pointer:get() ~= nil then
		self.Pointer:set(nil)
	end

	self.Wiping = pressed and point ~= nil
	if point and pressed then
		local inside = Vector2.new(math.clamp(point.X, 0, 1), math.clamp(point.Y, 0, 1))
		local last = self._last
		if last == nil then
			self._options.OnStroke(inside.X, inside.Y, inside.X, inside.Y)
			self._last = inside
		elseif Vector2.new((inside.X - last.X) * spanX, (inside.Y - last.Y) * spanY).Magnitude > 0.015 then
			self._options.OnStroke(last.X, last.Y, inside.X, inside.Y)
			self._last = inside
		end
	else
		self._last = nil
	end
end

function WipeView.Destroy(self: WipeView)
	self._trove:Destroy()
end

return WipeView
