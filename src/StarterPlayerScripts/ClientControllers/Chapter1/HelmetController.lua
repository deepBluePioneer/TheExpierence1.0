--!strict
--[[
	HelmetController (client): the space suit's helmet you wear in the museum. It
	is in the world, round the camera (Components/Helmet), while you look out of
	your own head, and hangs a little behind as you turn, walk and breathe
	(Shared/HelmetSway).

	Its instruments (Components/HelmetHud) take the place of the counter and of
	your own lives at the top of the screen: the heart, a seal for each life, which
	way you look, the room, what is restored. Each life you lose cracks the glass.
	Its lamp warns of what hunts you already, never of what still creeps up on you.
	The Hatchlings' web is spun on the glass (FaceWebController asks On and Web).

	  controller:On() -> boolean                  you are wearing it, and it is drawn
	  controller:Web(strands, share, film)        the web on the glass
	  controller:Hang() -> Vector2                how far its middle is from the screen's, in screen heights, y down

	Where a device or a place can't make meshes and pictures while it runs, there
	is no helmet, and all that it replaces is there as before.

	Debug window (F4) section "Helmet": its numbers, lives and a hunter to try
	(only drawn), and gizmos: the glass, and where it hangs.

	Demo step "Helmet" (DemoConfig): { Lives, Near } to draw instead of what is
	true; none: the truth.

	Patterns: Knit controller; components; Timer.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Tags = require(ReplicatedStorage.Source.Tags)
local HelmetConfig = require(ReplicatedStorage.Source.Shared.HelmetConfig)
local HelmetReadout = require(ReplicatedStorage.Source.Shared.HelmetReadout)
local HelmetShape = require(ReplicatedStorage.Source.Shared.HelmetShape)
local HelmetSway = require(ReplicatedStorage.Source.Shared.HelmetSway)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)
local Helmet = require(script.Parent.Parent.Parent.Components.Helmet)
local HelmetHud = require(script.Parent.Parent.Parent.Components.HelmetHud)

local STEP_NAME = "Helmet"
local FIRST_PERSON = 1.5 -- studs: the camera is this near its subject
local FIELD = 70 -- degrees: the view it is made for (a kick that widens it shows more of the frame)
local WORK = 0.004 -- seconds a frame for its pictures, until they are done
local LOOK = 0.1 -- seconds between looks at what hunts you
local FAR = 60 -- degrees, or studs, in one frame: you were put there
local HUNTS = { Chase = true, Strike = true, Lunge = true } -- the ball monster's Behavior
local SWARMS = { Hunt = true, Circle = true, Leap = true, Hold = true } -- a Hatchling's phase

local Tuning = table.clone(HelmetConfig) :: any
local REMAKES = {}
for _, key in HelmetConfig.Shape do
	REMAKES[key] = true
end

local HelmetController = Knit.CreateController({ Name = "HelmetController" })

function HelmetController:KnitInit()
	self._trove = Trove.new()
	self._sway = HelmetSway.New()
	self._was = nil :: CFrame?
	self._worn = false
	self._near, self._pulse, self._beats, self._breath = 0, 0, 0, 0
	self._hang = Vector2.zero
	self._try = { On = false, Lives = 3, Near = 0 }
	self._debug = { Enabled = false }
end

function HelmetController:On(): boolean
	return self._worn
end

function HelmetController:Hang(): Vector2
	return self._hang
end

function HelmetController:Web(strands: { any }, share: number, film: number)
	self._helmet:Web(strands, share, film)
end

-- Whether you look out of your own head (not hiding, in a cutscene, or watching another).
local function ownEyes(camera: Camera): boolean
	return camera.CameraType == Enum.CameraType.Custom
		and Players.LocalPlayer.Character ~= nil
		and camera.CameraSubject ~= nil
		and camera.CameraSubject:IsDescendantOf(Players.LocalPlayer.Character)
		and (camera.CFrame.Position - camera.Focus.Position).Magnitude < FIRST_PERSON
end

-- How near what hunts already is, in studs; nil: nothing does.
function HelmetController:_hunter(eye: Vector3): number?
	local least = math.huge
	for _, ball in CollectionService:GetTagged(Tags.TentacleBall) do
		if ball:IsA("BasePart") and HUNTS[ball:GetAttribute("Behavior")] then
			least = math.min(least, (ball.Position - eye).Magnitude)
		end
	end
	for _, root in CollectionService:GetTagged(Tags.Mascot) do
		if root:IsA("BasePart") and root:GetAttribute("State") == "Hunt" then
			least = math.min(least, (root.Position - eye).Magnitude)
		end
	end
	local spider = self._hatchlings:Nearest(eye, SWARMS)
	if spider then
		least = math.min(least, spider)
	end
	return if least < math.huge then least else nil
end

function HelmetController:_look()
	local camera = Workspace.CurrentCamera
	if camera and self._worn then
		self._near = HelmetReadout.Near(Tuning, self:_hunter(camera.CFrame.Position))
	end
end

-- The old counter and your own lives, while the helmet has them.
function HelmetController:_wear(on: boolean)
	if on == self._worn then
		return
	end
	self._worn, self._was = on, nil
	self._lives:Hud().OnGlass:set(on)
	self._restoration:Hud().OnGlass:set(on)
	if not on then
		self._hold:SetOpening(nil)
		self._helmet:Place(nil)
		self._hud:Place(nil)
	end
end

function HelmetController:_step(dt: number)
	local camera, helmet = Workspace.CurrentCamera, self._helmet
	if not camera or camera.ViewportSize.Y < 1 then
		return
	end
	helmet:Fit(math.tan(math.rad(FIELD / 2)), camera.ViewportSize.X / camera.ViewportSize.Y)
	self._hud:Fit(camera.ViewportSize.X / camera.ViewportSize.Y)
	helmet:Work(WORK)
	self:_wear(Tuning.On and helmet.Ready and ownEyes(camera))
	if not self._worn then
		return
	end

	-- How the head moved.
	local now, was = camera.CFrame, self._was or camera.CFrame
	self._was = now
	local pitch, yaw = now:ToEulerAnglesYXZ()
	local wasPitch, wasYaw = was:ToEulerAnglesYXZ()
	local right = -math.deg((yaw - wasYaw + math.pi) % (2 * math.pi) - math.pi)
	local up = math.deg(pitch - wasPitch)
	local walked = ((now.Position - was.Position) * Vector3.new(1, 0, 1)).Magnitude
	if math.abs(right) > FAR or math.abs(up) > FAR or walked > FAR then
		right, up, walked = 0, 0, 0
	end
	local sway = self._sway
	HelmetSway.Step(sway, Tuning, right, up, walked, dt)
	local at = now
		* CFrame.new(sway.X, sway.Y, 0)
		* CFrame.fromEulerAnglesYXZ(math.rad(sway.Pitch), math.rad(sway.Yaw), math.rad(sway.Roll))
	helmet:Place(at)
	self._hud:Place(at)
	local tall = 2 * math.tan(math.rad(camera.FieldOfView / 2))
	self._hang = Vector2.new(-math.tan(math.rad(sway.Yaw)), -math.tan(math.rad(sway.Pitch))) / tall

	-- What you hold is outside: the frame and the ring are before it.
	local wide, high = HelmetShape.Half(Tuning, math.tan(math.rad(FIELD / 2)), camera.ViewportSize.X / camera.ViewportSize.Y)
	self._hold:SetOpening({ Middle = self._hang, Wide = wide / tall, High = high / tall, Low = -HelmetShape.Ring(Tuning) / tall })

	-- What it says.
	local me, try = Players.LocalPlayer, self._try
	local full = self._lives:Tuning().Lives
	local lives = if try.On then try.Lives else me:GetAttribute("Lives") or full
	local near = if try.On then try.Near else self._near
	self._pulse += (near - self._pulse) * (1 - math.exp(-1.5 * dt)) -- a heart takes a moment
	self._beats += HelmetReadout.Rate(Tuning, self._pulse) / 60 * dt
	local night = Workspace:GetAttribute("FlowState") == "Play"
	local room = me:GetAttribute("Room")
	self._hud:Draw({
		Heading = -math.deg(yaw) % 360,
		Beats = self._beats,
		Near = if near > 0 then math.max(self._pulse, 0.1) else 0,
		Lives = lives,
		Full = full,
		Room = if typeof(room) == "string" then RoomName(room) else "",
		Restored = if night then Workspace:GetAttribute("RestoredCount") or 0 else nil,
		Total = Workspace:GetAttribute("RestoreTotal") or 0,
	})
	helmet:Crack(me.UserId % 1000, math.max(0, full - lives))
	-- Breath: quicker with the heart, and it clears between.
	self._breath += dt / Tuning.BreathTime * (1 + 1.4 * self._pulse)
	helmet:Wear(0.55 + 0.45 * math.sin(self._breath * 2 * math.pi) + 0.35 * self._pulse)

	if self._debug.Enabled and Ceive.Enabled ~= false then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 220, 255))
		Ceive.Sphere:Draw(at, Tuning.Radius, 12, 360)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 180, 90))
		Ceive.Ray:Draw(at.Position + now.LookVector * 0.3, at.Position + at.LookVector * 0.3)
	end
end

function HelmetController:_drawPanel()
	local helmet, sway = self._helmet, self._sway
	Iris.Text({
		if helmet.Failed
			then `none here: {helmet.Why}`
			else string.format("%s, %.1f right, %.1f up, heart %d", if self._worn then "worn" else "off", -sway.Yaw, sway.Pitch, HelmetReadout.Rate(Tuning, self._pulse)),
	})
	IrisBind.Checkbox(Tuning, "On", "Wear it")
	IrisBind.Checkbox(self._debug, "Enabled", "Draw gizmos: the glass (blue), where it hangs (orange)")
	Iris.SeparatorText({ "To try, only drawn" })
	IrisBind.Checkbox(self._try, "On", "Instead of what is true")
	IrisBind.Slider(self._try, "Lives", "Lives", 0, 3, 1)
	IrisBind.Slider(self._try, "Near", "A hunter, so near", 0, 1, 0.05)
	Iris.SeparatorText({ "Tuning" })
	for _, e in HelmetConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) and REMAKES[e[1]] then
			helmet:Rebuild()
		end
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in HelmetConfig :: any do
			Tuning[key] = value
		end
		helmet:Rebuild()
	end
end

function HelmetController:KnitStart()
	local trove = self._trove
	self._lives = Knit.GetController("LivesController")
	self._hold = Knit.GetController("HoldController")
	self._restoration = Knit.GetController("RestorationController")
	self._hatchlings = Knit.GetController("HatchlingController")
	local folder = trove:Add(Instance.new("Folder"))
	folder.Name = "Helmet"
	folder.Parent = Workspace
	self._helmet = trove:Add(Helmet.new(Tuning, folder))
	self._hud = trove:Add(HelmetHud.new(Tuning, folder))

	local clock = trove:Add(Timer.new(LOOK))
	trove:Connect(clock.Tick, function()
		self:_look()
	end)
	clock:Start()
	-- After the camera and whatever shakes it, before the web on it.
	RunService:BindToRenderStep(STEP_NAME, Enum.RenderPriority.Last.Value - 1, function(dt: number)
		self:_step(dt)
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(STEP_NAME)
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Helmet", function()
		self:_drawPanel()
	end))
	if RunService:IsStudio() then
		Knit.GetController("DemoController"):On("Helmet", function(value: any)
			local try = self._try
			try.On = typeof(value) == "table"
			if try.On then
				try.Lives, try.Near = value.Lives or 3, value.Near or 0
			end
		end)
	end
end

return HelmetController
