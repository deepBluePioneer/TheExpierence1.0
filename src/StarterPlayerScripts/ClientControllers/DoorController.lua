--!strict
--[[
	DoorController (client, cosmetics + debug only)

	Door panels are moved by the Simulation's Doors group and their state is
	owned by DoorService; this controller only:
	  - colours each wall button by its door (green open, red closed, amber locked)
	  - pushes the button in briefly when pressed (PressedAt attribute)
	  - plays sounds if DoorConfig has sound ids
	  - draws the "Doors" section of the debug window (F4) and its gizmos

	Buttons are local-only cosmetic changes (the server never moves them).
]]

local CollectionService = game:GetService("CollectionService")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)

local Tags = require(ReplicatedStorage.Source.Tags)
local DoorConfig = require(ReplicatedStorage.Source.Shared.DoorConfig)

-- Mirror of the server's tuning, for the panel (changes are sent to DoorService).
local Tuning = table.clone(DoorConfig)
local TUNING = {
	{ "OpenTime", 0.05, 5, 0.05 },
	{ "LiftClearance", 0, 10, 0.25 },
	{ "PromptHoldDuration", 0, 3, 0.05 },
	{ "MaxActivationDistance", 2, 30, 0.5 },
	{ "ButtonCooldown", 0, 5, 0.05 },
	{ "BlockPadding", 0, 3, 0.05 },
	{ "BlockLookAhead", 0, 2, 0.05 },
	{ "TrappedDepth", 0, 3, 0.05 },
}

local DebugDraw = {
	Enabled = false,
	Links = true,
	State = true,
	Blocking = true,
}
local GIZMO_GROUPS = {
	{ "Links", "Button -> door links (cyan)" },
	{ "State", "Door state: open (green) / closed (red)" },
	{ "Blocking", "Doorway volume, flashes yellow when blocked" },
}

type ButtonState = { Part: BasePart, Base: CFrame, LastPressedAt: number }

local DoorController = Knit.CreateController({ Name = "DoorController" })

function DoorController:KnitInit()
	self._trove = Trove.new()
	self._buttons = {} :: { [BasePart]: ButtonState }
end

local function playSound(id: string, parent: Instance)
	if id == "" then
		return
	end
	local sound = Instance.new("Sound")
	sound.SoundId = id
	sound.RollOffMaxDistance = 80
	sound.Parent = parent
	sound:Play()
	sound.Ended:Once(function()
		sound:Destroy()
	end)
end

function DoorController:_onButtonAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._buttons[instance] then
		return
	end
	self._buttons[instance] = { Part = instance, Base = instance.CFrame, LastPressedAt = -math.huge }
end

-- Every frame: button colour and press animation.
function DoorController:_renderButtons(now: number)
	for part, state in self._buttons do
		if part.Parent == nil then
			continue
		end
		local color = if part:GetAttribute("DoorLocked") == true
			then Tuning.LockedColor
			elseif part:GetAttribute("DoorOpen") == true then Tuning.OpenColor
			else Tuning.ClosedColor
		if part.Color ~= color then
			part.Color = color
		end

		local pressedAt = part:GetAttribute("PressedAt")
		if typeof(pressedAt) == "number" and pressedAt ~= state.LastPressedAt then
			state.LastPressedAt = pressedAt
			playSound(Tuning.ButtonSoundId, part)
		end
		local t = (now - state.LastPressedAt) / math.max(Tuning.PressTime, 1e-3)
		local push = if t >= 0 and t < 1 then math.sin(t * math.pi) * Tuning.PressDepth else 0
		local target = state.Base * CFrame.new(0, 0, push) -- +Z is into the wall (button faces out)
		if part.CFrame ~= target then
			part.CFrame = target
		end
	end
end

function DoorController:_drawGizmos(now: number)
	if not (DebugDraw.Enabled and Ceive.Enabled ~= false) then
		return
	end
	local doors = CollectionService:GetTagged(Tags.Door)
	for _, door in doors do
		if not door:IsA("BasePart") then
			continue
		end
		local closed = door:GetAttribute("DoorClosedCFrame")
		if DebugDraw.State then
			local open = door:GetAttribute("DoorOpen") == true
			Ceive.PushProperty("Color3", if open then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(255, 70, 60))
			Ceive.Box:Draw(door.CFrame, door.Size + Vector3.one * 0.1, false)
			Ceive.Text:Draw(door.Position + Vector3.new(0, door.Size.Y / 2 + 1.5, 0), string.format(
				"%s %s%s",
				tostring(door:GetAttribute("DoorId")),
				if open then "open" else "closed",
				if door:GetAttribute("Locked") then " (locked)" else ""
			), 14)
		end
		if DebugDraw.Blocking and typeof(closed) == "CFrame" then
			local blockedAt = door:GetAttribute("DoorBlockedAt")
			local recent = typeof(blockedAt) == "number" and now - blockedAt < 1
			Ceive.PushProperty("Color3", if recent then Color3.fromRGB(255, 230, 60) else Color3.fromRGB(120, 120, 120))
			local padding = Tuning.BlockPadding * 2
			Ceive.Box:Draw(closed, door.Size + Vector3.new(padding, padding, padding + 1), false)
		end
	end
	if DebugDraw.Links then
		Ceive.PushProperty("Color3", Color3.fromRGB(80, 220, 255))
		for part in self._buttons do
			local id = part:GetAttribute("DoorId")
			for _, door in doors do
				if door:IsA("BasePart") and door:GetAttribute("DoorId") == id then
					Ceive.Ray:Draw(part.Position, door.Position)
				end
			end
		end
	end
end

local function checkbox(target: { [string]: any }, key: string, label: string): boolean
	local changed = false
	Iris.PushId(key)
	local state = Iris.State(target[key])
	if state:get() ~= target[key] then
		state:set(target[key])
	end
	local box = Iris.Checkbox({ label }, { isChecked = state })
	if box.checked() or box.unchecked() then
		target[key] = state:get()
		changed = true
	end
	Iris.PopId()
	return changed
end

function DoorController:_drawPanel()
	local service = Knit.GetService("DoorService")
	local total, open, locked = 0, 0, 0
	for _, door in CollectionService:GetTagged(Tags.Door) do
		total += 1
		if door:GetAttribute("DoorOpen") == true then
			open += 1
		end
		if door:GetAttribute("Locked") == true then
			locked += 1
		end
	end
	Iris.Text({ string.format("%d doors  %d open  %d locked  %d buttons", total, open, locked, #CollectionService:GetTagged(Tags.DoorButton)) })

	Iris.SameLine()
	if Iris.Button({ "Open all" }).clicked() then
		service.SetAll:Fire(true)
	end
	if Iris.Button({ "Close all" }).clicked() then
		service.SetAll:Fire(false)
	end
	Iris.End()

	Iris.SeparatorText({ "Gizmos" })
	checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Tuning (server)" })
	for _, entry in TUNING do
		local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
		Iris.PushId(key)
		local state = Iris.State(Tuning[key])
		if state:get() ~= Tuning[key] then
			state:set(Tuning[key])
		end
		if Iris.SliderNum({ key, increment, min, max }, { number = state }).numberChanged() then
			Tuning[key] = state:get()
			service.SetTuning:Fire(key, Tuning[key])
		end
		Iris.PopId()
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, entry in TUNING do
			Tuning[entry[1]] = DoorConfig[entry[1]]
			service.SetTuning:Fire(entry[1], Tuning[entry[1]])
		end
	end
end

function DoorController:KnitStart()
	local trove = self._trove

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.DoorButton), function(instance)
		self:_onButtonAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.DoorButton), function(instance)
		self._buttons[instance :: BasePart] = nil
	end)
	for _, instance in CollectionService:GetTagged(Tags.DoorButton) do
		self:_onButtonAdded(instance)
	end

	-- Door movement sound when a door's target changes.
	local function watchDoor(instance: Instance)
		if instance:IsA("BasePart") then
			trove:Connect(instance:GetAttributeChangedSignal("DoorOpen"), function()
				playSound(Tuning.MoveSoundId, instance)
			end)
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Door), watchDoor)
	for _, instance in CollectionService:GetTagged(Tags.Door) do
		watchDoor(instance)
	end

	trove:Connect(RunService.RenderStepped, function()
		local now = time()
		self:_renderButtons(now)
		self:_drawGizmos(now)
	end)

	trove:Add(Knit.GetController("DebugPanelController"):Register("Doors", function()
		self:_drawPanel()
	end))
end

function DoorController:Destroy()
	self._trove:Destroy()
end

return DoorController
