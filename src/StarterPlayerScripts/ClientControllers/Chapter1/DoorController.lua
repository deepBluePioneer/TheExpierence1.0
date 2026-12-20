--!strict
--[[
	DoorController (client, cosmetics + debug only)

	Door panels are moved by the Simulation's Doors group and their state is
	owned by DoorService; this controller only:
	  - colours each wall button by its door (green open, red closed, amber locked,
	    or its key's color, dimmed, if a key opens it)
	  - opens and rattles the lock on a button a key opens (ButtonLock)
	  - hides the prompt of the button on the other side of the door
	  - pushes the button in briefly when pressed (PressedAt attribute)
	  - plays sounds if DoorConfig has sound ids
	  - draws the "Doors" section of the debug window (F4) and its gizmos

	Buttons are local-only cosmetic changes (the server never moves them).
]]

local CollectionService = game:GetService("CollectionService")
local Players = game:GetService("Players")
local ReplicatedStorage = game:GetService("ReplicatedStorage")
local RunService = game:GetService("RunService")

local Knit = require(ReplicatedStorage.Packages.Knit)
local Trove = require(ReplicatedStorage.Packages.Trove)
local Ceive = require(ReplicatedStorage.Packages.imgizmo)
local Iris = require(ReplicatedStorage.Packages.iris)
local IrisBind = require(ReplicatedStorage.Source.Shared.IrisBind)

local Tags = require(ReplicatedStorage.Source.Tags)
local DoorConfig = require(ReplicatedStorage.Source.Shared.DoorConfig)
local KeyConfig = require(ReplicatedStorage.Source.Shared.KeyConfig)
local DoorSide = require(ReplicatedStorage.Source.Shared.DoorSide)
local PromptLocation = require(ReplicatedStorage.Source.Shared.PromptLocation)
local ButtonLock = require(script.Parent.Parent.Parent.Components.ButtonLock)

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

-- Ours alone: how the locks move.
local LOCK_TUNING = {
	{ "LockedDim", 0, 1, 0.05 },
	{ "LockTurnTime", 0.05, 1, 0.05 },
	{ "LockPopTime", 0.05, 1, 0.01 },
	{ "LockDropTime", 0.1, 2, 0.05 },
	{ "LatchTime", 0.05, 2, 0.05 },
	{ "RattleTime", 0.1, 2, 0.05 },
	{ "RattleAngle", 0, 30, 1 },
}

local DebugDraw = {
	Enabled = false,
	Links = true,
	Sides = true,
	State = true,
	Blocking = true,
}
local GIZMO_GROUPS = {
	{ "Links", "Button -> door links (cyan)" },
	{ "Sides", "Buttons you can reach from this side (green) / can't (grey)" },
	{ "State", "Door state: open (green) / closed (red)" },
	{ "Blocking", "Doorway volume, flashes yellow when blocked" },
}

type ButtonState = { Part: BasePart, Base: CFrame, LastPressedAt: number }

local DoorController = Knit.CreateController({ Name = "DoorController" })

function DoorController:KnitInit()
	self._trove = Trove.new()
	self._buttons = {} :: { [BasePart]: ButtonState }
	self._panels = {} :: { [string]: BasePart } -- DoorId -> a panel of that door
	self._locks = {} :: { [Instance]: any }
	self._doorTroves = {} :: { [Instance]: any }
end

function DoorController:_onButtonAdded(instance: Instance)
	if not instance:IsA("BasePart") or self._buttons[instance] then
		return
	end
	self._buttons[instance] = { Part = instance, Base = instance.CFrame, LastPressedAt = -math.huge }
	if instance:GetAttribute("KeyId") then
		self._locks[instance] = ButtonLock.new(instance, Tuning :: any)
	end
end

function DoorController:_onButtonRemoved(instance: Instance)
	self._buttons[instance :: BasePart] = nil
	local lock = self._locks[instance]
	if lock then
		self._locks[instance] = nil
		lock:Destroy()
	end
end

-- Every frame: a button's prompt only reaches players on its side of the door.
-- (Its range goes to 0 on this client; Enabled is the server's.)
function DoorController:_renderPrompts()
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not (root and root:IsA("BasePart")) then
		return
	end
	for part in self._buttons do
		local prompt = PromptLocation.Prompt(part)
		local door = self._panels[part:GetAttribute("DoorId") :: string]
		if prompt then
			local reach = door == nil or DoorSide.Same(door, root.Position, PromptLocation.Position(part))
			local range = if reach then Tuning.MaxActivationDistance else 0
			if prompt.MaxActivationDistance ~= range then
				prompt.MaxActivationDistance = range
			end
		end
	end
end

-- Every frame: button colour and press animation.
function DoorController:_renderButtons(now: number)
	for part, state in self._buttons do
		if part.Parent == nil then
			continue
		end
		local key = KeyConfig.Keys[part:GetAttribute("KeyId") :: string]
		local color = if part:GetAttribute("DoorLocked") == true
			then (if key then key.Color:Lerp(Color3.new(), Tuning.LockedDim) else Tuning.LockedColor)
			elseif part:GetAttribute("DoorOpen") == true then Tuning.OpenColor
			else Tuning.ClosedColor
		if part.Color ~= color then
			part.Color = color
		end

		local pressedAt = part:GetAttribute("PressedAt")
		if typeof(pressedAt) == "number" and pressedAt ~= state.LastPressedAt then
			state.LastPressedAt = pressedAt
			self._audio:Play("Door.Button", part)
			if part:GetAttribute("DoorLocked") == true and part:GetAttribute("KeyId") == nil then
				self._audio:Play("Door.Denied", part)
			end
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
	if DebugDraw.Sides then
		for part in self._buttons do
			local prompt = PromptLocation.Prompt(part)
			local near = prompt ~= nil and prompt.MaxActivationDistance > 0
			Ceive.PushProperty("Color3", if near then Color3.fromRGB(80, 255, 120) else Color3.fromRGB(120, 120, 120))
			Ceive.Sphere:Draw(CFrame.new(PromptLocation.Position(part)), 0.5, 8, 360)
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
	IrisBind.Checkbox(DebugDraw, "Enabled", "Draw gizmos")
	for _, group in GIZMO_GROUPS do
		IrisBind.Checkbox(DebugDraw, group[1], group[2])
	end

	Iris.SeparatorText({ "Tuning (server)" })
	for _, entry in TUNING do
		local key, min, max, increment = entry[1], entry[2], entry[3], entry[4]
		if IrisBind.Slider(Tuning, key, key, min, max, increment) then
			service.SetTuning:Fire(key, Tuning[key])
		end
	end
	Iris.SeparatorText({ "Locks (this client)" })
	for _, e in LOCK_TUNING do
		IrisBind.Slider(Tuning, e[1], e[1], e[2], e[3], e[4])
	end
	if Iris.Button({ "Reset to defaults" }).clicked() then
		for _, e in LOCK_TUNING do
			Tuning[e[1]] = DoorConfig[e[1]]
		end
		for _, entry in TUNING do
			Tuning[entry[1]] = DoorConfig[entry[1]]
			service.SetTuning:Fire(entry[1], Tuning[entry[1]])
		end
	end
end

function DoorController:KnitStart()
	local trove = self._trove
	self._audio = Knit.GetController("AudioController")

	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.DoorButton), function(instance)
		self:_onButtonAdded(instance)
	end)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.DoorButton), function(instance)
		self:_onButtonRemoved(instance)
	end)
	for _, instance in CollectionService:GetTagged(Tags.DoorButton) do
		self:_onButtonAdded(instance)
	end

	-- Door movement sound when a door's target changes.
	local function watchDoor(instance: Instance)
		if instance:IsA("BasePart") and not self._doorTroves[instance] then
			local doorTrove = trove:Extend()
			self._doorTroves[instance] = doorTrove
			local id = instance:GetAttribute("DoorId")
			if typeof(id) == "string" then
				self._panels[id] = instance
			end
			doorTrove:Connect(instance:GetAttributeChangedSignal("DoorOpen"), function()
				self._audio:Play(if instance:GetAttribute("DoorOpen") == true then "Door.Open" else "Door.Close", instance)
			end)
		end
	end
	trove:Connect(CollectionService:GetInstanceAddedSignal(Tags.Door), watchDoor)
	trove:Connect(CollectionService:GetInstanceRemovedSignal(Tags.Door), function(instance: Instance)
		local doorTrove = self._doorTroves[instance]
		if doorTrove then
			self._doorTroves[instance] = nil
			doorTrove:Destroy()
		end
		for id, panel in self._panels do
			if panel == instance then
				self._panels[id] = nil
			end
		end
	end)
	for _, instance in CollectionService:GetTagged(Tags.Door) do
		watchDoor(instance)
	end

	trove:Connect(RunService.RenderStepped, function()
		local now = time()
		self:_renderButtons(now)
		self:_renderPrompts()
		for _, lock in self._locks do
			lock:Step(now)
		end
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
