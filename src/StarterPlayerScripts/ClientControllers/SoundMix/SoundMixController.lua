--!strict
--[[
	SoundMixController (client, SoundMix place only): the stands you walk up to
	and the Mixer window.

	Stands (tag SoundStand): the prompt plays the stand's sound from its Speaker
	part, so distance is real, and selects it in the Mixer. The sign's Status
	label shows "No sound yet", "Playing", "Changed"...

	Mixer (Iris window, open from the start; F4 hides it): the draft (saved by
	itself; Publish, Revert, Undo), the selected sound's settings and candidates,
	scenes (SoundScenes) and the list of every sound. The values themselves live
	in AudioController, which sends changes to SoundMixService's draft.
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
local Fusion = require(ReplicatedStorage.CustomPackages.FusionRoot.Fusion)

local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local SoundConfig = require(ReplicatedStorage.Source.Shared.SoundConfig)
local MixerConfig = require(ReplicatedStorage.Source.Shared.SoundMixConfig).Mixer
local Rules = require(ReplicatedStorage.Source.Shared.SoundMixRules)
local SoundScenes = require(ReplicatedStorage.Source.Shared.SoundScenes)
local Tags = require(ReplicatedStorage.Source.Tags)

local New, Hydrate, Value, OnEvent = Fusion.New, Fusion.Hydrate, Fusion.Value, Fusion.OnEvent

local Tuning = table.clone(MixerConfig) :: { [string]: number }
local TUNING = { -- key, label, min, max, step
	{ "RepeatGap", "Repeat every (s)", 0.2, 10, 0.1 },
	{ "StopFade", "Fade when stopped (s)", 0, 3, 0.1 },
	{ "SceneFade", "Scene fade when stopped (s)", 0, 5, 0.1 },
}
local DebugDraw = { Enabled = true, Min = true, Max = true } -- the selected stand's rings

type Stand = { Key: string, Speaker: BasePart, Trove: any, Status: any, Action: any }
type Playing = { Handle: any?, At: any, Repeat: boolean, Next: number }

local SoundMixController = Knit.CreateController({ Name = "SoundMixController" })

local KEYS: { string } = {}
for key in SoundConfig.Sounds do
	table.insert(KEYS, key)
end
table.sort(KEYS)

function SoundMixController:KnitInit()
	self._trove = Trove.new()
	self._stands = {} :: { [Instance]: Stand }
	self._playing = {} :: { [string]: Playing }
	self._selected = ""
	self._random = Random.new()
	self._scene = nil :: any -- { Scene, Handles, Shots }
	self._confirm = "" -- "Publish" | "Revert" | "Undo" while asking
	self._message = ""
	self._view = {
		Search = "",
		Paste = "",
		Missing = false,
		Changed = false,
		FromStand = false, -- the Mixer's Play uses the stand, not a spot in front of you
		Repeat = false,
		Bus = 0, -- 0 = all, otherwise an index into SoundConfig.Buses
	}
end

---------------------------------------------------------------------------
-- Playing
---------------------------------------------------------------------------
local function inFrontOfCamera(): Vector3
	local camera = Workspace.CurrentCamera
	return if camera then camera.CFrame.Position + camera.CFrame.LookVector * 10 else Vector3.zero
end

function SoundMixController:_standOf(key: string): Stand?
	for _, stand in self._stands do
		if stand.Key == key then
			return stand
		end
	end
	return nil
end

function SoundMixController:IsPlaying(key: string): boolean
	return self._playing[key] ~= nil
end

function SoundMixController:Stop(key: string)
	local playing = self._playing[key]
	if playing then
		self._playing[key] = nil
		if playing.Handle then
			playing.Handle:Stop(Tuning.StopFade)
		end
	end
end

function SoundMixController:StopAll(except: string?)
	for _, key in KEYS do
		if key ~= except then
			self:Stop(key)
		end
	end
	self:StopScene()
end

-- Loops (and repeated one-shots) play until stopped; other one-shots play once.
function SoundMixController:PlayKey(key: string, at: any)
	local entry = self._audio:Entry(key)
	if entry == nil then
		return
	end
	self:Stop(key)
	if entry.Loop then
		self._playing[key] = { Handle = self._audio:Loop(key, at, 1), At = at, Repeat = false, Next = 0 }
		return
	end
	self._audio:Play(key, at, { Force = true })
	if self._view.Repeat then
		self._playing[key] = { At = at, Repeat = true, Next = time() + Tuning.RepeatGap }
	end
end

function SoundMixController:_playFromMixer(key: string)
	local stand = self:_standOf(key)
	self:PlayKey(key, if self._view.FromStand and stand then stand.Speaker else inFrontOfCamera())
end

function SoundMixController:Select(key: string)
	if self._selected ~= key then
		self._audio:SetCompare(nil)
		self._selected = key
		self._message = ""
	end
end

---------------------------------------------------------------------------
-- Scenes
---------------------------------------------------------------------------
local function padPosition(): Vector3?
	local pad = CollectionService:GetTagged(Tags.SoundScenePad)[1]
	return if pad and pad:IsA("BasePart") then pad.Position else nil
end

-- In front of a key's stand, or onto the scene pad with no key (the server moves you).
function SoundMixController:_goTo(key: string?)
	self._trove:AddPromise(self._stage:GoTo(key):catch(function(err)
		self._message = "Couldn't move you: " .. tostring(err)
	end))
end

function SoundMixController:StopScene()
	local playing = self._scene
	if playing == nil then
		return
	end
	self._scene = nil
	for _, handle in playing.Handles do
		handle:Stop(Tuning.SceneFade)
	end
	self._audio:SetMuffle(0)
	self._audio:SetReverb("None")
end

function SoundMixController:PlayScene(scene: SoundScenes.Scene)
	local origin = padPosition()
	if origin == nil then
		self._message = "The scene pad hasn't loaded yet"
		return
	end
	self:StopAll()
	self:_goTo(nil)
	self._audio:SetReverb(scene.Reverb)
	self._audio:SetMuffle(scene.Muffle or 0)
	local playing = { Scene = scene, Handles = {}, Shots = {} }
	for _, layer in scene.Layers do
		local at = origin + layer.At
		if layer.Every then
			table.insert(playing.Shots, { Layer = layer, At = at, Next = time() + self._random:NextNumber(0.2, layer.Every[2]) })
		else
			local handle = self._audio:Loop(layer.Key, at, layer.Level or 1, layer.Range)
			if handle then
				handle:SetPitch(layer.Pitch or 1)
				table.insert(playing.Handles, handle)
			end
		end
	end
	self._scene = playing
end

function SoundMixController:_step()
	local now = time()
	for key, playing in self._playing do
		if playing.Repeat and now >= playing.Next then
			playing.Next = now + Tuning.RepeatGap
			self._audio:Play(key, playing.At, { Force = true })
		end
	end
	if self._scene then
		for _, shot in self._scene.Shots do
			if now >= shot.Next then
				local layer = shot.Layer
				shot.Next = now + self._random:NextNumber(layer.Every[1], layer.Every[2])
				self._audio:Play(layer.Key, shot.At, { Volume = layer.Level, Pitch = layer.Pitch, Range = layer.Range })
			end
		end
	end
	for _, stand in self._stands do
		stand.Status:set((self:_statusOf(stand.Key)))
		stand.Action:set(if self._playing[stand.Key] then "Stop" else "Play")
	end
end

-- What a sign and the list say about a key.
function SoundMixController:_statusOf(key: string): string
	local entry = self._audio:Entry(key)
	local parts = {}
	if entry.Asset == "" then
		table.insert(parts, "No sound yet")
	elseif self._audio:LoadState(entry.Asset) == "Failed" then
		table.insert(parts, "Can't load")
	end
	if self._playing[key] then
		table.insert(parts, "Playing")
	end
	if self._audio:IsChanged(key) then
		table.insert(parts, "Changed")
	end
	return table.concat(parts, " · ")
end

---------------------------------------------------------------------------
-- Stands
---------------------------------------------------------------------------
function SoundMixController:_onStandAdded(model: Instance)
	local key = model:GetAttribute("Key")
	if self._stands[model] or typeof(key) ~= "string" or SoundConfig.Sounds[key] == nil then
		return
	end
	local speaker = model:FindFirstChild("Speaker")
	local sign = model:FindFirstChild("Sign")
	local status = sign and sign:FindFirstChild("Status", true)
	if not (speaker and speaker:IsA("BasePart") and status) then
		return
	end
	local trove = Trove.new()
	local stand: Stand = { Key = key, Speaker = speaker, Trove = trove, Status = Value(""), Action = Value("Play") }
	trove:Add(New("ProximityPrompt")({
		ActionText = stand.Action,
		ObjectText = key,
		KeyboardKeyCode = Enum.KeyCode.E,
		MaxActivationDistance = Tuning.PromptRange,
		RequiresLineOfSight = false,
		Exclusivity = Enum.ProximityPromptExclusivity.OnePerButton,
		Parent = PromptLocation.Parent(speaker),
		[OnEvent("Triggered")] = function()
			self:Select(key)
			if self._playing[key] then
				self:Stop(key)
			else
				self:PlayKey(key, speaker)
			end
		end,
	}))
	Hydrate(status)({ Text = stand.Status })
	self._stands[model] = stand
end

function SoundMixController:_onStandRemoved(model: Instance)
	local stand = self._stands[model]
	if stand then
		self._stands[model] = nil
		self:Stop(stand.Key)
		stand.Trove:Destroy()
	end
end

---------------------------------------------------------------------------
-- Mixer window
---------------------------------------------------------------------------
-- Iris gives a widget its place once, when it first appears, from how many
-- widgets came before it that frame. So anything that comes and goes sits in a
-- block: the outer group keeps its place, and everything inside is made anew
-- (in order) whenever `contents`, which names what's shown, changes.
local function block(id: string, contents: string, draw: () -> ())
	IrisBind.Push(id)
	Iris.Group()
	IrisBind.Push("contents" .. contents)
	Iris.Group()
	draw()
	Iris.End()
	IrisBind.Pop()
	Iris.End()
	IrisBind.Pop()
end

-- Runs a SoundMixService call and shows what came back.
function SoundMixController:_call(name: string, ...)
	self._message = "Working…"
	self._trove:AddPromise(self._service[name](self._service, ...)
		:andThen(function(ok: boolean, message: string?)
			self._message = message or (if ok then "Done" else "That didn't work")
		end)
		:catch(function(err)
			self._message = "Failed: " .. tostring(err)
		end))
end

function SoundMixController:_input(field: string, label: string, hint: string)
	IrisBind.Push(field)
	Iris.InputText({ label, hint }, { text = IrisBind.State(self._view, field) })
	IrisBind.Pop()
end

-- A button that asks before it acts. True on the frame the answer is yes.
function SoundMixController:_confirmed(id: string, label: string, question: string): boolean
	local yes = false
	IrisBind.Push(id)
	if self._confirm == id then
		Iris.SameLine()
		Iris.Text({ question })
		if Iris.Button({ "Yes" }).clicked() then
			self._confirm = ""
			yes = true
		end
		if Iris.Button({ "No" }).clicked() then
			self._confirm = ""
		end
		Iris.End()
	elseif Iris.Button({ label }).clicked() then
		self._confirm = id
	end
	IrisBind.Pop()
	return yes
end

function SoundMixController:_drawDraft()
	local draft, published = self._audio:Draft(), self._audio:Published()
	if not draft.Ready then
		Iris.Text({ "Loading the draft…" })
		return
	end
	local changed = #self._audio:ChangedKeys()
	Iris.Text({ string.format("Draft: %s · %d sounds differ from the code · published version %d", draft.Status, changed, published.Version) })
	if draft.Error then
		Iris.Text({ "Can't save: " .. draft.Error })
	end
	if self:_confirmed("Publish", "Publish", "Send this mix to players (new servers)?") then
		self:_call("Publish")
	end
	if self:_confirmed("Revert", "Revert draft", "Drop every change since the last publish?") then
		self._audio:SetCompare(nil)
		self:_call("RevertDraft")
	end
	if published.CanUndo and self:_confirmed("Undo", "Undo publish", "Publish the mix from before again?") then
		self:_call("UndoPublish")
	end
	if self._message ~= "" then
		Iris.Text({ self._message })
	end
end

function SoundMixController:_useAsset(key: string, asset: string)
	local entry = self._audio:Entry(key)
	self._audio:SetCompare(nil)
	entry.Asset = asset
	self._audio:Changed(key) -- a playing loop swaps over by itself
	if asset ~= "" and not (entry.Loop and self._playing[key]) then
		self:_playFromMixer(key)
	end
end

function SoundMixController:_candidateRows(key: string): { any }
	local original = SoundConfig.Sounds[key].Asset
	local rows = { { Asset = original, Name = if original == "" then "None" else "The code's sound", Note = "", Pasted = false } }
	for _, item in SoundConfig.Candidates[key] or {} do
		table.insert(rows, { Asset = item.Asset, Name = item.Name, Note = item.Source .. ", " .. item.Licence, Pasted = false })
	end
	local pasted = self._audio:Draft().Candidates
	for _, item in pasted and pasted[key] or {} do
		table.insert(rows, { Asset = item.Asset, Name = item.Name, Note = "licence not recorded", Pasted = true })
	end
	return rows
end

function SoundMixController:_drawCandidates(key: string, rows: { any })
	Iris.SeparatorText({ "Recordings (click one to hear it and use it)" })
	local now = self._audio:Entry(key).Asset
	for i, row in rows do
		IrisBind.Push("candidate" .. i)
		Iris.SameLine()
		if Iris.Button({ (if row.Asset == now then "▶ " else "   ") .. row.Name }).clicked() then
			self:_useAsset(key, row.Asset)
		end
		local state = self._audio:LoadState(row.Asset)
		local note = row.Note
		if state == "Failed" then
			note = "CAN'T LOAD (wrong id, or this game has no permission)  " .. note
		elseif state == "Loading" then
			note = "loading…  " .. note
		end
		Iris.Text({ note })
		if row.Pasted and Iris.SmallButton({ "Remove" }).clicked() then
			self:_call("RemoveCandidate", key, row.Asset)
		end
		Iris.End()
		IrisBind.Pop()
	end
	self:_input("Paste", "Roblox audio id", "id or link")
	if Iris.Button({ "Add to the list" }).clicked() and self._view.Paste ~= "" then
		self:_call("AddCandidate", key, self._view.Paste)
		self._view.Paste = ""
	end
end

-- "Volume 0.4 → 0.5" for each field that isn't as published.
function SoundMixController:_differences(key: string): string
	local entry = self._audio:Entry(key)
	local published = self._audio:Published().Keys[key] or {}
	local parts = {}
	for _, field in Rules.FieldOrder do
		local before = if published[field] ~= nil then published[field] else (SoundConfig.Sounds[key] :: any)[field]
		if math.abs(entry[field] - before) > 5e-4 then
			table.insert(parts, string.format("%s %g → %g", field, before, math.round(entry[field] * 1000) / 1000))
		end
	end
	local asset = published.Asset or SoundConfig.Sounds[key].Asset
	if entry.Asset ~= asset then
		table.insert(parts, "another recording")
	end
	return table.concat(parts, ", ")
end

function SoundMixController:_drawSelected()
	local key = self._selected
	local entry = if key ~= "" then self._audio:Entry(key) else nil
	if entry == nil then
		Iris.Text({ "Press E at a stand, or pick a sound from the list below." })
		return
	end
	local comparing = self._audio:Comparing() == key
	Iris.SeparatorText({ string.format("%s  [%s, %s]", key, entry.Bus, if entry.Loop then "loop" else "one-shot") })
	Iris.SameLine()
	if Iris.Button({ if self._playing[key] then "Stop" else "Play" }).clicked() then
		if self._playing[key] then
			self:Stop(key)
		else
			self:_playFromMixer(key)
		end
	end
	if Iris.Button({ "Solo" }).clicked() then
		self:StopAll(key)
		if not self._playing[key] then
			self:_playFromMixer(key)
		end
	end
	if Iris.Button({ "Stop all" }).clicked() then
		self:StopAll()
	end
	if Iris.Button({ "Go to its stand" }).clicked() then
		self:_goTo(key)
	end
	Iris.End()
	Iris.SameLine()
	IrisBind.Checkbox(self._view, "FromStand", "Play from its stand")
	if not entry.Loop then
		IrisBind.Checkbox(self._view, "Repeat", "Repeat")
	end
	Iris.End()
	if not entry.Loop and self._view.Repeat then
		IrisBind.Slider(Tuning, "RepeatGap", "Repeat every (s)", 0.2, 10, 0.1)
	end

	if not comparing then
		local differences = self:_differences(key)
		Iris.Text({ if differences == "" then "As published." else "Since the last publish: " .. differences })
	end
	if self._audio:Published().Keys[key] then
		Iris.Text({ "The published mix overrides the code for this sound." })
	end
	Iris.SameLine()
	if Iris.Button({ if comparing then "Back to the draft" else "Compare with published" }).clicked() then
		self._audio:SetCompare(if comparing then nil else key)
	end
	if not comparing and Iris.Button({ "Reset to the code's values" }).clicked() then
		self._audio:ResetKey(key)
	end
	if Iris.Button({ "Print as code" }).clicked() then
		print("[SoundMix]\n" .. self._audio:ConfigLine(key))
	end
	Iris.End()
	self._audio:DrawKeyEditor(key)
end

function SoundMixController:_drawScenes()
	Iris.Text({ "Sounds that happen together, around the pad. You're moved there." })
	local playing = self._scene
	for i, scene in SoundScenes do
		IrisBind.Push("scene" .. i)
		local on = playing ~= nil and playing.Scene == scene
		if Iris.Button({ (if on then "Stop: " else "Play: ") .. scene.Name }).clicked() then
			if on then
				self:StopScene()
			else
				self:PlayScene(scene)
			end
		end
		if on then
			local seen = {}
			for j, layer in scene.Layers do
				if not seen[layer.Key] then
					seen[layer.Key] = true
					IrisBind.Push("layer" .. j)
					if Iris.SmallButton({ "    tune " .. layer.Key .. (if self._audio:Has(layer.Key) then "" else "  (no sound yet)") }).clicked() then
						self:Select(layer.Key)
					end
					IrisBind.Pop()
				end
			end
		end
		IrisBind.Pop()
	end
end

function SoundMixController:_drawList()
	local view = self._view
	self:_input("Search", "Search", "part of a name")
	Iris.SameLine()
	IrisBind.Checkbox(view, "Missing", "No sound yet")
	IrisBind.Checkbox(view, "Changed", "Changed")
	if Iris.Button({ "Bus: " .. (SoundConfig.Buses[view.Bus] or "all") }).clicked() then
		view.Bus = (view.Bus + 1) % (#SoundConfig.Buses + 1)
	end
	Iris.End()

	local search = string.lower(view.Search)
	local filtered = search ~= "" or view.Missing or view.Changed or view.Bus > 0
	local shown = {}
	for _, key in KEYS do
		local entry = self._audio:Entry(key)
		if
			(search ~= "" and not string.find(string.lower(key), search, 1, true))
			or (view.Missing and entry.Asset ~= "")
			or (view.Changed and not self._audio:IsChanged(key))
			or (view.Bus > 0 and entry.Bus ~= SoundConfig.Buses[view.Bus])
		then
			continue
		end
		table.insert(shown, key)
	end
	block("rows", if filtered then table.concat(shown, ",") else "all", function()
		self:_drawRows(shown, filtered)
	end)
end

function SoundMixController:_drawRows(shown: { string }, filtered: boolean)
	if #shown == 0 then
		Iris.Text({ "Nothing matches." })
	end
	local group = ""
	for _, key in shown do
		local prefix = string.match(key, "^[^%.]+") or key
		if not filtered and prefix ~= group then
			if group ~= "" then
				Iris.End()
				IrisBind.Pop()
			end
			group = prefix
			IrisBind.Push("group" .. prefix)
			Iris.Tree({ prefix })
		end
		IrisBind.Push("row" .. key)
		local status = self:_statusOf(key)
		if Iris.SmallButton({ (if key == self._selected then "▶ " else "   ") .. key .. (if status ~= "" then "   " .. status else "") }).clicked() then
			self:Select(key)
		end
		IrisBind.Pop()
	end
	if group ~= "" then
		Iris.End()
		IrisBind.Pop()
	end
end

function SoundMixController:_draw()
	IrisBind.Clear()
	-- Fixed widths: a block has no width of its own for the usual shares to be of.
	Iris.PushConfig({ ContentWidth = UDim.new(0, 300), ItemWidth = UDim.new(0, 520) })
	local draft, published = self._audio:Draft(), self._audio:Published()
	block("draft", table.concat({ tostring(draft.Ready), tostring(draft.Error ~= nil), tostring(published.CanUndo == true), self._confirm, tostring(self._message ~= "") }, ","), function()
		self:_drawDraft()
	end)

	local key = self._selected
	local comparing = self._audio:Comparing() ~= nil
	local overridden = published.Keys[key] ~= nil
	block("selected", table.concat({ key, tostring(comparing), tostring(overridden), tostring(self._view.Repeat) }, ","), function()
		self:_drawSelected()
	end)
	local rows = if key ~= "" and not comparing then self:_candidateRows(key) else {}
	local assets = { key }
	for _, row in rows do
		table.insert(assets, row.Asset)
	end
	block("candidates", table.concat(assets, ","), function()
		if #rows > 0 then
			self:_drawCandidates(key, rows)
		end
	end)

	Iris.CollapsingHeader({ "Scenes" })
	block("scenes", if self._scene then self._scene.Scene.Name else "", function()
		self:_drawScenes()
	end)
	Iris.End()
	Iris.CollapsingHeader({ "All sounds" })
	self:_drawList()
	Iris.End()
	Iris.CollapsingHeader({ "Buses, reverb and weather" })
	self._audio:DrawMix()
	Iris.End()
	Iris.CollapsingHeader({ "Mixer settings and gizmos" })
	self:_drawSettings()
	Iris.End()
	Iris.PopConfig()
end

function SoundMixController:_drawSettings()
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos (the selected sound's stand)")
	IrisBind.Checkbox(DebugDraw, "Min", "Full volume inside (green)")
	IrisBind.Checkbox(DebugDraw, "Max", "Silent beyond (red)")
	Iris.Text({ "Rings of playing sounds: the Audio window, under Gizmos." })
	for _, e in TUNING do
		IrisBind.Slider(Tuning, e[1], e[2], e[3], e[4], e[5])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in MixerConfig do
			Tuning[key] = value
		end
	end
end

-- The selected stand's rings while it's silent (AudioController draws them for
-- whatever is playing).
function SoundMixController:_drawRings()
	if not DebugDraw.Enabled or Ceive.Enabled == false or self._selected == "" or self._playing[self._selected] then
		return
	end
	local stand = self:_standOf(self._selected)
	local entry = self._audio:Entry(self._selected)
	if stand and entry then
		local flat = CFrame.new(stand.Speaker.Position) * CFrame.Angles(math.pi / 2, 0, 0)
		if DebugDraw.Min then
			Ceive.PushProperty("Color3", Color3.fromRGB(90, 230, 120))
			Ceive.Circle:Draw(flat, math.max(entry.Min, 0.1), 32, 360)
		end
		if DebugDraw.Max then
			Ceive.PushProperty("Color3", Color3.fromRGB(240, 90, 80))
			Ceive.Circle:Draw(flat, entry.Max, 48, 360)
		end
	end
end

function SoundMixController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")
	self._service = Knit.GetService("SoundMixService")
	self._stage = Knit.GetService("SoundStageService")

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.SoundStand), function(instance)
		self:_onStandAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.SoundStand), function(instance)
		self:_onStandRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.SoundStand) do
		self:_onStandAdded(instance)
	end
	trove:Add(function()
		for model in self._stands do
			self:_onStandRemoved(model)
		end
		self:StopAll()
	end)

	local timer = trove:Add(Timer.new(Tuning.Step))
	trove:Connect(timer.Tick, function()
		self:_step()
	end)
	timer:Start()
	trove:Connect(RunService.RenderStepped, function()
		self:_drawRings()
	end)

	local panel = Knit.GetController("DebugPanelController")
	panel:SetGizmos(true) -- Min (green) and Max (red) rings
	trove:Add(panel:RegisterWindow("Mixer", function()
		self:_draw()
	end, { StartOpen = true, Size = Vector2.new(560, 680), Position = Vector2.new(20, 60) }))
end

function SoundMixController:Destroy()
	self._trove:Destroy()
end

return SoundMixController
