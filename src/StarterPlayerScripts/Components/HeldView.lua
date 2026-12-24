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
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Trove = require(ReplicatedStorage.Packages.Trove)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local HeldItem = require(script.Parent.HeldItem)

local New, Children, Value = Fusion.New, Fusion.Children, Fusion.Value

local BEHIND = 0.5 -- studs: the first-person camera sits this far behind the eye
local LIFT = 1.2 -- studs a Tool comes up from below as it is taken out

local HeldView = {}
HeldView.__index = HeldView

export type HeldView = typeof(setmetatable(
	{} :: {
		_held: HeldItem.HeldItem,
		_trove: any,
		_on: any,
		_ambient: any,
		_light: any,
		_falls: any,
		_camera: Camera,
		_hand: BasePart,
		_fore: BasePart,
		_items: { [BasePart]: BasePart }, -- the Tool's own part -> its copy
		_shoulder: Vector3?, -- seen from the eye
		_shown: boolean,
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
	trove:Add(New("ScreenGui")({
		Name = "HeldView",
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		ResetOnSpawn = false,
		DisplayOrder = -10,
		ScreenInsets = Enum.ScreenInsets.None,
		Enabled = on,
		[Children] = New("ViewportFrame")({
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			CurrentCamera = camera,
			Ambient = ambient,
			LightColor = light,
			LightDirection = falls,
			[Children] = { body, camera },
		}),
	}))
	return setmetatable({
		_held = held,
		_trove = trove,
		_on = on,
		_ambient = ambient,
		_light = light,
		_falls = falls,
		_camera = camera,
		_hand = hand,
		_fore = fore,
		_items = items,
		_shoulder = nil,
		_shown = false,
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

-- Where the elbow is: both bones their own length, bent towards the pole.
local function elbowAt(shoulder: Vector3, wrist: Vector3, upper: number, fore: number, pole: Vector3): Vector3
	local way = wrist - shoulder
	local long = math.clamp(way.Magnitude, math.abs(upper - fore) + 0.01, upper + fore - 0.01)
	local along = way.Unit
	local out = pole - shoulder
	out -= along * out:Dot(along)
	local part = (upper * upper - fore * fore + long * long) / (2 * long)
	local bend = math.sqrt(math.max(0, upper * upper - part * part))
	return wrist - along * (long - part) + (if out.Magnitude > 1e-3 then out.Unit else -Vector3.yAxis) * bend
end

-- After the HeldItem's own Update. eye nil: you don't look out of your own head, so nothing is drawn.
function HeldView.Update(self: HeldView, settings: any, eye: CFrame?, halfWidth: number, fieldOfView: number)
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
	local wrist = hand * held.Joints.HandWrist
	local pole = shoulder + Vector3.new(settings.ElbowOut, -settings.ElbowDown, 0) * scale
	local elbow = elbowAt(shoulder, wrist, held.Joints.Upper, held.Joints.Fore, pole)
	local up = (elbow - wrist).Unit
	local right = up:Cross(hand.ZVector).Unit
	local fore = CFrame.fromMatrix(Vector3.zero, right, up)
	self._hand.CFrame = hand
	self._fore.CFrame = fore + (wrist - fore * held.Joints.ForeWrist)

	local handle = held.Tool:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") then
		local at = hand * held.Grip.CFrame * held.Tool.Grip:Inverse()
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
