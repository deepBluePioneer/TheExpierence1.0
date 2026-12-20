--!strict
--[[
	GradeController (client, cosmetics only): a colour grade per room.

	Rooms are the AmbienceZone boxes LevelBuilder "Audio" builds (one per room
	and corridor; the same boxes room sound and dust use). Each tagged box gets
	a GradeRoom component (a ZonePlus zone with localPlayerEntered /
	localPlayerExited), made in the tag's added handler and destroyed in its
	removed handler, so boxes streaming out and in are handled. The controller
	keeps the set of boxes the local player's character is in; the smallest one
	is the room (doorway overlaps pick the room you're stepping into).

	When the room changes, a local ColorCorrectionEffect "RoomGrade" in
	Lighting blends to that room's look (Tuning.Looks) over BlendTime. It sits
	on top of the level's own grade (Lighting.LevelGrade), so a neutral look
	changes nothing. Look: box's Grade attribute → the room's name →
	Tuning.Default. Outside every box: Tuning.Neutral.

	Lighting profile: each look's Light table sets the room's own exposure,
	ambient, sky diffuse, fog (Atmosphere) and glow (Bloom); keys it leaves out
	blend back to the level's values, read once the level is built (Workspace
	LevelReady). Cleanup puts the level's values back.

	Debug window (F4) section "Room grade": on/off, blend time, ZonePlus
	accuracy (Rebuild remakes the zones), the current room and look, sliders
	and a tint for every look plus its Lighting group (changes to the look
	you're in show at once),
	Print config, Reset to defaults; gizmos of the boxes. Workspace attribute
	RoomGradeDebug = true forces the gizmos on without the panel.
]]

local CollectionService = game:GetService("CollectionService")
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")
local Workspace = game:GetService("Workspace")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)

local Tags = require(ReplicatedStorage.Source.Tags)
local GradeConfig = require(ReplicatedStorage.Source.Shared.GradeConfig)
local GradeRoom = require(script.Parent.Parent.Parent.Components.GradeRoom)

type Look = GradeConfig.Look
type GradeRoom = GradeRoom.GradeRoom

-- Live copy of the frozen defaults: the panel edits it, code reads it on every change.
local function copyLooks(): { [string]: Look }
	local looks = {}
	for name, look in GradeConfig.Looks do
		local live = table.clone(look) :: any
		live.Light = table.clone(look.Light)
		looks[name] = live
	end
	return looks
end
local Tuning = table.clone(GradeConfig) :: any
Tuning.Looks = copyLooks()

local DebugDraw = { Enabled = false, Boxes = true, Current = true }
local DEBUG_ATTRIBUTE = "RoomGradeDebug"

local TUNING_RANGES = { -- key, min, max, step
	BlendTime = { 0, 5, 0.05 },
	Brightness = { -0.3, 0.3, 0.005 },
	Contrast = { -0.5, 0.5, 0.005 },
	Saturation = { -1, 1, 0.01 },
	Exposure = { -3, 2, 0.01 },
	Diffuse = { 0, 1, 0.01 },
	Fog = { 0, 1, 0.01 },
	Haze = { 0, 10, 0.05 },
	Glow = { 0, 3, 0.01 },
	GlowThreshold = { 0, 4, 0.01 },
}
-- Where each lighting key lives: { "Lighting" | "Atmosphere" | "Bloom", property }.
local LIGHT_TARGETS: { [string]: { string } } = {
	Exposure = { "Lighting", "ExposureCompensation" },
	Ambient = { "Lighting", "Ambient" },
	Diffuse = { "Lighting", "EnvironmentDiffuseScale" },
	Fog = { "Atmosphere", "Density" },
	Haze = { "Atmosphere", "Haze" },
	FogColor = { "Atmosphere", "Color" },
	Glow = { "Bloom", "Intensity" },
	GlowThreshold = { "Bloom", "Threshold" },
}
local LOOK_KEYS = { "Brightness", "Contrast", "Saturation" }
local ACCURACIES = { "Low", "Medium", "High", "Precise" }

local GradeController = Knit.CreateController({ Name = "GradeController" })

function GradeController:KnitInit()
	self._trove = Trove.new()
	self._rooms = {} :: { [BasePart]: GradeRoom }
	self._inside = {} :: { [GradeRoom]: boolean }
	self._current = nil :: GradeRoom?
	self._tweens = {} :: { Tween }
	self._effect = nil :: ColorCorrectionEffect?
	-- The level's own lighting, read once it's built (LevelReady); nil until then,
	-- and until then only the colour grade changes.
	self._base = nil :: { [string]: any }?
	self._targets = {} :: { [string]: Instance } -- Lighting, Atmosphere, Bloom
end

-- Reads the level's lighting (what rooms go back to) and the instances it lives on.
function GradeController:_captureBase()
	if self._base then
		return -- once: after this the values on this client are ours
	end
	local targets: { [string]: Instance } = { Lighting = Lighting }
	local atmosphere = Lighting:FindFirstChildOfClass("Atmosphere")
	local bloom = Lighting:FindFirstChildOfClass("BloomEffect")
	if atmosphere then
		targets.Atmosphere = atmosphere
	end
	if bloom then
		targets.Bloom = bloom
	end
	local base = {}
	for key, where in LIGHT_TARGETS do
		local target = targets[where[1]]
		if target then
			base[key] = (target :: any)[where[2]]
		end
	end
	self._targets = targets
	self._base = base
	self:_apply(0)
end

-- Puts the level's lighting back (cleanup).
function GradeController:_restoreBase()
	local base = self._base
	if base == nil then
		return
	end
	for key, where in LIGHT_TARGETS do
		local target = self._targets[where[1]]
		if target and target.Parent and base[key] ~= nil then
			(target :: any)[where[2]] = base[key]
		end
	end
end

function GradeController:_cancelTweens()
	for _, tween in self._tweens do
		tween:Cancel()
	end
	table.clear(self._tweens)
end

-- What each target should blend to: the colour grade, and the lighting keys
-- (the room's value, else the level's).
function GradeController:_goals(look: Look): { [Instance]: { [string]: any } }
	local goals: { [Instance]: { [string]: any } } = {}
	if self._effect then
		goals[self._effect] = {
			Brightness = look.Brightness,
			Contrast = look.Contrast,
			Saturation = look.Saturation,
			TintColor = look.Tint,
		}
	end
	local base = self._base
	if base == nil then
		return goals
	end
	for key, where in LIGHT_TARGETS do
		local target = self._targets[where[1]]
		local value = look.Light[key]
		if value == nil then
			value = base[key]
		end
		if target and target.Parent and value ~= nil then
			goals[target] = goals[target] or {}
			goals[target][where[2]] = value
		end
	end
	return goals
end

function GradeController:_lookName(room: GradeRoom?): string?
	return if room then room:Look(Tuning.Looks, Tuning.Default) else nil
end

function GradeController:_lookFor(room: GradeRoom?): Look
	local name = self:_lookName(room)
	return (if Tuning.Enabled and name then Tuning.Looks[name] else nil) or Tuning.Neutral
end

-- Blends the RoomGrade effect and the lighting to the current room's look.
function GradeController:_apply(blendTime: number)
	self:_cancelTweens()
	local goals = self:_goals(self:_lookFor(self._current))
	local info = TweenInfo.new(blendTime, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
	for target, goal in goals do
		if blendTime <= 0 then
			for property, value in goal do
				(target :: any)[property] = value
			end
		else
			local tween = TweenService:Create(target, info, goal)
			table.insert(self._tweens, tween)
			tween:Play()
		end
	end
end

-- The smallest box the character is in.
function GradeController:_pickRoom()
	local best: GradeRoom? = nil
	for room in self._inside do
		if best == nil or room.Volume < best.Volume then
			best = room
		end
	end
	if best ~= self._current then
		self._current = best
		self:_apply(Tuning.BlendTime)
	end
end

function GradeController:_onZoneAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._rooms[instance] then
		return
	end
	self._rooms[instance] = GradeRoom.new(instance, Tuning.Accuracy, function(room)
		self._inside[room] = true
		self:_pickRoom()
	end, function(room)
		self._inside[room] = nil
		self:_pickRoom()
	end)
end

function GradeController:_onZoneRemoved(instance: Instance)
	local room = self._rooms[instance :: BasePart]
	if room == nil then
		return
	end
	self._rooms[instance :: BasePart] = nil
	self._inside[room] = nil
	room:Destroy()
	self:_pickRoom()
end

-- Remakes every room's zone (after changing Accuracy, which a zone reads once).
function GradeController:_rebuild()
	local parts = {}
	for part in self._rooms do
		table.insert(parts, part)
	end
	for _, part in parts do
		self:_onZoneRemoved(part)
	end
	for _, instance in CollectionService:GetTagged(Tags.AmbienceZone) do
		self:_onZoneAdded(instance)
	end
end

local function slider(target: { [string]: any }, key: string): boolean
	local range = TUNING_RANGES[key]
	return IrisBind.Slider(target, key, key, range[1], range[2], range[3])
end

local function num(value: number): string
	return tostring(math.round(value * 1000) / 1000)
end

local function rgbText(c: Color3): string
	return string.format("rgb(%d, %d, %d)", math.round(c.R * 255), math.round(c.G * 255), math.round(c.B * 255))
end

-- One look as GradeConfig Lua: look(...) with its Light table when it has one.
local function lookLine(name: string, look: Look): string
	local c = look.Tint
	local head = string.format(
		"\t\t%s = look(%s, %s, %s, %d, %d, %d",
		name,
		num(look.Brightness),
		num(look.Contrast),
		num(look.Saturation),
		math.round(c.R * 255),
		math.round(c.G * 255),
		math.round(c.B * 255)
	)
	local light = {}
	for _, entry in GradeConfig.LightKeys do
		local key, value = entry[1], (look.Light :: any)[entry[1]]
		if value ~= nil then
			local text = if typeof(value) == "Color3" then rgbText(value) else num(value)
			table.insert(light, string.format("\t\t\t%s = %s,", key, text))
		end
	end
	if #light == 0 then
		return head .. "),"
	end
	return head .. ", {\n" .. table.concat(light, "\n") .. "\n\t\t}),"
end

-- A look's Lighting rows (shown straight under the look, not in a group of
-- their own, so they're easy to find): per key, a "use this room's value" checkbox and,
-- when used, its slider or colour. Returns true when anything changed.
function GradeController:_drawLight(look: Look): boolean
	local changed = false
	local light = look.Light :: any
	local base = self._base or {}
	Iris.SeparatorText({ "Lighting" })
	if self._base == nil then
		Iris.Text({ "(level not built yet: lighting starts once it is)" })
	end
	for _, entry in GradeConfig.LightKeys do
		local key, kind = entry[1], entry[2]
		IrisBind.Push(key)
		-- Driven by the state, not box.checked(): Iris fires checked() whenever
		-- a ticked box is (re)created, e.g. on opening this group, which used to
		-- overwrite every room value with the level's.
		local use = { Use = light[key] ~= nil }
		local useState = IrisBind.State(use, "Use") -- writes use.Use when you clicked
		Iris.Checkbox({ key .. " (room's own)" }, { isChecked = useState })
		if use.Use and light[key] == nil then
			light[key] = base[key] or (if kind == "color" then Color3.new(0, 0, 0) else 0)
			changed = true
		elseif not use.Use and light[key] ~= nil then
			light[key] = nil
			changed = true
		end
		if light[key] ~= nil then
			if kind == "color" then
				local colour = IrisBind.State(light, key)
				if Iris.InputColor3({ key }, { color = colour }).numberChanged() then
					light[key] = colour:get()
					changed = true
				end
			else
				changed = slider(light, key) or changed
			end
		elseif base[key] ~= nil then
			local value = base[key]
			Iris.Text({ "   level: " .. (if typeof(value) == "Color3" then rgbText(value) else num(value)) })
		end
		IrisBind.Pop()
	end
	return changed
end

function GradeController:_drawLooks(lookName: string?)
	local names = {}
	for name in Tuning.Looks do
		table.insert(names, name)
	end
	table.sort(names)
	for _, name in names do
		local look = Tuning.Looks[name]
		IrisBind.Push(name)
		Iris.Tree({ if name == lookName then name .. "  (here)" else name })
		local changed = false
		Iris.SeparatorText({ "Colour grade" })
		for _, key in LOOK_KEYS do
			changed = slider(look, key) or changed
		end
		IrisBind.Push("Tint")
		local tint = IrisBind.State(look, "Tint")
		if Iris.InputColor3({ "Tint" }, { color = tint }).numberChanged() then
			look.Tint = tint:get()
			changed = true
		end
		IrisBind.Pop()
		changed = self:_drawLight(look) or changed
		Iris.End()
		IrisBind.Pop()
		if changed and name == lookName then
			self:_apply(0)
		end
	end
	return names
end

function GradeController:_drawPanel()
	local room = self._current
	local lookName = self:_lookName(room)
	Iris.Text({
		if room then string.format("In: %s  (look %s)", room.Name, tostring(lookName)) else "In: no room box (neutral)",
	})

	Iris.SeparatorText({ "Gizmos" })
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	IrisBind.Checkbox(DebugDraw, "Boxes", "Room boxes (each in its look's tint)")
	IrisBind.Checkbox(DebugDraw, "Current", "Current room (white, labelled)")

	Iris.SeparatorText({ "Tuning" })
	if IrisBind.Checkbox(Tuning, "Enabled", "Room grades on") then
		self:_apply(Tuning.BlendTime)
	end
	slider(Tuning, "BlendTime")
	Iris.Text({ "ZonePlus accuracy (then Rebuild)" })
	IrisBind.Push("Accuracy")
	local accuracy = IrisBind.State(Tuning, "Accuracy")
	Iris.SameLine()
	for _, name in ACCURACIES do
		Iris.RadioButton({ name, name }, { index = accuracy })
	end
	Iris.End()
	IrisBind.Pop()
	if Iris.Button({ "Rebuild zones" }).clicked() then
		self:_rebuild()
	end

	Iris.SeparatorText({ "Looks" })
	local names = self:_drawLooks(lookName)

	if Iris.Button({ "Print config" }).clicked() then
		local lines = { "\tLooks = table.freeze({" }
		for _, name in names do
			table.insert(lines, lookLine(name, Tuning.Looks[name]))
		end
		table.insert(lines, "\t}),")
		print(table.concat(lines, "\n"))
	end
	Iris.SameLine()
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for key, value in GradeConfig do
			if key ~= "Looks" then
				Tuning[key] = value
			end
		end
		for name, look in GradeConfig.Looks do
			local live = Tuning.Looks[name]
			for key, value in look do
				(live :: any)[key] = value
			end
			live.Light = table.clone(look.Light) -- the config's own is frozen
		end
		self:_apply(0)
	end
	Iris.End()
end

function GradeController:_drawGizmos()
	local forced = Workspace:GetAttribute(DEBUG_ATTRIBUTE) == true
	if not ((DebugDraw.Enabled or forced) and Ceive.Enabled ~= false) then
		return
	end
	for _, room in self._rooms do
		if room == self._current and DebugDraw.Current then
			Ceive.PushProperty("Color3", Color3.new(1, 1, 1))
			Ceive.Box:Draw(room.CFrame, room.Size, false)
			local top = room.CFrame.Position + Vector3.new(0, room.Size.Y / 2 - 3, 0)
			Ceive.Text:Draw(top, room.Name .. " · " .. tostring(self:_lookName(room)), 14)
		elseif room ~= self._current and DebugDraw.Boxes then
			Ceive.PushProperty("Color3", self:_lookFor(room).Tint)
			Ceive.Box:Draw(room.CFrame, room.Size, false)
		end
	end
end

function GradeController:KnitStart()
	local trove = self._trove

	local effect = trove:Add(Instance.new("ColorCorrectionEffect"))
	effect.Name = "RoomGrade"
	effect.Parent = Lighting -- made here, so only this player sees it
	self._effect = effect
	self:_apply(0)
	trove:Add(function()
		self:_cancelTweens()
		self:_restoreBase()
	end)
	-- The level builds after the server starts: read its lighting once it's done.
	if Workspace:GetAttribute("LevelReady") == true then
		self:_captureBase()
	end
	trove:Connect(Workspace:GetAttributeChangedSignal("LevelReady"), function()
		if Workspace:GetAttribute("LevelReady") == true then
			self:_captureBase()
		end
	end)

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.AmbienceZone), function(instance)
		self:_onZoneRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.AmbienceZone) do
		self:_onZoneAdded(instance)
	end
	trove:Add(function()
		for _, room in self._rooms do
			room:Destroy()
		end
		table.clear(self._rooms)
		table.clear(self._inside)
	end)

	trove:Connect(RunService.RenderStepped, function()
		self:_drawGizmos()
	end)
	trove:Add(Knit.GetController("DebugPanelController"):Register("Room grade", function()
		self:_drawPanel()
	end))
end

return GradeController
