--!strict
--[[
	HeldView (client, Fusion): your own forearm, hand and Tool in first person,
	drawn in a ViewportFrame over the world, so walls and doors never cut into them.

	It is a copy: the real arm stays hidden and the real Tool is hidden while this
	shows (its lights still shine). The copy is posed from the eye with the numbers
	of HoldConfig and an elbow worked out here, not from the body, which turns later
	than you look; so the arm never swings its open end into view.

	The world's lights don't reach a ViewportFrame: SetLight passes on what
	ViewLight finds. Hidden behind every other ScreenGui (DisplayOrder).

	Through a helmet (SetOpening) only what is within its round opening and over its
	neck ring shows.
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local HoldPose = require(ReplicatedStorage.Source.Shared.HoldPose)
local HeldItem = require(script.Parent.HeldItem)

local New, Children, Value = Fusion.New, Fusion.Children, Fusion.Value

local BEHIND = 0.5 -- studs: the first-person camera sits this far behind the eye
local LIFT = 1.2 -- studs a Tool comes up from below as it is taken out

local HeldView = {}
HeldView.__index = HeldView

-- The helmet's: all in screen heights. Middle: from the screen's, y down. Wide, High: its half sizes; its ends are
-- round. Low: how far below its middle the ring begins.
export type Opening = { Middle: Vector2, Wide: number, High: number, Low: number }

export type HeldView = typeof(setmetatable(
	{} :: {
		_held: HeldItem.HeldItem,
		_trove: any,
		_on: any,
		_ambient: any,
		_light: any,
		_falls: any,
		_camera: Camera,
		_over: any,
		_group: any,
		_corner: any,
		_frame: any,
		_open: boolean,
		_hand: BasePart,
		_fore: BasePart,
		_items: { [BasePart]: BasePart }, -- the Tool's own part -> its copy
		_shoulder: Vector3?, -- seen from the eye
		_shown: boolean,
		_handle: CFrame, -- the copy of the Handle, seen from the eye
	},
	HeldView
))

-- A part to look at only: no joints, lights or sounds.
local function copy(part: BasePart, parent: Instance): BasePart
	local made = part:Clone()
	for _, child in made:GetDescendants() do
		if not (child:IsA("DataModelMesh") or child:IsA("Decal") or child:IsA("SurfaceAppearance")) then
			child:Destroy()
		end
	end
	for _, tag in made:GetTags() do
		made:RemoveTag(tag)
	end
	made.LocalTransparencyModifier = 0
	made.Anchored = true
	made.Parent = parent
	return made
end

function HeldView.new(held: HeldItem.HeldItem): HeldView
	local trove = Trove.new()
	local body = trove:Add(Instance.new("Model"))
	for _, child in held.Character:GetChildren() do
		if child:IsA("Clothing") or child:IsA("BodyColors") then
			child:Clone().Parent = body
		end
	end
	local fore, hand = copy(held.Arm[2], body), copy(held.Arm[3], body)
	local humanoid = Instance.new("Humanoid") -- it puts the sleeve on
	humanoid.DisplayDistanceType = Enum.HumanoidDisplayDistanceType.None
	humanoid.Parent = body
	local items = {}
	for _, part in held.Tool:GetDescendants() do
		if part:IsA("BasePart") then
			items[part] = copy(part, body)
		end
	end

	local on = Value(false)
	local ambient, light, falls = Value(Color3.new()), Value(Color3.new()), Value(-Vector3.yAxis)
	local camera = trove:Add(Instance.new("Camera"))
	camera.CFrame = CFrame.new(0, 0, BEHIND)
	local frame = New("ViewportFrame")({
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		CurrentCamera = camera,
		Ambient = ambient,
		LightColor = light,
		LightDirection = falls,
		[Children] = { body, camera },
	})
	local corner = New("UICorner")({ CornerRadius = UDim.new(0.5, 0) })
	local group = trove:Add(New("CanvasGroup")({ BackgroundTransparency = 1, [Children] = corner }))
	local over = New("Frame")({ Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, [Children] = frame })
	trove:Add(New("ScreenGui")({
		Name = "HeldView",
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		ResetOnSpawn = false,
		DisplayOrder = -10,
		ScreenInsets = Enum.ScreenInsets.None,
		Enabled = on,
		[Children] = over,
	}))
	return setmetatable({
		_held = held,
		_trove = trove,
		_on = on,
		_ambient = ambient,
		_light = light,
		_falls = falls,
		_camera = camera,
		_over = over,
		_group = group,
		_corner = corner,
		_frame = frame,
		_open = false,
		_hand = hand,
		_fore = fore,
		_items = items,
		_shoulder = nil,
		_shown = false,
		_handle = CFrame.identity,
	}, HeldView) :: any
end

function HeldView._show(self: HeldView, on: boolean)
	if on then
		for part in self._items do
			part.LocalTransparencyModifier = 1
		end
	elseif self._shown then
		for part in self._items do
			part.LocalTransparencyModifier = 0
		end
	end
	if on ~= self._shown then
		self._shown = on
		self._on:set(on)
	end
end

-- After the HeldItem's own Update. nudge: how the hand trembles, seen from the eye. eye nil: you don't look out of your own head, so nothing is drawn.
function HeldView.Update(
	self: HeldView,
	settings: any,
	eye: CFrame?,
	halfWidth: number,
	fieldOfView: number,
	nudge: CFrame
)
	if eye == nil then
		self:_show(false)
		return
	end
	local held = self._held
	local scale = held.Scale
	local root = held.Root.CFrame
	local shoulder = self._shoulder
	if shoulder == nil then
		shoulder = root:PointToObjectSpace(held.Shoulder.WorldPosition) - root:PointToObjectSpace(eye.Position)
		self._shoulder = shoulder
	end
	assert(shoulder)
	local lift = CFrame.new(0, -LIFT * (1 - held:Raised()) ^ 2, 0)
	local hand = lift * held:HandFrom(settings, halfWidth)
	hand = CFrame.new(hand.Position) * nudge * hand.Rotation
	local wrist = hand * held.Joints.HandWrist
	local pole = shoulder + Vector3.new(settings.ElbowOut, -settings.ElbowDown, 0) * scale
	local elbow = HoldPose.Elbow(shoulder, wrist, held.Joints.Upper, held.Joints.Fore, pole)
	self._hand.CFrame = hand
	self._fore.CFrame = HoldPose.Fore(elbow, wrist, hand, held.Joints.ForeWrist)

	local handle = held.Tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		local at = hand * held.Grip.CFrame * held.Tool.Grip:Inverse()
		self._handle = at
		for part, made in self._items do
			made.CFrame = at * handle.CFrame:ToObjectSpace(part.CFrame)
			made.Color = part.Color -- (a lens goes dark with its torch)
			made.Material = part.Material
			made.Transparency = part.Transparency
		end
	end
	local arm = if settings.ShowArm then 0 else 1
	self._hand.Transparency = arm
	self._fore.Transparency = arm
	self._camera.FieldOfView = fieldOfView
	self:_show(true)
end

-- What of it shows: nil: all of it.
function HeldView.SetOpening(self: HeldView, opening: Opening?, screen: Vector2)
	local over, group, frame = self._over, self._group, self._frame
	if (opening ~= nil) ~= self._open then
		self._open = opening ~= nil
		frame.Parent = if opening then group else over
		group.Parent = if opening then over else nil
		over.ClipsDescendants = opening ~= nil
		over.Size = UDim2.fromScale(1, 1)
		frame.Position, frame.Size = UDim2.new(), UDim2.fromScale(1, 1)
	end
	if not opening then
		return
	end
	local tall = screen.Y
	local middle = Vector2.new(screen.X / 2, tall / 2) + opening.Middle * tall
	local corner = middle - Vector2.new(opening.Wide, opening.High) * tall
	over.Size = UDim2.new(1, 0, 0, middle.Y + opening.Low * tall)
	group.Position = UDim2.fromOffset(corner.X, corner.Y)
	group.Size = UDim2.fromOffset(opening.Wide * 2 * tall, opening.High * 2 * tall)
	frame.Position = UDim2.fromOffset(-corner.X, -corner.Y)
	frame.Size = UDim2.fromOffset(screen.X, tall)
end

-- Where the Handle is drawn, seen from the eye; nil while nothing is. (What can't be drawn in a ViewportFrame,
-- like the flamethrower's fire, starts there in the world.)
function HeldView.Handle(self: HeldView): CFrame?
	return if self._shown then self._handle else nil
end

-- ambient, light: what comes from all round and from one side. falls: which way that one goes, in the world.
function HeldView.SetLight(self: HeldView, ambient: Color3, light: Color3, falls: Vector3, eye: CFrame)
	self._ambient:set(ambient)
	self._light:set(light)
	self._falls:set(eye:VectorToObjectSpace(falls))
end

function HeldView.Destroy(self: HeldView)
	self:_show(false)
	self._trove:Destroy()
end

return HeldView
