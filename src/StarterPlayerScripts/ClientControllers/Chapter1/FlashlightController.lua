--!strict
--[[
	FlashlightController (client)

	Aims your own flashlight (FlashlightService's Flashlight Tool: the "Lamp"
	attachment in its Handle, tagged HeadLamp) at whatever is under the middle
	of your screen, smoothed by AimSpeed, so the hot spot lands where you look
	even though the torch is in your hand below your eyes. Other players' lamps
	point where their torch points (the aim is local and isn't sent anywhere).
	The server owns on/off (the tool's On attribute; click to toggle) and puts
	it away while you carry or wipe a painting (Busy). Every lamp clicks
	(Flashlight.Click, from its torch) when it's switched.

	Roblox lights stop at 60 studs, so your own lamp also has a Reach light
	(client only, in Workspace.Terrain): a SpotLight held ReachBack studs short
	of wherever the beam lands, out to Reach studs, aimed along the beam. It
	fades in once the beam lands beyond ReachFrom, so up close nothing changes
	and far walls get a pool of light.

	The artwork you're carrying hangs between the lamp and the room, so on your
	screen it casts no shadows while you hold it (CastShadow off, put back when
	you let go). Everyone else still sees its shadow.

	Debug window section "Flashlight": your torch's state and a Toggle button,
	light sliders (local preview: they change
	your own lamp only; copy good values into FlashlightConfig) and gizmos for
	every lamp's aim.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Input = require(ReplicatedStorage.Packages.Input)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local FlashlightConfig = require(ReplicatedStorage.Source.Shared.FlashlightConfig)

local Tuning = table.clone(FlashlightConfig) :: { [string]: any }
local TUNING = {
	{ "Brightness", 0, 10, 0.05 },
	{ "Range", 4, 60, 1 }, -- SpotLight range tops out at 60
	{ "Angle", 5, 90, 1 },
	{ "HaloBrightness", 0, 5, 0.05 },
	{ "HaloRange", 4, 60, 1 },
	{ "HaloAngle", 20, 150, 1 },
	{ "SpillBrightness", 0, 3, 0.05 },
	{ "SpillRange", 1, 20, 0.5 },
	{ "Reach", 60, 300, 5 },
	{ "ReachBrightness", 0, 15, 0.1 },
	{ "ReachAngle", 10, 120, 1 },
	{ "ReachBack", 4, 40, 1 },
	{ "ReachFrom", 10, 60, 1 },
	{ "ReachFull", 10, 80, 1 },
	{ "DimClose", 0, 20, 0.5 },
	{ "DimNear", 0, 1, 0.01 },
	{ "DimFull", 1, 60, 1 },
	{ "ArtDim", 0, 1, 0.01 },
	{ "DimSpeed", 0.5, 30, 0.5 },
	{ "AimSpeed", 1, 60, 1 },
	{ "AimMinDistance", 1, 20, 0.5 },
}
local DebugDraw = { Enabled = false, Aim = true, Reach = true, Art = true }

local FlashlightController = Knit.CreateController({ Name = "FlashlightController" })

function FlashlightController:KnitInit()
	self._trove = Trove.new()
	self._lamps = {} :: { [Attachment]: any } -- lamp -> its Trove (the click sound)
	self._held = {} :: { [BasePart]: boolean } -- carried parts with their shadows off
	self._carried = {} :: { [Instance]: any } -- Carryable root -> its Trove
	self._aimAt = nil :: Vector3?
	self._hitDistance = 0
	self._dim = 1 -- current share of full beam brightness (glare dimming)
	self._onArt = nil :: Vector3? -- where the beam lands on artwork, or nil
	self._reach = nil :: Attachment?
	self._reachLight = nil :: SpotLight?
	self._ray = RaycastParams.new()
	self._ray.FilterType = Enum.RaycastFilterType.Exclude
end

-- Your own lamp and the torch's Handle, while the torch is in your hand.
function FlashlightController:_own(): (Attachment?, BasePart?)
	local character = Players.LocalPlayer.Character
	for lamp in self._lamps do
		local handle = lamp.Parent
		if handle and handle:IsA("BasePart") and character and lamp:IsDescendantOf(character) then
			return lamp, handle
		end
	end
	return nil, nil
end

-- Your torch, wherever it is (hand or backpack).
function FlashlightController:_tool(): Tool?
	local player = Players.LocalPlayer
	for _, where in { player.Character, player:FindFirstChildOfClass("Backpack") } do
		local tool = where and where:FindFirstChild(FlashlightConfig.ToolName)
		if tool and tool:IsA("Tool") then
			return tool
		end
	end
	return nil
end

-- The lamp's resting place in the Handle (just past the lens, set by FlashlightService).
local function rest(lamp: Attachment): CFrame
	local value = lamp:GetAttribute("Rest")
	return if typeof(value) == "CFrame" then value else CFrame.identity
end

local function isOn(lamp: Attachment): boolean
	local tool = lamp:FindFirstAncestorOfClass("Tool")
	return tool ~= nil and tool:GetAttribute("On") == true
end

function FlashlightController:_aim(dt: number)
	local lamp, handle = self:_own()
	local camera = Workspace.CurrentCamera
	-- The trailer camera flies far from you: no reach light chasing its aim.
	local recording = Players.LocalPlayer:GetAttribute("TrailerRecording") == true
	if recording or not (lamp and handle and camera and isOn(lamp)) then
		self._aimAt = nil
		if self._reachLight then
			self._reachLight.Enabled = false
		end
		return
	end
	-- The point under the middle of the screen (past you and what you carry).
	local ignore: { Instance } = { Players.LocalPlayer.Character :: Instance }
	for part in self._held do
		table.insert(ignore, part)
	end
	self._ray.FilterDescendantsInstances = ignore
	local from = camera.CFrame.Position
	local look = camera.CFrame.LookVector
	local hit = Workspace:Raycast(from, look * Tuning.Reach, self._ray)
	-- Aim the lamp itself within its own range; the Reach light covers beyond.
	local landed = if hit then hit.Distance else Tuning.Reach
	local distance = math.max(math.min(landed, Tuning.Range), Tuning.AimMinDistance)
	local target = from + look * distance
	self._aimAt = from + look * landed
	self._hitDistance = if hit then hit.Distance else 0

	local origin = (handle.CFrame * rest(lamp)).Position
	local want = handle.CFrame:ToObjectSpace(CFrame.lookAt(origin, target))
	local alpha = 1 - math.exp(-Tuning.AimSpeed * dt)
	lamp.CFrame = lamp.CFrame:Lerp(want, alpha)
	self:_placeReach(origin, hit, alpha)
	self:_dimBeam(lamp, origin, hit, dt)
end

-- How bright the beam should be for what it lands on: dimmer up close, and
-- dimmer again on artwork (parts with a CarryId), so paintings aren't blown out.
local function wantedDim(distance: number?, onArt: boolean): number
	if distance == nil then
		return 1
	end
	local span = math.max(Tuning.DimFull - Tuning.DimClose, 0.01)
	local t = math.clamp((distance - Tuning.DimClose) / span, 0, 1)
	t = t * t * (3 - 2 * t) -- smoothstep
	local dim = Tuning.DimNear + (1 - Tuning.DimNear) * t
	return if onArt then dim * Tuning.ArtDim else dim
end

-- Eases your beam and halo toward wantedDim (local: only your screen).
function FlashlightController:_dimBeam(lamp: Attachment, origin: Vector3, hit: RaycastResult?, dt: number)
	local onArt = hit ~= nil and hit.Instance:GetAttribute("CarryId") ~= nil
	self._onArt = if onArt and hit then hit.Position else nil
	local distance = if hit then (hit.Position - origin).Magnitude else nil
	local target = wantedDim(distance, onArt)
	self._dim += (target - self._dim) * (1 - math.exp(-Tuning.DimSpeed * dt))
	local beam = lamp:FindFirstChild("Beam")
	local halo = lamp:FindFirstChild("Halo")
	if beam and beam:IsA("Light") then
		beam.Brightness = Tuning.Brightness * self._dim
	end
	if halo and halo:IsA("Light") then
		halo.Brightness = Tuning.HaloBrightness * self._dim
	end
end

-- The far light: just short of where the beam lands, aimed along it.
function FlashlightController:_placeReach(origin: Vector3, hit: RaycastResult?, alpha: number)
	if not self._reach then
		local attachment = Instance.new("Attachment")
		attachment.Name = "FlashlightReach"
		local light = Instance.new("SpotLight")
		light.Face = Enum.NormalId.Front
		light.Shadows = false
		light.Brightness = 0
		light.Color = FlashlightConfig.Color
		light.Parent = attachment
		attachment.Parent = Workspace.Terrain
		self._trove:Add(attachment)
		self._reach, self._reachLight = attachment, light
	end
	local attachment, light = self._reach :: Attachment, self._reachLight :: SpotLight
	local strength = 0
	if hit then
		local span = math.max(Tuning.ReachFull - Tuning.ReachFrom, 0.01)
		strength = math.clamp((hit.Distance - Tuning.ReachFrom) / span, 0, 1)
	end
	light.Enabled = strength > 0.01
	if not light.Enabled or not hit then
		light.Brightness = 0 -- so it jumps into place when it next lights
		return
	end
	local along = (hit.Position - origin).Unit
	local at = hit.Position - along * Tuning.ReachBack
	local want = CFrame.lookAt(at, hit.Position)
	-- Jump when it first lights; glide after, so it doesn't swim on every frame.
	attachment.WorldCFrame = if light.Brightness <= 0.01 then want else attachment.WorldCFrame:Lerp(want, alpha)
	light.Brightness = Tuning.ReachBrightness * strength
	light.Range = math.min(Tuning.ReachBack + 24, 60)
	light.Angle = Tuning.ReachAngle
end

function FlashlightController:_applyTuning()
	local lamp = self:_own()
	if not lamp then
		return
	end
	local function set(name: string, prefix: string)
		local light = lamp:FindFirstChild(name)
		if light and light:IsA("Light") then
			light.Brightness = Tuning[prefix .. "Brightness"]
			light.Range = Tuning[prefix .. "Range"]
			if light:IsA("SpotLight") then
				light.Angle = Tuning[prefix .. "Angle"]
			end
		end
	end
	set("Beam", "")
	set("Halo", "Halo")
	set("Spill", "Spill")
end

-- A click switches the torch in your hand, but never while you carry or wipe
-- a painting, and never for a click that picks one up, throws it or starts a
-- clean (the same button: CarryController:ClickTaken). The server checks again.
function FlashlightController:_click()
	local character = Players.LocalPlayer.Character
	local tool = self:_tool()
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (tool and root and tool.Parent == character) or tool:GetAttribute("Busy") then
		return
	end
	if (root:GetAttribute("CarryId") or "") ~= "" or (root:GetAttribute("Restoring") or "") ~= "" then
		return
	end
	if self._carry:ClickTaken() then
		return
	end
	tool:Activate()
end

-- A lamp streamed in or taken out: click from its torch whenever it's switched.
function FlashlightController:_addLamp(instance: Instance)
	if not instance:IsA("Attachment") or self._lamps[instance] then
		return
	end
	local lampTrove = Trove.new()
	self._lamps[instance] = lampTrove
	local tool = instance:FindFirstAncestorOfClass("Tool")
	if tool then
		lampTrove:Connect(tool:GetAttributeChangedSignal("On"), function()
			local handle = instance.Parent
			if handle and handle:IsA("BasePart") and instance:IsDescendantOf(Workspace) then
				self._audio:Play("Flashlight.Click", handle)
			end
		end)
	end
end

function FlashlightController:_removeLamp(instance: Instance)
	local lampTrove = self._lamps[instance :: Attachment]
	if lampTrove then
		self._lamps[instance :: Attachment] = nil
		lampTrove:Destroy()
	end
end

-- Shadows off on the piece you carry; back on when you let go.
function FlashlightController:_watchCarry(root: Instance)
	if not root:IsA("BasePart") then
		return
	end
	local me = Players.LocalPlayer.UserId
	local function parts(): { BasePart }
		local list = {}
		local id = root:GetAttribute("CarryId")
		local model = root:FindFirstAncestorWhichIsA("Model") or root
		for _, d in model:GetDescendants() do
			if d:IsA("BasePart") and d:GetAttribute("CarryId") == id then
				table.insert(list, d)
			end
		end
		table.insert(list, root)
		return list
	end
	local function update()
		local mine = root:GetAttribute("CarriedBy") == me
		for _, part in parts() do
			if mine and not self._held[part] and part.CastShadow then
				self._held[part] = true
				part.CastShadow = false
			elseif not mine and self._held[part] then
				self._held[part] = nil
				part.CastShadow = true
			end
		end
	end
	-- One Trove a piece, gone when the piece streams out (_unwatchCarry).
	local old = self._carried[root]
	if old then
		old:Destroy()
	end
	local trove = Trove.new()
	self._carried[root] = trove
	trove:Connect(root:GetAttributeChangedSignal("CarriedBy"), update)
	if root:GetAttribute("CarriedBy") == me then
		update()
	end
end

function FlashlightController:_unwatchCarry(root: Instance)
	local trove = self._carried[root]
	if trove then
		self._carried[root] = nil
		trove:Destroy()
	end
	-- Its parts are gone with it: forget the ones marked as in your hands.
	for part in self._held do
		if not part:IsDescendantOf(Workspace) then
			self._held[part] = nil
		end
	end
end

function FlashlightController:_drawGizmos()
	if not (DebugDraw.Enabled and DebugDraw.Aim) then
		return
	end
	Ceive.PushProperty("Color3", Color3.fromRGB(255, 230, 120))
	for lamp in self._lamps do
		if lamp.Parent then
			local cf = lamp.WorldCFrame
			Ceive.Sphere:Draw(cf, 0.2, 8, 360)
			Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * math.min(Tuning.Range, 20))
		end
	end
	if self._aimAt then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 120, 60))
		Ceive.Sphere:Draw(CFrame.new(self._aimAt), 0.35, 8, 360)
	end
	if DebugDraw.Art and self._onArt then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 80, 200))
		Ceive.Circle:Draw(CFrame.new(self._onArt), 0.8, 16, 360)
		Ceive.Text:Draw(self._onArt + Vector3.new(0, 1.2, 0), string.format("art: beam x%.2f", self._dim), 12)
	end
	local reach = self._reach
	if DebugDraw.Reach and reach and self._reachLight and self._reachLight.Enabled then
		Ceive.PushProperty("Color3", Color3.fromRGB(120, 220, 255))
		local cf = reach.WorldCFrame
		Ceive.Sphere:Draw(cf, 0.5, 8, 360)
		Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * Tuning.ReachBack)
	end
end

function FlashlightController:_drawPanel()
	local count, held = 0, 0
	for _ in self._lamps do
		count += 1
	end
	for _ in self._held do
		held += 1
	end
	Iris.Text({ string.format("%d lamps; yours %s; %d carried parts without shadows", count, if self:_own() then "fitted" else "missing", held) })
	local tool = self:_tool()
	local character = Players.LocalPlayer.Character
	Iris.Text({
		if tool
			then string.format(
				"your torch: %s, %s%s",
				if tool:GetAttribute("On") then "on" else "off",
				if character and tool.Parent == character then "in hand" else "in backpack",
				if tool:GetAttribute("Busy") then " (put away: carrying or wiping)" else ""
			)
			else "your torch: none",
	})
	if tool and character and tool.Parent == character and Iris.Button({ "Toggle (like a click)" }).clicked() then
		tool:Activate()
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Aim", "Lamp aim (yellow), aim point (orange)")
	IrisBind.Checkbox(DebugDraw, "Reach", "Reach light (cyan)")
	IrisBind.Checkbox(DebugDraw, "Art", "Beam on artwork (pink)")
	Iris.Text({ string.format("beam lands %.0f studs away; reach light %s", self._hitDistance, if self._reachLight and self._reachLight.Enabled then string.format("%.1f", self._reachLight.Brightness) else "off") })
	Iris.Text({
		string.format(
			"glare dimming: beam at %d%%%s",
			math.round(self._dim * 100),
			if self._onArt then " (on artwork)" else ""
		),
	})
	Iris.SeparatorText({ "Your lamp (local preview)" })
	local changed = false
	for _, e in TUNING do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			changed = true
		end
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in FlashlightConfig do
			Tuning[k] = v
		end
		changed = true
	end
	if changed then
		self:_applyTuning()
	end
end

function FlashlightController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._carry = Knit.GetController("CarryController")
	-- Clicks switch the torch, unless the art takes them (see _click).
	local mouse = trove:Construct(Input.Mouse)
	trove:Connect(mouse.LeftDown, function()
		self:_click()
	end)
	local gamepad = trove:Construct(Input.Gamepad)
	trove:Connect(gamepad.ButtonDown, function(button: Enum.KeyCode, processed: boolean)
		if button == Enum.KeyCode.ButtonR2 and not processed then
			self:_click()
		end
	end)
	local touch = trove:Construct(Input.Touch)
	trove:Connect(touch.TouchTapInWorld, function(_, processed: boolean)
		if not processed then
			self:_click()
		end
	end)
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.HeadLamp), function(instance)
		self:_addLamp(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.HeadLamp), function(instance)
		self:_removeLamp(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.HeadLamp) do
		self:_addLamp(instance)
	end
	trove:Add(function()
		for lamp in self._lamps do
			self:_removeLamp(lamp)
		end
	end)

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Carryable), function(root)
		self:_watchCarry(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Carryable), function(root)
		self:_unwatchCarry(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Carryable) do
		self:_watchCarry(root)
	end
	trove:Add(function()
		for root in self._carried do
			self:_unwatchCarry(root)
		end
	end)
	trove:Add(function()
		for part in self._held do
			part.CastShadow = true
		end
		table.clear(self._held)
	end)

	trove:Connect(RunService.RenderStepped, function(dt)
		self:_aim(dt)
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Flashlight", function()
		self:_drawPanel()
	end))
end

return FlashlightController
