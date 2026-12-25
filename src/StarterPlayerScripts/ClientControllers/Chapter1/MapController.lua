--!strict
--[[
	MapController (client): the minimap you see while you hold the Map tool.

	MapService gives every character a Map Tool (tag MapTool) and sends the
	museum's floor plan (Shared/MapPlan), which is drawn here once per museum as
	one picture (Components/MapPicture, an EditableImage). While your own map is
	in your hand the plan shows in the lower right corner, north (-Z) up:

	  you             an arrow that points where you look
	  other players   a dot each in their own colour: where their character is
	                  when it is streamed in, else where the server says (Player
	                  attribute MapAt). Only players who are in (LivesState "In").
	  rooms           each one's name on its floor (MapPlan.Labels), as large as
	                  fits; the one you are in (Player attribute Room) in red

	On a touch screen it sits higher, over the jump button (PreferredInput).
	Sounds come from the map in the hand: Map.Open, Map.Close (SoundConfig).

	A published game needs "Enable Mesh / Image APIs" on in Experience Settings
	for the picture; without it the paper, your arrow and the dots still show.

	Debug window (F4) section "Map": every slider of MapConfig, live (Rate goes
	to the server), gizmos, Draw again, Print changes, Reset. Workspace attribute
	MapDebug = true switches the gizmos on without the window. A MapConfig
	slider's name as a number attribute on your Map Tool changes that for you only.

	Patterns: Knit controller; tag handler with a Trove per Tool (they come and go
	with each character); Fusion for the screen; data-driven config (Tuning, read
	every frame).
]]

local AssetService = game:GetService("AssetService")
local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local TableUtil = require(ReplicatedStorage.Packages.TableUtil)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local EggFeel = require(ReplicatedStorage.Source.Shared.EggFeel)
local MapConfig = require(ReplicatedStorage.Source.Shared.MapConfig)
local MapPlan = require(ReplicatedStorage.Source.Shared.MapPlan)
local MapPicture = require(script.Parent.Parent.Parent.Components.MapPicture)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local Tuning = TableUtil.Copy(MapConfig, true) :: any
local DebugDraw = { Enabled = false, Players = true, Bounds = true }
local GIZMO_GROUPS = {
	{ "Players", "Where the map has each other player (blue)" },
	{ "Bounds", "The plan's edges, at your feet (yellow)" },
}
local REDRAW = { Pixels = true } -- sliders that need the picture drawn again

local player = Players.LocalPlayer

type Dot = { At: any, Shown: any, Color: Color3, Gui: Instance, U: number, V: number, World: Vector3?, Fresh: boolean }

local MapController = Knit.CreateController({ Name = "MapController" })

function MapController:KnitInit()
	self._trove = Trove.new()
	self._tools = {} :: { [Instance]: any } -- a Trove for each Map Tool
	self._mine = nil :: Tool? -- your own map, while it is in your hand
	self._plan = nil :: MapPlan.Plan?
	self._image = nil :: EditableImage?
	self._pixels = 0 -- a tile, in the picture
	self._dots = {} :: { [Player]: Dot }
	self._own = setmetatable({}, { __index = Tuning }) :: any -- your tool's own numbers, over Tuning

	self._held = Value(false)
	self._picture = Value(Content.none)
	self._shape = Value(Vector2.new(2, 1)) -- the plan, tiles wide and high
	self._screen = Value(Vector2.new(1280, 720))
	self._touch = Value(false)
	self._facing = Value(0) -- degrees clockwise from north
	self._you = Value(Vector2.new(0.5, 0.5))
	self._others = Value({} :: { Instance })
	self._names = Value({} :: { Instance })
	self._room = Value("") -- the room you are in
	self._tick = Value(0) -- bumped when a number changes, so that the screen follows
end

local function rgb(c: { number }): Color3
	return Color3.fromRGB(c[1], c[2], c[3])
end

local function colorOf(other: Player): Color3
	return Color3.fromHSV((other.UserId * 0.618034) % 1, 0.7, 1)
end

-- Your own numbers: an attribute on your Map Tool named as a slider wins.
function MapController:_readOwn()
	table.clear(self._own)
	local tool = self._mine
	if tool then
		for _, e in MapConfig.Sliders do
			local value = tool:GetAttribute(e[1])
			if typeof(value) == "number" then
				self._own[e[1]] = value
			end
		end
	end
	self._tick:set(self._tick:get(false) + 1)
end

-- Whether a Map Tool of yours is in your hand, and which.
function MapController:_seeHeld()
	local held: Tool? = nil
	for tool in self._tools do
		if tool:IsA("Tool") and player.Character and tool.Parent == player.Character then
			held = tool
		end
	end
	if held == self._mine then
		return
	end
	local was = self._mine
	self._mine = held
	self._held:set(held ~= nil)
	self:_readOwn()
	local from = (held or was) :: Tool
	local handle = from:FindFirstChild("Handle")
	if handle and handle:IsA("BasePart") and handle:IsDescendantOf(Workspace) then
		self._audio:Play(if held then "Map.Open" else "Map.Close", handle)
	end
end

function MapController:_onTool(tool: Instance)
	if self._tools[tool] or not tool:IsA("Tool") then
		return
	end
	local trove = Trove.new()
	self._tools[tool] = trove
	trove:Connect(tool.AncestryChanged, function()
		self:_seeHeld()
	end)
	trove:Connect(tool.AttributeChanged, function()
		if tool == self._mine then
			self:_readOwn()
		end
	end)
	self:_seeHeld()
end

function MapController:_offTool(tool: Instance)
	local trove = self._tools[tool]
	if trove then
		self._tools[tool] = nil
		trove:Destroy()
		self:_seeHeld()
	end
end

-- The plan as a picture. Without Roblox's leave to make one, the paper stays bare.
function MapController:_draw()
	local plan = self._plan
	if self._image then
		self._image:Destroy()
		self._image = nil
	end
	self._picture:set(Content.none)
	if not plan then
		return
	end
	self._shape:set(Vector2.new(plan.Wide, plan.High))
	local pixels, wide, high = MapPicture.Size(plan, Tuning.Pixels)
	local ok, result = pcall(function()
		local image = AssetService:CreateEditableImage({ Size = Vector2.new(wide, high) })
		image:WritePixelsBuffer(Vector2.zero, Vector2.new(wide, high), MapPicture.Draw(plan, pixels, {
			Room = Tuning.Room,
			Corridor = Tuning.Corridor,
			Stairs = Tuning.Stairs,
			Wall = Tuning.Wall,
		}))
		return image
	end)
	if not ok or result == nil then
		warn("[MapController] the map's picture could not be made (Experience Settings: Enable Mesh / Image APIs): " .. tostring(result))
		return
	end
	self._image, self._pixels = result, pixels
	self._picture:set(Content.fromObject(result))
end

-- Asks the server for the museum's plan (again when another museum is ready).
function MapController:_ask()
	if self._asking then
		self._asking:cancel() -- an older answer must not come in over a newer one
	end
	self._asking = self._trove:AddPromise(self._service:GetPlan():andThen(function(packed: unknown)
		self._plan = if typeof(packed) == "buffer" then MapPlan.Unpack(packed) else nil
		self:_draw()
	end):catch(function(problem)
		warn("[MapController] no plan from the server: " .. tostring(problem))
	end))
end

function MapController:_dot(other: Player): Dot
	local dot = self._dots[other]
	if dot then
		return dot
	end
	local at, shown, color = Value(Vector2.new(0.5, 0.5)), Value(false), colorOf(other)
	local tick, own = self._tick, self._own
	local gui = New("Frame")({
		Name = other.Name,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = Computed(function()
			local p = at:get()
			return UDim2.fromScale(p.X, p.Y)
		end),
		Size = Computed(function()
			tick:get()
			return UDim2.fromOffset(own.Other, own.Other)
		end),
		BackgroundColor3 = color,
		BorderSizePixel = 0,
		Visible = shown,
		ZIndex = 2,
		[Children] = {
			New("UICorner")({ CornerRadius = UDim.new(0.5, 0) }),
			New("UIStroke")({ Color = Color3.new(0, 0, 0), Thickness = 1, Transparency = 0.3 }),
		},
	})
	dot = { At = at, Shown = shown, Color = color, Gui = gui, U = 0.5, V = 0.5, World = nil, Fresh = true }
	self._dots[other] = dot
	local list = table.clone(self._others:get(false))
	table.insert(list, gui)
	self._others:set(list)
	return dot
end

-- The rooms' names, written again when the plan, its size on screen or their numbers change.
function MapController:_name()
	local plan, size, own = self._plan, self._size:get(false), self._own
	local key = if plan then `{size.X} {own.NameLeast} {own.NameMost}` else ""
	if plan == self._named and key == self._nameKey then
		return
	end
	self._named, self._nameKey = plan, key
	for _, gui in self._names:get(false) do
		gui:Destroy()
	end
	local list = {}
	if plan then
		local room = self._room
		for _, label in MapPlan.Labels(plan, size.X / plan.Wide, own.NameLeast, own.NameMost) do
			table.insert(
				list,
				New("TextLabel")({
					Name = label.Name,
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(label.X / plan.Wide, label.Z / plan.High),
					Size = UDim2.fromOffset(label.Wide, label.High),
					BackgroundTransparency = 1,
					Text = table.concat(label.Lines, "\n"),
					TextSize = label.Size,
					LineHeight = MapPlan.Line,
					Font = Enum.Font.GothamBold,
					TextColor3 = Computed(function()
						return rgb(if room:get() == label.Name then MapConfig.YouColor else MapConfig.Wall)
					end),
					TextStrokeColor3 = rgb(MapConfig.PaperColor),
					TextStrokeTransparency = 0.3,
				})
			)
		end
	end
	self._names:set(list)
end

function MapController:_dropDot(other: Player)
	local dot = self._dots[other]
	if not dot then
		return
	end
	self._dots[other] = nil
	local list = table.clone(self._others:get(false))
	local index = table.find(list, dot.Gui)
	if index then
		table.remove(list, index)
	end
	self._others:set(list)
	dot.Gui:Destroy()
end

-- Where a player is for the map: their character if it is here, else what the server says.
local function whereIs(other: Player): Vector3?
	if other:GetAttribute("LivesState") ~= "In" then
		return nil
	end
	local character = other.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if root and root:IsA("BasePart") and root:IsDescendantOf(Workspace) then
		return root.Position
	end
	local told = other:GetAttribute("MapAt")
	return if typeof(told) == "Vector3" then told else nil
end

function MapController:_step(dt: number)
	local plan = self._plan
	if not (self._mine and plan) then
		return
	end
	self:_name()
	self._room:set(tostring(player:GetAttribute("Room")))
	local camera = Workspace.CurrentCamera
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if camera and root and root:IsA("BasePart") then
		local u, v = MapPlan.Point(plan, root.Position.X, root.Position.Z)
		self._you:set(Vector2.new(math.clamp(u, 0, 1), math.clamp(v, 0, 1)))
		local look = camera.CFrame.LookVector
		if math.abs(look.X) + math.abs(look.Z) > 1e-3 then
			self._facing:set(math.deg(math.atan2(look.X, -look.Z)))
		end
	end
	local blend = 1 - math.exp(-self._own.Ease * dt)
	for _, other in Players:GetPlayers() do
		if other == player then
			continue
		end
		local dot = self:_dot(other)
		local at = whereIs(other)
		dot.World = at
		if not at then
			dot.Shown:set(false)
			dot.Fresh = true
			continue
		end
		local u, v = MapPlan.Point(plan, at.X, at.Z)
		u, v = math.clamp(u, 0, 1), math.clamp(v, 0, 1)
		if dot.Fresh then
			dot.U, dot.V, dot.Fresh = u, v, false
		else
			dot.U += (u - dot.U) * blend
			dot.V += (v - dot.V) * blend
		end
		dot.At:set(Vector2.new(dot.U, dot.V))
		dot.Shown:set(true)
	end
end

function MapController:_drawGizmos()
	local plan = self._plan
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false and plan) then
		return
	end
	if DebugDraw.Players then
		Ceive.PushProperty("Color3", Color3.fromRGB(70, 150, 255))
		for _, dot in self._dots do
			if dot.World then
				Ceive.Sphere:Draw(CFrame.new(dot.World), 1.5, 8, 360)
			end
		end
	end
	local root = player.Character and player.Character:FindFirstChild("HumanoidRootPart")
	if DebugDraw.Bounds and root and root:IsA("BasePart") then
		local y = root.Position.Y - 2.5
		local x0, z0 = MapPlan.World(plan, 0, 0)
		local x1, z1 = MapPlan.World(plan, 1, 1)
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 225, 60))
		Ceive.Ray:Draw(Vector3.new(x0, y, z0), Vector3.new(x1, y, z0))
		Ceive.Ray:Draw(Vector3.new(x1, y, z0), Vector3.new(x1, y, z1))
		Ceive.Ray:Draw(Vector3.new(x1, y, z1), Vector3.new(x0, y, z1))
		Ceive.Ray:Draw(Vector3.new(x0, y, z1), Vector3.new(x0, y, z0))
	end
end

function MapController:_drawPanel()
	local plan = self._plan
	if plan then
		Iris.Text({ string.format("Plan: %d by %d tiles; %d floor runs, %d walls", plan.Wide, plan.High, #plan.Runs / 4, #plan.Walls / 4) })
		local image = self._image
		Iris.Text({ if image then string.format("Picture: %d by %d, %d pixels a tile", image.Size.X, image.Size.Y, self._pixels) else "Picture: none (Enable Mesh / Image APIs?)" })
	else
		Iris.Text({ "No plan: this level isn't a generated museum, or it isn't ready" })
	end
	local shown = 0
	for _, dot in self._dots do
		shown += if dot.World then 1 else 0
	end
	Iris.Text({ string.format("Map in your hand: %s; other players on it: %d", if self._mine then "yes" else "no", shown) })
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, g in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, g[1], g[2])
	end
	Iris.SeparatorText({ "Tuning" })
	for _, e in MapConfig.Sliders do
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			self:_changed(e[1])
		end
	end
	if Iris.Button({ "Draw again" }).clicked() then
		self:_ask()
	end
	if Iris.Button({ "Print changes" }).clicked() then
		print("[MapConfig]\n" .. EggFeel.Changes(MapConfig, Tuning))
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in TableUtil.Copy(MapConfig, true) :: any do
			Tuning[key] = value
		end
		for _, e in MapConfig.Sliders do
			self:_changed(e[1], true)
		end
		self:_draw()
	end
end

-- A number changed in the debug window.
function MapController:_changed(key: string, quiet: boolean?)
	self._tick:set(self._tick:get(false) + 1)
	if key == "Rate" then
		self._service.SetTuning:Fire(key, Tuning[key])
	elseif REDRAW[key] and not quiet then
		self:_draw()
	end
end

function MapController:_build(playerGui: Instance)
	local own, tick = self._own, self._tick
	local screen, shape, touch = self._screen, self._shape, self._touch
	-- The plan's size on screen: as big as both shares of the screen allow.
	local size = Computed(function()
		tick:get()
		local view, tiles = screen:get(), shape:get()
		local wide = math.min(own.Width * view.X, own.High * view.Y * tiles.X / tiles.Y)
		return Vector2.new(math.max(math.floor(wide), 8), math.max(math.floor(wide * tiles.Y / tiles.X), 8))
	end)
	self._size = size
	local look, you = self._facing, self._you
	self._trove:Add(New("ScreenGui")({
		Name = "MapHud",
		DisplayOrder = 4, -- over your arm (HeldView), under the counters and toasts
		ResetOnSpawn = false,
		Enabled = self._held,
		Parent = playerGui,
		[Children] = {
			New("Frame")({
				Name = "Paper",
				AnchorPoint = Vector2.new(1, 1),
				Position = Computed(function()
					tick:get()
					return UDim2.new(1, -own.Margin, 1, -own.Margin - (if touch:get() then own.TouchLift else 0))
				end),
				Size = Computed(function()
					local s = size:get()
					return UDim2.fromOffset(s.X + 2 * own.Pad, s.Y + 2 * own.Pad)
				end),
				BackgroundColor3 = rgb(MapConfig.PaperColor),
				BackgroundTransparency = Computed(function()
					tick:get()
					return own.Paper
				end),
				BorderSizePixel = 0,
				[Children] = {
					New("UICorner")({ CornerRadius = UDim.new(0, 4) }),
					New("UIStroke")({ Color = rgb(MapConfig.Wall), Thickness = 1, Transparency = 0.4 }),
					New("ImageLabel")({
						Name = "Plan",
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.5),
						Size = Computed(function()
							local s = size:get()
							return UDim2.fromOffset(s.X, s.Y)
						end),
						BackgroundTransparency = 1,
						ImageContent = self._picture,
						ResampleMode = Enum.ResamplerMode.Pixelated,
						[Children] = {
							New("Frame")({
								Name = "Names",
								Size = UDim2.fromScale(1, 1),
								BackgroundTransparency = 1,
								[Children] = self._names,
							}),
							New("Frame")({
								Name = "Others",
								Size = UDim2.fromScale(1, 1),
								BackgroundTransparency = 1,
								[Children] = self._others,
							}),
							New("TextLabel")({
								Name = "You",
								AnchorPoint = Vector2.new(0.5, 0.5),
								Position = Computed(function()
									local p = you:get()
									return UDim2.fromScale(p.X, p.Y)
								end),
								Size = Computed(function()
									tick:get()
									return UDim2.fromOffset(own.You, own.You)
								end),
								Rotation = look,
								BackgroundTransparency = 1,
								Text = "▲",
								TextScaled = true,
								Font = Enum.Font.GothamBold,
								TextColor3 = rgb(MapConfig.YouColor),
								TextStrokeColor3 = Color3.new(1, 1, 1),
								TextStrokeTransparency = 0.2,
								ZIndex = 3,
							}),
						},
					}),
				},
			}),
		},
	}))
end

function MapController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("MapService")
	self:_build(player:WaitForChild("PlayerGui", 30) :: Instance)

	-- The screen's size, and whether it is a touch screen.
	local function sized()
		local camera = Workspace.CurrentCamera
		if camera then
			self._screen:set(camera.ViewportSize)
		end
	end
	local sizeTrove = trove:Extend()
	local function onCamera()
		sizeTrove:Clean()
		local camera = Workspace.CurrentCamera
		if camera then
			sizeTrove:Connect(camera:GetPropertyChangedSignal("ViewportSize"), sized)
		end
		sized()
	end
	trove:Connect(Workspace:GetPropertyChangedSignal("CurrentCamera"), onCamera)
	onCamera()
	local function input()
		self._touch:set(UserInputService.PreferredInput == Enum.PreferredInput.Touch)
	end
	trove:Connect(UserInputService:GetPropertyChangedSignal("PreferredInput"), input)
	input()

	-- Your Map Tools: one for each character you get.
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.MapTool), function(tool)
		if tool:IsDescendantOf(player) or (player.Character and tool:IsDescendantOf(player.Character)) then
			self:_onTool(tool)
		end
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.MapTool), function(tool)
		self:_offTool(tool)
	end)
	for _, tool in CollectionService:GetTagged(Tags.MapTool) do
		if tool:IsDescendantOf(player) or (player.Character and tool:IsDescendantOf(player.Character)) then
			self:_onTool(tool)
		end
	end

	trove:Connect(self._service.PlanChanged, function()
		self:_ask()
	end)
	self:_ask()

	trove:Connect(Players.PlayerRemoving, function(other)
		self:_dropDot(other)
	end)
	trove:Connect(RunService.RenderStepped, function(dt: number)
		self:_step(dt)
		self:_drawGizmos()
	end)
	trove:Add(function()
		for tool in self._tools do
			self:_offTool(tool)
		end
		if self._image then
			self._image:Destroy()
		end
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Map", function()
		self:_drawPanel()
	end))
	-- Gizmos can be forced on without the panel: Workspace attribute MapDebug.
	local function fromAttribute()
		if Workspace:GetAttribute("MapDebug") == true then
			DebugDraw.Enabled = true
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("MapDebug"), fromAttribute)
	fromAttribute()
end

return MapController
