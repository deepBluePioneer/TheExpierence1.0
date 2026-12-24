--!strict
--[[
	CarryController (client: UI, prediction hints, cosmetics, debug)

	The Carry simulation group does the carrying; this controller:
	  - draws the reticle (Fusion): a small dot that opens into a ring with a
	    "Carry" / "Throw" hint when you look at art in reach or hold a piece
	  - on touch, shows a Carry / Throw button that fires CarryAction's
	    Scriptable binding (mouse and R2 are bound directly), and a Drop button
	    (DropAction) while carrying
	  - forces prediction on for the piece under the reticle and the one you
	    carry (hung art is anchored, so the engine wouldn't predict it)
	  - plays Carry.Grab / Carry.Drop
	  - makes the piece you carry see-through, for you only (SeeThrough)
	  - draws the "Carry" debug section (F4): live tuning sent to CarryService,
	    and gizmos for the aim ray, hold point and carried piece

	  - keeps the mouse cursor hidden and locked to the centre (the reticle
	    replaces it), except while the F4 Debug window is open

	First person itself is set by CarryService (Player.CameraMode).
]]

local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

-- The Iris panel's copy of the replicated tuning (see _drawPanel).
local Shown: { [string]: any } = {}
local ServerSeen: { [string]: any } = {}
local Promise = require(ReplicatedStorage.Packages.promise)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local CarryConfig = require(ReplicatedStorage.Source.Shared.CarryConfig)
local Carry = require(ReplicatedStorage.Source.Simulation.Carry)
local Flame = require(ReplicatedStorage.Source.Simulation.Flame)

local New, Children, OnEvent, Value, Computed = Fusion.New, Fusion.Children, Fusion.OnEvent, Fusion.Value, Fusion.Computed

local SEE_THROUGH_RATE = 12 -- how fast a piece turns see-through and solid again (1/s)
local PRESS_TIME = 0.15 -- a touch press is held this long so a 30 Hz step sees it

-- Panel: key, min, max, step (values live on Workspace "Carry<Key>", set by CarryService).
local TUNING = {
	{ "Reach", 3, 30, 0.5 },
	{ "HoldDistance", 1, 12, 0.25 },
	{ "HoldSizeFactor", 0, 1.5, 0.05 },
	{ "HoldHeight", -4, 3, 0.1 },
	{ "FollowGain", 1, 40, 0.5 },
	{ "MaxSpeed", 5, 120, 1 },
	{ "TurnGain", 1, 40, 0.5 },
	{ "MaxTurn", 1, 40, 0.5 },
	{ "SeeThrough", 0, 1, 0.05 },
	{ "DropKeep", 0, 1, 0.05 },
	{ "ThrowSpeed", 0, 150, 1 },
	{ "ThrowSizeRef", 1, 20, 0.5 },
	{ "ThrowMinScale", 0, 1, 0.05 },
	{ "ThrowLift", 0, 40, 0.5 },
	{ "ThrowSpin", 0, 20, 0.5 },
	{ "MaxCarrySize", 2, 30, 0.5 },
}
local DebugDraw = {
	Enabled = false,
	Aim = true,
	Hold = true,
	Piece = true,
	Throw = true,
}
local GIZMO_GROUPS = {
	{ "Aim", "Aim ray: hit art (green) / nothing (grey)" },
	{ "Hold", "Hold point (cyan)" },
	{ "Piece", "Carried / targeted piece (yellow)" },
	{ "Throw", "Throw arc while carrying (orange)" },
}

local function fireAction(name: string, state: boolean)
	local context = Players.LocalPlayer:FindFirstChild("GameplayContext")
	local action = context and context:FindFirstChild(name)
	local binding = action and action:FindFirstChild("Scriptable")
	if binding and binding:IsA("InputBinding") then
		binding:Fire(state)
	end
end

local function localRoot(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local CarryController = Knit.CreateController({ Name = "CarryController" })

function CarryController:KnitInit()
	self._trove = Trove.new()
	self._pressing = false
	self._forced = {} :: { [BasePart]: boolean } -- parts we set to PredictionMode.On
	self._lastCarry = ""
	self._seeThrough = {} :: { [BasePart]: number } -- parts that aren't solid now, and by how much
	self._aim = nil :: { Origin: Vector3, Hit: Vector3?, Root: BasePart? }?
	self._ui = {
		Mode = Value("idle"), -- "idle" | "target" | "clean" | "busy" | "carry" | "hidden"
		Input = Value(UserInputService.PreferredInput),
	}
end

-- Parts of one piece (same CarryId under the root's model).
local function partsOf(root: BasePart): { BasePart }
	local id = root:GetAttribute("CarryId")
	local parts = {}
	for _, p in (if root.Parent then root.Parent:GetDescendants() else {}) do
		if p:IsA("BasePart") and p:GetAttribute("CarryId") == id then
			table.insert(parts, p)
		end
	end
	return parts
end

-- Keep prediction on for exactly the pieces in `wanted` (outside the simulation: allowed).
function CarryController:_predict(wanted: { BasePart })
	local keep: { [BasePart]: boolean } = {}
	for _, root in wanted do
		for _, p in partsOf(root) do
			keep[p] = true
			if not self._forced[p] then
				self._forced[p] = true
				RunService:SetPredictionMode(p, Enum.PredictionMode.On)
			end
		end
	end
	for p in self._forced do
		if not keep[p] then
			self._forced[p] = nil
			if p.Parent then
				RunService:SetPredictionMode(p, Enum.PredictionMode.Automatic)
			end
		end
	end
end

-- The piece you carry is see-through on your screen only, so you can see where
-- you're going. LocalTransparencyModifier leaves the real transparency alone.
function CarryController:_updateSeeThrough(dt: number)
	local root = localRoot()
	local carryId = root and root:GetAttribute("CarryId")
	local piece = if typeof(carryId) == "string" and carryId ~= "" then Carry.Piece(carryId) else nil
	local held: { [BasePart]: boolean } = {}
	if piece then
		for _, part in partsOf(piece.Root) do
			held[part] = true
			self._seeThrough[part] = self._seeThrough[part] or 0
		end
	end
	local blend = 1 - math.exp(-SEE_THROUGH_RATE * dt)
	for part, amount in self._seeThrough do
		local goal = if held[part] then math.clamp(Carry.Setting("SeeThrough"), 0, 1) else 0
		amount += (goal - amount) * blend
		if math.abs(goal - amount) < 0.01 then
			amount = goal
		end
		local picture = false
		for _, child in part:GetChildren() do
			if child:IsA("Decal") then -- the artwork, and the web over it
				picture = true
				child.LocalTransparencyModifier = amount
			end
		end
		-- The board behind a picture would show through it as a solid sheet: hide it.
		part.LocalTransparencyModifier = if picture and amount > 0 then 1 else amount
		self._seeThrough[part] = if amount == 0 and not held[part] then nil else amount
	end
end

function CarryController:_pressTouch(actionName: string?)
	if self._pressing then
		return
	end
	local name = actionName or "CarryAction"
	self._pressing = true
	fireAction(name, true)
	self._trove:AddPromise(Promise.delay(PRESS_TIME):finally(function()
		fireAction(name, false)
		self._pressing = false
	end))
end

function CarryController:_buildGui()
	local ui = self._ui
	local playerGui = Players.LocalPlayer:WaitForChild("PlayerGui")
	local ringSize = Computed(function()
		return if ui.Mode:get() == "idle" then UDim2.fromOffset(6, 6) else UDim2.fromOffset(22, 22)
	end)
	local hint = Computed(function()
		local mode = ui.Mode:get()
		if mode == "idle" or ui.Input:get() == Enum.PreferredInput.Touch then
			return ""
		end
		local gamepad = ui.Input:get() == Enum.PreferredInput.Gamepad
		if mode == "busy" then
			return "In use"
		elseif mode == "carry" then
			return if gamepad then "R2  Throw    L2  Drop" else "Click  Throw    Right-click  Drop"
		end
		local verb = if mode == "clean" then "Clean" else "Carry"
		return (if gamepad then "R2  " else "Click  ") .. verb
	end)
	local gui = New("ScreenGui")({
		Name = "CarryReticle",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 5,
		Enabled = Computed(function()
			return ui.Mode:get() ~= "hidden"
		end),
		Parent = playerGui,
		[Children] = {
			New("Frame")({
				Name = "Reticle",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = ringSize,
				BackgroundColor3 = Color3.fromRGB(240, 236, 226),
				BackgroundTransparency = Computed(function()
					return if ui.Mode:get() == "idle" then 0.25 else 1
				end),
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
					New("UIStroke")({
						Color = Computed(function()
							return if ui.Mode:get() == "carry" then Color3.fromRGB(255, 205, 90) else Color3.fromRGB(240, 236, 226)
						end),
						Thickness = 2,
						Transparency = Computed(function()
							return if ui.Mode:get() == "idle" then 1 else 0.1
						end),
					}),
				},
			}),
			New("TextLabel")({
				Name = "Hint",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0.5, 18),
				Size = UDim2.fromOffset(200, 22),
				BackgroundTransparency = 1,
				Font = Enum.Font.GothamMedium,
				TextSize = 15,
				TextColor3 = Color3.fromRGB(240, 236, 226),
				TextStrokeTransparency = 0.6,
				Text = hint,
			}),
			New("TextButton")({
				Name = "CarryButton",
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -150, 1, -60),
				Size = UDim2.fromOffset(96, 96),
				BackgroundColor3 = Color3.fromRGB(20, 20, 24),
				BackgroundTransparency = 0.25,
				TextColor3 = Color3.fromRGB(240, 236, 226),
				Font = Enum.Font.GothamBold,
				TextSize = 20,
				Text = Computed(function()
					local mode = ui.Mode:get()
					return if mode == "busy" then "In use" elseif mode == "carry" then "Throw" elseif mode == "clean" then "Clean" else "Carry"
				end),
				Visible = Computed(function()
					return ui.Input:get() == Enum.PreferredInput.Touch and ui.Mode:get() ~= "idle"
				end),
				[OnEvent("Activated")] = function()
					self:_pressTouch()
				end,
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
					New("UIStroke")({ Color = Color3.fromRGB(240, 236, 226), Transparency = 0.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				},
			}),
			New("TextButton")({
				Name = "DropButton",
				AnchorPoint = Vector2.new(1, 1),
				Position = UDim2.new(1, -260, 1, -60),
				Size = UDim2.fromOffset(80, 80),
				BackgroundColor3 = Color3.fromRGB(20, 20, 24),
				BackgroundTransparency = 0.25,
				TextColor3 = Color3.fromRGB(240, 236, 226),
				Font = Enum.Font.GothamBold,
				TextSize = 18,
				Text = "Drop",
				Visible = Computed(function()
					return ui.Input:get() == Enum.PreferredInput.Touch and ui.Mode:get() == "carry"
				end),
				[OnEvent("Activated")] = function()
					self:_pressTouch("DropAction")
				end,
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(1, 0) }),
					New("UIStroke")({ Color = Color3.fromRGB(240, 236, 226), Transparency = 0.5, ApplyStrokeMode = Enum.ApplyStrokeMode.Border }),
				},
			}),
		},
	})
	self._trove:Add(gui)
end

function CarryController:_onFrame()
	local root = localRoot()
	local camera = Workspace.CurrentCamera
	if root == nil or camera == nil then
		self._ui.Mode:set("idle")
		self:_predict({})
		return
	end
	local carryId = root:GetAttribute("CarryId")
	carryId = if typeof(carryId) == "string" then carryId else ""

	-- Sounds when the carried piece changes (the attribute is predicted, so this is instant).
	if carryId ~= self._lastCarry then
		local before = if self._lastCarry ~= "" then Carry.Piece(self._lastCarry) else nil
		local after = if carryId ~= "" then Carry.Piece(carryId) else nil
		if after then
			self._audio:Play("Carry.Grab", after.Root)
		elseif before then
			self._audio:Play("Carry.Drop", before.Root)
		end
		self._lastCarry = carryId
	end

	local wanted: { BasePart } = {}
	local origin = camera.CFrame.Position
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { root.Parent :: Instance }
	local hit = Workspace:Raycast(origin, camera.CFrame.LookVector * Carry.Setting("Reach"), params)
	local _, target = Carry.PieceOf(if hit then hit.Instance else nil)
	if carryId == "" and Flame.Held(root.Parent) then
		target = nil -- the button fires the flamethrower
	end
	self._aim = { Origin = origin, Hit = if hit then hit.Position else nil, Root = target }

	if carryId ~= "" then
		local piece = Carry.Piece(carryId)
		if piece then
			table.insert(wanted, piece.Root)
		end
		self._ui.Mode:set("carry")
	elseif (root:GetAttribute("Restoring") or "") ~= "" then
		self._ui.Mode:set("hidden") -- at an easel: the cloth replaces the reticle
	elseif target and target:GetAttribute("Cleaning") == true then
		self._ui.Mode:set("busy") -- another player is at that easel
	elseif target and Carry.OnEasel(target) then
		self._ui.Mode:set("clean") -- a click cleans it (RestorationController)
	elseif target and target:GetAttribute("Cleaning") ~= true and Carry.Size(target) <= Carry.Setting("MaxCarrySize") and not Carry.HeldByOther(target, target:GetAttribute("CarryId") :: string) then
		table.insert(wanted, target)
		self._ui.Mode:set("target")
	else
		self._ui.Mode:set("idle")
	end
	self:_predict(wanted)

	if DebugDraw.Enabled then
		self:_drawGizmos(camera, carryId)
	end
end

-- True when a click right now goes to the art: picking up or throwing a piece,
-- cleaning one on an easel, wiping, or a piece someone else is cleaning. The
-- flashlight ignores those clicks (FlashlightController).
function CarryController:ClickTaken(): boolean
	return self._ui.Mode:get() ~= "idle"
end

function CarryController:_drawGizmos(camera: Camera, carryId: string)
	local aim = self._aim
	if DebugDraw.Aim and aim then
		local finish = aim.Hit or (aim.Origin + camera.CFrame.LookVector * Carry.Setting("Reach"))
		Ceive.PushProperty("Color3", if aim.Root then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(140, 140, 140))
		Ceive.Ray:Draw(aim.Origin + camera.CFrame.LookVector * 0.5 - Vector3.yAxis * 0.2, finish)
	end
	local piece = if carryId ~= "" then Carry.Piece(carryId) else nil
	local root = if piece then piece.Root elseif aim then aim.Root else nil
	if DebugDraw.Hold and root then
		local hold = Carry.HoldCFrame(camera.CFrame, root)
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
		Ceive.Box:Draw(hold, Vector3.new(0.4, 0.4, 0.4), false)
		Ceive.Ray:Draw(hold.Position, hold.Position + hold.LookVector * 1.5)
	end
	if DebugDraw.Throw and piece then
		-- Where a click would send it: the same launch the sim uses, under gravity, 2 s.
		local art = piece.Root
		local scale = math.clamp(Carry.Setting("ThrowSizeRef") / math.max(Carry.Size(art), 0.1), Carry.Setting("ThrowMinScale"), 1)
		local velocity = camera.CFrame.LookVector * Carry.Setting("ThrowSpeed") * scale + Vector3.yAxis * Carry.Setting("ThrowLift")
		local gravity = Vector3.new(0, -Workspace.Gravity, 0)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 150, 40))
		local start = Carry.Center(art)
		local last = start
		for i = 1, 20 do
			local t = i * 0.1
			local point = start + velocity * t + gravity * (t * t / 2)
			Ceive.Ray:Draw(last, point)
			last = point
		end
	end
	if DebugDraw.Piece and root and root.Parent and root.Parent:IsA("Model") then
		local cf, size = root.Parent:GetBoundingBox()
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
		Ceive.Box:Draw(cf, size + Vector3.one * 0.15, false)
		Ceive.Text:Draw(cf.Position + Vector3.new(0, size.Y / 2 + 0.8, 0), string.format("%s  %.1f studs", tostring(root:GetAttribute("CarryId")), Carry.Size(root)), 14)
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string)
	Iris.PushId(key)
	local state = IrisBind.State(target, key)
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
	end
	Iris.PopId()
end

function CarryController:_drawPanel()
	local service = Knit.GetService("CarryService")
	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, entry in GIZMO_GROUPS do
		checkbox(DebugDraw, entry[1], entry[2])
	end
	Iris.SeparatorText({ "Tuning (server and clients)" })
	for _, e in TUNING do
		local key = e[1] :: string
		Iris.PushId(key)
		-- Show the server's value, but only take it when the server's value
		-- itself changes, so a drag isn't pulled back while the server catches up.
		local current = Carry.Setting(key)
		if ServerSeen[key] ~= current then
			ServerSeen[key] = current
			Shown[key] = current
		end
		local state = IrisBind.State(Shown, key)
		if Iris.SliderNum({ key, e[4], e[2], e[3] }, { number = state }).numberChanged() then
			service.SetTuning:Fire(key, state:get())
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key in CarryConfig do
			service.SetTuning:Fire(key, nil)
		end
	end
	local root = localRoot()
	Iris.Text({ "Carrying: " .. tostring(root and root:GetAttribute("CarryId") or "") })
end

function CarryController:KnitStart()
	self._audio = Knit.GetController("AudioController")
	self:_buildGui()
	self._trove:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), function()
		self._ui.Input:set(UserInputService.PreferredInput)
	end)
	self._trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_onFrame()
		self:_updateSeeThrough(dt)
	end)
	-- The cursor lock lives in CursorController (every place).
	local debugPanel = Knit.GetController("DebugPanelController")
	self._trove:Add(debugPanel:Register("Carry", function()
		self:_drawPanel()
	end))
end

return CarryController
