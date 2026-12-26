--!strict
--[[
	RestorationController (client, Chapter 1): the restoration as a player sees
	it (RestorationService runs the rules).

	  - a WebCover on every painting (Tags.Carryable) that is streamed in
	  - the easel view (WipeView) while HumanoidRootPart.Restoring names an
	    easel: strokes are drawn at once and sent in batches (Wipe)
	  - a click on a webbed painting standing on an easel asks to clean it
	  - markers on the nearest free easel and on a clean painting's place, which
	    also shows a highlighted ghost of it (HangSpot)
	  - the screen (RestorationHud): counter, label, toasts, results
	  - a shine on a painting the moment it's wiped clean (CleanShine)
	  - sounds: Restore.* from the painting, Ui.Results from the elevator

	Debug window (F4) section "Restoration".
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Timer = require(ReplicatedStorage.Packages.timer)
local Promise = require(ReplicatedStorage.Packages.promise)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Tags = require(ReplicatedStorage.Source.Tags)
local Config = require(ReplicatedStorage.Source.Shared.RestorationConfig)
local ArtFee = require(ReplicatedStorage.Source.Shared.ArtFee)
local EaselZone = require(ReplicatedStorage.Source.Shared.EaselZone)
local RoomName = require(ReplicatedStorage.Source.Shared.RoomName)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local Carry = require(ReplicatedStorage.Source.Simulation.Carry)

local Components = script.Parent.Parent.Parent.Components
local WebImages = require(Components.WebImages)
local WebCover = require(Components.WebCover)
local WipeView = require(Components.WipeView)
local CleanShine = require(Components.CleanShine)
local HangSpot = require(Components.HangSpot)
local RestorationHud = require(Components.RestorationHud)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local SEND_STEP = 0.1 -- seconds between Wipe messages
local MAX_NUMBERS = Config.WipeNumbers -- the most one message may hold (RestorationService)
local REFRESH = 0.1 -- seconds between looks at markers and the label

local Tuning = table.clone(Config) :: { [string]: any }
local DebugDraw = { Enabled = false, Easels = true, Places = true, Webbed = false }
-- key, min, max, step, server too
local TUNING = {
	{ "BrushRadius", 0.03, 0.4, 0.01, true },
	{ "CleanShare", 0.3, 1, 0.01, true },
	{ "WipeSpeed", 1, 60, 1, true },
	{ "CleanPause", 0, 6, 0.1, true },
	{ "EaselZoneWidth", 2, 24, 0.5, true },
	{ "EaselZoneHeight", 2, 24, 0.5, true },
	{ "WallCatch", 0, 15, 0.25, true },
	{ "CatchTime", 0.5, 10, 0.25, true },
	{ "StepAway", 1, 12, 0.5, true },
	{ "FadeTime", 0.2, 10, 0.1, true },
	{ "ResultsTime", 3, 120, 1, true },
	{ "ReturnRetry", 5, 60, 1, true },
	{ "AllDonePause", 0, 30, 0.5, true },
	{ "ToastTime", 0.5, 10, 0.25, false },
	{ "PlacePulse", 0.2, 5, 0.1, false },
	{ "PlaceFill", 0, 1, 0.05, false },
	{ "ViewMargin", 1, 2, 0.05, false },
	{ "ViewTime", 0, 2, 0.05, false },
	{ "StickSpeed", 0.2, 4, 0.1, false },
}

type Session = { Root: BasePart, Canvas: BasePart, View: any, From: Vector3, Trove: any }

local RestorationController = Knit.CreateController({ Name = "RestorationController" })

function RestorationController:KnitInit()
	self._trove = Trove.new()
	self._covers = {} :: { [Instance]: any }
	self._images = nil :: { EditableImage }?
	self._session = nil :: Session?
	self._pressed = false -- the carry button, last frame
	self._carrying = false -- hands full, last frame
	self._pending = {} :: { number } -- points waiting to be sent
	self._wipeLoop = nil :: any
	self._marker = {
		Title = Value(""), -- "" = hidden
		Detail = Value(""),
		Color = Value(GiltStyle.Colors.Gilt),
		Attachment = nil :: Attachment?,
	}
	self._hang = nil :: any -- HangSpot: where the painting in hand goes
end

local function localRoot(): BasePart?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The painting in this player's hands.
local function carried(): BasePart?
	local root = localRoot()
	local id = root and root:GetAttribute("CarryId")
	local piece = if typeof(id) == "string" and id ~= "" then Carry.Piece(id) else nil
	return if piece then piece.Root else nil
end

local function text(instance: Instance, key: string, otherwise: string): string
	local value = instance:GetAttribute(key)
	return if typeof(value) == "string" and value ~= "" then value else otherwise
end

-- What is written on the screen (HelmetController takes the counter over).
function RestorationController:Hud(): any
	return self._hud
end

---------------------------------------------------------------------------
-- Covers
---------------------------------------------------------------------------
function RestorationController:_addCover(root: Instance)
	if not root:IsA("BasePart") or self._covers[root] then
		return
	end
	local cover = WebCover.new(root, self._images, Tuning.WebResolution)
	self._covers[root] = cover
	cover:Watch("Web", function()
		if root:GetAttribute("Web") == "Clean" then
			self._audio:Play("Restore.Clean", root)
			if cover.Canvas then
				cover:Add(CleanShine.Play(cover.Canvas, Tuning.CleanPause))
			end
		end
	end)
	cover:Watch("EaselId", function()
		if text(root, "EaselId", "") ~= "" then
			self._audio:Play("Restore.Place", root)
		end
	end)
end

function RestorationController:_removeCover(root: Instance)
	local cover = self._covers[root]
	if cover then
		self._covers[root] = nil
		cover:Destroy()
	end
end

---------------------------------------------------------------------------
-- Cleaning
---------------------------------------------------------------------------
function RestorationController:_send()
	if #self._pending >= 2 then
		self._service.Wipe:Fire(self._pending)
	end
	self._pending = {}
end

function RestorationController:_stroke(root: BasePart, ax: number, ay: number, bx: number, by: number)
	if root:GetAttribute("Web") ~= "Webbed" then
		return
	end
	local cover = self._covers[root]
	if cover then
		cover:Wipe(ax, ay, bx, by, Tuning.BrushRadius)
	end
	local pending = self._pending
	local n = #pending
	if ax == bx and ay == by then
		-- A new stroke (the cloth just touched down): never joined to the last one.
		self:_send()
		self._pending = { ax, ay }
		return
	end
	if n == 0 or pending[n - 1] ~= ax or pending[n] ~= ay then
		self:_send()
		self._pending = { ax, ay }
	end
	table.insert(self._pending, bx)
	table.insert(self._pending, by)
	if #self._pending >= MAX_NUMBERS then
		self:_send()
	end
end

function RestorationController:_open(easelId: string)
	self:_close()
	local root: BasePart? = nil
	for _, easel in CollectionService:GetTagged(Tags.Easel) do
		if easel:GetAttribute("EaselId") == easelId then
			local piece = Carry.Piece(text(easel, "ArtId", ""))
			root = if piece then piece.Root else nil
		end
	end
	local canvas = root and root.Parent and root.Parent:FindFirstChild("Canvas", true)
	local hrp = localRoot()
	if not (root and hrp and canvas and canvas:IsA("BasePart")) then
		self._service.StepBack:Fire()
		return
	end
	local trove = self._trove:Extend()
	local view = trove:Add(WipeView.new({
		Canvas = canvas,
		Tuning = Tuning,
		OnStroke = function(ax, ay, bx, by)
			self:_stroke(root, ax, ay, bx, by)
		end,
		OnLeave = function()
			self:_stepBack()
		end,
	}))
	trove:Add(self._cursor:Free("Restoring"))
	local timer = trove:Add(Timer.new(SEND_STEP))
	trove:Connect(timer.Tick, function()
		self:_send()
	end)
	timer:Start()
	self._wipeLoop = self._audio:Loop("Restore.Wipe", canvas, 0)
	trove:Add(function()
		if self._wipeLoop then
			self._wipeLoop:Stop(0.2)
			self._wipeLoop = nil
		end
	end)
	self._session = { Root = root, Canvas = canvas, View = view, From = hrp.Position, Trove = trove }
end

function RestorationController:_close()
	local session = self._session
	if session == nil then
		return
	end
	self._session = nil
	self:_send()
	session.Trove:Destroy()
	self._hud.Cleaning:set(nil)
	self._hud.Pointer:set(nil)
	-- Once the last strokes have had time to come back, show what the server has.
	self._trove:AddPromise(Promise.delay(1.5):andThen(function()
		local cover = self._covers[session.Root]
		if cover and (self._session == nil or self._session.Root ~= session.Root) then
			cover:Reconcile()
		end
	end))
end

function RestorationController:_stepBack()
	self:_close()
	self._service.StepBack:Fire()
end

-- Watch this character for the server putting it at an easel or taking it away.
function RestorationController:_onCharacter(character: Model)
	local trove = self._characterTrove
	trove:Clean()
	self:_close()
	trove:AddPromise(Promise.new(function(resolve)
		resolve(character:WaitForChild("HumanoidRootPart", 30))
	end):andThen(function(root: BasePart?)
		if root == nil or character.Parent == nil then
			return
		end
		local function onRestoring()
			local easelId = text(root, "Restoring", "")
			if easelId ~= "" then
				self:_open(easelId)
			else
				self:_close()
			end
		end
		trove:Connect(root:GetAttributeChangedSignal("Restoring"), onRestoring)
		onRestoring()
	end))
end

-- The carry button, pressed with empty hands at a webbed painting on an easel: clean it.
function RestorationController:_click()
	local hrp = localRoot()
	local pressed = hrp ~= nil and hrp:GetAttribute("CarryWasHeld") == true
	local wasPressed, wasCarrying = self._pressed, self._carrying
	self._pressed, self._carrying = pressed, carried() ~= nil
	local camera = Workspace.CurrentCamera
	if not pressed or wasPressed or wasCarrying or self._session or hrp == nil or camera == nil then
		return
	end
	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Exclude
	params.FilterDescendantsInstances = { hrp.Parent :: Instance }
	local hit = Workspace:Raycast(camera.CFrame.Position, camera.CFrame.LookVector * Carry.Setting("Reach"), params)
	local id, aimed = Carry.PieceOf(if hit then hit.Instance else nil)
	if aimed and Carry.OnEasel(aimed) and aimed:GetAttribute("Cleaning") ~= true then
		self._service.Clean:Fire(id)
	end
end

function RestorationController:_onFrame()
	self:_click()
	local session = self._session
	if session then
		local hrp = localRoot()
		if hrp == nil or (hrp.Position - session.From).Magnitude > Tuning.StepAway then
			self:_stepBack()
		else
			local webbed = session.Root:GetAttribute("Web") == "Webbed"
			self._hud.Cleaning:set(if webbed then "Wiping" else "Clean")
			self._hud.Pointer:set(if webbed then session.View.Pointer:get() else nil)
			self._hud.Radius:set(session.View.Radius:get())
			if self._wipeLoop then
				self._wipeLoop:SetVolume(if webbed and session.View.Wiping then 1 else 0, 0.1)
			end
		end
	end
	if self._hang then
		self._hang:Step(time())
	end
	self:_drawGizmos()
end

---------------------------------------------------------------------------
-- Markers
---------------------------------------------------------------------------
-- A painting's canvas place on the wall.
local function placeOf(root: BasePart): CFrame?
	local home = root:GetAttribute("HomeCFrame")
	local canvas = root.Parent and root.Parent:FindFirstChild("Canvas", true)
	if typeof(home) ~= "CFrame" or not (canvas and canvas:IsA("BasePart")) then
		return nil
	end
	return home * root.CFrame:ToObjectSpace(canvas.CFrame)
end

-- The results screen's countdown, from the server's clock.
function RestorationController:_countDown()
	local ends = Workspace:GetAttribute("FlowStateEnds")
	if Workspace:GetAttribute("FlowState") == "Results" and typeof(ends) == "number" then
		self._hud.ReturnIn:set(math.max(math.ceil(ends - Workspace:GetServerTimeNow()), 0))
	end
end

function RestorationController:_refresh()
	self:_countDown()
	local hrp = localRoot()
	local play = Workspace:GetAttribute("FlowState") == "Play"
	local cleaning = self._session ~= nil
	local art = carried()
	local webbed = art ~= nil and art:GetAttribute("Web") == "Webbed"
	-- (a painting with a key waiting behind it can't go back yet: no marker for its place)
	local clean = art ~= nil and art:GetAttribute("Web") == "Clean" and art:GetAttribute("HidesKey") ~= true
	local here = if hrp then hrp.Position else Vector3.zero

	-- The nearest empty easel is where a webbed painting goes.
	local nearest: BasePart?, nearestAt = nil, math.huge
	for _, easel in CollectionService:GetTagged(Tags.Easel) do
		if not easel:IsA("BasePart") then
			continue
		end
		if webbed and text(easel, "ArtId", "") == "" then
			local distance = (easel.Position - here).Magnitude
			if distance < nearestAt then
				nearest, nearestAt = easel, distance
			end
		end
	end
	-- Places on the wall: only the one for the clean painting in hand.
	local place: BasePart? = nil
	for _, spot in CollectionService:GetTagged(Tags.PaintingSpot) do
		local mine = clean and art ~= nil and spot:GetAttribute("ArtId") == art:GetAttribute("CarryId")
		if mine and spot:IsA("BasePart") then
			place = spot
		end
	end
	if (if self._hang then self._hang.Spot else nil) ~= place then
		if self._hang then
			self._hang:Destroy()
			self._hang = nil
		end
		if place and art then
			self._hang = HangSpot.new(place, art, Tuning :: any)
		end
	end

	-- The marker: where to take what you're carrying.
	local target: Vector3? = nil
	local title, detail, color = "", "", GiltStyle.Colors.Gilt
	if play and Tuning.ShowMarkers and not cleaning and art then
		if clean then
			local at = placeOf(art)
			if at then
				local top = if place then place.Size.Y / 2 else 0
				target = at.Position + Vector3.new(0, top + 0.6, 0) -- over the place, not across it
				title, detail, color = "HANG IT HERE", RoomName(text(art, "HomeRoom", "Museum")), Tuning.PlaceColor
			end
		elseif nearest then
			target, title = nearest.Position + Vector3.new(0, 7, 0), "EASEL"
		end
	end
	local attachment = self._marker.Attachment
	if attachment and target then
		attachment.WorldPosition = target
		local distance = string.format("%d studs", math.round((target - here).Magnitude))
		detail = if detail == "" then distance else detail .. "  \u{00B7}  " .. distance
	end
	for key, value in { Title = title, Detail = detail, Color = color } :: { [string]: any } do
		if self._marker[key]:get() ~= value then
			self._marker[key]:set(value)
		end
	end

	local session = self._session
	local cover = session and self._covers[session.Root]
	if cover then
		cover:Settle()
	end
	self:_label()
end

-- The label of the painting you're cleaning, only while you're at its easel.
function RestorationController:_label()
	local hover = self._hud.Hover
	local root = if self._session then self._session.Root else nil
	if root == nil or root:GetAttribute("Web") == nil then
		if hover:get() ~= nil then
			hover:set(nil)
		end
		return
	end
	local clean = root:GetAttribute("Web") ~= "Webbed"
	local title = text(root, "Title", "Untitled")
	local fee = root:GetAttribute("Fee")
	local note = (if clean then "Clean" else "Webbed")
		.. (if typeof(fee) == "number" then "  " .. ArtFee.Format(fee) else "")
	local current = hover:get()
	if current == nil or current.Title ~= title or current.Note ~= note then
		hover:set({ Title = title, Artist = text(root, "Artist", "Unknown artist"), Note = note, Clean = clean })
	end
end

function RestorationController:_buildMarkers()
	local attachment = self._trove:Add(Instance.new("Attachment"))
	attachment.Name = "RestorationMarker"
	attachment.Parent = Workspace.Terrain
	self._marker.Attachment = attachment
	local marker = self._marker
	self._trove:Add(New("BillboardGui")({
		Name = "RestorationMarker",
		Adornee = attachment,
		AlwaysOnTop = true,
		Size = UDim2.fromOffset(320, 64),
		SizeOffset = Vector2.new(0, 0.5), -- stands on its point
		LightInfluence = 0,
		ResetOnSpawn = false,
		Enabled = Computed(function()
			return marker.Title:get() ~= ""
		end),
		Parent = self._hud.Gui,
		[Children] = {
			GiltStyle.Label({
				Name = "Title",
				Size = UDim2.fromScale(1, 0.6),
				FontFace = GiltStyle.Fonts.Title,
				TextSize = 30,
				TextColor3 = marker.Color,
				TextStrokeTransparency = 0,
				Text = marker.Title,
			}),
			GiltStyle.Label({
				Name = "Detail",
				Position = UDim2.fromScale(0, 0.6),
				Size = UDim2.fromScale(1, 0.4),
				TextSize = 20,
				TextStrokeTransparency = 0.1,
				Text = marker.Detail,
			}),
		},
	}))
end

---------------------------------------------------------------------------
-- Debug window
---------------------------------------------------------------------------
function RestorationController:_drawPanel()
	local service = self._service
	local images = 0
	for _, cover in self._covers do
		if cover._image then
			images += 1
		end
	end
	Iris.Text({
		string.format(
			"%s of %s restored, fees %s",
			tostring(Workspace:GetAttribute("RestoredCount")),
			tostring(Workspace:GetAttribute("RestoreTotal")),
			ArtFee.Format(Workspace:GetAttribute("RestoreFees") or 0)
		),
	})
	Iris.Text({
		string.format(
			"webs drawn: %s, part-cleaned images held: %d",
			if self._images then "yes" else "NO (Mesh / Image APIs off)",
			images
		),
	})
	Iris.SameLine()
	for _, entry in { { "CleanMine", "Clean mine" }, { "RestoreMine", "Restore mine" }, { "RestoreTen", "Restore 10" } } do
		Iris.PushId(entry[1])
		if Iris.Button({ entry[2] }).clicked() then
			service.Command:Fire(entry[1])
		end
		Iris.PopId()
	end
	if Iris.Button({ "End the night" }).clicked() then
		Knit.GetService("GameFlowService").Command:Fire("Depart")
	end
	Iris.End()
	Iris.SeparatorText({ "Tuning" })
	for _, e in TUNING do
		Iris.PushId(e[1])
		if IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4]) then
			if e[5] then
				service.SetTuning:Fire(e[1], Tuning[e[1]])
			end
			if e[1] == "FadeTime" then
				self._hud:SetFadeTime(Tuning.FadeTime)
			end
		end
		Iris.PopId()
	end
	IrisBind.Checkbox(Tuning, "ShowMarkers", "Markers on easels and places")
	IrisBind.Push("PlaceColor")
	Iris.InputColor3({ "PlaceColor" }, { color = IrisBind.State(Tuning, "PlaceColor") })
	IrisBind.Pop()
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Config :: any do
			Tuning[k] = v
		end
		self._hud:SetFadeTime(Tuning.FadeTime)
		for _, e in TUNING do
			if e[5] then
				service.SetTuning:Fire(e[1], Tuning[e[1]])
			end
		end
	end
	Iris.SeparatorText({ "Saved data (DataService)" })
	if Iris.Button({ "Saved cash +$1,000" }).clicked() then
		service.Command:Fire("AddSavedCash")
	end
	if Iris.Button({ "Reset saved cash" }).clicked() then
		service.Command:Fire("ResetSavedCash")
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Easels", "Easels and their zones: empty (green) / in use (orange)")
	IrisBind.Checkbox(DebugDraw, "Places", "Empty places on the walls (yellow)")
	IrisBind.Checkbox(DebugDraw, "Webbed", "Webbed paintings within 40 studs (white)")
end

function RestorationController:_drawGizmos()
	if not DebugDraw.Enabled or Ceive.Enabled == false then
		return
	end
	if DebugDraw.Easels then
		for _, easel in CollectionService:GetTagged(Tags.Easel) do
			if easel:IsA("BasePart") then
				Ceive.PushProperty(
					"Color3",
					if text(easel, "ArtId", "") == ""
						then Color3.fromRGB(90, 230, 120)
						else Color3.fromRGB(255, 150, 40)
				)
				Ceive.Ray:Draw(easel.Position, easel.Position + easel.CFrame.LookVector * 4)
				local box, size = EaselZone.Box(easel, Tuning.EaselZoneWidth, Tuning.EaselZoneHeight)
				Ceive.Box:Draw(box, size, false)
				Ceive.Text:Draw(easel.Position + Vector3.new(0, 8, 0), text(easel, "EaselId", "?"), 14)
			end
		end
	end
	if DebugDraw.Places then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 220, 60))
		for _, spot in CollectionService:GetTagged(Tags.PaintingSpot) do
			if spot:IsA("BasePart") then
				Ceive.Box:Draw(spot.CFrame, spot.Size, false)
			end
		end
	end
	local camera = Workspace.CurrentCamera
	if DebugDraw.Webbed and camera then
		Ceive.PushProperty("Color3", Color3.fromRGB(235, 235, 235))
		for root, cover in self._covers do
			if
				cover.Canvas
				and root:GetAttribute("Web") == "Webbed"
				and (cover.Canvas.Position - camera.CFrame.Position).Magnitude < 40
			then
				Ceive.Box:Draw(cover.Canvas.CFrame, cover.Canvas.Size + Vector3.one * 0.1, false)
			end
		end
	end
end

---------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------
function RestorationController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._cursor = Knit.GetController("CursorController")
	self._service = Knit.GetService("RestorationService")
	self._characterTrove = trove:Extend()
	self._hud = trove:Add(RestorationHud.new(Tuning.FadeTime))
	self:_buildMarkers()

	self._images = WebImages.New(Tuning.WebResolution, Tuning.WebHaze)
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Carryable), function(root)
		self:_addCover(root)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Carryable), function(root)
		self:_removeCover(root)
	end)
	for _, root in CollectionService:GetTagged(Tags.Carryable) do
		self:_addCover(root)
	end

	local player = Players.LocalPlayer
	trove:Connect(player.CharacterAdded, function(character)
		self:_onCharacter(character)
	end)
	if player.Character then
		self:_onCharacter(player.Character)
	end

	local function sync()
		self._hud.Restored:set(Workspace:GetAttribute("RestoredCount") or 0)
		self._hud.Total:set(Workspace:GetAttribute("RestoreTotal") or 0)
	end
	for _, key in { "RestoredCount", "RestoreTotal" } do
		trove:Connect(Workspace:GetAttributeChangedSignal(key), sync)
	end
	sync()
	local function onState()
		local state = Workspace:GetAttribute("FlowState") or "Gathering"
		self._hud.State:set(state)
		local leaving = state == "Departing" or state == "Results"
		self._hud.Black:set(if leaving then 0 else 1)
		if leaving and self._session then
			self:_stepBack()
		end
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("FlowState"), onState)
	onState()

	trove:Add(self._service.Restored:Connect(function(userId: number, title: string, fee: number, at: Vector3)
		self._hud:Toast(userId, title, fee, Tuning.ToastTime)
		self._audio:Play("Restore.Hang", at)
	end))
	trove:Add(self._service.Results:Connect(function(results)
		self:_countDown()
		self._hud:ShowResults(results)
		local cab = CollectionService:GetTagged(Tags.Elevator)[1]
		if cab then
			self._audio:Play("Ui.Results", cab)
		end
	end))

	trove:Connect(RunService.RenderStepped, function()
		self:_onFrame()
	end)
	local timer = trove:Add(Timer.new(REFRESH))
	trove:Connect(timer.Tick, function()
		self:_refresh()
	end)
	timer:StartNow()
	trove:Add(Knit.GetController("DebugPanelController"):Register("Restoration", function()
		self:_drawPanel()
	end))
end

function RestorationController:Destroy()
	if self._hang then
		self._hang:Destroy()
	end
	self._trove:Destroy()
end

return RestorationController
