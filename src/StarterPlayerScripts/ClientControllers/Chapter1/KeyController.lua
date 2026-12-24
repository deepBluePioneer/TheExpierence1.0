--!strict
--[[
	KeyController (client): what the colored keys look like on screen.

	KeyService decides everything; this controller only:
	  - puts a sign on both faces of every locked door with a KeyId: its key's
	    shape and color, gone once it's unlocked (KeySign)
	  - gives the KeyNote a "Look closer" prompt that opens the photo large
	    (closes on a second press, or on leaving the Zone round it: NoteRange)
	  - shows a short message when a key is taken, returned, needed or used
	  - makes a revealed key bob up and down where it waits (WaitingKey)
	  - plays Key.Take where the key was, Key.Unlock and Door.Denied at the button
	    that was pressed
	  - draws the "Keys" section of the debug window (F4) and its gizmos

	The key itself is a Tool, so the hotbar shows who has it.
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Promise = require(ReplicatedStorage.Packages.promise)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)
local Zone = require(ReplicatedStorage.CustomPackages.ZoneRoot.Zone)

local Tags = require(ReplicatedStorage.Source.Tags)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local GiltStyle = require(ReplicatedStorage.Source.Shared.GiltStyle)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)

local Components = script.Parent.Parent.Parent.Components
local KeySign = require(Components.KeySign)
local WaitingKey = require(Components.WaitingKey)

local New, Children, Value, Computed = Fusion.New, Fusion.Children, Fusion.Value, Fusion.Computed

local SOUNDS = { Taken = "Key.Take", Need = "Door.Denied", Opened = "Key.Unlock" } -- by event, played where it happened

local Tuning = table.clone(KeyConfig) :: { [string]: any }
local TUNING = { -- key, min, max, step, on the server
	{ "PickupRange", 2, 20, 0.5, true },
	{ "RevealDistance", 0.5, 10, 0.25, true },
	{ "AlcoveSize", 1, 4, 0.1, true },
	{ "AlcoveDepth", 0.5, 1.7, 0.05, true },
	{ "AlcoveMaxHeight", 2, 12, 0.5, true },
	{ "LightBrightness", 0, 10, 0.1, true },
	{ "LightRange", 1, 30, 0.5, true },
	{ "BobHeight", 0, 0.5, 0.01, false },
	{ "BobTime", 0.3, 8, 0.1, false },
	{ "BobEase", 0.5, 20, 0.5, false },
	{ "ToastTime", 0.5, 15, 0.5, false },
	{ "NotePromptRange", 2, 20, 0.5, false },
	{ "NoteRange", 4, 40, 1, false },
}
local COMMANDS = { "Give", "Return", "Rehide", "Unlock", "Lock" }
local DebugDraw = { Enabled = false, Key = true, Reach = true, Doors = true, Note = true }

type Note = { Text: string, Image: string, Aspect: number, Title: string, Part: BasePart }

local KeyController = Knit.CreateController({ Name = "KeyController" })

function KeyController:KnitInit()
	self._trove = Trove.new()
	self._signs = {} :: { [Instance]: any }
	self._prompts = {} :: { [Instance]: any }
	self._waiting = {} :: { [Instance]: any }
	self._noteTrove = self._trove:Extend()
	self._message = Value("")
	self._messageColor = Value(GiltStyle.Colors.Parchment)
	self._messageTimer = self._trove:Extend()
	self._note = Value(nil :: Note?)
end

---------------------------------------------------------------------------
-- Components: one per tagged door and key
---------------------------------------------------------------------------
function KeyController:_addDoor(door: Instance)
	local def = KeyConfig.Keys[door:GetAttribute("KeyId") :: string]
	if door:IsA("BasePart") and def and not self._signs[door] then
		self._signs[door] = KeySign.new(door, def)
	end
end

function KeyController:_addKey(model: Instance)
	if model:IsA("Model") and not self._waiting[model] then
		self._waiting[model] = WaitingKey.new(model, Tuning :: any)
	end
end

---------------------------------------------------------------------------
-- The note
---------------------------------------------------------------------------
function KeyController:_addNote(note: Instance)
	if not note:IsA("BasePart") or self._prompts[note] then
		return
	end
	local trove = self._trove:Extend()
	self._prompts[note] = trove
	local function build()
		trove:Clean()
		local where = PromptLocation.Parent(note)
		local prompt = trove:Add(New("ProximityPrompt")({
			Name = "NotePrompt",
			ActionText = (where:GetAttribute("ActionText") :: string?) or "Look closer",
			ObjectText = (where:GetAttribute("ObjectText") :: string?) or "Note",
			MaxActivationDistance = Tuning.NotePromptRange,
			RequiresLineOfSight = false,
			Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton,
			Parent = where,
		}))
		trove:Connect(prompt.Triggered, function()
			self:_toggleNote(note)
		end)
		trove:Connect(note.ChildAdded, function(child: Instance)
			if child.Name == PromptLocation.Name then
				build() -- its place streamed in after the note
			end
		end)
	end
	build()
end

function KeyController:_toggleNote(note: BasePart)
	local def = KeyConfig.Keys[note:GetAttribute("KeyId") :: string]
	local image, aspect, title = note:GetAttribute("Image"), note:GetAttribute("Aspect"), note:GetAttribute("Title")
	if self._note:get() or not def or typeof(image) ~= "string" or typeof(aspect) ~= "number" then
		self:_openNote(nil)
		return
	end
	self:_openNote({
		Text = string.format("I left the %s behind this one.", def.Name),
		Image = image,
		Aspect = aspect,
		Title = if typeof(title) == "string" then title else "",
		Part = note,
	})
end

-- Opens or closes the photo. While it's open a Zone round the note closes it
-- again when you walk away.
function KeyController:_openNote(note: Note?)
	self._noteTrove:Clean()
	self._note:set(note)
	if note == nil then
		return
	end
	local area = self._noteTrove:Add(Instance.new("Part"))
	area.Name = "NoteZone"
	area.Shape = Enum.PartType.Ball
	area.Size = Vector3.one * Tuning.NoteRange * 2
	area.Position = note.Part.Position
	area.Anchored = true
	area.CanCollide = false
	area.CanTouch = false
	area.CanQuery = true -- Zone's overlap queries need it
	area.Transparency = 1
	area.Parent = Workspace
	local zone = self._noteTrove:Add(Zone.new(area), "destroy")
	-- (destroying the zone drops its connections)
	zone.localPlayerExited:Connect(function()
		self:_openNote(nil)
	end)
	self._noteTrove:Connect(Players.LocalPlayer.CharacterRemoving, function()
		self:_openNote(nil)
	end)
end

local function removed(list: { [Instance]: any }, instance: Instance)
	local item = list[instance]
	if item then
		list[instance] = nil
		item:Destroy()
	end
end

---------------------------------------------------------------------------
-- Screen
---------------------------------------------------------------------------
function KeyController:_buildGui()
	local note, ink = self._note, GiltStyle.Colors.Ink
	local function field(get: (Note) -> any, otherwise: any)
		return Computed(function()
			local open = note:get()
			return if open then get(open) else otherwise
		end)
	end
	self._trove:Add(New("ScreenGui")({
		Name = "Keys",
		ResetOnSpawn = false,
		IgnoreGuiInset = true,
		DisplayOrder = 7,
		Parent = Players.LocalPlayer:WaitForChild("PlayerGui"),
		[Children] = {
			GiltStyle.Label({
				Name = "Message",
				AnchorPoint = Vector2.new(0.5, 0),
				Position = UDim2.new(0.5, 0, 0, 56),
				Size = UDim2.new(0.9, 0, 0, 30),
				FontFace = GiltStyle.Fonts.Title,
				TextSize = 26,
				TextColor3 = self._messageColor,
				Text = self._message,
			}),
			New("Frame")({
				Name = "Note",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				Size = UDim2.fromScale(0.8, 0.72),
				BackgroundColor3 = GiltStyle.Colors.Parchment,
				Visible = Computed(function()
					return note:get() ~= nil
				end),
				[Children] = {
					New("UIAspectRatioConstraint")({ AspectRatio = 0.86 }),
					New("UICorner")({ CornerRadius = UDim.new(0, 4) }),
					New("ImageLabel")({
						Name = "Photo",
						AnchorPoint = Vector2.new(0.5, 0.5),
						Position = UDim2.fromScale(0.5, 0.4),
						Size = UDim2.fromScale(0.86, 0.7),
						BackgroundTransparency = 1,
						Image = field(function(open)
							return open.Image
						end, ""),
						[Children] = {
							New("UIAspectRatioConstraint")({
								AspectRatio = field(function(open)
									return open.Aspect
								end, 1),
							}),
						},
					}),
					GiltStyle.Label({
						Name = "Title",
						Position = UDim2.fromScale(0.05, 0.77),
						Size = UDim2.fromScale(0.9, 0.08),
						FontFace = GiltStyle.Fonts.Title,
						TextScaled = true,
						TextColor3 = ink,
						TextStrokeTransparency = 1,
						Text = field(function(open)
							return open.Title
						end, ""),
					}),
					GiltStyle.Label({
						Name = "Words",
						Position = UDim2.fromScale(0.05, 0.87),
						Size = UDim2.fromScale(0.9, 0.07),
						FontFace = GiltStyle.Fonts.Italic,
						TextScaled = true,
						TextColor3 = ink,
						TextStrokeTransparency = 1,
						Text = field(function(open)
							return open.Text
						end, ""),
					}),
				},
			}),
		},
	}))
end

function KeyController:_say(text: string, color: Color3)
	self._message:set(text)
	self._messageColor:set(color)
	self._messageTimer:Clean()
	self._messageTimer:AddPromise(Promise.delay(Tuning.ToastTime):andThen(function()
		self._message:set("")
	end))
end

function KeyController:_onEvent(kind: string, keyId: string, userId: number, at: Vector3?)
	local def = KeyConfig.Keys[keyId]
	if def == nil then
		return
	end
	local player = Players:GetPlayerByUserId(userId)
	local who = if player == Players.LocalPlayer then "You" elseif player then player.DisplayName else "Someone"
	if kind == "Taken" then
		self:_say(string.format("%s found the %s", who, def.Name), def.Color)
	elseif kind == "Returned" then
		self:_say(string.format("The %s is back behind its painting", def.Name), def.Color)
	elseif kind == "Desk" then
		self:_say(string.format("The %s is on the front desk", def.Name), def.Color)
	elseif kind == "Floor" then
		self:_say(string.format("The %s lies below its painting", def.Name), def.Color)
	elseif kind == "Need" then
		self:_say(string.format("You need the %s", def.Name), def.Color)
	elseif kind == "Opened" then
		self:_say(string.format("The %s is open", if self._state[keyId] then self._state[keyId].Opens else def.Opens), def.Color)
	end
	local sound = SOUNDS[kind]
	if sound and at then
		self._audio:Play(sound, at)
	end
end

---------------------------------------------------------------------------
-- Debug
---------------------------------------------------------------------------
function KeyController:_drawGizmos()
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	if DebugDraw.Key then
		for _, key in CollectionService:GetTagged(Tags.Key) do
			local def = KeyConfig.Keys[key:GetAttribute("KeyId") :: string]
			if key:IsA("Model") and def then
				local at = key:GetPivot()
				Ceive.PushProperty("Color3", def.Color)
				Ceive.Box:Draw(at, Vector3.new(Tuning.AlcoveSize, Tuning.AlcoveSize, Tuning.AlcoveDepth), false)
				Ceive.Text:Draw(at.Position + Vector3.new(0, 2, 0), def.Name, 14)
				if DebugDraw.Reach then
					Ceive.PushProperty("Color3", Color3.fromRGB(80, 255, 120))
					Ceive.Sphere:Draw(CFrame.new(at.Position), Tuning.PickupRange, 12, 360)
				end
			end
		end
	end
	if DebugDraw.Doors then
		for _, door in CollectionService:GetTagged(Tags.Door) do
			local def = KeyConfig.Keys[door:GetAttribute("KeyId") :: string]
			if door:IsA("BasePart") and def then
				Ceive.PushProperty("Color3", def.Color)
				Ceive.Box:Draw(door.CFrame, door.Size + Vector3.one * 0.3, false)
			end
		end
	end
	if DebugDraw.Note then
		Ceive.PushProperty("Color3", Color3.fromRGB(255, 230, 60))
		for _, note in CollectionService:GetTagged(Tags.KeyNote) do
			if note:IsA("BasePart") then
				Ceive.Sphere:Draw(CFrame.new(note.Position), Tuning.NoteRange, 12, 360)
			end
		end
	end
end

-- A value changed in the panel: the server's go to KeyService, ours apply here.
function KeyController:_tuned(name: string, onServer: boolean)
	if onServer then
		self._service.SetTuning:Fire(name, Tuning[name])
	elseif name == "NotePromptRange" then
		for note in self._prompts do
			local prompt = PromptLocation.Prompt(note)
			if prompt then
				prompt.MaxActivationDistance = Tuning.NotePromptRange
			end
		end
	end
end

function KeyController:_drawPanel()
	for id, key in self._state do
		Iris.PushId(id)
		Iris.Text({ string.format("%s: %s%s", id, key.State, if key.Holder ~= 0 then " by " .. key.Holder else "") })
		Iris.PopId()
	end
	Iris.SameLine()
	for _, name in COMMANDS do
		Iris.PushId(name)
		if Iris.Button({ name }).clicked() then
			self._service.Command:Fire(name)
		end
		Iris.PopId()
	end
	Iris.End()
	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Key", "Key and alcove (key's color)")
	IrisBind.Checkbox(DebugDraw, "Reach", "How far it can be taken from (green)")
	IrisBind.Checkbox(DebugDraw, "Note", "The note's zone (yellow)")
	IrisBind.Checkbox(DebugDraw, "Doors", "Doors it opens (key's color)")
	Iris.SeparatorText({ "Tuning (alcove sizes apply on Rehide, NoteRange on opening the note)" })
	for _, e in TUNING do
		local name = e[1] :: string
		if IrisBind.Slider(Tuning, name, name, e[2], e[3], e[4]) then
			self:_tuned(name, e[5])
		end
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, e in TUNING do
			local name = e[1] :: string
			Tuning[name] = (KeyConfig :: any)[name]
			self:_tuned(name, e[5])
		end
	end
end

function KeyController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("KeyService")
	self._state = {} :: { [string]: { State: string, Holder: number, Opens: string } }
	self:_buildGui()

	for tag, handlers in
		{
			[Tags.Door] = { Add = self._addDoor, List = self._signs },
			[Tags.KeyNote] = { Add = self._addNote, List = self._prompts },
			[Tags.Key] = { Add = self._addKey, List = self._waiting },
		} :: { [string]: any }
	do
		trove:Connect(CollectionService:GetInstanceAddedSignal(tag), function(instance: Instance)
			handlers.Add(self, instance)
		end)
		trove:Connect(CollectionService:GetInstanceRemovedSignal(tag), function(instance: Instance)
			removed(handlers.List, instance)
		end)
		for _, instance in CollectionService:GetTagged(tag) do
			handlers.Add(self, instance)
		end
	end

	self._service.State:Observe(function(state)
		self._state = state
	end)
	trove:Connect(self._service.Event, function(...)
		self:_onEvent(...)
	end)
	trove:Connect(RunService.RenderStepped, function(dt: number)
		for _, key in self._waiting do
			key:Step(dt)
		end
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Keys", function()
		self:_drawPanel()
	end))
end

function KeyController:Destroy()
	self._trove:Destroy()
end

return KeyController
