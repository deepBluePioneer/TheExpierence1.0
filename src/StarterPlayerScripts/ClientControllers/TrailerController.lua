--!strict
--[[
	TrailerController (client, every place, dev only): plays the trailer's
	shots (TrailerService.Shots) on your camera for recording. Players never
	see it: it only starts from the debug window, which only opens in Studio
	or for DebugConfig.AllowedUserIds.

	Play all: a black countdown (start your recorder), then every shot in
	order. Each shot glides the camera through its points on a smooth curve
	(Shared/CameraPath) over its Duration with its Easing, zooming from FovStart
	to FovEnd; a shot whose Transition is "Fade" comes in through black, and
	the trailer starts and ends on black. F8 plays it all (no debug window
	needed, so nothing of it shows in a recording); Backspace stops it.
	Hooks (event driven, for code, recorders and tests):
	  StateChanged(state)        "Loading" -> "Countdown" -> "Playing" ->
	                             "Ending" -> "Idle"
	  ShotStarted(name, index)   a shot comes on screen
	  CueFired(text, shotName)   a cue is sent to the server
	mirrored on LocalPlayer attributes TrailerState, TrailerShot and
	TrailerCue ("<n> <cue text>", n counts up so repeats still change it).

	From the client command bar: LocalPlayer:SetAttribute("TrailerCommand",
	"Play") (or "Stop", or "Play:<shot name>" for one shot).

	Recording mode, while it plays: every screen UI off (your HUD, Roblox's
	menus, the debug window), the mouse cursor, proximity prompts and gizmos
	hidden, your own avatar invisible (HideCharacter), and optional letterbox
	bars. All of it goes back when it ends.

	Debug window section "Trailer": Play all / per-shot Play, Stop, Loop,
	letterbox and countdown settings, and gizmos for every shot's path and
	camera points.
]]

local Players = game:GetService("Players")
local ProximityPromptService = game:GetService("ProximityPromptService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local StarterGui = game:GetService("StarterGui")
local UserInputService = game:GetService("UserInputService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Signal = require(ReplicatedStorage.Packages.Signal)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Input = require(ReplicatedStorage.Packages.Input)
local Promise = require(ReplicatedStorage.Packages.promise)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local Config = require(ReplicatedStorage.Source.Shared.TrailerConfig)
local DebugConfig = require(ReplicatedStorage.Source.Shared.DebugConfig)
local CameraPath = require(ReplicatedStorage.Source.Shared.CameraPath)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local RENDER_NAME = "TrailerCamera"
local PRELOAD_RADIUS = 90 -- studs around each camera point whose meshes and textures load first
local SPOT_SPACING = 40 -- camera points closer than this share one streaming request
local SETTLE_QUIET = 1.5 -- seconds with nothing new streaming in before it starts
local SETTLE_MAX = 45 -- ...but never wait longer than this
local PRELOAD_BATCH = 40 -- objects per PreloadAsync call (so the bar moves)
local BATCH_TIMEOUT = 12 -- seconds one batch may take (an asset that never loads mustn't stall it)
local ART_MAX = 180 -- seconds for all the art; past this the rest is skipped
local CONTENT_CLASSES = { "MeshPart", "SpecialMesh", "Decal", "Texture", "SurfaceAppearance", "MaterialVariant", "ParticleEmitter", "Beam", "ImageLabel", "ImageButton" }
local ContentProvider = game:GetService("ContentProvider")

local function hasContent(instance: Instance): boolean
	for _, class in CONTENT_CLASSES do
		if instance:IsA(class) then
			return true
		end
	end
	return false
end

-- Loading bar: streaming, then art, then settling.
local STREAM_SHARE, ART_SHARE = 0.3, 0.65
local PLAY_KEY = Enum.KeyCode.F8
local STOP_KEY = Enum.KeyCode.Backspace

local Tuning = table.clone(Config) :: { [string]: any }
local TUNING = {
	{ "Countdown", 0, 10, 0.5 },
	{ "EndHold", 0, 5, 0.25 },
	{ "Speed", 0.1, 2, 0.05 },
	{ "LetterboxRatio", 1.5, 3, 0.01 },
}
local DebugDraw = { Enabled = false, Paths = true, Points = true, Names = true } -- (off until ticked, like every feature's)

type Shot = {
	Name: string,
	Order: number,
	Points: { CFrame },
	Duration: number,
	Easing: string,
	FovStart: number,
	FovEnd: number,
	Transition: string,
	FadeTime: number,
	Skip: boolean,
	Cues: { { At: number, Action: string, Target: string, On: boolean, Text: string } },
}
type Cue = { Shot: Shot, Path: any, Start: number, Length: number }

local TrailerController = Knit.CreateController({ Name = "TrailerController" })

local function allowed(): boolean
	if not Config.Enabled then
		return false
	end
	if Config.StudioOnly then
		return RunService:IsStudio()
	end
	return RunService:IsStudio() or table.find(DebugConfig.AllowedUserIds, Players.LocalPlayer.UserId) ~= nil
end

function TrailerController:KnitInit()
	self.StateChanged = Signal.new()
	self.ShotStarted = Signal.new()
	self.CueFired = Signal.new()
	self._state = "Idle"
	self._cueCount = 0
	self._trove = Trove.new()
	self._shots = {} :: { Shot }
	self._paths = {} :: { [Shot]: any }
	self._play = nil :: any -- the running playback's trove
	self._black = Value(0)
	self._bars = Value(0) -- letterbox bar height, pixels
	self._count = Value("")
	self._status = Value("") -- loading line
	self._progress = Value(-1) -- loading bar, 0..1 (hidden below 0)
end

---------------------------------------------------------------------------
-- Shots
---------------------------------------------------------------------------
function TrailerController:_setShots(shots: { Shot })
	self._shots = shots
	table.clear(self._paths)
	for _, shot in shots do
		self._paths[shot] = CameraPath.new(shot.Points)
	end
end

-- The timeline: each shot's start and length in trailer seconds.
function TrailerController:_cues(only: Shot?): ({ Cue }, number)
	local cues: { Cue } = {}
	local t = 0
	for _, shot in self._shots do
		if (only and shot == only) or (not only and not shot.Skip) then
			table.insert(cues, { Shot = shot, Path = self._paths[shot], Start = t, Length = shot.Duration })
			t += shot.Duration
		end
	end
	return cues, t
end

---------------------------------------------------------------------------
-- Recording mode
---------------------------------------------------------------------------
function TrailerController:_enterRecording(trove: any)
	local player = Players.LocalPlayer
	local playerGui = player:WaitForChild("PlayerGui")
	local camera = Workspace.CurrentCamera

	-- Screen UI off (the overlay is made after this, so it stays on).
	for _, gui in playerGui:GetChildren() do
		if gui:IsA("ScreenGui") and gui.Enabled then
			gui.Enabled = false
			trove:Add(function()
				gui.Enabled = true
			end)
		end
	end
	-- UI made mid-trailer (a respawn re-adds ResetOnSpawn guis): off, and on again after.
	trove:Connect(playerGui.ChildAdded, function(gui)
		if gui:IsA("ScreenGui") and gui.Name ~= "TrailerOverlay" and gui.Enabled then
			gui.Enabled = false
			trove:Add(function()
				if gui.Parent then
					gui.Enabled = true
				end
			end)
		end
	end)
	player:SetAttribute("TrailerRecording", true)
	trove:Add(function()
		player:SetAttribute("TrailerRecording", nil)
	end)
	-- Only what was on comes back (HideCoreGui keeps the chat and player list off).
	for _, kind in Enum.CoreGuiType:GetEnumItems() do
		if kind ~= Enum.CoreGuiType.All and StarterGui:GetCoreGuiEnabled(kind) then
			StarterGui:SetCoreGuiEnabled(kind, false)
			trove:Add(function()
				StarterGui:SetCoreGuiEnabled(kind, true)
			end)
		end
	end
	local mouseIcon = UserInputService.MouseIconEnabled
	UserInputService.MouseIconEnabled = false
	local prompts = ProximityPromptService.Enabled
	pcall(function()
		ProximityPromptService.Enabled = false
	end)
	local gizmos = Ceive.Enabled
	Ceive.Enabled = false
	trove:Add(function()
		UserInputService.MouseIconEnabled = mouseIcon
		pcall(function()
			ProximityPromptService.Enabled = prompts
		end)
		Ceive.Enabled = gizmos
	end)

	-- The camera is ours until the end.
	local cameraType, fov = camera.CameraType, camera.FieldOfView
	camera.CameraType = Enum.CameraType.Scriptable
	trove:Add(function()
		camera.CameraType = cameraType
		-- Your character now (you may have respawned during the trailer).
		local character = player.Character
		local humanoid = character and character:FindFirstChildOfClass("Humanoid")
		if humanoid then
			camera.CameraSubject = humanoid
		end
		camera.FieldOfView = fov
	end)

	-- Letterbox bars sized to the window.
	local function bars()
		local size = camera.ViewportSize
		local picture = size.X / math.max(Tuning.LetterboxRatio, 0.1)
		self._bars:set(if Tuning.Letterbox then math.max((size.Y - picture) / 2, 0) else 0)
	end
	bars()
	trove:Connect(camera:GetPropertyChangedSignal("ViewportSize"), bars)

	-- The overlay: black for countdowns and fades, the bars, the countdown.
	local black, barHeight, count = self._black, self._bars, self._count
	local status, progress = self._status, self._progress
	trove:Add(New("ScreenGui")({
		Name = "TrailerOverlay",
		IgnoreGuiInset = true,
		DisplayOrder = 2000,
		ResetOnSpawn = false,
		Parent = playerGui,
		[Children] = {
			New("Frame")({
				Name = "Black",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BorderSizePixel = 0,
				BackgroundTransparency = Computed(function()
					return 1 - black:get()
				end),
				ZIndex = 1,
			}),
			New("Frame")({
				Name = "BarTop",
				Size = Computed(function()
					return UDim2.new(1, 0, 0, barHeight:get())
				end),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BorderSizePixel = 0,
				ZIndex = 2,
			}),
			New("Frame")({
				Name = "BarBottom",
				AnchorPoint = Vector2.new(0, 1),
				Position = UDim2.fromScale(0, 1),
				Size = Computed(function()
					return UDim2.new(1, 0, 0, barHeight:get())
				end),
				BackgroundColor3 = Color3.new(0, 0, 0),
				BorderSizePixel = 0,
				ZIndex = 2,
			}),
			GiltStyle.Label({
				Name = "Countdown",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(400, 120),
				FontFace = GiltStyle.Fonts.Title,
				TextSize = 96,
				TextColor3 = GiltStyle.Colors.Gilt,
				Text = count,
				ZIndex = 3,
			}),
			New("Frame")({
				Name = "Loading",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromOffset(420, 70),
				BackgroundTransparency = 1,
				ZIndex = 3,
				Visible = Computed(function()
					return progress:get() >= 0
				end),
				[Children] = {
					GiltStyle.Label({
						Name = "Status",
						Size = UDim2.new(1, 0, 0, 34),
						FontFace = GiltStyle.Fonts.Italic,
						TextSize = 24,
						TextColor3 = GiltStyle.Colors.Parchment,
						Text = Computed(function()
							return string.format("%s  %d%%", status:get(), math.floor(math.clamp(progress:get(), 0, 1) * 100))
						end),
						ZIndex = 3,
					}),
					New("Frame")({
						Name = "Track",
						Position = UDim2.fromOffset(0, 44),
						Size = UDim2.new(1, 0, 0, 4),
						BackgroundColor3 = GiltStyle.Colors.Faded,
						BackgroundTransparency = 0.7,
						BorderSizePixel = 0,
						ZIndex = 3,
						[Children] = {
							New("Frame")({
								Name = "Fill",
								Size = Computed(function()
									return UDim2.fromScale(math.clamp(progress:get(), 0, 1), 1)
								end),
								BackgroundColor3 = GiltStyle.Colors.Gilt,
								BorderSizePixel = 0,
								ZIndex = 4,
							}),
						},
					}),
				},
			}),
		},
	}))
	trove:Add(function()
		black:set(0)
		count:set("")
		status:set("")
		progress:set(-1)
	end)
end

-- Your avatar out of shot (reapplied each frame: the camera scripts reset it).
local function hideCharacter()
	local character = Players.LocalPlayer.Character
	if not character then
		return
	end
	for _, d in character:GetDescendants() do
		if d:IsA("BasePart") or d:IsA("Decal") then
			d.LocalTransparencyModifier = 1
		end
	end
end

---------------------------------------------------------------------------
-- Playback
---------------------------------------------------------------------------
-- Hooks: signals plus LocalPlayer attributes (see header).
function TrailerController:_setState(state: string)
	if self._state == state then
		return
	end
	self._state = state
	Players.LocalPlayer:SetAttribute("TrailerState", state)
	self.StateChanged:Fire(state)
end

function TrailerController:_shotStarted(name: string, index: number)
	Players.LocalPlayer:SetAttribute("TrailerShot", name)
	self.ShotStarted:Fire(name, index)
end

function TrailerController:_cueFired(text: string, shotName: string)
	self._cueCount += 1
	Players.LocalPlayer:SetAttribute("TrailerCue", self._cueCount .. " " .. text)
	self.CueFired:Fire(text, shotName)
end

function TrailerController:Stop()
	local play = self._play
	if play then
		self._play = nil
		play:Destroy()
	end
	Players.LocalPlayer:SetAttribute("TrailerShot", nil)
	self:_setState("Idle")
end

-- How black the screen is at time t of a cue list (fades at Fade cuts and both ends).
local function blackAt(cues: { Cue }, total: number, t: number): number
	local amount = 0
	for i, cue in cues do
		local half = cue.Shot.FadeTime / 2
		local fadeIn = i == 1 or cue.Shot.Transition == "Fade"
		if fadeIn and half > 0 then
			-- Into black before this cue, out of it after.
			local d = math.abs(t - cue.Start)
			if d < half then
				amount = math.max(amount, 1 - d / half)
			end
		end
	end
	local last = cues[#cues]
	local half = (if last then last.Shot.FadeTime else Tuning.FadeTime) / 2
	if half > 0 and t > total - half then
		amount = math.max(amount, math.clamp((t - (total - half)) / half, 0, 1))
	end
	return math.clamp(amount, 0, 1)
end

function TrailerController:Play(only: Shot?)
	self:Stop()
	local cues, total = self:_cues(only)
	if #cues == 0 then
		warn("[Trailer] no shots to play: add shot folders to the trailer folder (tag Trailer)")
		return
	end
	local trove = Trove.new()
	self._play = trove
	self:_enterRecording(trove)
	self:_setState("Loading")
	local camera = Workspace.CurrentCamera
	local countdown = if only then 0 else Tuning.Countdown
	local waited = 0 -- real seconds of countdown so far
	local t = 0 -- trailer seconds
	local after = 0 -- real seconds of black after the end
	local shown = 0 -- index of the shot on screen (for ShotStarted)
	self._black:set(1)
	local service = Knit.GetService("TrailerService")

	-- Timed cues (doors, lights): each runs once when the trailer reaches it.
	local fired: { [string]: boolean } = {}
	local function fireDue(now: number)
		for ci, c in cues do
			for i, sc in c.Shot.Cues or {} do
				local key = ci .. ":" .. i
				if not fired[key] and c.Start + sc.At <= now then
					fired[key] = true
					service.Command:Fire("Cue", c.Shot.Name, i)
					self:_cueFired(sc.Text, c.Shot.Name)
				end
			end
		end
	end
	-- Streaming: every camera point (a few studs apart share one), held by
	-- the server for the whole trailer and loaded before the countdown.
	local spots: { Vector3 } = {}
	for _, c in cues do
		for _, cf in c.Shot.Points do
			local near = false
			for _, s in spots do
				if (s - cf.Position).Magnitude < SPOT_SPACING then
					near = true
					break
				end
			end
			if not near then
				table.insert(spots, cf.Position)
			end
		end
	end
	service.Command:Fire("Focus", spots)
	trove:Add(function()
		service.Command:Fire("Focus", {})
	end)
	fireDue(0) -- the opening shot's set-up cues, while it is still black

	local loading = true
	local settling: number? = nil -- when the settle wait began
	local lastArrival = os.clock()
	local player = Players.LocalPlayer
	self._status:set("Streaming the museum")
	self._progress:set(0)
	trove:AddPromise(Promise.each(spots, function(spot: Vector3, i: number)
		return Promise.try(function()
			player:RequestStreamAroundAsync(spot, 10)
		end)
			:catch(function() end)
			:finally(function()
				self._progress:set(STREAM_SHARE * i / #spots)
			end)
	end)
		:andThen(function()
			-- Art: what's near the shots first (so nothing pops in on camera),
			-- then everything else in the level, in batches so the bar moves.
			self._status:set("Loading the art")
			local seen: { [Instance]: boolean } = {}
			local list: { Instance } = {}
			local function add(instance: Instance)
				if seen[instance] then
					return
				end
				seen[instance] = true
				if hasContent(instance) then
					table.insert(list, instance)
				end
			end
			local params = OverlapParams.new()
			for _, spot in spots do
				for _, part in Workspace:GetPartBoundsInRadius(spot, PRELOAD_RADIUS, params) do
					add(part)
					for _, d in part:GetDescendants() do
						add(d)
					end
				end
			end
			local level = Workspace:FindFirstChild("Level")
			if level then
				for _, d in level:GetDescendants() do
					add(d)
				end
			end
			local batches: { { Instance } } = {}
			for i = 1, #list, PRELOAD_BATCH do
				table.insert(batches, table.move(list, i, math.min(i + PRELOAD_BATCH - 1, #list), 1, {}))
			end
			local started = os.clock()
			local stalled, failed = 0, 0
			return Promise.each(batches, function(batch: { Instance }, i: number)
				if os.clock() - started > ART_MAX then
					self._progress:set(STREAM_SHARE + ART_SHARE * i / #batches)
					return nil -- out of time: skip the rest
				end
				return Promise.try(function()
					game:GetService("ContentProvider"):PreloadAsync(batch, function(_, status)
						if status == Enum.AssetFetchStatus.Failure or status == Enum.AssetFetchStatus.TimedOut then
							failed += 1
						end
					end)
				end)
					:timeout(BATCH_TIMEOUT)
					:catch(function()
						stalled += 1
					end)
					:finally(function()
						self._progress:set(STREAM_SHARE + ART_SHARE * i / #batches)
					end)
			end):finally(function()
				if stalled > 0 or failed > 0 or os.clock() - started > ART_MAX then
					warn(string.format("[Trailer] art preload: %d batch(es) timed out, %d asset(s) failed, %.0fs", stalled, failed, os.clock() - started))
				end
			end)
		end)
		:finally(function()
			self._status:set("Settling")
			settling = os.clock()
			lastArrival = os.clock()
		end))
	-- Settle: wait until streaming goes quiet (late fixtures, glass, lenses).
	-- Anything with art that streams in while settling is preloaded too.
	local inFlight = 0
	trove:Connect(Workspace.DescendantAdded, function(instance: Instance)
		lastArrival = os.clock()
		if settling and loading and hasContent(instance) then
			inFlight += 1
			trove:AddPromise(Promise.try(function()
				ContentProvider:PreloadAsync({ instance })
			end)
				:timeout(BATCH_TIMEOUT)
				:catch(function() end)
				:finally(function()
					inFlight -= 1
				end))
		end
	end)

	RunService:BindToRenderStep(RENDER_NAME, Enum.RenderPriority.Camera.Value + 1, function(dt: number)
		if Tuning.HideCharacter then
			hideCharacter()
		end
		if loading and settling then
			local now = os.clock()
			local quiet = math.clamp((now - lastArrival) / SETTLE_QUIET, 0, 1)
			self._progress:set(STREAM_SHARE + ART_SHARE + (1 - STREAM_SHARE - ART_SHARE) * quiet)
			-- Done when streaming is quiet AND nothing is still downloading.
			local queued = ContentProvider.RequestQueueSize + inFlight
			if queued > 0 then
				self._status:set(string.format("Settling (%d downloads left)", queued))
			else
				self._status:set("Settling")
			end
			local done = now - lastArrival >= SETTLE_QUIET and queued == 0
			if now - settling >= SETTLE_MAX and not done then
				warn(string.format("[Trailer] started with %d downloads still queued after %ds", queued, SETTLE_MAX))
			end
			if done or now - settling >= SETTLE_MAX then
				loading = false
				self._progress:set(-1)
				self._status:set("")
				self:_setState(if countdown > 0 then "Countdown" else "Playing")
			end
		end
		if loading then
			self._black:set(1)
			local first = cues[1]
			camera.CFrame = first.Path:At(0)
			return
		end
		if waited < countdown then
			waited += dt
			self._count:set(tostring(math.max(math.ceil(countdown - waited), 1)))
			self._black:set(1)
			local first = cues[1]
			camera.CFrame = first.Path:At(0)
			camera.FieldOfView = first.Shot.FovStart
			return
		end
		self._count:set("")
		if t == 0 then
			self:_setState("Playing")
		end
		if t >= total then
			self:_setState("Ending")
			self._black:set(1)
			after += dt
			if after >= Tuning.EndHold then
				if Tuning.Loop then
					t, after = 0, 0
					table.clear(fired)
					shown = 0
					fireDue(0)
				else
					self:Stop()
				end
			end
			return
		end
		t = math.min(t + dt * Tuning.Speed, total)
		fireDue(t)
		local cue, index = cues[#cues], #cues
		for i, c in cues do
			if t < c.Start + c.Length then
				cue, index = c, i
				break
			end
		end
		if index ~= shown then
			shown = index
			self:_shotStarted(cue.Shot.Name, index)
		end
		local alpha = CameraPath.Ease((t - cue.Start) / cue.Length, cue.Shot.Easing)
		camera.CFrame = cue.Path:At(alpha)
		camera.FieldOfView = cue.Shot.FovStart + (cue.Shot.FovEnd - cue.Shot.FovStart) * alpha
		self._black:set(blackAt(cues, total, t))
	end)
	trove:Add(function()
		RunService:UnbindFromRenderStep(RENDER_NAME)
	end)
	-- A respawn mid-trailer (a threat got your idle avatar): keep rolling,
	-- keep the camera ours (the new character's camera scripts take it back).
	trove:Connect(Players.LocalPlayer.CharacterAdded, function()
		camera.CameraType = Enum.CameraType.Scriptable
	end)
end

---------------------------------------------------------------------------
-- Debug window
---------------------------------------------------------------------------
function TrailerController:_drawGizmos()
	if self._play or not (DebugDraw.Enabled and next(self._shots)) then
		return
	end
	for _, shot in self._shots do
		local path = self._paths[shot]
		if DebugDraw.Paths and path and #shot.Points > 1 then
			Ceive.PushProperty("Color3", Color3.fromRGB(90, 220, 255))
			local points = path:Sample(math.max(#shot.Points * 12, 12))
			for i = 1, #points - 1 do
				Ceive.Ray:Draw(points[i], points[i + 1])
			end
		end
		if DebugDraw.Points then
			Ceive.PushProperty("Color3", Color3.fromRGB(255, 210, 90))
			for _, cf in shot.Points do
				Ceive.Sphere:Draw(cf, 0.3, 8, 360)
				Ceive.Ray:Draw(cf.Position, cf.Position + cf.LookVector * 2.5)
			end
		end
		if DebugDraw.Names and shot.Points[1] then
			Ceive.PushProperty("Color3", Color3.new(1, 1, 1))
			Ceive.Text:Draw(shot.Points[1].Position + Vector3.new(0, 1, 0), string.format("%s (%.1fs)", shot.Name, shot.Duration), 14)
		end
	end
end

function TrailerController:_drawPanel()
	local service = Knit.GetService("TrailerService")
	local cues, total = self:_cues(nil)
	Iris.Text({ string.format("%d shots, %d in Play all, %.1fs. F8 plays all, Backspace stops", #self._shots, #cues, total / math.max(Tuning.Speed, 0.01)) })
	if #self._shots == 0 then
		Iris.Text({ "No shots yet: put CutsceneService Helper point folders inside the folder tagged Trailer." })
	end
	Iris.SameLine()
	if Iris.Button({ "Play all" }).clicked() then
		self:Play(nil)
	end
	if Iris.Button({ "Stop" }).clicked() then
		self:Stop()
	end
	if Iris.Button({ "Refresh shots" }).clicked() then
		service.Command:Fire("Refresh")
	end
	Iris.End()
	Iris.SeparatorText({ "Shots" })
	for i, shot in self._shots do
		Iris.PushId("shot_" .. i .. "_" .. shot.Name)
		Iris.SameLine()
		if Iris.Button({ "Play" }).clicked() then
			self:Play(shot)
		end
		Iris.Text({ string.format("%s  %d points  %.1fs  %s  %s  %d cues%s", shot.Name, #shot.Points, shot.Duration, shot.Easing, shot.Transition, #(shot.Cues or {}), if shot.Skip then "  (skipped)" else "") })
		Iris.End()
		Iris.PopId()
	end
	Iris.SeparatorText({ "Recording" })
	IrisBind.Checkbox(Tuning, "Letterbox", "Letterbox bars")
	IrisBind.Checkbox(Tuning, "HideCharacter", "Hide my avatar")
	IrisBind.Checkbox(Tuning, "Loop", "Loop")
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for k, v in Config do
			Tuning[k] = v
		end
	end
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Paths", "Camera paths (cyan)")
	IrisBind.Checkbox(DebugDraw, "Points", "Camera points and their aim (yellow)")
	IrisBind.Checkbox(DebugDraw, "Names", "Shot names (white)")
end

function TrailerController:KnitStart()
	if not allowed() then
		return
	end
	local trove = self._trove
	local service = Knit.GetService("TrailerService")
	trove:Add(service.Shots:Observe(function(shots: { Shot })
		self:_setShots(shots)
	end))
	local keyboard = trove:Construct(Input.Keyboard)
	trove:Connect(keyboard.KeyDown, function(key: Enum.KeyCode)
		if key == STOP_KEY and self._play then
			self:Stop()
		elseif key == PLAY_KEY then
			if self._play then
				self:Stop()
			else
				self:Play(nil)
			end
		end
	end)
	local player = Players.LocalPlayer
	trove:Connect(player:GetAttributeChangedSignal("TrailerCommand"), function()
		local command = player:GetAttribute("TrailerCommand")
		if command == nil then
			return
		end
		player:SetAttribute("TrailerCommand", nil)
		if command == "Play" then
			self:Play(nil)
		elseif command == "Stop" then
			self:Stop()
		elseif typeof(command) == "string" and string.sub(command, 1, 5) == "Play:" then
			for _, shot in self._shots do
				if shot.Name == string.sub(command, 6) then
					self:Play(shot)
				end
			end
		end
	end)
	trove:Add(function()
		self:Stop()
	end)
	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Trailer", function()
		self:_drawPanel()
	end))
end

return TrailerController
